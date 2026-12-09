#!/bin/bash
# UserPromptSubmit (async): claude-mem provider failover on ANY error, not only quota.
# claude-mem's own quota fallback skips errors it files as `auth` (e.g. gateway 403 "quota exhausted"),
# so this flips CLAUDE_MEM_PROVIDER itself, keyed on its cooldown file:
#   preferred provider armed a cooldown today → switch to CLAUDE_MEM_QUOTA_FALLBACK_PROVIDER
#   on fallback and preferred has no cooldown from today → switch back (daily retry; a failed probe re-arms → flips again)
# ponytail: date-granular; a failed daily probe leaves capture paused until the worker's probe window ends.
set -u
MEM_DIR=${CLAUDE_MEM_DIR:-$HOME/.claude-mem}
SETTINGS="$MEM_DIR/settings.json"
COOLDOWN="$MEM_DIR/quota-cooldown.json"
PREF=openai-compatible # j97 gateway: free for the user, Claude fallback costs sub quota
[ -f "$SETTINGS" ] || exit 0
cat >/dev/null # drain hook stdin

FB=$(jq -r '.CLAUDE_MEM_QUOTA_FALLBACK_PROVIDER // empty' "$SETTINGS")
CUR=$(jq -r '.CLAUDE_MEM_PROVIDER // empty' "$SETTINGS")
[ -n "$FB" ] && [ "$FB" != "$PREF" ] || exit 0
TODAY=$(date +%F)
ARMED_DAY=$(jq -r --arg p "$PREF" '[.[]? | select(.provider == $p) | .armedAtMs / 1000 | strflocaltime("%F")] | first // empty' "$COOLDOWN" 2>/dev/null)

set_provider() {
  jq --arg p "$1" '.CLAUDE_MEM_PROVIDER = $p' "$SETTINGS" >"$SETTINGS.tmp" && mv "$SETTINGS.tmp" "$SETTINGS"
}
if [ "$CUR" = "$PREF" ] && [ "$ARMED_DAY" = "$TODAY" ]; then
  set_provider "$FB"
elif [ "$CUR" = "$FB" ] && [ "$ARMED_DAY" != "$TODAY" ]; then
  set_provider "$PREF"
fi
exit 0
