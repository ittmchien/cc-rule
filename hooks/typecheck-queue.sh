#!/bin/bash
# Machine-wide typecheck serializer (CLAUDE.md Typecheck Queue).
# Usage: typecheck-queue.sh <command...>
# Atomic mkdir lock — replaces old pgrep-based queue, which raced when two
# sessions launched typechecks simultaneously.
set -u
LOCK="$HOME/.claude/hooks/.typecheck-lock"
. "$HOME/.claude/hooks/hook-lib.sh"

# Typecheck stamp (typecheck-stamp.sh): husky init → yarn shim on PATH, so a
# wrapped `yarn typecheck` stamps + shares husky's turbo hash. Stamped-tree
# commit = lint-staged only → no queue; lint-staged fixes re-stamped after.
[ -f "$HOME/.config/husky/init.sh" ] && . "$HOME/.config/husky/init.sh"
STAMP="$HOME/.claude/hooks/typecheck-stamp.sh"
export CLAUDE_TC_RUN="$$.$RANDOM"
IS_COMMIT=""
is_git_commit "$*" && IS_COMMIT=1
# single arg = whole shell command (compound `git add … && git commit …`);
# multi arg = plain argv
run_cmd() {
  local rc
  if [ $# -eq 1 ]; then bash -c "$1"; else "$@"; fi
  rc=$?
  [ -n "$IS_COMMIT" ] && [ $rc -eq 0 ] && "$STAMP" restamp "$CLAUDE_TC_RUN"
  return $rc
}
# ponytail: stamp is checked in the wrapper's cwd repo → a `cd`/`git -C` commit
# always queues (another repo's stamp could be fresh).
if [ -n "$IS_COMMIT" ] && ! printf '%s' "$*" | grep -qE '(^|[;&|][[:space:]]*)cd[[:space:]]|git[[:space:]]+-C' \
   && "$STAMP" fresh >/dev/null 2>&1; then
  echo "[queue] tree already typechecked → commit skips typecheck + queue wait"
  run_cmd "$@"
  exit $?
fi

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
  # Silent lock wait read as a hung task (empty output for 19min, 2026-10-13) →
  # name the holder once per holder.
  if [ -n "$owner" ] && [ "$owner" != "${LAST_OWNER:-}" ]; then
    echo "[queue] waiting on queue lock: pid $owner $(ps -ww -o command= -p "$owner" 2>/dev/null | cut -c1-120)"
    LAST_OWNER=$owner
  fi
  sleep 5
done
echo $$ > "$LOCK/pid"
trap 'rm -rf "$LOCK"' EXIT INT TERM

# Lock only serializes wrapper users (Claude sessions). A heavy run started
# outside (user's own terminal, or a Claude command that slipped the gate)
# holds no lock → wait it out too, holding the lock so queued sessions keep
# total order. Two-layer skip: cmdline (is_bg_proc — wrappers, waiters, dev
# servers, tsserver/--watch) + parent chain (is_editor_service — language
# servers only; integrated-terminal runs still count as competition).
external_running() {
  local pid cmd
  for pid in $(pgrep -f "$HEAVY_PAT"); do
    [ "$pid" = "$$" ] && continue
    cmd=$(ps -ww -o command= -p "$pid" 2>/dev/null | tr '\n' ' ')
    [ -z "${cmd// /}" ] && continue
    is_bg_proc "$cmd" && continue
    is_editor_service "$pid" && continue
    BLOCKER="$pid ${cmd:0:120}"
    return 0
  done
  return 1
}
BLOCKER=""
while external_running; do
  # tell the task log why it is stalled — a silent wait reads as a hung run
  echo "[queue] waiting on heavy process: $BLOCKER"
  sleep 5
done

# Lock serializes sessions, but one slot can still fan out: turbo defaults to
# concurrency 10 → husky `turbo typecheck` spawned 6+ tsc at once on 16GB RAM,
# swap filled (19/20GB) and runs took 50min+ (2026-09-25). Cap unless caller set it.
export TURBO_CONCURRENCY="${TURBO_CONCURRENCY:-2}"

run_cmd "$@"
