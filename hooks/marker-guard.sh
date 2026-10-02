#!/bin/bash
# PreToolUse (Bash): gate markers are MAIN-LOOP authority. A subagent touching
# claude-reviewed-/claude-docsync-/etc would self-approve past the review/docs/
# branch/completion gates without the work being done — deny any subagent Bash
# command referencing a gate-marker path. Main loop (no agent_type) flows free.
set -u
# shared marker list: MARKER_RE + log_subagent_block live in hook-lib.sh
. "$(dirname "$0")/hook-lib.sh"
IN=$(cat)
AGENT_TYPE=$(printf '%s' "$IN" | jq -r '.agent_type // empty')
[ -z "$AGENT_TYPE" ] && exit 0
CMD=$(printf '%s' "$IN" | jq -r '.tool_input.command // empty')
printf '%s' "$CMD" | grep -qE "$MARKER_RE" || exit 0

# SBG: main loop can't see this deny (subagent's own tool result), so log it
# for subagent-blocked-gate.sh (Stop hook) to surface. One line per block.
# ponytail: whitespace-split match, not a real shell tokenizer — quoted paths
# with spaces won't isolate cleanly, good enough for the marker-path case.
SID=$(printf '%s' "$IN" | jq -r '.session_id // "nosession"')
MATCH=$(printf '%s' "$CMD" | tr ' ' '\n' | grep -E "$MARKER_RE" | tr '\n' ',' | sed 's/,$//')
log_subagent_block "$SID" "$AGENT_TYPE" "$MATCH" "$CMD"

# DRY: shared decision JSON (hook-lib)
pretool_decision deny 'Gate markers are main-loop authority — do NOT retry or work around. Stop this step, finish what you can, and make the FIRST line of your final report: `BLOCKED: <marker> needed — <why/what you were doing>`. Main loop is notified automatically.'
exit 0
