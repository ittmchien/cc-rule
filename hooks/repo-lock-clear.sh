#!/bin/bash
# Stop hook: release this session's repo locks (repo-lock-guard.sh) — turn
# over, the other chat may proceed; a lock with a pending queued commit (live hold) stays.
# Crashed sessions expire via the guard's 30-min staleness check instead.
set -u
SID=$(cat | jq -r '.session_id // "nosession"')
. "$(dirname "$0")/hook-lib.sh"
[ -d "$REPO_LOCK_DIR" ] || exit 0
for f in "$REPO_LOCK_DIR"/*; do
  [ -f "$f" ] || continue
  # Hold files belong to queued commits (typecheck-queue.sh); dead holder → leftover, drop it.
  if [[ "$f" == *.hold ]]; then repo_hold_live "${f%.hold}" || rm -f "$f"; continue; fi
  # Queued commit still pending keeps the lock: a branch switch by another chat would move its staged index.
  repo_hold_live "$f" && continue
  [ "$(awk '{print $1}' "$f" 2>/dev/null)" = "$SID" ] && rm -f "$f"
done
exit 0
