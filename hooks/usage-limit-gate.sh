#!/bin/bash
# Usage Limit rule (global CLAUDE.md): 5h or 7d window at >=100% means Claude
# Code is likely billing extra usage → stop all work until the user says go.
# Hooks don't receive rate_limits, so read the snapshot cc-statusline writes.
#   usage-limit-gate.sh          PreToolUse (all tools): deny while HIT
#   usage-limit-gate.sh prompt   UserPromptSubmit: inject additionalContext
# Fails OPEN on any error (missing/bad snapshot) so it never bricks a session.
set -u
MODE="${1:-pretool}"
IN=$(cat)
SNAP="${USAGE_LIMIT_SNAPSHOT:-$HOME/.claude/state/rate-limits.json}"
MARKER_DIR="${USAGE_LIMIT_MARKER_DIR:-/tmp}"
[ -r "$SNAP" ] || exit 0

deny() {
  jq -cn --arg r "$1" \
    '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:"deny",permissionDecisionReason:$r}}'
}

SID=$(printf '%s' "$IN" | jq -r '.session_id // "nosession"' 2>/dev/null) || exit 0
MARKER="$MARKER_DIR/claude-usage-override-$SID"
[ -e "$MARKER" ] && exit 0

# HIT = used >= 100 AND reset still in the future (expired window = ignore).
# Output: "<label> <seconds-until-reset>" per hit window, e.g. "7d 5400".
NOW=$(date +%s)
HITS=$(jq -r --argjson now "$NOW" '
  [["5h", .five_hour], ["7d", .seven_day]][]
  | select((.[1].used_percentage // 0) >= 100 and (.[1].resets_at // 0) > $now)
  | "\(.[0]) \(.[1].resets_at - $now | floor)"' "$SNAP" 2>/dev/null) || exit 0
[ -z "$HITS" ] && exit 0

SUMMARY=$(printf '%s\n' "$HITS" | while read -r label secs; do
  printf '%s 100%%, resets in %dh %dm; ' "$label" $((secs / 3600)) $((secs % 3600 / 60))
done)
SUMMARY="${SUMMARY%; }"
REASON="Usage limit hit ($SUMMARY) — likely billing extra usage. STOP all work now: tell the user in Vietnamese which limit is hit and when it resets; do NOT continue or downgrade models. Continue only if the user explicitly says so → main loop runs: touch $MARKER"

if [ "$MODE" = "prompt" ]; then
  jq -cn --arg c "$REASON" '{hookSpecificOutput:{hookEventName:"UserPromptSubmit",additionalContext:$c}}'
  exit 0
fi

# The override touch itself must pass, else the override is impossible.
CMD=$(printf '%s' "$IN" | jq -r '.tool_input.command // empty' 2>/dev/null)
printf '%s' "$CMD" | grep -qE "^[[:space:]]*touch[[:space:]]+[^;&|]*claude-usage-override-[^;&|]*$" && exit 0

deny "$REASON"
exit 0
