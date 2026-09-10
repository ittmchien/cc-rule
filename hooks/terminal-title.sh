#!/bin/bash
# terminal-title: rename terminal tab to "<task ID> - <short Vietnamese desc>".
# Two modes:
#  - hook mode (UserPromptSubmit, stdin JSON): prompt mentions a Jira-style ID
#    -> store bare ID (a NEW id resets any stale desc), re-assert stored title
#    every prompt so anything overwriting the title only wins until next turn
#  - CLI mode: terminal-title.sh --set "DP-1652 - sửa lỗi builder" -> the model
#    appends the description once the task is clear (Terminal Title rule in
#    global CLAUDE.md)
# ponytail: ID = uppercase KEY-123 with 2+ digits (kills UTF-8/MD-5 false
# hits); lowercase accepted, uppercased. Widen regex if a project differs.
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
STATE="/tmp/claude-termtitle-$(basename "$TTYDEV")"
set_title() { printf '\033]0;%s\007' "$1" > "$TTYDEV" 2>/dev/null; }

if [ "${1:-}" = "--set" ]; then
  [ -n "${2:-}" ] && { printf '%s' "$2" > "$STATE"; set_title "$2"; }
  exit 0
fi

IN=$(cat)
PROMPT=$(printf '%s' "$IN" | jq -r '.prompt // empty')
# ponytail: strip filesystem paths BEFORE matching — the scratchpad dir
# `/private/tmp/claude-501/...` made the case-insensitive match fire on
# `claude-501` and rename the tab to CLAUDE-501. Tokens starting with / ~ ./ ../
# are dropped; URLs are kept, so an ID pasted inside a Linear link still counts.
# The blacklist catches the same words when they arrive unslashed (backticks,
# relative paths) — keep it short, it is a denylist not a spec.
ID=$(printf '%s' "$PROMPT" \
  | tr '[:space:]' '\n' \
  | grep -vE '^(/|~|\.{1,2}/)' \
  | grep -oiE '[A-Z][A-Z0-9]{1,9}-[0-9]{2,}' \
  | grep -viE '^(claude|console|tmp)-' \
  | head -1 | tr '[:lower:]' '[:upper:]')
if [ -n "$ID" ]; then
  # same ID -> keep "<ID> - <desc>"; new/changed ID -> reset to bare ID
  case "$(cat "$STATE" 2>/dev/null)" in "$ID"*) ;; *) printf '%s' "$ID" > "$STATE" ;; esac
fi
[ -f "$STATE" ] && set_title "$(cat "$STATE")"
exit 0
