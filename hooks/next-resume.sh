#!/bin/bash
# Resume Next servers paused by next-server-gate on code edits (SIGCONT → the watcher delivers every
# edit made while frozen → one hot reload). Wired to: Stop (turn end — a user's server is never left
# frozen), PreToolUse mcp__chrome-devtools__* (browser test needs a live server), SessionStart (a crashed
# session's pauses). Never blocks, prints nothing.
set -u
cat >/dev/null # hook payload unused
. "$(dirname "$0")/hook-lib.sh" 2>/dev/null || exit 0
next_resume
exit 0
