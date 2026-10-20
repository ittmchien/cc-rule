#!/bin/bash
# Stop (main loop): CLAUDE.md "Approach Note" — code edited this turn (edit-dirty
# marker, same as completion-check-gate.sh) → final reply must carry a `Cách làm:`
# section. Missing → block once per dirty mtime (ASKED holds the mtime it asked for;
# a later edit = new mtime = asks again). Defers while subagent/workflow tasks run.
set -u
export LC_ALL=en_US.UTF-8
IN=$(cat)
SID=$(printf '%s' "$IN" | jq -r '.session_id // empty' 2>/dev/null)
[ -n "$SID" ] || exit 0
MARK_DIR=${APPROACH_MARK_DIR:-/tmp}
DIRTY="$MARK_DIR/claude-edit-dirty-$SID"
ASKED="$MARK_DIR/claude-approach-asked-$SID"
[ -f "$DIRTY" ] || exit 0

# DRY: shared mtime + subagent / running-agents guards (hook-lib)
. "$(dirname "$0")/hook-lib.sh" || exit 0
STAMP=$(mtime "$DIRTY")
[ "$(cat "$ASKED" 2>/dev/null)" = "$STAMP" ] && exit 0
is_subagent "$IN" && exit 0
has_running_agents "$IN" && exit 0
printf '%s' "$IN" | jq -r '.last_assistant_message // empty' | grep -q 'Cách làm:' && exit 0
printf '%s\n' "$STAMP" > "$ASKED"
jq -cn '{decision:"block",reason:"Approach Note rule (global CLAUDE.md): code was edited this turn. Add a `**Cách làm:**` section (Vietnamese) to the final report: per change, the idea/technique chosen and why (e.g. flex vs grid, Map vs find, hook vs rule text) and what the code does, in plain words — no code dump. Place it before any `Summary:` line."}'
