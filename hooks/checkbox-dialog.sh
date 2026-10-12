#!/bin/bash
# macOS checkbox dialog (JXA NSAlert; no built-in checkbox dialog exists).
# Usage: checkbox-dialog.sh <title> <prompt> <item>...   (no item pre-checked; scrolls when many; always waits)
# stdout = checked items, one per line (+ "Other" text as a last line while its box is checked; env DIALOG_FREE_TEXT=1). Exit: 0 OK (maybe none checked) | 3 chat (button / user left) | 1 error/no GUI.
# CHECKBOX_DIALOG_DRY="item1|item2" | chat skips the GUI (tests).
set -u
[ "$#" -ge 3 ] || exit 1
TITLE=$1 PROMPT=$2
shift 2

if [ -n "${CHECKBOX_DIALOG_DRY:-}" ]; then
  [ "$CHECKBOX_DIALOG_DRY" = chat ] && exit 3
  printf '%s\n' "$CHECKBOX_DIALOG_DRY" | tr '|' '\n'
  exit 0
fi

# Away from the Mac (idle/locked) → chat (exit 3). Else alert (sound + banner) before the live dialog;
# the DRY paths above never reach here.
. "$(dirname "$0")/hook-lib.sh" 2>/dev/null || exit 1
user_at_mac || exit 3
dialog_notify "$TITLE" "$PROMPT"
# nsalert.js run() output goes to stdout; failure or no GUI → exit 1; user left while open → chat (exit 3).
RC=0
OUT=$(run_nsalert checkbox "$TITLE" "$PROMPT" "$@") || RC=$?
[ "$RC" -ne "$DIALOG_AWAY_RC" ] || exit 3
[ "$RC" -eq 0 ] || exit "$RC"
[ -z "$OUT" ] || printf '%s\n' "$OUT"
