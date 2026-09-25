#!/bin/bash
# PreToolUse (Bash): gate markers are MAIN-LOOP authority. A subagent touching
# claude-reviewed-/claude-docsync-/etc would self-approve past the review/docs/
# branch/completion gates without the work being done — deny any subagent Bash
# command referencing a gate-marker path. Main loop (no agent_type) flows free.
set -u
IN=$(cat)
[ -z "$(printf '%s' "$IN" | jq -r '.agent_type // empty')" ] && exit 0
CMD=$(printf '%s' "$IN" | jq -r '.tool_input.command // empty')
# guard fix: also cover branch-guard state files — a subagent rewriting the
# recorded original branch would bypass the branch rule same as a marker touch
printf '%s' "$CMD" | grep -qE '/tmp/claude-(reviewed|docsync|branch-ok|edit-routing|verified|edit-dirty|browser-profile)-|\.claude/hooks/state/' || exit 0
jq -cn '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:"deny",permissionDecisionReason:"Gate markers are main-loop authority — subagents never touch/remove them. Do your task, report back; the main loop satisfies its own gates."}}'
exit 0
