#!/bin/bash
# PreToolUse hook (Bash): Spawned Process Cleanup rule — dev-server port = the
# project's declared one (vite.config port / dev|start script -p|--port|PORT= /
# .env PORT) if free (explicit optional); busy → next free above it; none →
# lowest free from 3000; explicit in both fallbacks so parallel chats never race.
# Escape: DEV_PORT_SKIP=1 (turbo multi-server `yarn dev`, non-web servers).
# Override: user asked a specific port → /tmp/claude-dev-port-ok-<sid> (one-shot).
# No `.next` clearing (dropped 2026-10-14): Next 16.3 prunes stale output on start
# and keeps the Turbopack dev cache — wiping it forced cold compiles (CPU/RAM spikes).
# ponytail: raw command matched (quotes kept so `pgrep -f "next dev"` passes);
# `yarn workspace x dev` / `--cwd` forms not matched — add if they bite
set -u
IN=$(cat)
CMD=$(printf '%s' "$IN" | jq -r '.tool_input.command // empty')
[ -z "$CMD" ] && exit 0
# DRY: normalize_cmd (quoted text/heredocs = data, not a server start) + pretool_decision
. "$(dirname "$0")/hook-lib.sh"
CMD_N=$(normalize_cmd "$CMD")

ANCHOR='(^|[;&|(][[:space:]]*)'
ENVS='([A-Za-z_][A-Za-z0-9_]*=[^[:space:]]*[[:space:]]+)*'
END='([[:space:]]|$|[;&|)])'
BIN="((npx|bunx|yarn|pnpm)[[:space:]]+)?(next[[:space:]]+(dev|start)$END|vite([[:space:]]*($|[;&|)])|[[:space:]]+(dev|serve|preview)$END|[[:space:]]+-)|craco[[:space:]]+start|react-scripts[[:space:]]+start)"
SCRIPT="((yarn|pnpm|bun)([[:space:]]+run)?[[:space:]]+|npm[[:space:]]+(run[[:space:]]+)?)(dev|start)(:[^[:space:];&|]+)?$END"
printf '%s' "$CMD_N" | grep -qE "$ANCHOR$ENVS($BIN|$SCRIPT)" || exit 0
# Server (re)start → the purposeful-stop mark from next-server-gate is over; a later panic is real.
START_ROOT=$(git -C "$(printf '%s' "$IN" | jq -r '.cwd // "."')" rev-parse --show-toplevel 2>/dev/null)
[ -n "$START_ROOT" ] && rm -f "$(next_kill_mark "$START_ROOT")"
# A server paused on code edit still serves this dir → resume it (reuse rule below then applies to a live one).
[ -n "$START_ROOT" ] && next_resume "$START_ROOT"
printf '%s' "$CMD" | grep -q 'DEV_PORT_SKIP=1' && exit 0
# Sessions opened before 2026-10-14 still carry the old "rm -rf .next on every start" rule in context
# (CLAUDE.md loads at session start; this hook is live) → tell them. A real cache symptom → own command.
if printf '%s' "$CMD_N" | grep -qE 'rm[[:space:]]+-[a-zA-Z]*[rR][a-zA-Z]*[[:space:]]+[^;&|]*\.next([[:space:]/]|$|[;&|])'; then
  pretool_decision deny "Rule changed (CLAUDE.md Spawned Process Cleanup, 2026-10-14): keep .next on Next start — Next 16.3 prunes stale output itself and the Turbopack dev cache makes restarts fast; wiping it forces cold compiles (CPU/RAM). Start without \`rm -rf .next\`. Real cache symptom (stuck/slow compile, stale code served, Turbopack panic) → run \`rm -rf .next\` as its own command first."
  exit 0
fi
# User-requested port override: one-shot marker lets an explicit, free port
# through (checked after the served-dir rule, consumed on use)
SID=$(printf '%s' "$IN" | jq -r '.session_id // "nosession"')
PORT_MARK="/tmp/claude-dev-port-ok-$SID"

deny() {
  pretool_decision deny "Dev-server rule: $1 App dir already served (pgrep -f 'next dev' + ps cwd) → reuse it, don't start a 2nd (Spawned Process Cleanup rule). User asked a specific port → touch $PORT_MARK, retry with that explicit port."
  exit 0
}

# Target dir = last `cd` in the command, relative to .cwd
CWD=$(printf '%s' "$IN" | jq -r '.cwd // "."')
DIR=$(printf '%s' "$CMD_N" | grep -oE "${ANCHOR}cd[[:space:]]+[^;&|[:space:]]+" | tail -1 | sed -E "s/.*cd[[:space:]]+//; s#^~#$HOME#")
case "$DIR" in "") DIR=$CWD ;; /*) ;; *) DIR="$CWD/$DIR" ;; esac
# Served-dir rule: dev-server ownership = APP DIR, not port. A running server whose
# cwd is the target dir (or nested either way = same app) is the user's → reuse,
# never start a 2nd (2026-08-06: Next 16 shared .next/dev, killing mine killed
# theirs). Tests inject servers via PATH shims for pgrep/lsof (no code switch).
# DRY: real_dir / pid_cwd / is_same_app shared with dev-server-idle-kill.sh (hook-lib)
TARGET=$(real_dir "$DIR")
for pid in $(pgrep -f "$DEV_SERVER_PAT" 2>/dev/null); do
  [ "$pid" = "$$" ] && continue
  SERVER_DIR=$(pid_cwd "$pid")
  [ -z "$SERVER_DIR" ] && continue
  is_same_app "$TARGET" "$(real_dir "$SERVER_DIR")" || continue
  SERVER_PORT=$(lsof -nP -a -p "$pid" -iTCP -sTCP:LISTEN -Fn 2>/dev/null | sed -n 's/^n.*:\([0-9][0-9]*\)$/\1/p' | head -1)
  pretool_decision deny "Dev server already running for $TARGET (pid $pid${SERVER_PORT:+, port $SERVER_PORT}) — reuse it, do not start another (Spawned Process Cleanup rule)."
  exit 0
done
# Dev-server cap (2026-10-15): max DEV_SERVER_MAX servers machine-wide (RAM) → wait for a slot.
# Deploy/release test (checkout on deploy/* or release) has priority: kills every non-priority
# server (by pid, user-asked), writes the preempt notice others' starts/waiters see, never waits.
# ponytail: two waiters freed at once can both start (window = server boot secs); mkdir lock if it bites
if is_priority_app "$DIR"; then
  KILLED=""
  while IFS=$'\t' read -r SDIR SPORT; do
    [ -z "$SDIR" ] && continue
    is_priority_app "$SDIR" && continue
    "$(dirname "$0")/dev-server-idle-kill.sh" kill "$SPORT" "$SDIR"
    KILLED="$KILLED $SDIR:$SPORT"
  done <<< "$(dev_server_list)"
  printf '%s\n' "$TARGET" > "$DEV_PREEMPT_FILE"
  if [ -n "$KILLED" ]; then
    pretool_decision deny "Deploy priority: killed non-deploy dev servers:$KILLED. Their sessions are told to wait (their restart is blocked until this deploy server stops). Retry the same start now."
    exit 0
  fi
elif dev_slot_blocked; then
  pretool_decision deny "Dev-server cap: $DEV_SLOT_WHY. Never kill another session's/user's server for a slot. Wait: run \`~/.claude/hooks/dev-server-slot-wait.sh\` with run_in_background (no timeout, no polling from chat); when it exits, restart the server and resume the interrupted test."
  exit 0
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
# one-shot port override, TTL (hook-lib marker_fresh)
if [ -n "$GIVEN" ] && marker_fresh "$PORT_MARK" && [ -n "$(free_from "$GIVEN" "$GIVEN")" ]; then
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
