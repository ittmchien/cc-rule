#!/bin/bash
# Stop hook: release this session's repo locks (repo-lock-guard.sh) — turn
# over, the other chat may proceed. Crashed sessions expire via the guard's
# 30-min staleness check instead.
set -u
SID=$(cat | jq -r '.session_id // "nosession"')
LOCKDIR="$HOME/.claude/hooks/state/repo-lock"
[ -d "$LOCKDIR" ] || exit 0
for f in "$LOCKDIR"/*; do
  [ -f "$f" ] || continue
  [ "$(awk '{print $1}' "$f" 2>/dev/null)" = "$SID" ] && rm -f "$f"
done
exit 0
