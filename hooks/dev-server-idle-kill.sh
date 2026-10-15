#!/bin/bash
# Spawned Process Cleanup: a dev server I started for browser tests dies IDLE secs
# (default 900 = 15 min) after the last browser activity.
#   dev-server-idle-kill.sh arm <port> [app-dir]  after each browser test: start/reset timer
#   dev-server-idle-kill.sh touch                 PreToolUse chrome-devtools: reset every timer
#   dev-server-idle-kill.sh loop <port>           internal detached watcher (one per port)
#   dev-server-idle-kill.sh kill <port> <app-dir> kill now (deploy-priority preempt)
# Kill by pid: listener + its node/yarn/npm/pnpm/bun ancestors in the same app dir,
# never pattern pkill. Port now held by another app (mine died, theirs took it) → left alone.
# ponytail: `touch` resets ALL armed servers (any browser use keeps every one alive);
# per-port heartbeat if that ever matters.
set -u
IDLE=${DEV_IDLE_SECS:-900}
POLL=${DEV_IDLE_POLL:-30}
DIR=${DEV_IDLE_DIR:-/tmp}
# DRY: real_dir / pid_cwd / is_same_app (shared with dev-server-port-gate.sh) + mtime
. "$(dirname "$0")/hook-lib.sh"

state() { printf '%s/claude-devidle-%s.%s' "$DIR" "$1" "$2"; }
listeners() { lsof -t -nP -iTCP:"$1" -sTCP:LISTEN 2>/dev/null; }

kill_app() { # $1 port, $2 app dir
  local pid p pids=""
  for pid in $(listeners "$1"); do
    is_same_app "$(real_dir "$(pid_cwd "$pid")")" "$2" || continue
    p=$pid
    while [ -n "$p" ] && [ "$p" -gt 1 ]; do
      case "$(basename "$(ps -o comm= -p "$p" 2>/dev/null)")" in node|bun|yarn|npm|pnpm) ;; *) break ;; esac
      is_same_app "$(real_dir "$(pid_cwd "$p")")" "$2" || break
      pids="$pids $p"
      p=$(ps -o ppid= -p "$p" 2>/dev/null | tr -d ' ')
    done
  done
  [ -z "$pids" ] && return
  kill $pids 2>/dev/null
  sleep 5
  kill -9 $pids 2>/dev/null
}

loop() {
  local port=$1 dirf
  dirf=$(state "$port" dir)
  while [ -f "$dirf" ] && [ -n "$(listeners "$port")" ]; do
    if [ $(( $(date +%s) - $(mtime "$dirf") )) -ge "$IDLE" ]; then
      kill_app "$port" "$(cat "$dirf")"
      break
    fi
    sleep "$POLL"
  done
  rm -f "$dirf" "$(state "$port" pid)"
}

arm() {
  local port=${1:-} pid app pidf
  [ -n "$port" ] || { echo "usage: $0 arm <port> [app-dir]" >&2; exit 2; }
  pid=$(listeners "$port" | head -1)
  [ -n "$pid" ] || { echo "no server listening on port $port" >&2; exit 1; }
  app=$(real_dir "${2:-$(pid_cwd "$pid")}")
  # rewrite = mtime bump = timer reset
  printf '%s\n' "$app" > "$(state "$port" dir)"
  pidf=$(state "$port" pid)
  if kill -0 "$(cat "$pidf" 2>/dev/null)" 2>/dev/null; then
    echo "idle timer reset: port $port"
    return
  fi
  nohup "$0" loop "$port" >/dev/null 2>&1 &
  echo $! > "$pidf"
  echo "idle kill armed: port $port ($app), kill after $((IDLE / 60)) min without browser activity"
}

case "${1:-}" in
  arm) arm "${2:-}" "${3:-}" ;;
  loop) loop "$2" ;;
  # deploy priority preempt (dev-server-port-gate.sh): same by-pid kill, no idle wait
  kill) kill_app "$2" "$(real_dir "$3")" ;;
  touch)
    cat >/dev/null
    for f in "$DIR"/claude-devidle-*.dir; do [ -f "$f" ] && touch "$f"; done
    ;;
  *) echo "usage: $0 arm <port> [app-dir] | touch" >&2; exit 2 ;;
esac
exit 0
