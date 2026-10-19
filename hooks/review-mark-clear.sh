#!/bin/bash
# PostToolUse hook (Bash): after a successful `git commit`, clear the reviewed
# marker so the NEXT commit requires a fresh review of its own diff.
set -u
IN=$(cat)
CMD=$(printf '%s' "$IN" | jq -r '.tool_input.command // empty')
# DRY: same commit matcher as commit-gates.sh (hook-lib) — `git -C <path>
# commit` / wrapped commits clear, `git log --grep commit` no longer does
. "$(dirname "$0")/hook-lib.sh"
is_git_commit "$CMD" || exit 0
# failed commit (e.g. pre-commit hook reject) keeps the review valid — don't
# clear. exit_code absent on older CC versions -> falls through to clear.
EC=$(printf '%s' "$IN" | jq -r '.tool_response.exit_code // empty')
[ -n "$EC" ] && [ "$EC" != "0" ] && exit 0
SID=$(printf '%s' "$IN" | jq -r '.session_id // empty')
[ -z "$SID" ] && exit 0
rm -f "/tmp/claude-reviewed-$SID" "/tmp/claude-docsync-$SID" \
  "/tmp/claude-review-snap-$SID" "/tmp/claude-rereview-ok-$SID" "$(review_round_file "$SID")"
# rule-trim-gate.sh: one trim approval = one commit
rm -f "$(rule_trim_marker "$SID")"
# cleanup pass: one cleanup = one commit
rm -f "$(cleanup_marker done "$SID")" "$(cleanup_marker skip "$SID")"
exit 0
