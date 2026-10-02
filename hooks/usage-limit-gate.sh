#!/bin/bash
# Usage Limit rule (global CLAUDE.md): 5h or 7d window at >=100% means Claude
# Code is likely billing extra usage → stop all work until the user says go.
# Hooks don't receive rate_limits, so read the snapshot cc-statusline writes.
# Near limit (90 <= pct < 100) also blocks until the user OKs that window period
# (marker claude-usage-near-ok-<sid>-<label>-<resets_at>), to keep quota for hotfixes.
# 5h window >= 70%: Agent spawns must pick model sonnet/haiku (opus/empty/fork denied) unless the
# one-shot marker claude-opus-ok-<sid> is set; HIT/NEAR denies still win. 7d has no 70% rule.
#   usage-limit-gate.sh          PreToolUse (all tools): deny while HIT or NEAR (no OK marker)
#   usage-limit-gate.sh prompt   UserPromptSubmit: inject additionalContext on HIT/NEAR,
#                                systemMessage warning once per window at >=90%
#   usage-limit-gate.sh stop     Stop (main loop only): while any window is still >=90%, delete THIS
#                                session's near-ok/override markers so the user re-decides next prompt
# Fails OPEN on any error (missing/bad snapshot) so it never bricks a session.
set -u
MODE="${1:-pretool}"
IN=$(cat)
SNAP="${USAGE_LIMIT_SNAPSHOT:-$HOME/.claude/state/rate-limits.json}"
MARKER_DIR="${USAGE_LIMIT_MARKER_DIR:-/tmp}"
[ -r "$SNAP" ] || exit 0

# DRY: JSON shape lives in hook-lib pretool_decision; lib missing → fail open
. "$(dirname "$0")/hook-lib.sh" 2>/dev/null || exit 0
deny() { pretool_decision deny "$1"; }

SID=$(printf '%s' "$IN" | jq -r '.session_id // "nosession"' 2>/dev/null) || exit 0
MARKER="$MARKER_DIR/claude-usage-override-$SID"
NOW=$(date +%s)

# Usage Limit sonnet-only rule: 5h window (reset in future) >= 70% → an Agent spawn needs model
# sonnet/haiku. Opus / empty model (inherits main = opus) / fork (always parent model) is denied
# unless the one-shot opus-ok marker exists. Decided in pass(), so HIT/NEAR denies still win and a
# spawn they block never consumes the marker. pretool mode only.
OPUS_MARK="$MARKER_DIR/claude-opus-ok-$SID"
OPUS_REASON=""
if [ "$MODE" = pretool ] && [ "$(printf '%s' "$IN" | jq -r '.tool_name // empty' 2>/dev/null)" = Agent ]; then
  FIVE_PCT=$(jq -r --argjson now "$NOW" '.five_hour | select((.resets_at // 0) > $now) | (.used_percentage // 0) | floor' "$SNAP" 2>/dev/null)
  if [ "${FIVE_PCT:-0}" -ge 70 ] 2>/dev/null; then
    MODEL=$(printf '%s' "$IN" | jq -r '.tool_input.model // empty' 2>/dev/null)
    STYPE=$(printf '%s' "$IN" | jq -r '.tool_input.subagent_type // empty' 2>/dev/null)
    if [ "$STYPE" = fork ] || ! is_cheap_model "$MODEL"; then
      OPUS_REASON="Usage ≥70% (5h $FIVE_PCT%): subagents sonnet only. Re-spawn with model: \"sonnet\". Task heavy (Implement tier / adversarial review)? ASK the user sonnet vs opus; user picks opus → touch $OPUS_MARK (own call, covers ONE spawn)."
    fi
  fi
fi
# Every pretool "allow" exit goes through here so the sonnet-only rule still applies.
pass() {
  [ -n "$OPUS_REASON" ] || exit 0
  [ -e "$OPUS_MARK" ] && { rm -f "$OPUS_MARK"; exit 0; }
  deny "$OPUS_REASON"
  exit 0
}

# Windows at >=90 with reset still in the future (expired window = ignore).
# Output per window: "<label> <pct> <resets_at> <seconds-until-reset>", e.g. "7d 92 1790000000 5400".
WINDOWS=$(jq -r --argjson now "$NOW" '
  [["5h", .five_hour], ["7d", .seven_day]][]
  | select((.[1].used_percentage // 0) >= 90 and (.[1].resets_at // 0) > $now)
  | "\(.[0]) \(.[1].used_percentage | floor) \(.[1].resets_at | floor) \(.[1].resets_at - $now | floor)"' "$SNAP" 2>/dev/null) || pass
[ -z "$WINDOWS" ] && pass

# Stop: still >=90% after a finished turn → drop this session's OK/override markers (user decides again
# next prompt). Main loop only; never rm on an empty dir/sid prefix; prints nothing, never blocks.
if [ "$MODE" = "stop" ]; then
  is_subagent "$IN" && exit 0 # DRY: shared main-loop guard (hook-lib)
  case "$SID" in "" | nosession) exit 0 ;; esac
  [ -n "$MARKER_DIR" ] || exit 0
  # Background work (subagents/shells) launched under the user's OK keeps it until the
  # session is truly idle — else the agents get denied the moment the main turn ends.
  [ "$(printf '%s' "$IN" | jq -r '.background_tasks // [] | length' 2>/dev/null)" -gt 0 ] 2>/dev/null && exit 0
  rm -f -- "$MARKER_DIR"/claude-usage-near-ok-"$SID"-* "$MARKER" "$OPUS_MARK" # + sonnet-only rule's opus-ok
  exit 0
fi

# Override marker lifts the HIT/NEAR gate (pretool/prompt); sonnet-only rule still applies (pass).
[ -e "$MARKER" ] && pass

fmt_reset() { printf '%dh %dm' $(($1 / 3600)) $(($1 % 3600 / 60)); }

# HIT = used >= 100. NEAR = 90 <= used < 100 without an OK marker for that window period
# (keyed per label+resets_at so an OK never carries over to the next window or the other one).
SUMMARY="" NEAR_SUMMARY="" NEAR_MARKERS=""
while read -r label pct reset secs; do
  if [ "$pct" -ge 100 ]; then
    SUMMARY+="$label 100%, resets in $(fmt_reset "$secs"); "
    continue
  fi
  near_marker="$MARKER_DIR/claude-usage-near-ok-$SID-$label-$reset"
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

[ -z "$REASON" ] && [ -z "$NEAR_REASON" ] && pass # sonnet-only rule decides the rest

# The override / near-OK touch itself must pass, else lifting the gate is impossible.
CMD=$(printf '%s' "$IN" | jq -r '.tool_input.command // empty' 2>/dev/null)
printf '%s' "$CMD" | grep -qE "^[[:space:]]*touch[[:space:]]+[^;&|]*claude-usage-(override|near-ok)-[^;&|]*$" && exit 0

# 100% wins: its override marker also lifts the near gate (early exit above).
deny "${REASON:-$NEAR_REASON}"
exit 0
