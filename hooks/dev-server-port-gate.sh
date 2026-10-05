#!/bin/bash
# PreToolUse hook (Bash): Spawned Process Cleanup rule — dev-server port = the
# project's declared one (vite.config port / dev|start script -p|--port|PORT= /
# .env PORT) if free (explicit optional); busy → next free above it; none →
# lowest free from 3000; explicit in both fallbacks so parallel chats never race.
# Escape: DEV_PORT_SKIP=1 (turbo multi-server `yarn dev`, non-web servers).
# Override: user asked a specific port → /tmp/claude-dev-port-ok-<sid> (one-shot).
# Also enforces: a Next start must clear `.next` in the same command (never via
# package.json edits) — stale `.next` causes stuck/slow dev compiles. ponytail:
# raw command matched (quotes kept so `pgrep -f "next dev"` passes); `yarn
# workspace x dev` / `--cwd` forms not matched — add if they bite
set -u
IN=$(cat)
CMD=$(printf '%s' "$IN" | jq -r '.tool_input.command // empty')
[ -z "$CMD" ] && exit 0

ANCHOR='(^|[;&|(][[:space:]]*)'
ENVS='([A-Za-z_][A-Za-z0-9_]*=[^[:space:]]*[[:space:]]+)*'
END='([[:space:]]|$|[;&|)])'
BIN="((npx|bunx|yarn|pnpm)[[:space:]]+)?(next[[:space:]]+(dev|start)$END|vite([[:space:]]*($|[;&|)])|[[:space:]]+(dev|serve|preview)$END|[[:space:]]+-)|craco[[:space:]]+start|react-scripts[[:space:]]+start)"
SCRIPT="((yarn|pnpm|bun)([[:space:]]+run)?[[:space:]]+|npm[[:space:]]+(run[[:space:]]+)?)(dev|start)(:[^[:space:];&|]+)?$END"
printf '%s' "$CMD" | grep -qE "$ANCHOR$ENVS($BIN|$SCRIPT)" || exit 0
printf '%s' "$CMD" | grep -q 'DEV_PORT_SKIP=1' && exit 0
# User-requested port override: one-shot marker lets an explicit, free port
# through (checked after the .next rule, consumed on use)
SID=$(printf '%s' "$IN" | jq -r '.session_id // "nosession"')
PORT_MARK="/tmp/claude-dev-port-ok-$SID"

# DRY: JSON shape lives in hook-lib pretool_decision
. "$(dirname "$0")/hook-lib.sh"
deny() {
  pretool_decision deny "Dev-server rule: $1 App dir already served (pgrep -f 'next dev' + ps cwd) → reuse it, don't start a 2nd (Spawned Process Cleanup rule). User asked a specific port → touch $PORT_MARK, retry with that explicit port."
  exit 0
}

# .next rule: a Next start clears .next in the same command (never via
# package.json). Next = literal `next dev|start`, or target dir (last `cd`,
# relative to .cwd) holds next.config.*
CWD=$(printf '%s' "$IN" | jq -r '.cwd // "."')
DIR=$(printf '%s' "$CMD" | grep -oE "${ANCHOR}cd[[:space:]]+[^;&|[:space:]]+" | tail -1 | sed -E "s/.*cd[[:space:]]+//; s#^~#$HOME#")
case "$DIR" in "") DIR=$CWD ;; /*) ;; *) DIR="$CWD/$DIR" ;; esac
# Served-dir rule: dev-server ownership = APP DIR, not port. A running server whose
# cwd is the target dir (or nested either way = same app) is the user's → reuse,
# never start a 2nd (2026-08-06: Next 16 shared .next/dev, killing mine killed
# theirs). Tests inject servers via PATH shims for pgrep/lsof (no code switch).
real_dir() { (cd "$1" 2>/dev/null && pwd -P) || printf '%s' "$1"; }
TARGET=$(real_dir "$DIR")
# "vite( |$)|bin/vite" so a vitest watcher is not mistaken for a dev server.
for pid in $(pgrep -f "next dev|vite( |$)|bin/vite|expo start|next-server" 2>/dev/null); do
  [ "$pid" = "$$" ] && continue
  SERVER_DIR=$(lsof -a -p "$pid" -d cwd -Fn 2>/dev/null | sed -n 's/^n//p' | head -1)
  [ -z "$SERVER_DIR" ] && continue
  SERVER_DIR=$(real_dir "$SERVER_DIR")
  case "$TARGET/" in "$SERVER_DIR"/*) ;; *) case "$SERVER_DIR/" in "$TARGET"/*) ;; *) continue ;; esac ;; esac
  SERVER_PORT=$(lsof -nP -a -p "$pid" -iTCP -sTCP:LISTEN -Fn 2>/dev/null | sed -n 's/^n.*:\([0-9][0-9]*\)$/\1/p' | head -1)
  pretool_decision deny "Dev server already running for $TARGET (pid $pid${SERVER_PORT:+, port $SERVER_PORT}) — reuse it, do not start another (Spawned Process Cleanup rule)."
  exit 0
done
if printf '%s' "$CMD" | grep -qE "$ANCHOR$ENVS((npx|bunx|yarn|pnpm)[[:space:]]+)?next[[:space:]]+(dev|start)$END" \
  || ls "$DIR"/next.config.* >/dev/null 2>&1; then
  printf '%s' "$CMD" | grep -qE 'rm[[:space:]]+-(rf|fr)[[:space:]]+[^;&|]*\.next([[:space:]]|$|[;&|])' \
    || deny "Next start must clear .next first in the same command: \`rm -rf .next && <start>\` (never edit package.json)."
fi

port_of() { grep -oE '(-p|--port)[[:space:]=]+[0-9]+|(^|[^A-Za-z0-9_])PORT=[0-9]+' | head -1 | grep -oE '[0-9]+$'; }
# first free port in $1..$2 (empty if none)
free_from() {
  local p
  for p in $(seq "$1" "$2"); do
    [ -z "$(lsof -nP -iTCP:"$p" -sTCP:LISTEN -t 2>/dev/null)" ] && { echo "$p"; return; }
  done
}

# Declared port of DIR, first hit wins: vite.config port, package.json dev/start
# script, .env PORT. ponytail: vite regex takes the first `port: N`, assumed to
# be server.port (a `hmr: { port }` above it would fool it)
DECL=""
for f in "$DIR"/vite.config.*; do
  [ -z "$DECL" ] && [ -f "$f" ] && DECL=$(grep -oE 'port:[[:space:]]*[0-9]+' "$f" | head -1 | grep -oE '[0-9]+$')
done
if [ -z "$DECL" ] && [ -f "$DIR/package.json" ]; then
  DECL=$(jq -r '.scripts.dev // empty, .scripts.start // empty' "$DIR/package.json" 2>/dev/null | while IFS= read -r s; do
    n=$(printf '%s' "$s" | port_of); [ -n "$n" ] && { echo "$n"; break; }
  done)
fi
[ -z "$DECL" ] && [ -f "$DIR/.env" ] && DECL=$(sed -nE 's/^PORT=([0-9]+).*/\1/p' "$DIR/.env" | head -1)

GIVEN=$(printf '%s' "$CMD" | port_of)
HINT="next: \`-p N\`, vite: \`--port N\`, CRA/craco: \`PORT=N\`"

# diaflow admin-portal host rule: Vite binds [::1] only here → unreachable at
# 127.0.0.1, the only host the browser may use (localhost cookies collide with Next
# admin; see browser-domain-gate.sh). Vite start in an apps/admin-portal dir must
# pass --host 127.0.0.1. Runs before the port exits so every path is covered.
case "$TARGET/" in */apps/admin-portal/*)
  if ls "$DIR"/vite.config.* >/dev/null 2>&1 \
    && ! printf '%s' "$CMD" | grep -qE '(^|[[:space:]])--host[[:space:]=]+127\.0\.0\.1($|[[:space:];&|)])'; then
    pretool_decision deny "Dev-server rule: admin-portal must bind IPv4 (Vite default is [::1] only; the browser uses http://127.0.0.1:<port> so its cookies stay apart from Next admin). Add --host 127.0.0.1: \`cd apps/admin-portal && yarn dev --port ${GIVEN:-${DECL:-<port>}} --host 127.0.0.1\`."
    exit 0
  fi ;;
esac

# Port override marker: explicit free port wins over declared/fallback port
if [ -n "$GIVEN" ] && [ -f "$PORT_MARK" ] && [ -n "$(free_from "$GIVEN" "$GIVEN")" ]; then
  rm -f "$PORT_MARK"
  exit 0
fi

if [ -n "$DECL" ]; then
  if [ -n "$(free_from "$DECL" "$DECL")" ]; then
    # free: app's own config binds it, so no explicit port is fine
    { [ -z "$GIVEN" ] || [ "$GIVEN" = "$DECL" ]; } && exit 0
    deny "port $GIVEN: use the project's configured port $DECL."
  fi
  FREE=$(free_from $((DECL + 1)) $((DECL + 99)))
  [ -z "$FREE" ] && deny "configured port $DECL busy and none free in $((DECL + 1))-$((DECL + 99)) — ask the user which server to stop."
  [ "$GIVEN" = "$FREE" ] && exit 0
  deny "configured port $DECL busy → use next free port $FREE explicitly (${HINT//N/$FREE}); turbo/multi-server or non-web → prefix \`DEV_PORT_SKIP=1\`."
fi

FREE=$(free_from 3000 3099)
[ -z "$FREE" ] && deny "no free TCP port in 3000-3099 — ask the user which server to stop."
[ -z "$GIVEN" ] && deny "add explicit port $FREE — ${HINT//N/$FREE}; turbo/multi-server or non-web → prefix \`DEV_PORT_SKIP=1\`."
[ "$GIVEN" = "$FREE" ] || deny "port $GIVEN: use lowest free port $FREE (3000 ascending)."
exit 0
