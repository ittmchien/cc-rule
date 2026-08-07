#!/bin/bash
# Auto OT logger for repos under ~/company.
# OT window: all of Sat/Sun, or from 18:30 on a weekday. Hours before 08:00
# belong to the previous day's session, so 22:00->02:00 stays one row.
# The marker holds "start,last-seen,turn-start"; `stop` refreshes last-seen so
# the end time is when work actually finished, not when a prompt was typed.
# It flushes once a prompt lands on a different workday (08:00 boundary) — the
# same grouping the OT report uses, so one evening is always exactly one row.
# Net hours: each prompt->stop turn is appended to intervals.csv; summing
# those durations excludes idle gaps between turns (dinner, meetings, etc)
# that the gross start/last-seen span would otherwise include.
# ponytail: one global marker, no per-repo split.
set -u
export LC_ALL=C

MODE="${1:-prompt}"
LOG="$HOME/company/ot-auto-log.csv"
MARKER="$HOME/.claude/hooks/state/ot-log/open-session"
INTERVALS="$HOME/.claude/hooks/state/ot-log/intervals.csv"

# cwd comes from the hook payload, not $PWD (hooks may run from elsewhere).
CWD=$(cat | jq -r '.cwd // empty' 2>/dev/null)
case "$CWD" in "$HOME"/company/*) ;; *) exit 0 ;; esac

NOW=$(date '+%Y-%m-%d %H:%M:%S')
DOW=$(date '+%u'); HM=$(date '+%H%M')
in_ot() { [ "$DOW" -gt 5 ] || [ "$HM" -ge 1830 ] || [ "$HM" -lt 800 ]; }

# Workday a timestamp belongs to: before 08:00 counts as the previous day.
workday() {
  local d=${1%% *} h=${1#* }
  if [ "${h%%:*}" -lt 8 ]; then
    date -j -v-1d -f '%Y-%m-%d' "$d" '+%Y-%m-%d'
  else
    echo "$d"
  fi
}

# $1=session start  $2=current turn start (empty once the turn has stopped)
save() { mkdir -p "$(dirname "$MARKER")"; printf '%s,%s,%s\n' "$1" "$NOW" "${2:-}" > "$MARKER"; }

if [ -f "$MARKER" ]; then IFS=, read -r START LAST TURN_START < "$MARKER"; else START=""; LAST=""; TURN_START=""; fi
# Parallel sessions share this marker; drop it if a concurrent write truncated it.
stamped() { case "$1" in [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]" "[0-9][0-9]:[0-9][0-9]:[0-9][0-9]) return 0 ;; esac; return 1; }
if [ -n "$START" ] && { ! stamped "$START" || ! stamped "${LAST:-}"; }; then START=""; TURN_START=""; fi
stamped "${TURN_START:-}" || TURN_START=""

# Stop = the turn just ended; that is the real end of work.
if [ "$MODE" = stop ]; then
  if [ -n "$TURN_START" ]; then
    mkdir -p "$(dirname "$INTERVALS")"
    [ -f "$INTERVALS" ] || echo "turn_start,turn_end" > "$INTERVALS"
    echo "$TURN_START,$NOW" >> "$INTERVALS"
  fi
  [ -n "$START" ] && save "$START"
  exit 0
fi

# A session closes as soon as we reach a different workday.
if [ -n "$START" ] && [ "$(workday "$NOW")" != "$(workday "$START")" ]; then
  [ -f "$LOG" ] || echo "start,end" > "$LOG"
  echo "$START,$LAST" >> "$LOG"
  rm -f "$MARKER"; START=""
fi

in_ot && save "${START:-$NOW}" "$NOW"
exit 0
