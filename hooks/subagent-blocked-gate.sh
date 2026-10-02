#!/bin/bash
# Stop hook (main loop only): marker-guard.sh logs subagent gate-marker denies
# to state/subagent-blocked/<session_id> because the subagent's own tool result
# never reaches the main loop. Surface that log here once, then move it out of
# the way so the next Stop passes (no infinite block loop).
set -u
IN=$(cat)
# SubagentStop may route here too — main loop only (DRY: shared hook-lib guard).
. "$(dirname "$0")/hook-lib.sh" || exit 0
is_subagent "$IN" && exit 0
SID=$(printf '%s' "$IN" | jq -r '.session_id // "nosession"')
LOG="$SUBAGENT_BLOCK_DIR/$SID" # DRY: same dir log_subagent_block writes (hook-lib)
[ -s "$LOG" ] || exit 0

CONTENT=$(cat "$LOG")
cat "$LOG" >> "$LOG.seen"
rm -f "$LOG"

LINES=$(printf '%s' "$CONTENT" | tr '\n' ';' | sed 's/;$//')
jq -cn --arg r "Subagent gate block(s) — handle before finishing: $LINES. For each: legit (user asked / rule allows) -> main loop touches the marker itself and redoes/resumes the step (SendMessage the agent or do it); otherwise tell the user what's blocked and ASK." \
  '{decision:"block",reason:$r}'
exit 0
