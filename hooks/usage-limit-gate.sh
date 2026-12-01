#!/bin/bash
# Usage Limit rule (global CLAUDE.md): 5h or 7d window at >=100% means Claude
# Code is likely billing extra usage → stop all work until the user says go.
# Hooks don't receive rate_limits, so read the snapshot cc-statusline writes; NEAR+ there → live re-check first.
# Near limit (USAGE_NEAR_PCT <= pct < 100, hook-lib) also blocks until the user OKs that window period
# (shared marker claude-usage-near-ok-<label>-<resets_at>: one OK covers every chat), to keep quota for hotfixes.
# Prompt mode shows a Continue/Pause macOS dialog for NEAR (never HIT); Continue touches the markers.
# Pretool shows the same dialog once per window period on the first denied tool (NEAR crossed mid-turn);
# Continue → markers written and that tool is allowed. Needs a long hook timeout (settings: 600, not 5).
# Any window >= USAGE_NEAR_PCT: deny ONCE per window period with the auto-resume arm steps; both steps
# (checkpoint <RESUME_DIR>/<sid>.md, bare usage-resume-wait.sh <sid>) always pass.
#   usage-limit-gate.sh          PreToolUse (all tools): deny while HIT or NEAR (no OK marker)
#   usage-limit-gate.sh prompt   UserPromptSubmit: inject additionalContext on HIT/NEAR,
#                                systemMessage warning once per window at NEAR
#   usage-limit-gate.sh stop     Stop (main loop only): kill a live resume loop unless limit_ended_turn;
#                                while any window at NEAR, delete the shared near-ok markers (kept while
#                                another chat is mid-turn); the override marker lasts until end of its day
# Pretool also denies a nested `claude` that skips user hooks (--bare / --setting-sources w/o user).
# Fails OPEN on any error (missing/bad snapshot) so it never bricks a session.
set -u
MODE="${1:-pretool}"
IN=$(cat)
MARKER_DIR="${USAGE_LIMIT_MARKER_DIR:-/tmp}"

# DRY: JSON shape lives in hook-lib pretool_decision; lib missing → fail open
. "$(dirname "$0")/hook-lib.sh" 2>/dev/null || exit 0
norm_payload # Windows: payload paths C:\… → /c/… (hook-lib)
deny() { pretool_decision deny "$1"; }

SID=$(printf '%s' "$IN" | jq -r '.session_id // "nosession"' 2>/dev/null) || exit 0
SNAP=$(usage_checked_snap "$SID") # this session's account usage; NEAR+ → live re-check (hook-lib)
TOOL=$(printf '%s' "$IN" | jq -r '.tool_name // empty' 2>/dev/null)
MARKER="$MARKER_DIR/claude-usage-override-$SID"
CKPT="$RESUME_DIR/$SID.md"
# Turn-active flag per session (prompt → set, Stop → clear) so one chat's Stop never pulls the shared
# near-ok OK from under another chat's running turn. ponytail: flag >6h old = dead session, ignored.
TURN_FLAG="$RESUME_DIR/$SID.turn"
other_turn_active() { find "$RESUME_DIR" -name '*.turn' ! -name "$SID.turn" -mmin -360 2>/dev/null | grep -q .; }
case "$MODE" in
  prompt) mkdir -p "$RESUME_DIR" 2>/dev/null && touch "$TURN_FLAG" 2>/dev/null ;;
  stop) is_subagent "$IN" || rm -f -- "$TURN_FLAG" ;;
esac

fmt_reset() { printf '%dh %dm' $(($1 / 3600)) $(($1 % 3600 / 60)); }
# Near-ok marker path per window period. $1 = label, $2 = resets_at (NEAR gate + Stop cancel).
near_ok_marker() { usage_near_ok_marker "$1" "$2"; } # DRY: shared with hotfix-sync-gate via hook-lib
# True when the limit (not a normal finish) ended the turn: the gate blocks every tool (>=100%, or
# NEAR without its near-ok marker → user paused). Same check hotfix-sync-gate yields on.
limit_ended_turn() { usage_tools_blocked "$SID"; }
# Exactly "<real hook path> <sid>" (~, $HOME or the expanded home); nothing chained, no other dir.
is_resume_launch() {
  local c="${1#"${1%%[![:space:]]*}"}" p rest
  for p in '~' '$HOME' "$HOME"; do
    rest="${c#"$p/.claude/hooks/usage-resume-wait.sh"}"
    [ "$rest" != "$c" ] && [[ "$rest" =~ ^[[:space:]]+[A-Za-z0-9_.-]+[[:space:]]*$ ]] && return 0
  done
  return 1
}

# Auto-resume cancel: normal finish → kill loop by stored pid (cmdline-verified), drop checkpoint/
# pid/asked flags; limit_ended_turn → keep (API-error ends fire StopFailure, never reach here).
# Before the snapshot check: a missing snapshot must not strand a loop.
if [ "$MODE" = stop ] && ! is_subagent "$IN" && LOOP_PID=$(resume_loop_pid "$SID"); then
  if limit_ended_turn; then
    jq -cn --arg p "$LOOP_PID" '{systemMessage:"Usage auto-resume: limit hit — resume loop pid \($p) kept; it wakes this chat after the reset."}'
  else
    kill "$LOOP_PID" 2>/dev/null # already exited = same end state
    rm -f -- "$CKPT" "$RESUME_DIR/$SID.pid" "$RESUME_DIR/$SID".asked-*
    jq -cn --arg p "$LOOP_PID" '{systemMessage:"Usage auto-resume: task ended below limit — resume loop pid \($p) killed, checkpoint removed."}'
  fi
fi

# Nested `claude` skipping user hooks (--bare, --setting-sources w/o `user`) bypasses this gate (2026-11-02
# probe leak) → deny at any usage unless OK'd today; runs before the snapshot check so none can't pass it.
# Only segments (split on ; & | ( ) newline) whose command word is `claude` count, so a commit message
# or echo mentioning the flags never trips it. ponytail: skips leading VAR=x and env/nohup/exec/time/command
# only; `bash -c '…'` or an alias/function wrapping claude is not seen.
is_hookless_claude() {
  local seg src i
  local -a w
  while IFS= read -r seg; do
    read -r -a w <<< "$seg"
    i=0
    while [ -n "${w[i]:-}" ] && { [[ "${w[i]}" =~ ^[A-Za-z_][A-Za-z0-9_]*= ]] || [[ "${w[i]}" =~ ^(env|nohup|exec|time|command)$ ]]; }; do i=$((i + 1)); done
    [ "${w[i]:-}" ] && [ "${w[i]##*/}" = claude ] || continue
    printf '%s' "$seg" | grep -qE -- '(^|[[:space:]])--bare([[:space:]]|$)' && return 0
    src=$(printf '%s' "$seg" | grep -oE -- '--setting-sources[= ]+[^[:space:]]+' | head -1)
    [ -n "$src" ] && ! printf '%s' "$src" | grep -q user && return 0
  done < <(printf '%s\n' "$1" | tr ';&|()' '\n\n\n\n\n')
  return 1
}
if [ "$MODE" = pretool ] && [ "$TOOL" = Bash ] && ! usage_override_ok "$SID"; then
  CMD=$(printf '%s' "$IN" | jq -r '.tool_input.command // empty' 2>/dev/null)
  if is_hookless_claude "$CMD"; then
    deny "Nested claude with user hooks skipped (--bare / --setting-sources without user) runs outside the usage gate and can bill extra usage unchecked. Prefer dropping the flag. Else ASK the user (VN); OK → main loop runs: touch $MARKER (valid until end of today), then retry."
    exit 0
  fi
fi

[ -r "$SNAP" ] || exit 0

# Always-pass (pretool), exact shapes only so nothing chains past: override/near-OK touch (else gate
# can't lift), bare resume-loop launch, bare usage-limit-set.sh [word], checkpoint Write/Edit.
if [ "$MODE" = pretool ]; then
  CMD=$(printf '%s' "$IN" | jq -r '.tool_input.command // empty' 2>/dev/null)
  printf '%s' "$CMD" | grep -qE "^[[:space:]]*touch[[:space:]]+[^;&|]*claude-usage-(override|near-ok)-[^;&|]*$" && exit 0
  printf '%s' "$CMD" | grep -qE '^[[:space:]]*bash[[:space:]]+(~|\$HOME|'"$HOME"')/\.claude/hooks/usage-limit-set\.sh([[:space:]]+[a-z0-9]+)?[[:space:]]*$' && exit 0
  is_resume_launch "$CMD" && exit 0
  case "$TOOL" in
    Write | Edit) [ "$(printf '%s' "$IN" | jq -r '.tool_input.file_path // empty' 2>/dev/null)" = "$CKPT" ] && exit 0 ;;
  esac
fi

# Auto-resume arm: any window >= USAGE_NEAR_PCT, main loop (subagents can't arm and would burn the one deny),
# no live loop → deny ONCE per window period (asked flag per label+resets_at). pretool only.
ARM_REASON="" ARM_FLAGS=() ARM_SUMMARY=""
if [ "$MODE" = pretool ] && ! is_subagent "$IN" && ! resume_loop_pid "$SID" >/dev/null; then
  while read -r label pct reset secs; do
    [ -n "$label" ] || continue
    flag="$RESUME_DIR/$SID.asked-$label-$reset"
    [ -e "$flag" ] && continue
    ARM_FLAGS+=("$flag")
    ARM_SUMMARY+="$label $pct%, resets in $(fmt_reset "$secs"); "
  done <<< "$(usage_windows "$SNAP" "$USAGE_NEAR_PCT")"
  [ -n "$ARM_SUMMARY" ] && ARM_REASON="Usage ≥${USAGE_NEAR_PCT}% (${ARM_SUMMARY%; }) — arm auto-resume NOW (main loop; this gate lets both steps through): 1) Write checkpoint $CKPT (task, done so far, next steps, repo/branch/files in progress). 2) Bash run_in_background: true, no timeout, this exact command alone: $HOME/.claude/hooks/usage-resume-wait.sh $SID — it prints RESUME after the reset and wakes you. After both:"
fi
# Deny once with the arm steps, then $1 (HIT/NEAR reason) or a plain retry. Flags unwritable →
# fail open: never a deny loop the main loop can't clear.
arm_gate() {
  [ -n "$ARM_REASON" ] || return 0
  mkdir -p "$RESUME_DIR" 2>/dev/null && touch "${ARM_FLAGS[@]}" 2>/dev/null || return 0
  find "$RESUME_DIR" -name '*.asked-*' -mtime +8 -delete 2>/dev/null # old periods, like usage-warned-*
  deny "$ARM_REASON ${1:-retry the denied call.}"
  exit 0
}

# Every pretool "allow" exit goes through here so the auto-resume arm still applies.
pass() {
  arm_gate
  exit 0
}

# Windows at >=USAGE_NEAR_PCT (hook-lib) with reset still in the future (expired window = ignore).
WINDOWS=$(usage_windows "$SNAP" "$USAGE_NEAR_PCT") || pass # DRY: shared snapshot reader (hook-lib)
[ -z "$WINDOWS" ] && pass

# Stop: still at NEAR after a finished turn → drop the shared near OK (user decides again next prompt);
# override kept (day-scoped). Main loop only; never rm on an empty dir/sid prefix; prints nothing, never blocks.
if [ "$MODE" = "stop" ]; then
  is_subagent "$IN" && exit 0 # DRY: shared main-loop guard (hook-lib)
  case "$SID" in "" | nosession) exit 0 ;; esac
  [ -n "$MARKER_DIR" ] || exit 0
  # Background work (subagents/shells) launched under the user's OK keeps it until the
  # session is truly idle — else the agents get denied the moment the main turn ends.
  # Resume loop excluded: it only idles until the reset.
  [ "$(printf '%s' "$IN" | jq -r '[.background_tasks // [] | .[] | select((.command // "") | contains("usage-resume-wait.sh") | not)] | length' 2>/dev/null)" -gt 0 ] 2>/dev/null && exit 0
  # Dialog-shown flags, so the next turn's first denied tool shows the dialog again (not a chat ask).
  rm -f -- "$RESUME_DIR/$SID".dialog-*
  other_turn_active || rm -f -- "$MARKER_DIR"/claude-usage-near-ok-*
  exit 0
fi

# Override marker (valid until end of the day it was touched) lifts the HIT/NEAR gate (pretool/prompt);
# the arm still applies (pass).
usage_override_ok "$SID" && pass

# HIT = used >= 100. NEAR = USAGE_NEAR_PCT <= used < 100 without an OK marker for that window period
# (keyed per label+resets_at so an OK never carries over to the next window or the other one).
SUMMARY="" NEAR_SUMMARY="" NEAR_MARKERS="" NEAR_TITLE="" NEAR_RESETS="" NEAR_KEY=""
while read -r label pct reset secs; do
  if [ "$pct" -ge 100 ]; then
    SUMMARY+="$label 100%, resets in $(fmt_reset "$secs"); "
    continue
  fi
  near_marker=$(near_ok_marker "$label" "$reset")
  [ -e "$near_marker" ] && continue
  NEAR_SUMMARY+="$label $pct%, resets in $(fmt_reset "$secs"); "
  NEAR_MARKERS+="$near_marker "
  NEAR_TITLE+="$label $pct%, "
  NEAR_RESETS+="$label: $(fmt_reset "$secs"), "
  NEAR_KEY+="$label-${reset}_"
done <<< "$WINDOWS"
SUMMARY="${SUMMARY%; }" NEAR_SUMMARY="${NEAR_SUMMARY%; }" NEAR_MARKERS="${NEAR_MARKERS% }"
NEAR_TITLE="${NEAR_TITLE%, }" NEAR_RESETS="${NEAR_RESETS%, }" NEAR_KEY="${NEAR_KEY%_}"
# Once-per-window-period flag: the NEAR dialog already ran for this session (prompt or pretool), so a
# Pause doesn't re-pop it on every denied tool call. Keyed by the NEAR windows (label + resets_at).
NEAR_DIALOG_FLAG="$RESUME_DIR/$SID.dialog-$NEAR_KEY"

# DRY: NEAR Continue/Pause dialog for prompt + pretool. The dialog writes the markers itself on Continue
# (survives this hook being killed); the bash touch is the fallback. Returns 0 only when Continue was
# chosen and the markers exist. Pause / chat / no GUI / user away / error → non-zero (caller keeps the deny).
# Marker paths have no spaces (<dir>/claude-usage-near-ok-<sid>-<label>-<ts>): word-split is safe.
near_dialog() {
  local choice
  choice=$(DIALOG_TOUCH_ON=Continue DIALOG_TOUCH_FILES="$NEAR_MARKERS" mac_button_dialog "$AGENT_NAME usage $NEAR_TITLE" \
    "Resets in $NEAR_RESETS. Continue working (quota kept for hotfixes)?" "" \
    "Continue" "Unlock tools until the window resets" "Pause" "Stay blocked; ask in chat" 2>/dev/null) || choice=""
  # shellcheck disable=SC2086
  [ "$choice" = Continue ] && touch $NEAR_MARKERS 2>/dev/null
}
REASON=""
[ -n "$SUMMARY" ] && REASON="Usage limit hit ($SUMMARY) — likely billing extra usage. STOP all work now: tell the user in Vietnamese which limit is hit and when it resets; do NOT continue or downgrade models. Continue only if the user explicitly says so → main loop runs: touch $MARKER (valid until end of today)"
NEAR_REASON=""
[ -n "$NEAR_SUMMARY" ] && NEAR_REASON="Usage near limit ($NEAR_SUMMARY) — keep remaining quota for hotfixes. STOP and ASK the user in Vietnamese whether to continue. User says yes → main loop runs: touch $NEAR_MARKERS (own call), then retry. User says no/no answer → pause, do nothing more."

if [ "$MODE" = "prompt" ]; then
  # Early warning: NEAR (pct < 100), once per window period (state file per label+resets_at).
  # Never blocks; only the UserPromptSubmit mode warns.
  WARN=""
  STATE_DIR="${USAGE_LIMIT_STATE_DIR:-$HOME/.claude/state}"
  if mkdir -p "$STATE_DIR" 2>/dev/null; then
    find "$STATE_DIR" -name 'usage-warned-*' -mtime +8 -delete 2>/dev/null
    find "$STATE_DIR/rate-limits" -name '*.json' -mtime +8 -delete 2>/dev/null # dead sessions' snapshots
    WARN=$(printf '%s\n' "$WINDOWS" | while read -r label pct reset secs; do
      [ "$pct" -ge 100 ] && continue
      flag="$STATE_DIR/usage-warned-$label-$reset"
      [ -e "$flag" ] && continue
      touch "$flag" 2>/dev/null || continue
      printf '%s at %d%% (resets in %s), ' "$label" "$pct" "$(fmt_reset "$secs")"
    done)
  fi
  # NEAR dialog (main loop, no HIT): Continue touches the near-ok markers itself, so the gate lifts
  # without a model round-trip (every tool incl. AskUserQuestion is denied while NEAR). Pause / chat /
  # no GUI / error → fall through to the chat-ask context below. Always shown per prompt; the flag only
  # stops the pretool path re-asking right after (same window period).
  DIALOG_MSG=""
  if [ -n "$NEAR_SUMMARY" ] && [ -z "$SUMMARY" ] && ! is_subagent "$IN"; then
    mkdir -p "$RESUME_DIR" 2>/dev/null && touch "$NEAR_DIALOG_FLAG" 2>/dev/null
    if near_dialog; then
      DIALOG_MSG="Usage $NEAR_TITLE: continued via dialog."
      NEAR_SUMMARY="" NEAR_REASON=""
    fi
  fi
  # Near-limit gate: make the model ask up front instead of discovering it via a denied tool.
  NEAR_CTX=""
  [ -n "$NEAR_REASON" ] && NEAR_CTX="Usage near-limit gate ACTIVE: every tool is denied until the user OKs. FIRST show the user this warning at the very top of your reply, in Vietnamese: ⚠️ $AGENT_NAME usage $NEAR_SUMMARY — then, before any work: $NEAR_REASON"
  CTX="$REASON${REASON:+${NEAR_CTX:+ }}$NEAR_CTX"
  [ -z "$WARN" ] && [ -z "$CTX" ] && [ -z "$DIALOG_MSG" ] && exit 0
  if [ -n "$WARN" ]; then
    WARN="⚠️ $AGENT_NAME usage ${WARN%, } — save remaining quota for hotfixes; extra usage starts at 100%."
  fi
  WARN="$WARN${WARN:+${DIALOG_MSG:+ }}$DIALOG_MSG"
  jq -cn --arg c "$CTX" --arg m "$WARN" '
    (if $c != "" then {hookSpecificOutput:{hookEventName:"UserPromptSubmit",additionalContext:$c}} else {} end)
    + (if $m != "" then {systemMessage:$m} else {} end)'
  exit 0
fi

[ -z "$REASON" ] && [ -z "$NEAR_REASON" ] && pass # the arm decides the rest

# Mid-turn NEAR (crossed it during a turn, so no prompt dialog): same Continue/Pause dialog on the first
# denied tool, main loop only, ONCE per window period per session (atomic noclobber flag → parallel tool
# calls / a Pause don't re-pop it). Continue → markers written, tool allowed now. HIT stays chat-only.
if [ -n "$NEAR_SUMMARY" ] && [ -z "$SUMMARY" ] && ! is_subagent "$IN" && mkdir -p "$RESUME_DIR" 2>/dev/null; then
  find "$RESUME_DIR" -name '*.dialog-*' -mtime +8 -delete 2>/dev/null # old periods, like *.asked-*
  # shellcheck disable=SC2015
  ( set -C; : > "$NEAR_DIALOG_FLAG" ) 2>/dev/null && near_dialog && pass
fi

# 100% wins: its override marker also lifts the near gate (early exit above). Arm steps first.
arm_gate "${REASON:-$NEAR_REASON}"
deny "${REASON:-$NEAR_REASON}"
exit 0
