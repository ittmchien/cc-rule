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
MARK="/tmp/claude-hotfix-sync-$SID"
[ -f "$MARK" ] || exit 0
read -r ORIG REL ROOT < "$MARK"
if git -C "$ROOT" merge-base --is-ancestor "$REL" "origin/$ORIG" 2>/dev/null; then
  rm -f "$MARK"
  exit 0
fi
jq -cn --arg r "Hotfix Flow (global CLAUDE.md): after MR dev, checkout $ORIG, git merge $REL (Merge Branch rule 2-6), push, then stop. User said skip -> rm $MARK" \
  '{decision:"block",reason:$r}'
exit 0
