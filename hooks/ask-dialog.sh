#!/bin/bash
# PreToolUse (AskUserQuestion, main loop): answer via macOS dialogs — CLAUDE.md "AskUserQuestion Dialog".
# All answered → allow + updatedInput(+answers); any unanswered/error/no GUI → no output = chat UI (never partial).
# ASK_DIALOG_DRY=<ans1|ans2…> (each timeout|fallback|label[,label]) skips dialogs (tests).
set -u
IN=$(cat)
. "$(dirname "$0")/hook-lib.sh" 2>/dev/null || exit 0
exec 2>/dev/null # fail open, no stderr noise
is_subagent "$IN" && exit 0
[ "$(jq -r '.tool_name // empty' <<< "$IN")" = AskUserQuestion ] || exit 0
TOOL_IN=$(jq -c '.tool_input // empty' <<< "$IN") && [ -n "$TOOL_IN" ] || exit 0
COUNT=$(jq -r '.questions | length' <<< "$TOOL_IN") || exit 0
case "$COUNT" in '' | 0 | *[!0-9]*) exit 0 ;; esac

TIMEOUT="${ASK_DIALOG_TIMEOUT:-30}"
case "$TIMEOUT" in '' | *[!0-9]*) TIMEOUT=30 ;; esac
DRY=$(printf '%s' "${ASK_DIALOG_DRY:-}" | tr '|' '\n')
ANSWERS='{}'
SUMMARY=''

i=0
while [ "$i" -lt "$COUNT" ]; do
  Q=$(jq -c ".questions[$i]" <<< "$TOOL_IN") || exit 0
  QUESTION=$(jq -r '.question // empty' <<< "$Q")
  [ -n "$QUESTION" ] || exit 0
  TITLE=$(jq -r '.header // empty | if . == "" then "Claude" else . end' <<< "$Q")
  IS_MULTI=$(jq -r '.multiSelect // false' <<< "$Q")
  RECOMMENDED=$(jq -r '[.options[].label | select(contains("(Recommended)"))][0] // empty' <<< "$Q")
  LABELS=()
  while IFS= read -r LABEL; do LABELS+=("$LABEL"); done < <(jq -r '.options[].label' <<< "$Q")
  [ "${#LABELS[@]}" -gt 0 ] || exit 0

  if [ -n "${ASK_DIALOG_DRY:-}" ]; then
    ANSWER=$(printf '%s\n' "$DRY" | sed -n "$((i + 1))p" | sed 's/ *, */, /g')
  elif [ "$IS_MULTI" != true ]; then
    # Single-select (≤4 options + "Answer in chat" button); chat → fallback below.
    BODY=$(jq -r '.question + "\n\n" + ([.options[] | .label + (if (.description // "") != "" then " — " + .description else "" end)] | join("\n"))' <<< "$Q")
    # Timeout only when a "(Recommended)" default exists; else 0 = wait for the user.
    ANSWER=$(mac_button_dialog "$TITLE" "$BODY" "$([ -n "$RECOMMENDED" ] && echo "$TIMEOUT" || echo 0)" "$RECOMMENDED" "${LABELS[@]}") || exit 0
  else
    # Checkbox dialog; docs: multi-select answers join labels with commas. Chat/timeout/error → rc≠0 → chat;
    # none checked → empty multi answer is ambiguous → chat.
    PICKED=$("$(dirname "$0")/checkbox-dialog.sh" "$TITLE" "$QUESTION" 0 "${LABELS[@]}") || exit 0 # no default → wait
    ANSWER=$(printf '%s\n' "$PICKED" | awk 'NF { printf "%s%s", (n++ ? ", " : ""), $0 }')
  fi

  NOTE=''
  if [ "$ANSWER" = timeout ]; then
    # Timeout is only valid for the button dialog, and only with a safe default.
    { [ "$IS_MULTI" != true ] && [ -n "$RECOMMENDED" ]; } || exit 0
    ANSWER=$RECOMMENDED
    NOTE=' (timeout → Recommended)'
  fi
  case "$ANSWER" in '' | fallback | chat) exit 0 ;; esac

  ANSWERS=$(jq -c --arg q "$QUESTION" --arg a "$ANSWER" '. + {($q): $a}' <<< "$ANSWERS") || exit 0
  SUMMARY="${SUMMARY:+$SUMMARY; }$QUESTION → $ANSWER$NOTE"
  i=$((i + 1))
done

jq -cn --argjson i "$TOOL_IN" --argjson a "$ANSWERS" --arg c "answered via dialog: $SUMMARY" \
  '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:"allow",updatedInput:($i + {answers:$a}),additionalContext:$c}}' || exit 0
