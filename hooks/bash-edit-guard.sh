#!/usr/bin/env bash
# PostToolUse (Bash): files a Bash command changed (tool_response.bashEditDiff,
# public beta — present in auto/bypass mode or with bashEditDiffEnabled) get the
# same follow-ups as Edit/Write: edit-dirty marker for completion-check-gate.sh,
# and the Type Safety scan on added lines of company .ts/.tsx. No field → no-op.
set -u
. "$(dirname "$0")/hook-lib.sh"
IN=$(cat)
norm_payload # Windows: payload paths C:\… → /c/… (hook-lib)
DIFF=$(printf '%s' "$IN" | jq -c '.tool_response.bashEditDiff // empty' 2>/dev/null)
[ -n "$DIFF" ] || exit 0
SID=$(printf '%s' "$IN" | jq -r '.session_id // "nosession"')
MARK_DIR="${BASH_EDIT_MARK_DIR:-/tmp}"

# Completion check: any project file changed counts as an edit this turn.
while read -r f; do
  is_project_path "$f" && { touch "$MARK_DIR/claude-edit-dirty-$SID"; break; }
done < <(printf '%s' "$DIFF" | jq -r '.changedFiles[]? // empty')

# Type Safety: banned patterns added (+ lines) beyond those removed (- lines).
BAD=""
while IFS=$'\t' read -r f added removed; do
  case "$f" in "$HOME/company/"*) ;; *) continue ;; esac
  case "$f" in *.d.ts) continue ;; *.ts|*.tsx|*.mts|*.cts) ;; *) continue ;; esac
  a=$(printf '%s' "$added" | grep -oE "$TYPE_BAN_RE" | wc -l | tr -d ' ')
  r=$(printf '%s' "$removed" | grep -oE "$TYPE_BAN_RE" | wc -l | tr -d ' ')
  [ "$a" -gt "$r" ] && BAD+="$f "
done < <(printf '%s' "$DIFF" | jq -r '.files[]? | [.filePath,
  ([.hunks[]?.lines[]? | select(startswith("+"))] | join(" ")),
  ([.hunks[]?.lines[]? | select(startswith("-"))] | join(" "))] | @tsv')
[ -n "$BAD" ] || exit 0
TYPE_MARK="$MARK_DIR/claude-type-ok-$SID"
marker_fresh "$TYPE_MARK" && { rm -f "$TYPE_MARK"; exit 0; } # one-shot, TTL (hook-lib)
jq -cn --arg f "${BAD% }" --arg m "$TYPE_MARK" '{decision:"block",reason:("core.md Type Safety: Bash edit added `any`/`@ts-ignore`/`@ts-expect-error`/`as unknown as` in " + $f + ". Revert it and use precise type > generic > `unknown`+narrow > targeted `as`. Truly unavoidable → ASK user; user OK → `touch " + $m + "` (covers ONE edit).")}'
