#!/bin/bash
# PreToolUse (Bash, main loop): commit in a rule repo (CLAUDE.md + hooks/hook-lib.sh) → trim first.
# One-shot rule-trim-ok marker per commit, cleared after a SUCCESSFUL commit by review-mark-clear.sh.
# Not ~/company-scoped on purpose (Git Rules Scope exception).
set -u
IN=$(cat)
. "$(dirname "$0")/hook-lib.sh"
is_subagent "$IN" && exit 0 # subagents can't touch markers (marker-guard) — main loop owns the gate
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

MARKER=$(rule_trim_marker "$SID")
[ -f "$MARKER" ] && exit 0

pretool_decision deny "Rule repo commit: trim the pending diff first — duplicated/verbose comments & headers, dead or redundant code, repeated rule text (rule lives in ONE place: skill or CLAUDE.md), long sentences → terse caveman style; keep behavior. Then run \`touch $MARKER\` (own Bash call) and retry the commit."
exit 0
