#!/bin/bash
# PreToolUse (mcp__chrome-devtools(-guest)?__.*): Browser MCP rule — user picks
# the devtools profile once per session (real vs devtools default/guest), then
# every devtools call must go through the picked MCP.
set -u
IN=$(cat)
SID=$(printf '%s' "$IN" | jq -r '.session_id // "nosession"')
TOOL=$(printf '%s' "$IN" | jq -r '.tool_name // empty')
MARK="/tmp/claude-browser-profile-$SID"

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

[ -s "$MARK" ] || deny "ASK the user first (AskUserQuestion): 'Profile của tôi' (mcp__chrome-devtools__*) or 'Mặc định devtools' (mcp__chrome-devtools-guest__*). Then run: echo real > $MARK  (or: echo guest > $MARK) ; retry with that MCP."
CHOSEN=$(cat "$MARK")
[ "$CHOSEN" = "$WANT" ] && exit 0
[ "$CHOSEN" = guest ] && USE=mcp__chrome-devtools-guest__ || USE=mcp__chrome-devtools__
deny "user picked '$CHOSEN' profile this session — use ${USE}* instead."
