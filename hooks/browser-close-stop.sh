#!/bin/bash
# Stop hook (main loop only, CLAUDE.md "Browser MCP"): close THIS session's chrome-devtools
# Chrome at the end of a turn where the user asked commit/push (claude-browser-close-<sid> marker)
# — SIGTERM by pid, never pkill; chrome-devtools-mcp relaunches it on the
# next call. Chrome main = descendant of this session's claude, --remote-debugging-pipe, no
# --type=. Deferred while a subagent/workflow runs. Never blocks. BROWSER_CLOSE_DRY_RUN=1 → print.
# ponytail: claude pid = nearest `claude` ancestor of $PPID (12 hops); none → no-op.
set -u
. "$(dirname "$0")/hook-lib.sh" || exit 0
. "$(dirname "$0")/browser-cookie-sync.sh" || exit 0

# Reads a `ps -axo pid=,ppid=,command=` snapshot on stdin; $1 = root pid.
# Prints pids of Chrome main processes anywhere below root (one pass, ancestor walk per match).
chrome_mains_under() {
  awk -v root="$1" '
    { pid=$1; par[pid]=$2; sub(/^ *[0-9]+ +[0-9]+ +/, "", $0); cmd[pid]=$0 }
    END {
      for (p in cmd) {
        c = cmd[p]
        # Beta = browser-mcp.sh channel; compat: stable matches MCP Chromes launched without --channel beta
        if (c !~ /\/(Google Chrome( Beta)?|Chromium)( |$)/ || c !~ /--remote-debugging-pipe/ || c ~ /--type=/) continue
        a = par[p]; d = 0
        while (a > 1 && d++ < 64) { if (a == root) { print p; break } a = par[a] }
      }
    }'
}

# Nearest ancestor of $1 whose command name is `claude`; empty when none.
find_claude_pid() {
  local pid="$1" i=0 comm
  while [ -n "$pid" ] && [ "$pid" -gt 1 ] && [ "$i" -lt 12 ]; do
    comm=$(ps -o comm= -p "$pid" 2>/dev/null)
    [ "${comm##*/}" = claude ] && { echo "$pid"; return; }
    pid=$(ps -o ppid= -p "$pid" 2>/dev/null | tr -d ' ')
    i=$((i+1))
  done
}

# Clone profile dir of Chrome pid $1 (its --user-data-dir under CLONE_ROOT); empty otherwise.
# Read BEFORE the SIGTERM — the process may be gone right after.
# ponytail: user-data-dir parsed up to the first space (profile paths have none).
clone_dir_of() {
  local dir
  dir=$(ps -o command= -p "$1" 2>/dev/null | sed -n 's/.*--user-data-dir=\([^ ]*\).*/\1/p')
  case "$dir" in "$CLONE_ROOT"/*) echo "$dir" ;; esac
}

# Clone logins → master: wait (≤3s; hook timeout is 5s) for each closed clone dir ($@) to lose
# its Chrome so cookies are flushed, then merge into its master. Still running / master busy →
# left pending; browser-mcp.sh retries at prune / next start.
sync_closed_clones() {
  local dir i
  for dir in "$@"; do
    if [ "${BROWSER_CLOSE_DRY_RUN:-}" = 1 ]; then echo "dry-run: would sync $dir → $(clone_master "$dir")"; continue; fi
    for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do dir_busy "$dir" || break; sleep 0.2; done
    cookie_sync "$dir" "$(clone_master "$dir")" || true
  done
}

main() {
  local in claude_pid pids pid killed="" clones=""
  in=$(cat)
  is_subagent "$in" && return 0
  has_running_agents "$in" && return 0
  local sid keep close
  sid=$(jq -r '.session_id // "nosession"' <<< "$in")
  keep="/tmp/claude-browser-keep-$sid" close="/tmp/claude-browser-close-$sid"
  # Chrome stays open across turns; closes only at the end of a turn whose prompt asked commit/push (marker from
  # skill-trigger-gate.sh; kept while deferred, consumed below).
  [ -e "$close" ] || return 0
  # User must log in (browser-tester reported LOGIN NEEDED): one-shot keep marker → skip this close.
  if [ -e "$keep" ]; then
    rm -f "$keep"
    jq -nc '{systemMessage:"Browser MCP: Chrome kept open for your login (closes at the next turn end)."}'
    return 0
  fi
  [ "${BROWSER_CLOSE_DRY_RUN:-}" = 1 ] || rm -f "$close"
  claude_pid=$(find_claude_pid "$PPID")
  [ -n "$claude_pid" ] || return 0
  pids=$(ps -axo pid=,ppid=,command= | chrome_mains_under "$claude_pid")
  [ -n "$pids" ] || return 0
  for pid in $pids; do
    clones="$clones $(clone_dir_of "$pid")"
    if [ "${BROWSER_CLOSE_DRY_RUN:-}" = 1 ]; then killed="$killed $pid"
    else kill -TERM "$pid" 2>/dev/null && killed="$killed $pid"; fi
  done
  [ -n "$killed" ] || return 0
  [ "${BROWSER_CLOSE_DRY_RUN:-}" = 1 ] && echo "dry-run: would kill${killed}"
  sync_closed_clones $clones
  [ "${BROWSER_CLOSE_DRY_RUN:-}" = 1 ] && return 0
  jq -nc --arg m "Browser MCP: closed this session's Chrome (pid${killed# }) — reopens on next devtools call." '{systemMessage:$m}'
}

# Test seam: sourced with BROWSER_CLOSE_LIB=1 → functions only.
[ "${BROWSER_CLOSE_LIB:-}" = 1 ] && return 0 2>/dev/null
main || true
exit 0
