#!/bin/bash
# PostToolUse hook (Edit|Write): mark that code was edited this turn, so the
# Stop hook (completion-check-gate.sh) knows to force a completion re-check.
# Cleared on UserPromptSubmit by edit-routing-clear.sh.
set -u
IN=$(cat)
# streamline: scratchpad/tmp and ~/.claude config writes aren't project code —
# same scope as edit-routing (hook-lib.sh is_project_path, incl. ~/.claude/hooks)
. "$(dirname "$0")/hook-lib.sh"
FP=$(printf '%s' "$IN" | jq -r '.tool_input.file_path // empty')
is_project_path "$FP" || exit 0
SID=$(printf '%s' "$IN" | jq -r '.session_id // "nosession"')
touch "/tmp/claude-edit-dirty-$SID"
exit 0
