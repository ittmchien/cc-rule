#!/bin/bash
# PostToolUse (Edit|Write|MultiEdit): core.md Code Quality — lookup into another array inside a
# loop/array callback (`.filter(x => other.includes(x))`) is O(n*m) → hoist a Set/Map/object once.
# Reminder only (never blocks): a regex can't tell an array `.includes` from a string one.
# Edit/MultiEdit: only lines new in this edit; Write: every line of the content (new file usually).
# Test files skipped (assert helpers are fine). JS/TS sources anywhere.
set -u
IN=$(cat)
TOOL=$(printf '%s' "$IN" | jq -r '.tool_name // empty')
FP=$(printf '%s' "$IN" | jq -r '.tool_input.file_path // empty')
case "$FP" in
  *.test.* | *.spec.* | */__tests__/*) exit 0 ;;
  *.ts | *.tsx | *.mts | *.cts | *.js | *.jsx | *.mjs | *.cjs) ;;
  *) exit 0 ;;
esac

case "$TOOL" in
  Edit) OLD=$(jq -r '.tool_input.old_string // empty' <<< "$IN"); NEW=$(jq -r '.tool_input.new_string // empty' <<< "$IN") ;;
  MultiEdit) OLD=$(jq -r '.tool_input.edits[]?.old_string // empty' <<< "$IN"); NEW=$(jq -r '.tool_input.edits[]?.new_string // empty' <<< "$IN") ;;
  Write) OLD=""; NEW=$(jq -r '.tool_input.content // empty' <<< "$IN") ;;
  *) exit 0 ;;
esac

LOOP_LOOKUP_RE='\.(filter|map|every|some|forEach|find|findIndex|reduce|flatMap)\(.*=>.*[A-Za-z_$][A-Za-z0-9_$.]*\.(includes|indexOf|find|findIndex|some)\('
# Lines added by this edit (not present before) that match.
HITS=$(grep -vxF -f <(printf '%s\n' "$OLD") <<< "$NEW" 2>/dev/null | grep -E "$LOOP_LOOKUP_RE" | sed -E 's/^[[:space:]]+//' | head -5)
[ -n "$HITS" ] || exit 0
jq -cn --arg f "$FP" --arg h "$HITS" '{hookSpecificOutput:{hookEventName:"PostToolUse",additionalContext:("core.md Code Quality (lookup in loop): \($f) — new line(s) look up another array per item:\n\($h)\nIf the receiver is an ARRAY, evaluate its use (core.md Code Quality): looked up by key/id → `Map`/object built once; membership → `Set`; only displayed in order → array OK. Size by realistic max N, not current data (unbounded collection → keyed; bounded small set → array fine). String `.includes` → ignore.")}}'
