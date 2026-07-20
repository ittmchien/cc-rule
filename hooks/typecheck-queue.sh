#!/bin/bash
# Machine-wide typecheck serializer (CLAUDE.md Typecheck Queue).
# Usage: typecheck-queue.sh <command...>
# Atomic mkdir lock — replaces old pgrep-based queue, which raced when two
# sessions launched typechecks simultaneously.
set -u
LOCK="$HOME/.claude/hooks/.typecheck-lock"
# Steal must be atomic: with parallel chats, two waiters both seeing a dead
# holder would rm -rf twice — the second rm can delete the NEXT winner's
# fresh lock → two holders. mv renames the dir first (only one mv wins),
# loser's mv fails harmlessly.
steal() { local g="$LOCK.stale.$$"; mv "$LOCK" "$g" 2>/dev/null && rm -rf "$g"; }
while ! mkdir "$LOCK" 2>/dev/null; do
  owner=$(cat "$LOCK/pid" 2>/dev/null)
  if [ -n "$owner" ] && ! kill -0 "$owner" 2>/dev/null; then
    # holder died without cleanup (SIGKILL) → steal
    steal; continue
  fi
  if [ -z "$owner" ] && [ -n "$(find "$LOCK" -maxdepth 0 -mmin +1 2>/dev/null)" ]; then
    # holder crashed between mkdir and pid write → stale after 1min
    steal; continue
  fi
  sleep 5
done
echo $$ > "$LOCK/pid"
trap 'rm -rf "$LOCK"' EXIT INT TERM

# Lock only serializes wrapper users (Claude sessions). A typecheck started
# outside (user's own terminal) holds no lock → wait it out too, holding the
# lock so queued sessions keep total order. Skip self, other wrappers
# (lock-serialized), waiters/monitors, Next servers, tsserver/--watch (VS Code
# internals — matched by cmdline, NOT parent chain: the old is_from_vscode
# walk wrongly exempted real typechecks run from VS Code integrated terminals,
# so the wait never triggered; removed 2026-07-16).
PATTERN='[t]sc([^a-zA-Z]|$)|[t]ype-?check'
external_running() {
  local pid cmd
  for pid in $(pgrep -f "$PATTERN"); do
    [ "$pid" = "$$" ] && continue
    cmd=$(ps -ww -o command= -p "$pid" 2>/dev/null | tr '\n' ' ')
    [ -z "${cmd// /}" ] && continue
    case "$cmd" in
      *"typecheck-queue.sh"*|*"while pgrep"*|*"do sleep"*|*"next dev"*|*"next start"*|*"next-server"*|*tsserver*|*"--watch"*|*" -w "*) continue ;;
    esac
    return 0
  done
  return 1
}
while external_running; do sleep 10; done

# single arg = whole shell command (compound `git add … && git commit …`);
# multi arg = plain argv
if [ $# -eq 1 ]; then bash -c "$1"; else "$@"; fi
