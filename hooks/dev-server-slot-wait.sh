#!/bin/bash
# Dev-server cap waiter (CLAUDE.md Spawned Process Cleanup): blocks while a deploy/release
# test holds priority or DEV_SERVER_MAX dev servers run machine-wide, then exits 0 → caller
# restarts its server and resumes. Run with run_in_background (dev-server-port-gate.sh deny
# names it); the shell loop does all waiting, never poll from chat.
set -u
. "$(dirname "$0")/hook-lib.sh"
POLL=${DEV_SLOT_POLL:-10}
LAST=""
while dev_slot_blocked; do
  # name the blocker once per change — a silent wait reads as a hung task
  if [ "$DEV_SLOT_WHY" != "$LAST" ]; then
    echo "[dev-slot] waiting: $DEV_SLOT_WHY"
    LAST=$DEV_SLOT_WHY
  fi
  sleep "$POLL"
done
echo "[dev-slot] slot free → restart the dev server and resume the test"
