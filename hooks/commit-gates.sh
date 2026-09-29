#!/bin/bash
# PreToolUse hook (Bash): commit gates in one pass — debug-leftover scan, code
# review, then docs sync (review + docs merged from review-gate-commit.sh +
# docs-sync-gate.sh: same trigger, same scoping, one git-status run). Each gate denies once with
# instructions; the main loop touches the named marker and retries. Markers
# are cleared per successful commit by review-mark-clear.sh.
# `git push` is NOT gated: push publishes commits (each already gated at
# commit time), not the working tree — gating it only re-flagged leftover
# foreign files the Task Hygiene rule says to leave alone.
set -u
IN=$(cat)
CMD=$(printf '%s' "$IN" | jq -r '.tool_input.command // empty')
# gate-bypass fix: regex, not substring — catches `git -C <path> commit` too
printf '%s' "$CMD" | grep -qE 'git([[:space:]]+[^[:space:]]+)*[[:space:]]+commit([[:space:]]|$)' || exit 0
SID=$(printf '%s' "$IN" | jq -r '.session_id // empty')
[ -z "$SID" ] && exit 0
CWD=$(printf '%s' "$IN" | jq -r '.cwd // empty')
[ -z "$CWD" ] && exit 0
REVIEWED="/tmp/claude-reviewed-$SID"
DOCSYNC="/tmp/claude-docsync-$SID"
DEBUGOK="/tmp/claude-debug-ok-$SID"

deny() {
  trap - EXIT # denied commit keeps the debug-ok marker for the retry
  jq -cn --arg r "$1" \
    '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:"deny",permissionDecisionReason:$r}}'
  exit 0
}

# Target-dir resolution + ~/company scoping shared across all git gates
. "$HOME/.claude/hooks/gate-lib.sh"
[ "$IN_SCOPE" -eq 0 ] && exit 0
GITDIR=$(cd "$REPO_ROOT" 2>/dev/null && git rev-parse --absolute-git-dir 2>/dev/null)

# Code Quality: no console.log/debugger on ADDED staged lines of code files.
# Runs before the markers early-exit so reviewed commits are still scanned.
# ponytail: staged diff only (`commit -a`/pathspec commits unscanned), merge
# commits skipped (incoming hunks aren't mine); widen if leftovers slip through.
if [ ! -f "$GITDIR/MERGE_HEAD" ]; then
  DEBUG_HITS=$(git -C "$REPO_ROOT" diff --cached -U0 --no-color 2>/dev/null | RE="$CODE_FILE_RE" awk '
    /^\+\+\+ /{f=substr($0,5); sub(/^b\//,"",f); code=(f ~ ENVIRON["RE"]); next}
    /^@@/{split($3,a,","); ln=substr(a[1],2)+0; next}
    /^\+/{if (code && ($0 ~ /console\.log\(/ || $0 ~ /^\+[[:space:]]*debugger;?[[:space:]]*$/)) print f ":" ln ": " substr($0,2,60); ln++}' | head -5)
  if [ -n "$DEBUG_HITS" ]; then
    [ -f "$DEBUGOK" ] || deny "CLAUDE.md Code Quality: no debug leftovers (console.log/debugger) in commits — remove them. Intentional (CLI output etc.) → \`touch $DEBUGOK\`, retry (covers one commit). Found:
$DEBUG_HITS"
    # marker consumed only if this hook ends up allowing the commit
    trap 'rm -f "$DEBUGOK"' EXIT
  fi
fi

[ -f "$REVIEWED" ] && [ -f "$DOCSYNC" ] && exit 0

# Merge commit with nothing of my own in it (no Edit/Write this turn → no
# kept-ours resolution to review): the diff is purely incoming → skip both
# gates. Conflict resolutions I typed set the dirty marker and stay gated.
[ -n "$GITDIR" ] && [ -f "$GITDIR/MERGE_HEAD" ] && [ ! -f "/tmp/claude-edit-dirty-$SID" ] && exit 0

STATUS=$(cd "$REPO_ROOT" 2>/dev/null && git status --porcelain 2>/dev/null)
CODE_CHANGES=$(printf '%s' "$STATUS" | grep -cE "$CODE_FILE_RE" || true)
[ "${CODE_CHANGES:-0}" -eq 0 ] && exit 0

if [ ! -f "$REVIEWED" ]; then
  deny "Pending diff contains $CODE_CHANGES unreviewed code file(s). Per the Code Review Before Commit/Push rule in global CLAUDE.md: (1) invoke the /code-review skill on the pending diff (staged + unstaged + untracked) now — scope is the USER'S OWN changes only: skip hunks merely incoming from dev, and for merge-conflict commits review only the resolutions where our side was kept; skip entirely if the diff is trivial (typo/comment/format/config); (2) fix critical findings; style/nit → fix if worth it, else list + why; your fix doubtful/risky → re-review automatically, else ask the user: review again or commit; + sibling sweep (same pattern repo-wide, fix twins) + browser re-test UI fixes, old and new cases (Fix re-test rule); (3) run: touch $REVIEWED ; (4) retry the commit."
fi

# docs-sync: only fires when no doc change rides along with the code change
# ponytail: doc detection = path heuristic (docs|specs dirs, .md files); widen if a project keeps docs elsewhere
DOC_CHANGES=$(printf '%s' "$STATUS" | grep -ciE '(^|/)(docs?|specs?)/|\.(md|mdx)$' || true)
[ "${DOC_CHANGES:-0}" -gt 0 ] && exit 0
deny "Docs Sync gate (after review loop, before commit): pending diff has $CODE_CHANGES code file(s) and NO doc changes. Per the Docs Sync rule in global CLAUDE.md: if this change alters project logic, business rules, architecture, API contracts, or conventions -> update the relevant EXISTING doc (docs/, specs, standards) NOW, in this same commit; if it is a refactor/visual tweak/bug fix with unchanged documented behavior -> no doc update, state that in one line. Then run: touch $DOCSYNC ; and retry the commit."
