#!/bin/bash
# PreToolUse (mcp__chrome-devtools__.*): Browser MCP rule — the MCP drives a
# logged-in Chrome profile: local + trusted hosts flow, rest asks.
# ponytail: checks URL args only; in-page clicks / back can still leave.
set -u
IN=$(cat)
TOOL=$(printf '%s' "$IN" | jq -r '.tool_name // empty')
URL=$(printf '%s' "$IN" | jq -r '.tool_input.url // empty')

# DRY: shared decision JSON (hook-lib)
. "$(dirname "$0")/hook-lib.sh"
ask() { pretool_decision ask "Browser MCP rule: $1 — needs user approval."; exit 0; }

[ -z "$URL" ] && exit 0
LOCAL='localhost|[^/:]+\.localhost|127\.[0-9.]+|0\.0\.0\.0|\[::1\]'
TRUSTED='(admin-dev|portal-dev)\.diaflow\.io'
printf '%s' "$URL" | grep -qiE "^(about:|data:|file:|(https?|wss?)://($LOCAL|$TRUSTED)([:/?#]|$))" && exit 0
ask "'$URL' is not localhost/trusted"
