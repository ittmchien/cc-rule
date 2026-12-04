#!/bin/bash
# PreToolUse (mcp__chrome-devtools__.*): Browser MCP rule — the MCP drives a
# logged-in Chrome profile: local + trusted hosts flow, rest asks.
# Approved hosts pass the rest of the session (state/browser-allow/<sid>; subagents share sid).
#   no arg: PreToolUse gate · `record`: PostToolUse, remember ran host · `allow <host>…`: chat OK
# ponytail: checks URL args only; in-page clicks / back can still leave.
set -u
ALLOW_DIR=${BROWSER_ALLOW_DIR:-$HOME/.claude/hooks/state/browser-allow}
if [ "${1:-}" = allow ]; then
  SID=${CLAUDE_CODE_SESSION_ID:?browser-domain-gate allow: CLAUDE_CODE_SESSION_ID unset}
  shift; [ $# -gt 0 ] || { echo "usage: browser-domain-gate.sh allow <host>..." >&2; exit 2; }
  mkdir -p "$ALLOW_DIR"
  printf '%s\n' "$@" | tr 'A-Z' 'a-z' >> "$ALLOW_DIR/$SID"
  echo "allowed this session: $*"; exit 0
fi
IN=$(cat)
URL=$(printf '%s' "$IN" | jq -r '.tool_input.url // empty')
SID=$(printf '%s' "$IN" | jq -r '.session_id // empty')
HOST=$(printf '%s' "$URL" | sed -nE 's#^[a-zA-Z]+://([^/?#@]*@)?(\[[^]]*\]|[^/:?#]+).*#\2#p' | tr 'A-Z' 'a-z')
is_allowed() { [ -n "$SID" ] && [ -n "$HOST" ] && grep -qxF "$HOST" "$ALLOW_DIR/$SID" 2>/dev/null; }

# DRY: shared decision JSON (hook-lib)
. "$(dirname "$0")/hook-lib.sh"
ask() { pretool_decision ask "Browser MCP rule: $1 — needs user approval (once → host allowed this session). User OK'd in chat → main loop runs \`~/.claude/hooks/browser-domain-gate.sh allow $HOST\`, retries (subagent: report BLOCKED)."; exit 0; }

[ -z "$URL" ] && exit 0
LOCAL='localhost|[^/:]+\.localhost|127\.[0-9.]+|0\.0\.0\.0|\[::1\]'
# Trusted remote dev hosts: diaflow admin/portal, devtify `<app>-dev[-local].*`
TRUSTED='(admin-dev|portal-dev)\.diaflow\.io|[a-z0-9-]+-dev(-local)?(\.[a-z0-9-]+)*\.devtify\.com'
# PostToolUse: an untrusted URL only runs after the user approved the ask → remember its host.
if [ "${1:-}" = record ]; then
  [[ "$URL" =~ ^(https?|wss?):// ]] && [ -n "$SID" ] && [ -n "$HOST" ] || exit 0
  printf '%s' "$URL" | grep -qiE "^(https?|wss?)://($LOCAL|$TRUSTED)([:/?#]|$)" && exit 0
  is_allowed || { mkdir -p "$ALLOW_DIR"; printf '%s\n' "$HOST" >> "$ALLOW_DIR/$SID"; }
  exit 0
fi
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
is_allowed && exit 0
ask "'$URL' is not localhost/trusted"
