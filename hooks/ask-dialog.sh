#!/bin/bash
# PreToolUse hook (AskUserQuestion, main loop only): answer via macOS dialog instead of the chat UI.
# Single-select ≤3 options → button dialog, ASK_DIALOG_TIMEOUT s (default 30); timeout → "(Recommended)" option, else chat.
# >3 options or multiSelect → choose-from-list, no timeout ("↩ Answer in chat"/Cancel → chat). Result = allow + updatedInput (+answers).
# Any question unanswered / error / no GUI → NO output = normal chat UI for the whole call (never partial).
# ASK_DIALOG_DRY=<ans1|ans2…> (or newline-separated; each timeout|fallback|label[,label]) skips dialogs (tests).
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
CHAT_ITEM='↩ Answer in chat'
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
  IS_BUTTONS=0
  { [ "$IS_MULTI" != true ] && [ "${#LABELS[@]}" -le 3 ]; } && IS_BUTTONS=1

  if [ -n "${ASK_DIALOG_DRY:-}" ]; then
    ANSWER=$(printf '%s\n' "$DRY" | sed -n "$((i + 1))p" | sed 's/ *, */, /g')
  elif [ "$IS_BUTTONS" -eq 1 ]; then
    BODY=$(jq -r '.question + "\n\n" + ([.options[] | .label + (if (.description // "") != "" then " — " + .description else "" end)] | join("\n"))' <<< "$Q")
    ANSWER=$(mac_button_dialog "$TITLE" "$BODY" "$TIMEOUT" "$RECOMMENDED" "${LABELS[@]}") || exit 0
  else
    # Comma-joined result (docs: multi-select answers join labels with commas); Cancel → osascript error → chat.
    # ponytail: no timeout on choose-from-list; the 600 s hook timeout in settings is the hard cap.
    MULTI_FLAG=0; [ "$IS_MULTI" = true ] && MULTI_FLAG=1
    ANSWER=$(osascript \
      -e 'on run argv' \
      -e 'set r to choose from list (items 4 thru -1 of argv) with title (item 1 of argv) with prompt (item 2 of argv) multiple selections allowed ((item 3 of argv) is "1")' \
      -e 'if r is false then error number -128' \
      -e 'set AppleScript'"'"'s text item delimiters to ", "' \
      -e 'return r as text' \
      -e 'end run' -- "$TITLE" "$QUESTION" "$MULTI_FLAG" "${LABELS[@]}" "$CHAT_ITEM" 2>/dev/null) || exit 0
  fi

  NOTE=''
  if [ "$ANSWER" = timeout ]; then
    # Timeout is only valid for the button dialog, and only with a safe default.
    { [ "$IS_BUTTONS" -eq 1 ] && [ -n "$RECOMMENDED" ]; } || exit 0
    ANSWER=$RECOMMENDED
    NOTE=' (timeout → Recommended)'
  fi
  case "$ANSWER" in '' | fallback | *"$CHAT_ITEM"*) exit 0 ;; esac

  ANSWERS=$(jq -c --arg q "$QUESTION" --arg a "$ANSWER" '. + {($q): $a}' <<< "$ANSWERS") || exit 0
  SUMMARY="${SUMMARY:+$SUMMARY; }$QUESTION → $ANSWER$NOTE"
  i=$((i + 1))
done

jq -cn --argjson i "$TOOL_IN" --argjson a "$ANSWERS" --arg c "answered via dialog: $SUMMARY" \
  '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:"allow",updatedInput:($i + {answers:$a}),additionalContext:$c}}' || exit 0
