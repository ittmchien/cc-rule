#!/bin/bash
# PostToolUse hook (Edit|Write): mark that code was edited this turn, so the
# Stop hook (completion-check-gate.sh) knows to force a completion re-check.
# Cleared on UserPromptSubmit by edit-routing-clear.sh.
set -u
IN=$(cat)
# streamline: scratchpad/tmp and ~/.claude writes aren't project code —
# don't trigger the completion re-check for them
FP=$(printf '%s' "$IN" | jq -r '.tool_input.file_path // empty')
case "$FP" in /tmp/*|/private/tmp/*|"$HOME/.claude/"*) exit 0 ;; esac
SID=$(printf '%s' "$IN" | jq -r '.session_id // "nosession"')
touch "/tmp/claude-edit-dirty-$SID"
exit 0
