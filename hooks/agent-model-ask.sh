#!/bin/bash
# PreToolUse (Agent, main loop): model + effort per spawn — CLAUDE.md "Subagent Model". Risky review → opus;
# else dialog (model buttons + effort popup for general types; AGENT_MODEL_ASK_TIMEOUT, default 30 s →
# sonnet-high) → updatedInput + allow; "Answer in chat" → deny with re-spawn instructions. Fails open.
# AGENT_MODEL_ASK_DRY=<Opus|Sonnet|Opus:xhigh|chat|timeout> skips the dialog (tests; effort default high).
set -u
IN=$(cat)
. "$(dirname "$0")/hook-lib.sh" 2>/dev/null || exit 0
exec 2>/dev/null # fail open, no stderr noise
is_subagent "$IN" && exit 0
[ "$(jq -r '.tool_name // empty' <<< "$IN")" = Agent ] || exit 0
TOOL_IN=$(jq -c '.tool_input // empty' <<< "$IN") && [ -n "$TOOL_IN" ] || exit 0
STYPE=$(jq -r '.subagent_type // empty' <<< "$TOOL_IN")
[ "$STYPE" = fork ] && exit 0
# The user already chose the model in chat (re-spawn after the "Answer in chat" deny): skip everything.
case "$(jq -r '.description // empty' <<< "$TOOL_IN")" in "[model:user]"*) exit 0 ;; esac

# updatedInput replaces the ENTIRE input → $1 = jq filter applied to the original, $2 = context.
emit() {
  jq -cn --argjson i "$(jq -c "$1" <<< "$TOOL_IN")" --arg c "$2" \
    '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:"allow",updatedInput:$i,additionalContext:$c}}' || exit 0
  exit 0
}

# General types get the model+effort grid agent (agents/<model>-<effort>.md); specialized types only get `model`
# (their effort is fixed by their own agent file, so no popup).
case "$STYPE" in '' | general-purpose | opus-* | sonnet-*) IS_GENERAL=1 ;; *) IS_GENERAL=0 ;; esac
EFFORTS=low,medium,high,xhigh,max
DEFAULT_EFFORT=high

# Code Review rule: risky review/verify → opus, no dialog. The user's one-shot sonnet-ok marker skips the force.
SID=$(jq -r '.session_id // empty' <<< "$IN")
SONNET_OK="${REVIEW_SONNET_MARK_DIR:-/tmp}/claude-review-sonnet-ok-$SID"
if REASON=$(review_needs_opus "$IN"); then
  if [ -e "$SONNET_OK" ]; then rm -f "$SONNET_OK"
  elif [ "$IS_GENERAL" = 1 ]; then emit "del(.model) | .subagent_type = \"opus-$DEFAULT_EFFORT\"" "risky review → opus-$DEFAULT_EFFORT ($REASON)"
  else emit '.model = "opus"' "risky review → opus ($REASON)"; fi
fi

TIMEOUT="${AGENT_MODEL_ASK_TIMEOUT:-30}"
case "$TIMEOUT" in '' | *[!0-9]*) TIMEOUT=30 ;; esac
TEXT="${STYPE:-general-purpose}: $(jq -r '.description // empty' <<< "$TOOL_IN" | tr '\n' ' ' | cut -c1-200)"
if [ -n "${AGENT_MODEL_ASK_DRY:-}" ]; then
  ANSWER=$(tr ':' '\t' <<< "$AGENT_MODEL_ASK_DRY")
else
  # Popup answer = "<model><TAB><effort>"; no GUI / Esc → timeout → Sonnet.
  if [ "$IS_GENERAL" = 1 ]; then export DIALOG_POPUP="$DEFAULT_EFFORT:$EFFORTS"; else unset DIALOG_POPUP; fi
  ANSWER=$(mac_button_dialog "Subagent model" "$TEXT" "$TIMEOUT" Sonnet Opus Sonnet) || ANSWER=timeout
fi

# "<model>[<TAB><effort>]" → choice + effort (missing/unknown effort → default).
CHOICE=${ANSWER%%$'\t'*}
EFFORT=${ANSWER#*$'\t'}
case ",$EFFORTS," in *",$EFFORT,"*) ;; *) EFFORT=$DEFAULT_EFFORT ;; esac
case "$CHOICE" in
  chat)
    pretool_decision deny 'User wants to pick model + effort in chat: ask in plain text (NOT AskUserQuestion), then re-spawn the same Agent with subagent_type `<model>-<effort>` (e.g. `opus-xhigh`; efforts low|medium|high|xhigh|max) — or `model` for specialized types — and `description` prefixed `[model:user] `.'
    exit 0 ;;
  Opus) MODEL=opus; CTX="user picked Opus" ;;
  Sonnet) MODEL=sonnet; CTX="user picked Sonnet" ;;
  *) MODEL=sonnet; EFFORT=$DEFAULT_EFFORT; CTX="no answer in ${TIMEOUT}s → sonnet" ;;
esac
if [ "$IS_GENERAL" = 1 ]; then
  emit "del(.model) | .subagent_type = \"$MODEL-$EFFORT\"" "$CTX, effort $EFFORT ($MODEL-$EFFORT)"
fi
emit ".model = \"$MODEL\"" "$CTX (model $MODEL)"
