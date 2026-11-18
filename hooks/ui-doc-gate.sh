#!/bin/bash
# UI docs gate (CLAUDE.md Task Routing "Frontend in a repo"): agents skipped the
# repo's UI docs → raw <button>/<input>, hardcoded colors, off-design sizes.
# Personal hook — never touches repo files (no team ESLint change).
#   ui-doc-gate.sh read  PostToolUse Read: record UI docs read per agent
#   ui-doc-gate.sh       PreToolUse Edit|Write|MultiEdit on ~/company UI files:
#     1. repo has UI docs (docs/standards/*{ui,design,component}*.md) unread by
#        THIS agent (main or subagent — fresh context each) → deny, list them
#        (read log = /tmp/claude-uidoc-read-<sid>-<agent_id|main>; reset = rm)
#     2. edit ADDS raw form tags / hardcoded colors (NEW > OLD count) → deny
set -u
. "$(dirname "$0")/hook-lib.sh"
IN=$(cat)
norm_payload # Windows: payload paths C:\… → /c/… (hook-lib)
SID=$(printf '%s' "$IN" | jq -r '.session_id // "nosession"')
AGENT=$(printf '%s' "$IN" | jq -r '.agent_id // "main"')
FP=$(printf '%s' "$IN" | jq -r '.tool_input.file_path // empty')
READ_LOG="${UI_DOC_DIR:-/tmp}/claude-uidoc-read-$SID-$AGENT"
case "$FP" in "$HOME/company/"*) ;; *) exit 0 ;; esac

if [ "${1:-}" = read ]; then
  case "$FP" in */docs/standards/*.md) printf '%s\n' "$FP" >>"$READ_LOG" ;; esac
  exit 0
fi

case "$FP" in *.tsx|*.jsx|*.css|*.scss) ;; *) exit 0 ;; esac
# new file → nearest existing dir
DIR=$(dirname "$FP")
while [ ! -d "$DIR" ]; do DIR=$(dirname "$DIR"); done
ROOT=$(git_toplevel "$DIR") || exit 0 # same form as the logged FP paths (hook-lib)

# 1. read-first: every UI doc of this repo must be in this agent's read log
# (`ui` as a word part only — `*ui*` would match "guidelines")
UNREAD=""
for d in "$ROOT"/docs/standards/*.md; do
  [ -f "$d" ] || continue
  case "$(basename "$d")" in ui-*|*-ui-*|*-ui.md|*design*|*component*) ;; *) continue ;; esac
  grep -qxF "$d" "$READ_LOG" 2>/dev/null || UNREAD="$UNREAD $d"
done
if [ -n "$UNREAD" ]; then
  pretool_decision deny "UI docs first (CLAUDE.md Task Routing, Frontend row): Read these repo UI docs (Read tool) before editing $FP, then follow them — component reuse, design tokens, size variants:$UNREAD"
  exit 0
fi

# 2. raw form tags / hardcoded colors — the component library itself is exempt
case "$FP" in */ui-web/*|*/ui-native/*|*.test.*|*.spec.*|*.stories.*) exit 0 ;; esac
TAG_RE='<(button|input|select|textarea)([[:space:]>/]|$)'
COLOR_RE='(bg|text|border|ring|fill|stroke|from|via|to|outline|shadow|decoration|divide)-\[(#|rgba?\(|hsla?\()|(color|background|backgroundColor|borderColor)[[:space:]]*:[[:space:]]*["'"'"']#'
count() { printf '%s' "$1" | grep -oE "$2" 2>/dev/null | wc -l | tr -d ' '; }
case "$(printf '%s' "$IN" | jq -r '.tool_name')" in
  Edit)
    OLD=$(printf '%s' "$IN" | jq -r '.tool_input.old_string // empty')
    NEW=$(printf '%s' "$IN" | jq -r '.tool_input.new_string // empty') ;;
  MultiEdit)
    OLD=$(printf '%s' "$IN" | jq -r '.tool_input.edits[]?.old_string // empty')
    NEW=$(printf '%s' "$IN" | jq -r '.tool_input.edits[]?.new_string // empty') ;;
  Write)
    NEW=$(printf '%s' "$IN" | jq -r '.tool_input.content // empty')
    OLD=$(cat "$FP" 2>/dev/null) ;;
  *) exit 0 ;;
esac
HITS=""
[ "$(count "$NEW" "$TAG_RE")" -gt "$(count "$OLD" "$TAG_RE")" ] &&
  HITS="raw form tag ($(printf '%s' "$NEW" | grep -oE "$TAG_RE" | sort -u | tr '\n' ' ')) → library component (<Button>/<Input>/<Select>/<Textarea>…; rg exports in packages/ui-web)"
[ "$(count "$NEW" "$COLOR_RE")" -gt "$(count "$OLD" "$COLOR_RE")" ] &&
  HITS="$HITS${HITS:+; }hardcoded color ($(printf '%s' "$NEW" | grep -oE "$COLOR_RE" | sort -u | head -3 | tr '\n' ' ')) → design token class"
[ -n "$HITS" ] || exit 0

MARK="/tmp/claude-ui-ok-$SID"
marker_fresh "$MARK" && { rm -f "$MARK"; exit 0; } # one-shot, TTL (hook-lib)
pretool_decision deny "UI docs (repo docs/standards): edit to $FP adds $HITS. Fix per the repo UI docs. Genuinely needed (no library equivalent, user OK) → main loop: touch $MARK (one edit); subagent → stop, report BLOCKED."
