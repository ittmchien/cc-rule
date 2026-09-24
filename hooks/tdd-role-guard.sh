#!/bin/bash
# PreToolUse (Edit|Write|NotebookEdit|Bash): TDD Split Agents rule — role walls.
# tdd-tester writes test files only; tdd-coder never touches test files (a coder
# that edits the test can "pass" by weakening it). Other agents / main loop free.
# ponytail: Bash check is a verb+path heuristic, not a parser; the main loop's
# test-file hash check is the backstop for anything it misses.
set -u
IN=$(cat)
ROLE=$(printf '%s' "$IN" | jq -r '.agent_type // empty')
case "$ROLE" in tdd-tester|tdd-coder) ;; *) exit 0 ;; esac
TOOL=$(printf '%s' "$IN" | jq -r '.tool_name // empty')

# Test surface: test/spec files, test dirs, snapshots/mocks, test runner config
TEST_RE='(^|[/[:space:]"'"'"'=])(__tests__|__mocks__|__snapshots__|tests?|e2e)(/|[[:space:]"'"'"']|$)|[._-](test|spec)\.[[:alnum:]]+|(^|[/[:space:]"'"'"'=])test_[^/[:space:]]*\.py|(jest|vitest|playwright|cypress)\.config\.|setupTests\.'

deny() {
  jq -cn --arg r "TDD role guard ($ROLE): $1" \
    '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:"deny",permissionDecisionReason:$r}}'
  exit 0
}

if [ "$TOOL" = "Bash" ]; then
  [ "$ROLE" = "tdd-coder" ] || exit 0
  CMD=$(printf '%s' "$IN" | jq -r '.tool_input.command // empty')
  # snapshot rewrite = editing the test's expectations
  printf '%s' "$CMD" | grep -qE '(^|[[:space:]])(-u|--updateSnapshot|--update-snapshots?)([[:space:]=]|$)' &&
    deny "snapshot update rewrites test expectations — never allowed for the coder. Make code match the snapshot or report back."
  # redirect into, or write-verb on, a test path within one command segment
  if printf '%s' "$CMD" | grep -qE ">{1,2}[[:space:]]*[^[:space:]&|;]*($TEST_RE)" ||
     printf '%s' "$CMD" | grep -qE "(sed[[:space:]]+[^;&|]*-i|perl[[:space:]]+[^;&|]*-i|tee|mv|cp|rm|truncate|git[[:space:]]+(checkout|restore|rm|mv))[[:space:]][^;&|]*($TEST_RE)"; then
    deny "Bash write on a test file. Tests are the tester's — change code, not tests. Test wrong? Report back to main loop."
  fi
  exit 0
fi

FILE=$(printf '%s' "$IN" | jq -r '.tool_input.file_path // .tool_input.notebook_path // empty')
[ -z "$FILE" ] && exit 0
if printf '%s' "$FILE" | grep -qE "$TEST_RE"; then
  [ "$ROLE" = "tdd-coder" ] && deny "'$FILE' is a test file — coder never edits tests. Change code; test wrong → report back."
else
  [ "$ROLE" = "tdd-tester" ] && deny "'$FILE' is not a test file — tester writes tests only, never impl/stubs. Missing interface → report back."
fi
exit 0
