#!/bin/bash
# PreToolUse hook (Bash): commit gates in one pass — debug-leftover scan, code
# review, then docs sync (review + docs merged from review-gate-commit.sh +
# docs-sync-gate.sh: same trigger, same scoping, one git-status run). All gates are evaluated and the
# unmet ones arrive in ONE deny with one combined touch line; the main loop handles all, retries once. Markers
# are cleared per successful commit by clear_commit_markers (hook-lib): review-mark-clear.sh for
# foreground commits, typecheck-queue.sh once a queued (background) commit succeeds.
# `git push` is NOT gated: push publishes commits (each already gated at
# commit time), not the working tree — gating it only re-flagged leftover
# foreign files the per-task staging rule (core.md Commit Messages) leaves alone.
set -u
IN=$(cat)
CMD=$(printf '%s' "$IN" | jq -r '.tool_input.command // empty')
# DRY: shared command-position matcher (hook-lib) — catches `git -C <path>
# commit` and wrapped commits, not `git log --grep commit`
. "$(dirname "$0")/hook-lib.sh"
is_git_commit "$CMD" || exit 0
SID=$(printf '%s' "$IN" | jq -r '.session_id // empty')
[ -z "$SID" ] && exit 0
CWD=$(printf '%s' "$IN" | jq -r '.cwd // empty')
[ -z "$CWD" ] && exit 0
REVIEWED="/tmp/claude-reviewed-$SID"
DOCSYNC="/tmp/claude-docsync-$SID"
DEBUGOK="/tmp/claude-debug-ok-$SID"
COMMENTOK="/tmp/claude-comment-ok-$SID"

# Every gate is evaluated, unmet ones collect here → ONE deny lists them all (one retry, not one per gate).
# GATES = numbered instructions; TOUCH = markers to touch once their item is done (optional ones named inline).
GATES=""; GATE_N=0; TOUCH=""
gate() { GATE_N=$((GATE_N + 1)); GATES="$GATES
$GATE_N. $1"; [ -z "${2:-}" ] || TOUCH="$TOUCH $2"; }
# DRY: JSON shape lives in hook-lib pretool_decision
deny() {
  trap - EXIT # denied commit keeps the debug-ok marker for the retry
  pretool_decision deny "$1"
  exit 0
}
# End of hook: no unmet gate → allow (consumes debug-ok via trap); else the combined deny.
finish() {
  [ "$GATE_N" -eq 0 ] && exit 0
  local then="then retry the commit (optional markers above: own Bash call, only when they apply)."
  [ -n "$TOUCH" ] && then="then ONE own Bash call: \`touch$TOUCH\` (append the optional markers above that apply) and retry the commit."
  # Merge commit: only logic-conflict resolutions need review (skill commit-flow Scope).
  [ "$MERGING" -eq 1 ] && then="$then Merge commit: review ONLY logic-conflict resolutions (focus = those files); trivial-only resolutions (imports/format/lockfile/version/i18n/comments) → no review/cleanup, just the touch + one-line reason in chat."
  deny "Commit gates: $GATE_N unmet — handle ALL in one pass, $then$GATES"
}

# Target-dir resolution + ~/company scoping shared across all git gates
. "$HOME/.claude/hooks/gate-lib.sh"
[ "$IN_SCOPE" -eq 0 ] && exit 0
# DRY: one merge-in-progress test (hook-lib), shared by both spots below
MERGING=0; is_merging "$REPO_ROOT" && MERGING=1

# Code Quality: no console.log/debugger on ADDED staged lines of code files.
# Runs before the markers early-exit so reviewed commits are still scanned.
# ponytail: staged diff only (`commit -a`/pathspec commits unscanned), merge
# commits skipped (incoming hunks aren't mine); widen if leftovers slip through.
if [ "$MERGING" -eq 0 ]; then
  DEBUG_HITS=$(git -C "$REPO_ROOT" diff --cached -U0 --no-color 2>/dev/null | RE="$CODE_FILE_RE" awk '
    /^\+\+\+ /{f=substr($0,5); sub(/^b\//,"",f); code=(f ~ ENVIRON["RE"]); next}
    /^@@/{split($3,a,","); ln=substr(a[1],2)+0; next}
    /^\+/{if (code && ($0 ~ /console\.log\(/ || $0 ~ /^\+[[:space:]]*debugger;?[[:space:]]*$/)) print f ":" ln ": " substr($0,2,60); ln++}' | head -5)
  # one-shot debug-ok / comment-ok, TTL (hook-lib marker_fresh); consumed (trap) only if the hook ends up allowing
  CONSUME=""
  if [ -n "$DEBUG_HITS" ]; then
    if marker_fresh "$DEBUGOK"; then
      CONSUME="$CONSUME $DEBUGOK"
    else
      gate "Debug leftovers (core.md Code Quality: no console.log/debugger in commits) — remove them. Intentional (CLI output etc.) → optional marker $DEBUGOK (covers one commit). Found:
$DEBUG_HITS"
    fi
  fi
  # Code Comments gate on ADDED lines: ticket ID / non-English / chronology / >2-line block (lint directives skipped).
  # ponytail: line heuristic, `//` inside a string can false-positive → marker; missing comments → cleanup (simplify) sweep.
  COMMENT_HITS=$(git -C "$REPO_ROOT" diff --cached -U0 --no-color 2>/dev/null | RE="$CODE_FILE_RE" perl -CS -Mutf8 -ne '
    sub flush { print "$rf:$rs [block of $rc comment lines, max 2]\n" if $rc > 2; $rc = 0 }
    END { flush() }
    if (/^\+\+\+ (?:b\/)?(.*)/) { flush(); $f = $1; $code = $f =~ /$ENV{RE}/; next }
    if (/^@@ -\S+ \+(\d+)/) { flush(); $ln = $1; next }
    next unless /^\+/;
    my $s = substr($_, 1); my $n = $ln++;
    next unless $code;
    my ($c) = $s =~ m{^\s*(?://|/\*|\*|\{/\*|#\s|--\s)(.*)};
    if (defined $c) {
      (my $t = $c) =~ s{\*/\s*\}?\s*$}{}; $t =~ s{^[\s*/]+}{};
      if ($t =~ /\S/ && $t !~ /^(?:eslint|prettier-ignore|\@ts-|istanbul|biome-ignore|webpack|noqa|type:)/) {
        unless ($rc) { $rf = $f; $rs = $n } $rc++;
      }
    } else { flush(); ($c) = $s =~ m{\s//\s(.*)} }
    next unless defined $c;
    my @why;
    push @why, "ticket ID" if $c =~ /\b(?:DP|CU)-[0-9a-z]+\b/i;
    push @why, "not English" if $c =~ /[àáảãạăắằẳẵặâấầẩẫậèéẻẽẹêếềểễệìíỉĩịòóỏõọôốồổỗộơớờởỡợùúủũụưứừửữựỳýỷỹỵđ]/i;
    push @why, "chronology" if $c =~ /\b(?:previously|no longer|originally|formerly|was (?:changed|replaced|removed)|changed from|instead of the old|old (?:logic|code|behavior|approach)|now (?:we|it))\b/i;
    print "$f:$n [", join(", ", @why), "] ", substr($c, 0, 70), "\n" if @why;
  ' | head -8)
  if [ -n "$COMMENT_HITS" ]; then
    if marker_fresh "$COMMENTOK"; then
      CONSUME="$CONSUME $COMMENTOK"
    else
      gate "Comments break core.md Code Comments — rewrite them. False positive (e.g. \`//\` inside a string) → optional marker $COMMENTOK (covers one commit). Found:
$COMMENT_HITS"
    fi
  fi
  [ -n "$CONSUME" ] && trap "rm -f$CONSUME" EXIT
fi

# Merge commit decided by the merge itself, not turn-wide edit state: no code path differs from both
# parents (gate-lib pending_code_files) → purely incoming / ours-theirs picks → skip review + docs gates.
SKIP_MERGE=0
[ "$MERGING" -eq 1 ] && [ -z "$(pending_code_files "$REPO_ROOT")" ] && SKIP_MERGE=1

# Post-review change gate: review-snapshot.sh hashed the pending code diff
# when the review started; code changed since → post-review fixes that the
# main loop must judge (re-review or self-approve). No snapshot (trivial-diff
# skip, no review ran) → gates behave as before.
# ponytail: snapshot cleared per commit (review-mark-clear.sh), so in a
# multi-group commit only the first group is compared; keep per-file hashes +
# subset check if later groups need it.
SNAP="/tmp/claude-review-snap-$SID"
REREVIEWOK="/tmp/claude-rereview-ok-$SID"
# Reviewer flow shared by both denies; full tier table lives in skill commit-flow.
REVIEW_HOW="reviewer tiers per skill commit-flow (same read-only brief + this task's paths): Codex available (\`~/.claude/hooks/codex-exec.sh --check\` exit 0) → small/normal \`codex-exec.sh review\` alone, risky/critical/>300 code lines round 1 = opus \`[review]\` Agent ∥ Codex; else / Codex failed / merge resolution → one \`[review] <summary>\` Claude Agent by risk: small → sonnet-medium, normal → sonnet-high, risky → opus-high, critical (auth/payment/API/migration/security) → opus-xhigh"
# rereview-ok = one-shot approval → TTL (hook-lib marker_fresh); reviewed/snap live until the commit.
if [ "$SKIP_MERGE" -eq 0 ] && [ -f "$REVIEWED" ] && [ -f "$SNAP" ] && ! marker_fresh "$REREVIEWOK"; then
  IFS=$'\t' read -r SNAP_ROOT SNAP_HASH < "$SNAP"
  if [ "$SNAP_ROOT" = "$REPO_ROOT" ] && [ "$(pending_code_hash "$REPO_ROOT")" != "$SNAP_HASH" ]; then
    gate "Code changed after the last review (post-review fixes) — needs work first. Judge the fixes yourself: risky or logic-changing (behavior/flow/business rules/API shape/shared code) → re-review now (new snapshot): $REVIEW_HOW; fix. Non-risky (mechanical/rename/comment/format/test-only/i18n text) → optional marker $REREVIEWOK, stating in one line why it's non-risky."
  fi
fi

# Review + docs gates: only when the markers are missing, not a pure-incoming merge, and code is pending.
STATUS=""; CODE_CHANGES=0
if [ "$SKIP_MERGE" -eq 0 ] && { [ ! -f "$REVIEWED" ] || [ ! -f "$DOCSYNC" ]; }; then
  STATUS=$(cd "$REPO_ROOT" 2>/dev/null && git status --porcelain 2>/dev/null)
  CODE_CHANGES=$(printf '%s' "$STATUS" | grep -cE "$CODE_FILE_RE" || true)
fi
[ "${CODE_CHANGES:-0}" -eq 0 ] && finish

if [ ! -f "$REVIEWED" ]; then
  gate "Pending diff contains $CODE_CHANGES unreviewed code file(s). Per the Code Review Before Commit/Push rule in global CLAUDE.md: (1) review the pending diff (staged + unstaged + untracked) now — $REVIEW_HOW; verify each finding vs code, Claude fixes — scope is the USER'S OWN changes only: skip hunks merely incoming from dev (merge commit → Merge note at the top); skip entirely if the diff is trivial (typo/comment/format/config); (2) fix critical findings; style/nit → fix if worth it, else list + why; your fix risky/logic-changing → re-review automatically, else touch $REREVIEWOK yourself and continue (no ask); + sibling sweep (same pattern repo-wide, fix twins) + browser re-test UI fixes, old and new cases (Fix re-test rule); (3) then $REVIEWED goes in the touch." "$REVIEWED"
fi

# docs-sync: only fires when no doc change rides along with the code change
# ponytail: doc detection = path heuristic (docs|specs dirs, .md files); widen if a project keeps docs elsewhere
DOC_CHANGES=$(printf '%s' "$STATUS" | grep -ciE '(^|/)(docs?|specs?)/|\.(md|mdx)$' || true)
if [ ! -f "$DOCSYNC" ] && [ "${DOC_CHANGES:-0}" -eq 0 ]; then
  gate "Docs Sync (decide after the review fixes, before commit): pending diff has $CODE_CHANGES code file(s) and NO doc changes. Per core.md Docs Sync: if this change alters project logic, business rules, architecture, API contracts, or conventions -> update the relevant EXISTING doc (docs/, specs, standards) NOW, in this same commit; if it is a refactor/visual tweak/bug fix with unchanged documented behavior -> no doc update, state that in one line. Then $DOCSYNC goes in the touch." "$DOCSYNC"
fi
finish
