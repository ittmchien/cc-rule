#!/bin/bash
# Stop hook: force a whole-task completion re-check before the turn ends, but
# ONLY when code was edited this turn (dirty marker set by edit-dirty-mark.sh).
# Blocks once with the re-check instruction; the loop verifies, touches the
# verified marker, and stops again -> allowed. Both markers cleared on
# UserPromptSubmit (edit-routing-clear.sh) so each task re-checks fresh.
# Defers while subagent/workflow tasks run (Stop background_tasks); fires on the Stop after they finish.
set -u
IN=$(cat)
SID=$(printf '%s' "$IN" | jq -r '.session_id // "nosession"')
DIRTY="/tmp/claude-edit-dirty-$SID"
VERIFIED="/tmp/claude-verified-$SID"

# No code edited this turn -> nothing to check (conversational/read-only turn).
[ -f "$DIRTY" ] || exit 0

. "$(dirname "$0")/hook-lib.sh" || exit 0
# Already re-checked -> allow the stop. TTL (hook-lib marker_fresh): a re-check long before this Stop is stale.
marker_fresh "$VERIFIED" && exit 0
has_running_agents "$IN" && exit 0
# Usage gate blocks all tools → verified marker untouchable, block would loop to the cap. Yield.
if usage_tools_blocked "$SID"; then
  echo '{"systemMessage":"Completion Check skipped: usage gate blocks tools. Re-check after usage is OK."}'
  exit 0
fi

cat <<EOF
{"decision":"block","reason":"Completion Check (core.md): code was edited this turn — re-verify the WHOLE task before finishing. rg every call site / sibling case, confirm no spot was fixed while others were left. Fix any misses. When the task is fully done, run: touch $VERIFIED ; then stop."}
EOF
