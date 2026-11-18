#!/bin/bash
# Stop hook: Hotfix Flow — after "MR dev" (push of hotfix/*-test, marker armed
# by git-rules-guard.sh), block the stop until <release-ref> is merged into the
# orig hotfix branch AND pushed (origin/<orig> contains it). Passed -> marker
# removed. Marker line: `<orig> <release-ref> <repo-root>`.
# ponytail: no fetch here (Stop must stay fast) — relies on refs fetched during
# the flow; a stale origin/<release> can pass early or block until the next fetch.
set -u
IN=$(cat)
SID=$(printf '%s' "$IN" | jq -r '.session_id // "nosession"')
MARK="${HOTFIX_SYNC_MARKER_DIR:-/tmp}/claude-hotfix-sync-$SID" # env = test seam
[ -f "$MARK" ] || exit 0
read -r ORIG REL ROOT < "$MARK"
if git -C "$ROOT" merge-base --is-ancestor "$REL" "origin/$ORIG" 2>/dev/null; then
  rm -f "$MARK"
  exit 0
fi
# Deadlock guard: while the usage gate denies every tool the model cannot merge/push, so blocking Stop
# only loops to the continuation cap. Yield with a reminder; marker kept → blocks again once usage is OK'd.
. "$(dirname "$0")/hook-lib.sh" 2>/dev/null || exit 0
if usage_tools_blocked "$SID"; then
  jq -cn --arg r "Hotfix Flow: merge $REL into $ORIG + push still pending (marker kept) — usage gate is blocking tools, so the Stop is not blocked. Finish after the user OKs usage." \
    '{systemMessage:$r}'
  exit 0
fi
jq -cn --arg r "Hotfix Flow (global CLAUDE.md): after MR dev, checkout $ORIG, git merge $REL (skill merge-branch 2-6), push, then stop. User said skip -> rm $MARK" \
  '{decision:"block",reason:$r}'
exit 0
