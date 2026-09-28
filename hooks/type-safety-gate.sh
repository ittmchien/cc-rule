#!/bin/bash
# PreToolUse (Edit|Write|MultiEdit): CLAUDE.md "Type Safety" rule — no new
# `any` / `@ts-ignore` / `@ts-expect-error` / `as unknown as`. Counts banned
# matches OLD vs NEW; only a NEW > OLD increase blocks (editing a line that
# already had one isn't a new violation). Company-scope .ts/.tsx/.mts/.cts only.
set -u
IN=$(cat)
TOOL=$(printf '%s' "$IN" | jq -r '.tool_name // empty')
FP=$(printf '%s' "$IN" | jq -r '.tool_input.file_path // empty')

case "$FP" in
  *.d.ts) exit 0 ;;
  *.ts|*.tsx|*.mts|*.cts) ;;
  *) exit 0 ;;
esac
case "$FP" in "$HOME/company/"*) ;; *) exit 0 ;; esac

# ponytail: word-boundary `\bany\b` avoids "company"/"anything" false-positives;
# strings/comments with "any" after `:` can still false-positive — accepted.
PATTERN='(:|<|,|\||&|\(|\bas)[[:space:]]*any\b|\bany\[\]|@ts-ignore|@ts-expect-error|as[[:space:]]+unknown[[:space:]]+as'
count() { printf '%s' "$1" | grep -oE "$PATTERN" 2>/dev/null | wc -l | tr -d ' '; }

case "$TOOL" in
  Edit)
    OLD=$(printf '%s' "$IN" | jq -r '.tool_input.old_string // empty')
    NEW=$(printf '%s' "$IN" | jq -r '.tool_input.new_string // empty')
    ;;
  MultiEdit)
    OLD=$(printf '%s' "$IN" | jq -r '.tool_input.edits[]?.old_string // empty')
    NEW=$(printf '%s' "$IN" | jq -r '.tool_input.edits[]?.new_string // empty')
    ;;
  Write)
    NEW=$(printf '%s' "$IN" | jq -r '.tool_input.content // empty')
    OLD=""
    [ -f "$FP" ] && OLD=$(cat "$FP" 2>/dev/null)
    ;;
  *) exit 0 ;;
esac

[ "$(count "$NEW")" -gt "$(count "$OLD")" ] || exit 0

SID=$(printf '%s' "$IN" | jq -r '.session_id // "nosession"')
MARK="/tmp/claude-type-ok-$SID"
if [ -f "$MARK" ]; then
  rm -f "$MARK"
  exit 0
fi

SNIPPETS=$(printf '%s' "$NEW" | grep -oE "$PATTERN" 2>/dev/null | head -3 | tr '\n' ';' | sed 's/;/; /g')
jq -cn --arg f "$FP" --arg s "$SNIPPETS" --arg m "$MARK" \
  '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:"deny",permissionDecisionReason:("CLAUDE.md Type Safety: edit adds `any`/`@ts-ignore`/`@ts-expect-error`/`as unknown as` in " + $f + ". Use precise type > generic > `unknown`+narrow > targeted `as`. Truly unavoidable → ASK user; user OK → `touch " + $m + "`, retry (covers ONE edit), add a comment explaining why. Offending: " + $s)}}'
