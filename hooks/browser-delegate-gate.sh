#!/bin/bash
# PreToolUse (mcp__chrome-devtools__.*): Browser MCP rule — browser work goes to a
# `sonnet` subagent (snapshots/screenshots billed at sonnet rate, main loop gets a
# summary). Subagent calls flow free; main loop needs a per-turn justification marker.
#   browser-delegate-gate.sh        PreToolUse gate
#   browser-delegate-gate.sh stop   Stop (main loop only): delete this session's marker
# Fails OPEN on parse errors.
set -u
MODE=${1:-}
IN=$(cat)
AGENT_TYPE=$(printf '%s' "$IN" | jq -r '.agent_type // empty' 2>/dev/null) || exit 0
SID=$(printf '%s' "$IN" | jq -r '.session_id // empty' 2>/dev/null) || exit 0
DIR=${BROWSER_MAIN_MARK_DIR:-/tmp}
[ -n "$AGENT_TYPE" ] && exit 0
[ -z "$SID" ] && exit 0
MARK="$DIR/claude-browser-main-ok-$SID"

if [ "$MODE" = "stop" ]; then
  [ -n "$DIR" ] && rm -f -- "$MARK"
  exit 0
fi

[ -f "$MARK" ] && exit 0
# DRY: shared decision JSON (hook-lib); lib missing → fail open
. "$(dirname "$0")/hook-lib.sh" 2>/dev/null || exit 0
pretool_decision deny "Browser MCP rule: delegate browser repro/re-test to a \`browser-tester\` agent (Agent tool, subagent_type browser-tester = sonnet high, no model dialog) with steps + expected results; it reports pass/fail + evidence. Main loop drives the browser only for debugging with unclear direction → state why in the reply, then run \`touch $MARK\` (own call) and retry."
exit 0
