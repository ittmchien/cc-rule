#!/usr/bin/env bash
# UserPromptSubmit hook: clear session-scoped per-turn markers so the next task
# starts fresh — edit-routing gate re-fires, and the completion-check dirty/
# verified state resets.
set -u
SID=$(cat | jq -r '.session_id // "nosession"')
rm -f "/tmp/claude-edit-routing-$SID" "/tmp/claude-edit-dirty-$SID" "/tmp/claude-verified-$SID"
exit 0
