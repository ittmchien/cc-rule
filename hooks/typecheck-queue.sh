#!/bin/bash
# Machine-wide typecheck serializer (CLAUDE.md Heavy Run Queue).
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
# Runs niced (yield CPU to interactive work); TYPECHECK_URGENT=1 (user said "gấp") → no nice + queue priority.
URGENT="${TYPECHECK_URGENT:-}"
NICE=""
[ -z "$URGENT" ] && command -v nice >/dev/null 2>&1 && NICE="nice -n 10"
IS_COMMIT=""
is_git_commit "$*" && IS_COMMIT=1
# Queued commit holds its repo lock past turn end (hook-lib repo_hold_live): another chat switching branches
# while it waits would carry the staged index onto the wrong branch. Same repo resolution as repo-lock-guard.
HOLD=""
if [ -n "$IS_COMMIT" ]; then
  CMD="$*"; CWD="$PWD"
  . "$HOME/.claude/hooks/gate-lib.sh"
  if [ "$IN_SCOPE" -eq 1 ] && mkdir -p "$REPO_LOCK_DIR"; then
    HOLD="$(repo_lock_file "$REPO_ROOT").hold"
    echo "$$ ${CLAUDE_CODE_SESSION_ID:-}" > "$HOLD"
    trap 'rm -f "$HOLD"' EXIT
  fi
fi
# single arg = whole shell command (compound `git add … && git commit …`);
# multi arg = plain argv
run_cmd() {
  local rc
  if [ $# -eq 1 ]; then $NICE bash -c "$1"; else $NICE "$@"; fi
  rc=$?
  [ -n "$IS_COMMIT" ] && [ $rc -eq 0 ] && "$STAMP" restamp "$CLAUDE_TC_RUN"
  # Queued commit = background task: review-mark-clear.sh fires at launch and leaves the markers → clear
  # them here, only once the commit really succeeded (failed husky/commitlint keeps the review).
  [ -n "$IS_COMMIT" ] && [ $rc -eq 0 ] && clear_commit_markers "${CLAUDE_CODE_SESSION_ID:-}"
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
# Priority (2026-10-15): a run from a deploy/* or release checkout, or TYPECHECK_URGENT, jumps the
# queue (never kills the running holder) — its waiter posts $LOCK.prio-<pid>; other waiters
# hold off while a live one exists. ponytail: wrapper cwd only, a `cd` inside the command is not seen.
PRIO=""
# Signal → exit, so the EXIT trap cleans up (a cleanup-only INT/TERM trap kept the wrapper
# running after removing its lock → command ran unlocked).
trap 'exit 143' INT TERM
if [ -n "$URGENT" ] || is_priority_app "$PWD"; then
  PRIO="$LOCK.prio-$$"
  touch "$PRIO"
  trap 'rm -f "$PRIO" "$HOLD"' EXIT # hold kept until the wrapper exits
fi
prio_waiting() {
  local f
  for f in "$LOCK".prio-*; do
    [ -e "$f" ] || continue
    kill -0 "${f##*-}" 2>/dev/null && return 0
    rm -f "$f" # waiter died without cleanup
  done
  return 1
}
while { [ -z "$PRIO" ] && prio_waiting; } || ! mkdir "$LOCK" 2>/dev/null; do
  if [ -z "$PRIO" ] && prio_waiting && [ -z "${PRIO_SEEN:-}" ]; then
    echo "[queue] priority run (deploy/release or urgent) → waiting for it"
    PRIO_SEEN=1
  fi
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
[ -n "$PRIO" ] && rm -f "$PRIO"
trap 'rm -rf "$LOCK"; rm -f "$HOLD"' EXIT # queue lock + commit hold released together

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
    # macOS pgrep -f also scans env (NODE_OPTIONS …tsc-incremental…) → re-match args only
    [[ $cmd =~ $HEAVY_PAT ]] || continue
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
# Bigger machine → TURBO_CONCURRENCY in ~/.claude/settings.json "env".
export TURBO_CONCURRENCY="${TURBO_CONCURRENCY:-2}"

run_cmd "$@"
