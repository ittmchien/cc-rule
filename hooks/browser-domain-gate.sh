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
# Trusted remote dev hosts: diaflow admin/portal, devtify `<app>-dev[-local].*`
TRUSTED='(admin-dev|portal-dev)\.diaflow\.io|[a-z0-9-]+-dev(-local)?(\.[a-z0-9-]+)*\.devtify\.com'
# diaflow admin-portal cookie rule: host-only diaflow_session/diaflow_ws on
# `localhost` are shared with Next admin (cookies ignore ports) → portal boot logs
# the user out of admin. A localhost|*.localhost|[::1] URL whose PORT is served by an
# apps/admin-portal process → deny, browse 127.0.0.1 (separate cookie jar).
# ponytail: first listener pid only; port-less (80/443) URLs skipped; cwd match is
# path-based (`*/apps/admin-portal/*`), a portal started from elsewhere slips past
PORTAL_URL_RE='^(https?)://(localhost|[^/:?#]+\.localhost|\[::1\]):([0-9]+)([/?#].*)?$'
if [[ "$URL" =~ $PORTAL_URL_RE ]]; then
  PORT=${BASH_REMATCH[3]}
  LISTEN=$(lsof -nP -iTCP:"$PORT" -sTCP:LISTEN -Fpn 2>/dev/null)
  PID=$(printf '%s\n' "$LISTEN" | sed -n 's/^p//p' | head -1)
  SERVER_DIR=""
  [ -n "$PID" ] && SERVER_DIR=$(lsof -a -p "$PID" -d cwd -Fn 2>/dev/null | sed -n 's/^n//p' | head -1)
  case "$SERVER_DIR/" in
    */apps/admin-portal/*)
      MSG="admin-portal must be browsed via ${BASH_REMATCH[1]}://127.0.0.1:$PORT${BASH_REMATCH[4]} — localhost shares host-only diaflow_session/diaflow_ws cookies with Next admin (ports ignored) and logs the user out."
      printf '%s\n' "$LISTEN" | grep -qE '^n(\*|127\.0\.0\.1):' \
        || MSG="$MSG Server bound to ::1 only — restart with \`--host 127.0.0.1\` (yours) or ask the user (theirs)."
      pretool_decision deny "Browser MCP rule: $MSG"
      exit 0 ;;
  esac
fi
printf '%s' "$URL" | grep -qiE "^(about:|data:|file:|(https?|wss?)://($LOCAL|$TRUSTED)([:/?#]|$))" && exit 0
ask "'$URL' is not localhost/trusted"
