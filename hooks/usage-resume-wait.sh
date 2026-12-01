#!/bin/bash
# Usage Limit auto-resume loop: usage-resume-wait.sh <session_id>, started by the main loop via Bash
# run_in_background (usage-limit-gate.sh hands it the exact command at >=USAGE_NEAR_PCT); its exit output
# wakes the main loop. Pid → <RESUME_DIR>/<sid>.pid (gate's Stop kills it by that pid). Each tick:
# checkpoint gone → RESUME-CANCELLED; target = latest resets_at of windows still >=USAGE_NEAR_PCT (kept once
# the window drops out); now >= target + RESUME_BUFFER_SEC → RESUME.
# ponytail: RESUME_TICK_SEC sleeps + wall-clock compare — macOS system sleep stalls one long sleep.
set -u
# Cancel exits with its own code: the task notification shows it, so a woken chat knows to do nothing
# without reading the output (the >=USAGE_NEAR_PCT gate denies that read once the checkpoint is gone).
CANCEL_EXIT=3
SID="${1:?usage: usage-resume-wait.sh <session_id>}"
. "$(dirname "$0")/hook-lib.sh" # usage_windows + RESUME_DIR
SNAP=$(usage_snap "$SID") # this session's own snapshot (per-account, see hook-lib)
TICK="${RESUME_TICK_SEC:-60}"
BUFFER="${RESUME_BUFFER_SEC:-60}"
CKPT="$RESUME_DIR/$SID.md"
PIDF="$RESUME_DIR/$SID.pid"

[ -r "$SNAP" ] || { echo "usage-resume-wait: snapshot $SNAP unreadable" >&2; exit 1; }
[ -e "$CKPT" ] || { echo "usage-resume-wait: checkpoint $CKPT missing — write it first" >&2; exit 1; }
# Single waiter per sid: a live loop (pid file still holds ITS pid, not $$) → no 2nd waiter; the EXIT
# trap drops the pid file only when it is still ours, so a stale exit never untracks a live loop.
RUNNING_PID=$(resume_loop_pid "$SID") && { echo "usage-resume-wait: loop already running (pid $RUNNING_PID) — nothing to do"; exit 0; }
printf '%s\n' "$$" > "$PIDF"
trap '[ "$(cat "$PIDF" 2>/dev/null)" = "$$" ] && rm -f -- "$PIDF"' EXIT
# Stop cancel: drop the pending sleep; the line tells a woken main loop to do nothing.
SLEEP_PID=""
trap '[ -n "$SLEEP_PID" ] && kill "$SLEEP_PID" 2>/dev/null; echo "RESUME-CANCELLED: task ended below limit — nothing to do"; exit "$CANCEL_EXIT"' TERM INT

TARGET=$(date +%s) # no window >=USAGE_NEAR_PCT any more → resume after the buffer
while :; do
  [ -e "$CKPT" ] || { echo "RESUME-CANCELLED: checkpoint $CKPT removed — nothing to do"; exit "$CANCEL_EXIT"; }
  LATEST=$(usage_windows "$(usage_checked_snap "$SID")" "$USAGE_NEAR_PCT" | awk '$3 > m { m = $3 } END { print m + 0 }')
  [ "$LATEST" -gt 0 ] && TARGET="$LATEST"
  [ "$(date +%s)" -ge $((TARGET + BUFFER)) ] && { echo "RESUME: read $CKPT and continue the task"; exit 0; }
  sleep "$TICK" &
  SLEEP_PID=$!
  wait "$SLEEP_PID"
done
