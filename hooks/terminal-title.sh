#!/bin/bash
# terminal-title: rename terminal tab to "<repo> - <branch>".
# Wired on UserPromptSubmit AND Stop -- Stop too because the branch can
# change mid-turn (e.g. checkout <branch>-test and back) and the title
# should reflect where we actually ended up, not just where the turn began.
# Subagent payloads (non-empty .agent_type) are skipped: their cwd/branch
# isn't the user's terminal context.
set -u
tty_dev() {
  { true > /dev/tty; } 2>/dev/null && { echo /dev/tty; return; }
  # no controlling tty (tool shells, hook contexts) -> walk ancestors to the
  # claude CLI process and use its terminal device
  local pid=$PPID t i=0
  while [ -n "$pid" ] && [ "$pid" -gt 1 ] && [ "$i" -lt 6 ]; do
    t=$(ps -o tty= -p "$pid" 2>/dev/null | tr -d ' ')
    [ -n "$t" ] && [ "$t" != "??" ] && { echo "/dev/$t"; return; }
    pid=$(ps -o ppid= -p "$pid" 2>/dev/null | tr -d ' ')
    i=$((i+1))
  done
}
TTYDEV=$(tty_dev)
[ -z "$TTYDEV" ] && exit 0
set_title() { printf '\033]0;%s\007' "$1" > "$TTYDEV" 2>/dev/null; }

IN=$(cat)
AGENT_TYPE=$(printf '%s' "$IN" | jq -r '.agent_type // empty' 2>/dev/null)
[ -n "$AGENT_TYPE" ] && exit 0

CWD=$(printf '%s' "$IN" | jq -r '.cwd // empty' 2>/dev/null)
[ -z "$CWD" ] && CWD="$PWD"

TOPLEVEL=$(git -C "$CWD" rev-parse --show-toplevel 2>/dev/null)
if [ -n "$TOPLEVEL" ]; then
  REPO=$(basename "$TOPLEVEL")
  BRANCH=$(git -C "$CWD" branch --show-current 2>/dev/null)
  [ -z "$BRANCH" ] && BRANCH=$(git -C "$CWD" rev-parse --short HEAD 2>/dev/null)
  TITLE="$REPO - $BRANCH"
else
  TITLE=$(basename "$CWD")
fi

set_title "$TITLE"
exit 0
