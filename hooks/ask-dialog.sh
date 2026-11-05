#!/bin/bash
# PreToolUse (AskUserQuestion, main loop): answer via macOS dialogs — CLAUDE.md "AskUserQuestion Dialog".
# All answered → allow + updatedInput(+answers); any unanswered/error/no GUI → no output = chat UI (never partial).
# Dialogs always wait for the user; 2+ questions = one tabbed dialog. ASK_DIALOG_DRY=<ans1|ans2…> (each fallback|chat|label[,label]) skips dialogs (tests).
set -u
IN=$(cat)
. "$(dirname "$0")/hook-lib.sh" 2>/dev/null || exit 0
exec 2>/dev/null # fail open, no stderr noise
is_subagent "$IN" && exit 0
[ "$(jq -r '.tool_name // empty' <<< "$IN")" = AskUserQuestion ] || exit 0
TOOL_IN=$(jq -c '.tool_input // empty' <<< "$IN") && [ -n "$TOOL_IN" ] || exit 0
COUNT=$(jq -r '.questions | length' <<< "$TOOL_IN") || exit 0
case "$COUNT" in '' | 0 | *[!0-9]*) exit 0 ;; esac
# Free-text "Other" field in every dialog (nsalert.js): typed text becomes the answer, like the chat UI's Other.
export DIALOG_FREE_TEXT=1
# Line under the dialog title (nsalert.js): session folder + git branch, so the user sees which chat is asking.
CWD=$(jq -r '.cwd // empty' <<< "$IN")
if [ -n "$CWD" ]; then
  case "$CWD" in "$HOME"*) SHOWN_DIR="~${CWD#"$HOME"}" ;; *) SHOWN_DIR=$CWD ;; esac
  BRANCH=$(git -C "$CWD" branch --show-current 2>/dev/null)
  export DIALOG_CONTEXT="📁 $SHOWN_DIR${BRANCH:+  ·  🌿 $BRANCH}"
fi

# PRESET = one answer line per question when answers are known up front: DRY seam, or ONE tabbed dialog for 2+ questions.
PRESET=$(printf '%s' "${ASK_DIALOG_DRY:-}" | tr '|' '\n')
if [ -z "${ASK_DIALOG_DRY:-}" ] && [ "$COUNT" -ge 2 ]; then
  PRESET=$(mac_tabs_dialog "$TOOL_IN") || exit 0
fi
ANSWERS='{}'
SUMMARY=''

i=0
while [ "$i" -lt "$COUNT" ]; do
  Q=$(jq -c ".questions[$i]" <<< "$TOOL_IN") || exit 0
  QUESTION=$(jq -r '.question // empty' <<< "$Q")
  [ -n "$QUESTION" ] || exit 0
  TITLE=$(jq -r --arg d "$AGENT_NAME" '.header // empty | if . == "" then $d else . end' <<< "$Q")
  IS_MULTI=$(jq -r '.multiSelect // false' <<< "$Q")
  RECOMMENDED=$(jq -r '[.options[].label | select(contains("(Recommended)"))][0] // empty' <<< "$Q")
  # Option pairs for the dialogs: label, description (newlines flattened), one per line.
  PAIRS=()
  while IFS= read -r LABEL && IFS= read -r DESC; do PAIRS+=("$LABEL" "$DESC"); done \
    < <(jq -r '.options[] | .label, ((.description // "") | gsub("\\s+"; " "))' <<< "$Q")
  [ "${#PAIRS[@]}" -gt 0 ] || exit 0
  LABELS=()
  for ((n = 0; n < ${#PAIRS[@]}; n += 2)); do LABELS+=("${PAIRS[n]}"); done

  if [ -n "$PRESET" ]; then
    ANSWER=$(printf '%s\n' "$PRESET" | sed -n "$((i + 1))p" | sed 's/ *, */, /g')
  elif [ "$IS_MULTI" != true ]; then
    # Single-select: one stacked button per option (label + description); "(Recommended)" only sets the Return-key default.
    ANSWER=$(mac_button_dialog "$TITLE" "$QUESTION" "$RECOMMENDED" "${PAIRS[@]}") || exit 0
  else
    # Checkbox dialog; docs: multi-select answers join labels with commas. Chat/error → rc≠0 → chat;
    # none checked → empty multi answer is ambiguous → chat.
    PICKED=$("$(dirname "$0")/checkbox-dialog.sh" "$TITLE" "$QUESTION" "${LABELS[@]}") || exit 0
    ANSWER=$(printf '%s\n' "$PICKED" | awk 'NF { printf "%s%s", (n++ ? ", " : ""), $0 }')
  fi

  case "$ANSWER" in '' | fallback | chat | away) exit 0 ;; esac

  ANSWERS=$(jq -c --arg q "$QUESTION" --arg a "$ANSWER" '. + {($q): $a}' <<< "$ANSWERS") || exit 0
  SUMMARY="${SUMMARY:+$SUMMARY; }$QUESTION → $ANSWER"
  i=$((i + 1))
done

jq -cn --argjson i "$TOOL_IN" --argjson a "$ANSWERS" --arg c "answered via dialog: $SUMMARY" \
  '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:"allow",updatedInput:($i + {answers:$a}),additionalContext:$c}}' || exit 0
