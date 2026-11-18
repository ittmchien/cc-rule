#!/bin/bash
# PreToolUse (Bash): commit in a rule repo (CLAUDE.md + hooks/hook-lib.sh) → trim first.
# Rule text staged (CLAUDE.md, skills/ agents/ commands/ rules/) → a finished `[trim]` agent is required: proof =
# hook-only rule-trim-done marker (rule-trim-done.sh, SubagentStop) and every staged rule file unchanged since it
# (mtime ≤ proof, index = worktree) — main loop and subagents alike. Other commits (hooks/ code…) → main-loop
# one-shot rule-trim-ok marker (TTL), cleared after a SUCCESSFUL commit by review-mark-clear.sh.
# Not ~/company-scoped on purpose (Git Rules Scope exception).
set -u
IN=$(cat)
. "$(dirname "$0")/hook-lib.sh"
CMD=$(printf '%s' "$IN" | jq -r '.tool_input.command // empty')
is_git_commit "$CMD" || exit 0
SID=$(printf '%s' "$IN" | jq -r '.session_id // empty')
[ -z "$SID" ] && exit 0
CWD=$(printf '%s' "$IN" | jq -r '.cwd // empty')
[ -z "$CWD" ] && exit 0

# gate-lib: REPO_ROOT from cwd / `cd` / `git -C` (its IN_SCOPE is ignored here)
. "$(dirname "$0")/gate-lib.sh"
[ -f "$REPO_ROOT/CLAUDE.md" ] && [ -f "$REPO_ROOT/hooks/hook-lib.sh" ] || exit 0
is_merging "$REPO_ROOT" && exit 0 # merge commit: incoming hunks aren't mine to trim

# `commit -a`/`--all` also commits unstaged tracked edits → judge vs HEAD, else the index.
# ponytail: pathspec commits (`git commit -- CLAUDE.md`) judged on the index only.
RANGE=--cached
normalize_cmd "$CMD" | grep -qE "${GIT_SUB}commit[^;&|]*[[:space:]](-[a-zA-Z]*a[a-zA-Z]*|--all)([[:space:]]|$)" && RANGE=HEAD
# Deletions excluded (--diff-filter=d): nothing left to trim → old ok-marker path.
RULE_FILES=$(git -C "$REPO_ROOT" diff "$RANGE" --name-only --diff-filter=d 2>/dev/null | grep -E '^(CLAUDE\.md|(skills|agents|commands|rules)/)')

TRIM_HOW="Rule repo commit: trim the pending diff first — duplicated/verbose comments & headers, dead or redundant code, repeated rule text (rule lives in ONE place: skill, CLAUDE.md or rules/core.md), long sentences → terse caveman style; keep behavior."
if [ -z "$RULE_FILES" ]; then
  is_subagent "$IN" && exit 0 # subagents can't touch markers (marker-guard) — main loop owns this gate
  MARKER=$(rule_trim_marker "$SID")
  marker_fresh "$MARKER" && exit 0
  pretool_decision deny "$TRIM_HOW Then run \`touch $MARKER\` (own Bash call) and retry the commit."
  exit 0
fi

# Rule text staged: proof must postdate every staged rule file (agent's own edits land before it finishes).
DONE=$(rule_trim_marker "$SID" done)
STALE=""
if [ -e "$DONE" ]; then
  T=$(mtime "$DONE")
  while IFS= read -r f; do
    if [ "$(mtime "$REPO_ROOT/$f")" -gt "$T" ] ||
       { [ "$RANGE" = --cached ] && ! git -C "$REPO_ROOT" diff --quiet -- "$f"; }; then
      STALE+="$f "
    fi
  done <<< "$RULE_FILES"
  [ -z "$STALE" ] && exit 0
fi
WHY="no finished \`[trim]\` agent this session"
[ -n "$STALE" ] && WHY="changed or unstaged after the last \`[trim]\` agent finished: ${STALE% }"
pretool_decision deny "$TRIM_HOW Staged rule text ($WHY) needs the trim AGENT, not a self-touched marker: spawn Agent description \`[trim] <summary>\` (subagent_type opus-<effort> — doc work; prompt: review + trim the pending rule diff in $REPO_ROOT, edit files in place, report what changed), WAIT for it to finish (the SubagentStop hook records the proof), \`git add\` its edits, retry the commit. Edit rule files after it finished → run it again. Subagent → stop, report \`BLOCKED: [trim] agent needed\`. A \`[trim]\` agent already finished and this still denies → hook can't see it: tell the user, never work around."
exit 0
