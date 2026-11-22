#!/bin/bash
# PreToolUse (Edit|Write|NotebookEdit|Bash): skill `tdd-split` — tdd-tester
# edits tests only, tdd-coder never edits tests (weakening a test fakes GREEN).
# ponytail: Bash check is a verb+path heuristic; main-loop hash check backstops.
set -u
IN=$(cat)
ROLE=$(printf '%s' "$IN" | jq -r '.agent_type // empty')
case "$ROLE" in tdd-tester|tdd-coder) ;; *) exit 0 ;; esac
TOOL=$(printf '%s' "$IN" | jq -r '.tool_name // empty')

# DRY: JSON shape (pretool_decision) + test surface regex (TEST_PATH_RE) live in hook-lib
. "$(dirname "$0")/hook-lib.sh"
norm_payload # Windows: payload paths C:\… → /c/… (hook-lib)
deny() { pretool_decision deny "TDD role guard ($ROLE): $1 Report back instead."; exit 0; }

if [ "$TOOL" = "Bash" ]; then
  [ "$ROLE" = "tdd-coder" ] || exit 0
  CMD=$(printf '%s' "$IN" | jq -r '.tool_input.command // empty')
  # snapshot update / redirect into / write-verb on a test path
  printf '%s' "$CMD" | grep -qE '(^|[[:space:]])(-u|--updateSnapshot|--update-snapshots?)([[:space:]=]|$)' &&
    deny "snapshot update rewrites test expectations."
  if printf '%s' "$CMD" | grep -qE ">{1,2}[[:space:]]*[^[:space:]&|;]*($TEST_PATH_RE)" ||
     printf '%s' "$CMD" | grep -qE "(sed[[:space:]]+[^;&|]*-i|perl[[:space:]]+[^;&|]*-i|tee|mv|cp|rm|truncate|git[[:space:]]+(checkout|restore|rm|mv))[[:space:]][^;&|]*($TEST_PATH_RE)"; then
    deny "Bash write on a test file — coder never edits tests."
  fi
  exit 0
fi

FILE=$(printf '%s' "$IN" | jq -r '.tool_input.file_path // .tool_input.notebook_path // empty')
[ -z "$FILE" ] && exit 0
if printf '%s' "$FILE" | grep -qE "$TEST_PATH_RE"; then
  [ "$ROLE" = "tdd-coder" ] && deny "'$FILE' is a test file — coder never edits tests."
else
  [ "$ROLE" = "tdd-tester" ] && deny "'$FILE' is not a test file — tester writes tests only, no impl/stubs."
fi
exit 0
