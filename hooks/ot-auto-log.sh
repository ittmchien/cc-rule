#!/bin/bash
# Auto OT logger for repos under ~/company. Modes: prompt (default, UserPromptSubmit), stop (Stop),
# gate (PreToolUse *), track (PostToolUse *), manual `type <bug|adhoc|none> <session_id>`.
# OT window: all of Sat/Sun, or from 18:00 on a weekday; before 08:00 belongs to the previous
# workday (22:00->02:00 is one session). The first prompt of a different workday flushes.
# State in ot-log/: open-session "start,last-seen" (shared; stop refreshes last-seen = real end),
#   turn-start-<sid> (per chat), turn-<sid> (track targets), ot-type ("sid,start,type" lines),
#   intervals.csv (one prompt->stop turn: turn_start,turn_end,repo,branch,ticket,ot_type;
#   old 2-column rows stay valid).
# OT type per OT session (one answer covers every chat): bug = fix bug/release (self-initiated OT),
#   adhoc = specifically requested task, none = personal work (recorded in intervals, never flushed).
#   Until set, each OT prompt asks, `gate` denies every tool but AskUserQuestion/ToolSearch/`type`,
#   `stop` blocks once.
# `track` logs a turn as none when all its explicit targets are outside ~/company.
# Flush writes one CSV row per ot_type (span of that type's turns).
# ponytail: one global marker, no per-repo split.
set -u
export LC_ALL=C
. "$(dirname "$0")/hook-lib.sh"

MODE="${1:-prompt}"
LOG="$HOME/company/ot-auto-log.csv"
STATE="$HOME/.claude/hooks/state/ot-log"
MARKER="$STATE/open-session"
INTERVALS="$STATE/intervals.csv"
TYPE_FILE="$STATE/ot-type"

IFS='|' read -r NOW DOW HM < <(date '+%Y-%m-%d %H:%M:%S|%u|%H%M')
in_ot() { [ "$DOW" -gt 5 ] || [ "$HM" -ge 1800 ] || [ "$HM" -lt 800 ]; }

# Workday a timestamp belongs to: before 08:00 counts as the previous day.
workday() {
  local d=${1%% *} h=${1#* }
  if [ "${h%%:*}" -lt 8 ]; then date -j -v-1d -f '%Y-%m-%d' "$d" '+%Y-%m-%d'; else echo "$d"; fi
}

save() { mkdir -p "$STATE"; printf '%s,%s\n' "$1" "$NOW" > "$MARKER"; }
# Parallel sessions share the marker: a concurrent write may truncate it, so validate timestamps.
stamped() { case "$1" in [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]" "[0-9][0-9]:[0-9][0-9]:[0-9][0-9]) return 0 ;; esac; return 1; }

START=""; LAST=""
[ -f "$MARKER" ] && IFS=, read -r START LAST _ < "$MARKER"  # extra fields (old 3-field markers) ignored
if [ -n "$START" ] && ! { stamped "$START" && stamped "$LAST"; }; then START=""; fi

# OT type of OT session $1, shared by every chat (latest line wins; old per-chat lines stay readable).
session_type() { awk -F, -v t="$1" '$2==t {v=$3} END {print v}' "$TYPE_FILE" 2>/dev/null; }
# $1=value (awk var v)  $2=awk filter: keep only matching ot-type lines.
filter_types() { [ -f "$TYPE_FILE" ] && awk -F, -v v="$1" "$2" "$TYPE_FILE" > "$TYPE_FILE.tmp" && mv "$TYPE_FILE.tmp" "$TYPE_FILE"; return 0; }

# Manual mode (no hook payload): record the open OT session's type for all chats ($3 = chat that set it).
if [ "$MODE" = type ]; then
  [[ "${2:-}" =~ ^(bug|adhoc|none)$ && -n "${3:-}" ]] || { echo "usage: ot-auto-log.sh type <bug|adhoc|none> <session_id>" >&2; exit 1; }
  [ -n "$START" ] || { echo "no open OT session" >&2; exit 1; }
  # One atomic rename: a parallel chat's stop never sees the session without a type.
  { awk -F, -v v="$START" '$2!=v' "$TYPE_FILE" 2>/dev/null; echo "$3,$START,$2"; } > "$TYPE_FILE.$$" && mv "$TYPE_FILE.$$" "$TYPE_FILE"
  echo "OT type for OT session $START (all chats, set by $3) set to $2"
  exit 0
fi

# Hook payload (not $PWD: hooks may run from elsewhere). Fields are \x1f-separated so cwd keeps any char.
IN=$(cat)
IFS=$'\x1f' read -r SID TOOL STOP_ACTIVE AGENT CWD < <(jq -r '[.session_id // "", .tool_name // "", (.stop_hook_active // false | tostring), .agent_type // "", .cwd // ""] | join("\u001f")' <<< "$IN" 2>/dev/null)
case "$CWD" in "$HOME"/company/*) ;; *) exit 0 ;; esac
TURN="$STATE/turn-$SID"
TURN_START_FILE=""; [ -n "$SID" ] && TURN_START_FILE="$STATE/turn-start-$SID"  # none without a payload sid

# Track (PostToolUse): a company target → `company` (wins); only non-company targets → append their
# repo roots; no path at all (Bash/Grep/Glob) → company. Outside $HOME and Claude's own state are
# neutral; in Bash ~/.claude/* is a tool invocation (queue wrapper, this hook).
# ponytail: relative paths are joined to the session cwd unnormalized (`../..` escapes unseen).
if [ "$MODE" = track ]; then
  [ -n "$START" ] && [ -n "$SID" ] || exit 0
  TARGETS=$(jq -r '.tool_input | (.file_path, .path, .notebook_path) | strings' <<< "$IN" 2>/dev/null)
  if [ "$TOOL" = Bash ]; then
    C=$(jq -r '.tool_input.command // empty' <<< "$IN" 2>/dev/null | tr -d "'\"")
    C=${C//\$\{HOME\}/$HOME}; C=${C//\$HOME/$HOME}
    TARGETS+=$'\n'$(grep -oE '(^|[;&|(][[:space:]]*)cd[[:space:]]+[^;&|[:space:]()]+' <<< "$C" | tail -1 | sed -E 's/.*cd[[:space:]]+//')
    TARGETS+=$'\n'$(grep -oE 'git[[:space:]]+-C[[:space:]]+[^;&|[:space:]()]+' <<< "$C" | sed -E 's/.*-C[[:space:]]+//')
    TARGETS+=$'\n'$(grep -oE '(^|[[:space:]=:(<>])~?/[^[:space:];&|()<>]*' <<< "$C" | sed -E 's|^[^~/]||')
  fi
  KIND=""; ROOTS=""
  while IFS= read -r t; do
    [ -n "$t" ] || continue
    case "$t" in "~") t=$HOME ;; "~/"*) t="$HOME/${t#\~/}" ;; /*) ;; *) t="$CWD/$t" ;; esac
    case "$t" in "$HOME/company"|"$HOME/company/"*) KIND=company; break ;; esac
    case "$t" in
      "$HOME/.claude/"*) { [ "$TOOL" != Bash ] && is_project_path "$t"; } || continue ;;
      "$HOME/"*) ;;
      *) continue ;;
    esac
    KIND=other
    d=$t; [ -d "$d" ] || d=$(dirname "$d")
    ROOTS+="$(git -C "$d" rev-parse --show-toplevel 2>/dev/null || echo "$d")"$'\n'
  done <<< "$TARGETS"
  if [ -z "$KIND" ] && [ -z "${TARGETS//[[:space:]]/}" ]; then
    case "$TOOL" in Bash|Grep|Glob) KIND=company ;; esac
  fi
  case "$KIND" in
    company) echo company > "$TURN" ;;
    other) grep -qsx company "$TURN" || printf '%s' "$ROOTS" >> "$TURN" ;;
  esac
  exit 0
fi

# True while the open OT session has no type chosen yet (fails open without a sid).
needs_type() { in_ot && [ -n "$START" ] && [ -n "$SID" ] && [ -z "$(session_type "$START")" ]; }
# The one ask text, reused by prompt/gate/stop (third option none = personal work, not OT).
ask_msg() { printf 'OT type not set for this OT session (one answer covers every chat). AskUserQuestion (VN) "OT này tự làm hay được yêu cầu?" options "Tự OT / Fix bug/release" (bug) / "Được yêu cầu — Additional adhoc task, specifically requested OT" (adhoc) / "Việc cá nhân — không tính OT" (none), then run ~/.claude/hooks/ot-auto-log.sh type <bug|adhoc|none> %s in its own Bash call.' "$SID"; }
TYPE_CMD_RE='^[[:space:]]*[^[:space:];&|$`]*ot-auto-log\.sh[[:space:]]+type[[:space:]]+(bug|adhoc|none)[[:space:]]+[A-Za-z0-9_-]+[[:space:]]*$'

# Gate (PreToolUse): until the type is set only the ask, ToolSearch and the main loop's type command run.
if [ "$MODE" = gate ]; then
  needs_type || exit 0
  case "$TOOL" in AskUserQuestion|ToolSearch) exit 0 ;; esac
  CMD=$(jq -r '.tool_input.command // empty' <<< "$IN" 2>/dev/null)
  if is_subagent "$IN"; then
    # A subagent must not pick the type for the user; log once for subagent-blocked-gate.sh.
    grep -qs $'\tot-type\t' "$SUBAGENT_BLOCK_DIR/$SID" || log_subagent_block "$SID" "$AGENT" ot-type "$CMD"
    pretool_decision deny 'OT type not set for this OT session — do NOT retry or work around. Stop this step, finish what you can, and make the FIRST line of your final report: `BLOCKED: ot-type — main must ask user`. Main loop is notified automatically.'
    exit 0
  fi
  [ "$TOOL" = Bash ] && [[ "$CMD" =~ $TYPE_CMD_RE ]] && exit 0
  pretool_decision deny "$(ask_msg)"
  exit 0
fi

# $1=file  $2=old header  $3=new header: create with new header, or upgrade the old one.
ensure_header() {
  if [ ! -f "$1" ]; then echo "$3" > "$1"
  elif [ "$(head -1 "$1")" = "$2" ]; then sed -i '' "1s/.*/$3/" "$1"
  fi
}

# Stop = the turn just ended; that is the real end of work.
if [ "$MODE" = stop ]; then
  # Type unset: block the main loop once to ask; record nothing, the continued turn is recorded on the real stop.
  if ! is_subagent "$IN" && needs_type && [ "$STOP_ACTIVE" != true ]; then
    jq -cn --arg r "$(ask_msg)" '{decision:"block",reason:$r}'
    exit 0
  fi
  # This chat's own turn start; no file (or no sid) → no row, only last-seen is refreshed.
  TURN_START=""
  if [ -f "$TURN_START_FILE" ]; then
    read -r TURN_START < "$TURN_START_FILE"; rm -f "$TURN_START_FILE"
    stamped "$TURN_START" || TURN_START=""
  fi
  if [ -n "$TURN_START" ]; then
    ensure_header "$INTERVALS" "turn_start,turn_end" "turn_start,turn_end,repo,branch,ticket,ot_type"
    DIR=$CWD; TOP=$(git -C "$CWD" rev-parse --show-toplevel 2>/dev/null); TYPE=$(session_type "$START")
    # Turn worked only outside ~/company (track) → not OT: type none, repo/branch of its dominant target.
    if [ -s "$TURN" ] && ! grep -qx company "$TURN"; then
      DIR=$(sort "$TURN" | uniq -c | sort -rn | head -1 | sed -E 's/^ *[0-9]+ //'); TOP=$DIR; TYPE=none
    fi
    REPO=$(basename "$TOP" | tr -d ',')
    BRANCH=$(git -C "$DIR" branch --show-current 2>/dev/null | tr -d ',')
    TICKET=$(grep -oiE 'DP-[0-9]+' <<< "$BRANCH" | head -1 | tr '[:lower:]' '[:upper:]')
    echo "$TURN_START,$NOW,$REPO,$BRANCH,$TICKET,$TYPE" >> "$INTERVALS"
  fi
  rm -f "$TURN"
  [ -n "$START" ] && save "$START"
  exit 0
fi

# New turn: drop the previous turn's targets so they never leak into this one.
rm -f "$TURN"

# Different workday → flush the session, one row per ot_type.
if [ -n "$START" ] && [ "$(workday "$NOW")" != "$(workday "$START")" ]; then
  ensure_header "$LOG" "start,end" "start,end,ot_type"
  # Per-type span from 6-column data rows (not the header) in this session.
  ALL=$(awk -F, -v s="$START" 'NF==6 && $1 ~ /^[0-9]/ && $1>=s { if (!($6 in lo) || $1<lo[$6]) lo[$6]=$1; if ($2>hi[$6]) hi[$6]=$2 } END { for (t in lo) print lo[t] "," hi[t] "," t }' "$INTERVALS" 2>/dev/null | sort)
  # none = personal work: never flushed (all-none session → no row); no typed turns at all → one untyped row.
  ROWS=$(grep -v ',none$' <<< "$ALL")
  [ -n "$ALL" ] || ROWS="$START,$LAST,"
  [ -z "$ROWS" ] || echo "$ROWS" >> "$LOG"
  filter_types "$START" '$2!=v'
  rm -f "$MARKER" "$STATE"/turn-start-*; START=""  # the evening is closed: every chat's open turn goes too
fi

in_ot || exit 0
START="${START:-$NOW}"
save "$START"
[ -n "$TURN_START_FILE" ] && echo "$NOW" > "$TURN_START_FILE"  # a prompt during an open turn restarts it
# No OT type for this OT session yet: ask on every prompt (any chat) until `type` is run once.
if needs_type; then
  jq -cn --arg c "$(ask_msg)" '{hookSpecificOutput:{hookEventName:"UserPromptSubmit",additionalContext:$c}}'
fi
exit 0
