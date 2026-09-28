#!/bin/bash
# PreToolUse (mcp__chrome-devtools(-guest)?__.*): Browser MCP rule — devtools
# default = guest profile, no ask. First call per session picks: guest free →
# guest; guest held by another chat → real Chrome. User explicitly asked for real
# → `echo real > $MARK`. Pick sticks: every later call must use the picked MCP.
# ponytail: launched --isolated when guest was busy, other chat later freed it →
# gate sees free but guest calls still hit the isolated temp profile.
set -u
IN=$(cat)
SID=$(printf '%s' "$IN" | jq -r '.session_id // "nosession"')
TOOL=$(printf '%s' "$IN" | jq -r '.tool_name // empty')
MARK="/tmp/claude-browser-profile-$SID"
GUEST_DIR="$HOME/.cache/chrome-devtools-mcp/chrome-devtools"

case "$TOOL" in
  mcp__chrome-devtools-guest__*) WANT=guest ;;
  mcp__chrome-devtools__*) WANT=real ;;
  *) exit 0 ;;
esac

deny() {
  jq -cn --arg r "Browser MCP rule: $1" \
    '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:"deny",permissionDecisionReason:$r}}'
  exit 0
}

# ppid chain of $1, one pid per line (depth-capped)
chain() {
  local pid="$1" depth=0
  while [ -n "$pid" ] && [ "$pid" -gt 1 ] && [ "$depth" -lt 20 ]; do
    echo "$pid"; pid=$(ps -o ppid= -p "$pid" 2>/dev/null | tr -d ' ')
    depth=$((depth+1))
  done
}

# Guest busy = a Chrome on the guest dir not under this session's claude
# (orphans count as busy, same as the launcher's dir_busy)
guest_busy() {
  local me p cpid
  for p in $(chain $$); do
    [ "$(basename "$(ps -o comm= -p "$p" 2>/dev/null)")" = claude ] && { me=$p; break; }
  done
  for cpid in $(pgrep -f -- "--user-data-dir=$GUEST_DIR( |$)"); do
    [ -n "${me:-}" ] && chain "$cpid" | grep -qx "$me" && continue
    return 0
  done
  return 1
}

if [ ! -s "$MARK" ]; then
  if [ "$WANT" = guest ]; then
    guest_busy && deny "guest profile held by another chat — use mcp__chrome-devtools__* (user's real Chrome) or mcp__playwright__* instead."
    echo guest > "$MARK"; exit 0
  fi
  guest_busy || deny "guest first — use mcp__chrome-devtools-guest__*. User explicitly asked for their real profile this session → run: echo real > $MARK ; retry."
  echo real > "$MARK"; exit 0
fi
CHOSEN=$(cat "$MARK")
[ "$CHOSEN" = "$WANT" ] && exit 0
[ "$CHOSEN" = guest ] && USE=mcp__chrome-devtools-guest__ || USE=mcp__chrome-devtools__
deny "'$CHOSEN' profile picked this session — use ${USE}* instead."
