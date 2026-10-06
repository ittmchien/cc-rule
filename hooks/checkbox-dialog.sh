#!/bin/bash
# macOS checkbox dialog (JXA NSAlert; no built-in checkbox dialog exists).
# Usage: checkbox-dialog.sh <title> <prompt> <timeout_s> <item>...   (no item pre-checked; scrolls when many)
# stdout = checked items, one per line. Exit: 0 OK (maybe none checked) | 3 "Answer in chat" | 4 timeout | 1 error/no GUI.
# CHECKBOX_DIALOG_DRY="item1|item2" | chat | timeout skips the GUI (tests).
set -u
[ "$#" -ge 4 ] || exit 1
TITLE=$1 PROMPT=$2 TIMEOUT=$3
shift 3
case "$TIMEOUT" in '' | *[!0-9]*) exit 1 ;; esac

if [ -n "${CHECKBOX_DIALOG_DRY:-}" ]; then
  case "$CHECKBOX_DIALOG_DRY" in
    chat) exit 3 ;;
    timeout) exit 4 ;;
  esac
  printf '%s\n' "$CHECKBOX_DIALOG_DRY" | tr '|' '\n'
  exit 0
fi

# Alert the user (sound + banner) before the live dialog; the DRY paths above never reach here.
. "$(dirname "$0")/hook-lib.sh" 2>/dev/null && dialog_notify "$TITLE" "$PROMPT"
# nsalert.js run() output goes to stdout; failure or no GUI → exit 1.
OUT=$(osascript -l JavaScript "$(dirname "$0")/nsalert.js" checkbox "$TITLE" "$PROMPT" "$TIMEOUT" "$@" 2>/dev/null)
RC=$?
[ "$RC" -eq 0 ] || exit "$RC"
[ -z "$OUT" ] || printf '%s\n' "$OUT"
