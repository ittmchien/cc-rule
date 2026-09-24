#!/bin/bash
# PreToolUse (mcp__playwright__.*|mcp__chrome-devtools(-guest)?__.*): Browser MCP rule —
# MCPs drive real Chrome (logged-in profiles): local + trusted hosts flow, rest asks.
# ponytail: checks URL args only; in-page clicks / back can still leave.
set -u
IN=$(cat)
TOOL=$(printf '%s' "$IN" | jq -r '.tool_name // empty')
URL=$(printf '%s' "$IN" | jq -r '.tool_input.url // empty')

ask() {
  jq -cn --arg r "Browser MCP rule: $1 — needs user approval." \
    '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:"ask",permissionDecisionReason:$r}}'
  exit 0
}

case "$TOOL" in *browser_run_code_unsafe) ask "arbitrary Playwright code" ;; esac
[ -z "$URL" ] && exit 0
LOCAL='localhost|[^/:]+\.localhost|127\.[0-9.]+|0\.0\.0\.0|\[::1\]'
TRUSTED='(admin-dev|portal-dev)\.diaflow\.io'
printf '%s' "$URL" | grep -qiE "^(about:|data:|file:|(https?|wss?)://($LOCAL|$TRUSTED)([:/?#]|$))" && exit 0
ask "'$URL' is not localhost/trusted"
