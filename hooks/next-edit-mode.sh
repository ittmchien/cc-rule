#!/bin/bash
# Switch what next-server-gate does to a same-repo Next server on a code edit:
#   kill  (default) — kill it; start again before a browser test (frees RAM)
#   pause           — SIGSTOP it, next-resume.sh SIGCONTs later (one reload, cache kept, RAM kept)
# Usage: next-edit-mode.sh [kill|pause]   (no arg = show current mode)
set -u
. "$(dirname "$0")/hook-lib.sh"
current() { [ "$(cat "$NEXT_EDIT_MODE_FILE" 2>/dev/null)" = pause ] && echo pause || echo kill; }
case "${1:-}" in
  "") echo "next edit mode: $(current)" ;;
  pause) mkdir -p "${NEXT_EDIT_MODE_FILE%/*}" && echo pause > "$NEXT_EDIT_MODE_FILE" && echo "next edit mode: pause" ;;
  # Leaving pause mode → wake every server still frozen, else it would stay stuck.
  kill) rm -f "$NEXT_EDIT_MODE_FILE"; next_resume; echo "next edit mode: kill (paused servers resumed)" ;;
  *) echo "usage: next-edit-mode.sh [kill|pause]" >&2; exit 2 ;;
esac
