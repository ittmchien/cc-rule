#!/bin/bash
# PreToolUse (Agent, main loop): model per spawn — CLAUDE.md "Subagent Model". Risky review → opus;
# else dialog (AGENT_MODEL_ASK_TIMEOUT, default 30 s → Sonnet) → updatedInput + allow; "Answer in chat" → deny
# with re-spawn instructions. Fails open.
# AGENT_MODEL_ASK_DRY=<Opus|Sonnet|chat|timeout> skips the dialog (tests).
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

# Code Review rule: risky review/verify → opus, no dialog. The user's one-shot sonnet-ok marker skips the force.
SID=$(jq -r '.session_id // empty' <<< "$IN")
SONNET_OK="${REVIEW_SONNET_MARK_DIR:-/tmp}/claude-review-sonnet-ok-$SID"
if REASON=$(review_needs_opus "$IN"); then
  if [ -e "$SONNET_OK" ]; then rm -f "$SONNET_OK"
  else emit '.model = "opus"' "risky review → opus ($REASON)"; fi
fi

TIMEOUT="${AGENT_MODEL_ASK_TIMEOUT:-30}"
case "$TIMEOUT" in '' | *[!0-9]*) TIMEOUT=30 ;; esac
TEXT="${STYPE:-general-purpose}: $(jq -r '.description // empty' <<< "$TOOL_IN" | tr '\n' ' ' | cut -c1-200)"
if [ -n "${AGENT_MODEL_ASK_DRY:-}" ]; then
  ANSWER="$AGENT_MODEL_ASK_DRY"
else
  ANSWER=$(mac_button_dialog "Subagent model" "$TEXT" "$TIMEOUT" Sonnet Opus Sonnet) || ANSWER=timeout # no GUI / Esc → Sonnet
fi

case "$ANSWER" in
  chat)
    pretool_decision deny 'User wants to pick the model in chat: ask in plain text (NOT AskUserQuestion), then re-spawn the same Agent with `model` set and `description` prefixed `[model:user] `.'
    exit 0 ;;
  Opus) MODEL=opus; GP_TYPE=opus-medium; CTX="user picked Opus" ;;
  Sonnet) MODEL=sonnet; GP_TYPE=sonnet-high; CTX="user picked Sonnet" ;;
  *) MODEL=sonnet; GP_TYPE=sonnet-high; CTX="no answer in ${TIMEOUT}s → sonnet" ;;
esac
case "$STYPE" in
  '' | general-purpose | sonnet-high | opus-medium) emit "del(.model) | .subagent_type = \"$GP_TYPE\"" "$CTX ($GP_TYPE)" ;;
  *) emit ".model = \"$MODEL\"" "$CTX (model $MODEL)" ;;
esac
