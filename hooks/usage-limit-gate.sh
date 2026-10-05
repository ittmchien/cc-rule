#!/bin/bash
# Usage Limit rule (global CLAUDE.md): 5h or 7d window at >=100% means Claude
# Code is likely billing extra usage → stop all work until the user says go.
# Hooks don't receive rate_limits, so read the snapshot cc-statusline writes.
# Near limit (90 <= pct < 100) also blocks until the user OKs that window period
# (marker claude-usage-near-ok-<sid>-<label>-<resets_at>), to keep quota for hotfixes.
# 5h OR 7d >= 70%: Agent spawns must pick sonnet/haiku (opus/empty/fork denied) unless the
# one-shot marker claude-opus-ok-<sid> is set; HIT/NEAR denies still win.
# Any window >= 95%: deny ONCE per window period with the auto-resume arm steps; both steps
# (checkpoint <RESUME_DIR>/<sid>.md, bare usage-resume-wait.sh <sid>) always pass.
#   usage-limit-gate.sh          PreToolUse (all tools): deny while HIT or NEAR (no OK marker)
#   usage-limit-gate.sh prompt   UserPromptSubmit: inject additionalContext on HIT/NEAR,
#                                systemMessage warning once per window at >=90%
#   usage-limit-gate.sh stop     Stop (main loop only): kill a live resume loop unless the limit ended the
#                                turn (no override AND a window >=100%, or in [90,100) w/o its near-ok
#                                marker = user paused); while any window is still >=90%, delete THIS
#                                session's near-ok/override markers so the user re-decides next prompt
# Fails OPEN on any error (missing/bad snapshot) so it never bricks a session.
set -u
MODE="${1:-pretool}"
IN=$(cat)
MARKER_DIR="${USAGE_LIMIT_MARKER_DIR:-/tmp}"

# DRY: JSON shape lives in hook-lib pretool_decision; lib missing → fail open
. "$(dirname "$0")/hook-lib.sh" 2>/dev/null || exit 0
SNAP="${USAGE_LIMIT_SNAPSHOT:-$USAGE_SNAP_DEFAULT}"
deny() { pretool_decision deny "$1"; }

SID=$(printf '%s' "$IN" | jq -r '.session_id // "nosession"' 2>/dev/null) || exit 0
TOOL=$(printf '%s' "$IN" | jq -r '.tool_name // empty' 2>/dev/null)
MARKER="$MARKER_DIR/claude-usage-override-$SID"
CKPT="$RESUME_DIR/$SID.md"

fmt_reset() { printf '%dh %dm' $(($1 / 3600)) $(($1 % 3600 / 60)); }
# DRY: near-ok marker path per window period. $1 = label, $2 = resets_at (NEAR gate + Stop cancel).
near_ok_marker() { printf '%s/claude-usage-near-ok-%s-%s-%s' "$MARKER_DIR" "$SID" "$1" "$2"; }
# True when the limit (not a normal finish) ended the turn: no override marker AND a window is
# >=100%, or in [90,100) without its near-ok marker (the NEAR gate blocked every tool → user paused).
limit_ended_turn() {
  [ -e "$MARKER" ] && return 1
  local label pct reset secs
  while read -r label pct reset secs; do
    [ -n "$label" ] || continue
    [ "$pct" -ge 100 ] && return 0
    [ -e "$(near_ok_marker "$label" "$reset")" ] || return 0
  done <<< "$(usage_windows "$SNAP" 90)"
  return 1
}
# Exactly "<real hook path> <sid>" (~, $HOME or the expanded home); nothing chained, no other dir.
is_resume_launch() {
  local c="${1#"${1%%[![:space:]]*}"}" p rest
  for p in '~' '$HOME' "$HOME"; do
    rest="${c#"$p/.claude/hooks/usage-resume-wait.sh"}"
    [ "$rest" != "$c" ] && [[ "$rest" =~ ^[[:space:]]+[A-Za-z0-9_.-]+[[:space:]]*$ ]] && return 0
  done
  return 1
}

# Auto-resume cancel: Stop with the loop alive = task ended below limit → kill by stored pid
# (cmdline-verified, never pattern pkill), drop checkpoint/pid/asked flags (so >=95% re-arms).
# Limit ended the turn (see limit_ended_turn: >=100% w/o override, or >=90% with no near-ok = user
# paused) → keep. API-error ends fire StopFailure, not Stop. Before the snapshot check: a missing
# snapshot must not strand a loop.
if [ "$MODE" = stop ] && ! is_subagent "$IN" && LOOP_PID=$(resume_loop_pid "$SID"); then
  if limit_ended_turn; then
    jq -cn --arg p "$LOOP_PID" '{systemMessage:"Usage auto-resume: limit hit — resume loop pid \($p) kept; it wakes this chat after the reset."}'
  else
    kill "$LOOP_PID" 2>/dev/null # already exited = same end state
    rm -f -- "$CKPT" "$RESUME_DIR/$SID.pid" "$RESUME_DIR/$SID".asked-*
    jq -cn --arg p "$LOOP_PID" '{systemMessage:"Usage auto-resume: task ended below limit — resume loop pid \($p) killed, checkpoint removed."}'
  fi
fi

[ -r "$SNAP" ] || exit 0

# Always-pass (pretool), exact shapes only so nothing chains past: override/near-OK touch (else
# the gate can't be lifted), bare resume-loop launch (real hook path), checkpoint Write/Edit.
if [ "$MODE" = pretool ]; then
  CMD=$(printf '%s' "$IN" | jq -r '.tool_input.command // empty' 2>/dev/null)
  printf '%s' "$CMD" | grep -qE "^[[:space:]]*touch[[:space:]]+[^;&|]*claude-usage-(override|near-ok)-[^;&|]*$" && exit 0
  is_resume_launch "$CMD" && exit 0 # real hook path only; /tmp/usage-resume-wait.sh etc. stay gated
  case "$TOOL" in
    Write | Edit) [ "$(printf '%s' "$IN" | jq -r '.tool_input.file_path // empty' 2>/dev/null)" = "$CKPT" ] && exit 0 ;;
  esac
fi

# Usage Limit sonnet-only rule: 5h OR 7d window (reset in future) >= 70% → an Agent spawn needs
# sonnet/haiku: model param, or agent sonnet-high (frontmatter sonnet, effort high) with no model.
# Opus / empty model (inherits main = opus, or opus-medium frontmatter) / fork (parent model) is
# denied; the one-shot opus-ok marker lets ONE opus-medium spawn (effort medium) through, any other
# opus spawn is denied with the marker kept. Decided in pass(), so HIT/NEAR denies still win and a
# spawn they block never consumes the marker. pretool mode only.
OPUS_MARK="$MARKER_DIR/claude-opus-ok-$SID"
OPUS_REASON="" OPUS_USE=0
if [ "$MODE" = pretool ] && [ "$TOOL" = Agent ]; then
  OPUS_WIN=$(usage_windows "$SNAP" 70 | awk '{printf "%s%s %s%%", (NR > 1 ? ", " : ""), $1, $2}') # "5h 72%, 7d 74%"
  if [ -n "$OPUS_WIN" ]; then
    MODEL=$(printf '%s' "$IN" | jq -r '.tool_input.model // empty' 2>/dev/null)
    STYPE=$(printf '%s' "$IN" | jq -r '.tool_input.subagent_type // empty' 2>/dev/null)
    # DRY: sonnet-high (empty model) counts as cheap via the shared is_cheap_model (hook-lib).
    if [ "$STYPE" != fork ] && is_cheap_model "$MODEL" "$STYPE"; then
      : # cheap spawn
    elif [ ! -e "$OPUS_MARK" ]; then
      OPUS_REASON="Usage ≥70% ($OPUS_WIN): subagents sonnet only → re-spawn with subagent_type: \"sonnet-high\" (sonnet, effort high; or model: \"sonnet\"). Task heavy (Implement tier / adversarial review)? ASK the user sonnet vs opus; opus → touch $OPUS_MARK (own call, ONE spawn), then subagent_type: \"opus-medium\" (effort medium, no model param); sonnet → \"sonnet-high\"."
    elif [ "$STYPE" = opus-medium ]; then
      OPUS_USE=1
    else
      OPUS_REASON="Usage ≥70% ($OPUS_WIN): opus OK'd but only for subagent_type \"opus-medium\" (effort medium) → re-spawn with subagent_type: \"opus-medium\", no model param ($OPUS_MARK kept)."
    fi
  fi
fi

# Auto-resume arm: any window >= 95%, main loop (subagents can't arm and would burn the one deny),
# no live loop → deny ONCE per window period (asked flag per label+resets_at). pretool only.
ARM_REASON="" ARM_FLAGS=() ARM_SUMMARY=""
if [ "$MODE" = pretool ] && ! is_subagent "$IN" && ! resume_loop_pid "$SID" >/dev/null; then
  while read -r label pct reset secs; do
    [ -n "$label" ] || continue
    flag="$RESUME_DIR/$SID.asked-$label-$reset"
    [ -e "$flag" ] && continue
    ARM_FLAGS+=("$flag")
    ARM_SUMMARY+="$label $pct%, resets in $(fmt_reset "$secs"); "
  done <<< "$(usage_windows "$SNAP" 95)"
  [ -n "$ARM_SUMMARY" ] && ARM_REASON="Usage ≥95% (${ARM_SUMMARY%; }) — arm auto-resume NOW (main loop; this gate lets both steps through): 1) Write checkpoint $CKPT (task, done so far, next steps, repo/branch/files in progress). 2) Bash run_in_background: true, no timeout, this exact command alone: $HOME/.claude/hooks/usage-resume-wait.sh $SID — it prints RESUME after the reset and wakes you. After both:"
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

# Every pretool "allow" exit goes through here so the arm + sonnet-only rules still apply.
pass() {
  arm_gate
  [ "$OPUS_USE" = 1 ] && rm -f "$OPUS_MARK"
  [ -n "$OPUS_REASON" ] && deny "$OPUS_REASON"
  exit 0
}

# Windows at >=90 with reset still in the future (expired window = ignore).
WINDOWS=$(usage_windows "$SNAP" 90) || pass # DRY: shared snapshot reader (hook-lib)
[ -z "$WINDOWS" ] && pass

# Stop: still >=90% after a finished turn → drop this session's OK/override markers (user decides again
# next prompt). Main loop only; never rm on an empty dir/sid prefix; prints nothing, never blocks.
if [ "$MODE" = "stop" ]; then
  is_subagent "$IN" && exit 0 # DRY: shared main-loop guard (hook-lib)
  case "$SID" in "" | nosession) exit 0 ;; esac
  [ -n "$MARKER_DIR" ] || exit 0
  # Background work (subagents/shells) launched under the user's OK keeps it until the
  # session is truly idle — else the agents get denied the moment the main turn ends.
  # Resume loop excluded: it only idles until the reset.
  [ "$(printf '%s' "$IN" | jq -r '[.background_tasks // [] | .[] | select((.command // "") | contains("usage-resume-wait.sh") | not)] | length' 2>/dev/null)" -gt 0 ] 2>/dev/null && exit 0
  rm -f -- "$MARKER_DIR"/claude-usage-near-ok-"$SID"-* "$MARKER" "$OPUS_MARK" # + sonnet-only rule's opus-ok
  exit 0
fi

# Override marker lifts the HIT/NEAR gate (pretool/prompt); arm + sonnet-only rules still apply (pass).
[ -e "$MARKER" ] && pass

# HIT = used >= 100. NEAR = 90 <= used < 100 without an OK marker for that window period
# (keyed per label+resets_at so an OK never carries over to the next window or the other one).
SUMMARY="" NEAR_SUMMARY="" NEAR_MARKERS=""
while read -r label pct reset secs; do
  if [ "$pct" -ge 100 ]; then
    SUMMARY+="$label 100%, resets in $(fmt_reset "$secs"); "
    continue
  fi
  near_marker=$(near_ok_marker "$label" "$reset")
  [ -e "$near_marker" ] && continue
  NEAR_SUMMARY+="$label $pct%, resets in $(fmt_reset "$secs"); "
  NEAR_MARKERS+="$near_marker "
done <<< "$WINDOWS"
SUMMARY="${SUMMARY%; }" NEAR_SUMMARY="${NEAR_SUMMARY%; }" NEAR_MARKERS="${NEAR_MARKERS% }"
REASON=""
[ -n "$SUMMARY" ] && REASON="Usage limit hit ($SUMMARY) — likely billing extra usage. STOP all work now: tell the user in Vietnamese which limit is hit and when it resets; do NOT continue or downgrade models. Continue only if the user explicitly says so → main loop runs: touch $MARKER"
NEAR_REASON=""
[ -n "$NEAR_SUMMARY" ] && NEAR_REASON="Usage near limit ($NEAR_SUMMARY) — keep remaining quota for hotfixes. STOP and ASK the user in Vietnamese whether to continue. User says yes → main loop runs: touch $NEAR_MARKERS (own call), then retry. User says no/no answer → pause, do nothing more."

if [ "$MODE" = "prompt" ]; then
  # Early warning: 90 <= pct < 100, once per window period (state file per label+resets_at).
  # Never blocks; only the UserPromptSubmit mode warns.
  WARN=""
  STATE_DIR="${USAGE_LIMIT_STATE_DIR:-$HOME/.claude/state}"
  if mkdir -p "$STATE_DIR" 2>/dev/null; then
    find "$STATE_DIR" -name 'usage-warned-*' -mtime +8 -delete 2>/dev/null
    WARN=$(printf '%s\n' "$WINDOWS" | while read -r label pct reset secs; do
      [ "$pct" -ge 100 ] && continue
      flag="$STATE_DIR/usage-warned-$label-$reset"
      [ -e "$flag" ] && continue
      touch "$flag" 2>/dev/null || continue
      printf '%s at %d%% (resets in %s), ' "$label" "$pct" "$(fmt_reset "$secs")"
    done)
  fi
  # Near-limit gate: make the model ask up front instead of discovering it via a denied tool.
  NEAR_CTX=""
  [ -n "$NEAR_REASON" ] && NEAR_CTX="Usage near-limit gate ACTIVE: every tool is denied until the user OKs. FIRST show the user this warning at the very top of your reply, in Vietnamese: ⚠️ Claude usage $NEAR_SUMMARY — then, before any work: $NEAR_REASON"
  CTX="$REASON${REASON:+${NEAR_CTX:+ }}$NEAR_CTX"
  [ -z "$WARN" ] && [ -z "$CTX" ] && exit 0
  if [ -n "$WARN" ]; then
    WARN="⚠️ Claude usage ${WARN%, } — save remaining quota for hotfixes; extra usage starts at 100%."
  fi
  jq -cn --arg c "$CTX" --arg m "$WARN" '
    (if $c != "" then {hookSpecificOutput:{hookEventName:"UserPromptSubmit",additionalContext:$c}} else {} end)
    + (if $m != "" then {systemMessage:$m} else {} end)'
  exit 0
fi

[ -z "$REASON" ] && [ -z "$NEAR_REASON" ] && pass # arm + sonnet-only rules decide the rest

# 100% wins: its override marker also lifts the near gate (early exit above). Arm steps first.
arm_gate "${REASON:-$NEAR_REASON}"
deny "${REASON:-$NEAR_REASON}"
exit 0
