#!/usr/bin/env bash
# PreToolUse (Edit|Write|Bash): Edit Model Routing enforcement.
# Subagent edits (payload has agent_type) flow free — they ARE the delegated
# workers. Main-loop edits need a marker that is CONSUMED per edit, so the loop
# can't ack once then batch a whole implementation inline. Tier isn't
# machine-detectable; the subagent boundary is. Bash file writes (sed -i,
# redirect, tee, python open(...,'w')) into project paths count as edits too.
set -u
. "$(dirname "$0")/hook-lib.sh"
IN=$(cat)
TOOL=$(printf '%s' "$IN" | jq -r '.tool_name // empty')
AGENT=$(printf '%s' "$IN" | jq -r '.agent_type // empty')
FP=$(printf '%s' "$IN" | jq -r '.tool_input.file_path // empty')
# marker-guard: gate markers move only via sanctioned Bash touch — writing one
# via Write/Edit is a gate bypass, deny for main loop and subagents alike.
# Shared MARKER_* list (hook-lib.sh) so every marker is covered, not a subset.
if [ "$TOOL" != Bash ] && printf '%s' "$FP" | grep -qE "^(/private)?$MARKER_TMP_RE|$MARKER_STATE_RE"; then
  # DRY: shared decision JSON (hook-lib)
  pretool_decision deny "Gate markers move only via the Bash touch named in the gate's own deny message, after doing what it asks — never via Write/Edit."
  exit 0
fi
[ -n "$AGENT" ] && exit 0

# Bash: project paths the command writes to. Quoted text is blanked first (commit
# messages, echo strings); heredoc bodies only feed python/node literal-path writes.
# ponytail: no cd tracking, quoted redirect targets missed — false negatives over false positives.
bash_targets() {
  local cmd cwd t
  cmd=$(printf '%s' "$IN" | jq -r '.tool_input.command // empty')
  cwd=$(printf '%s' "$IN" | jq -r '.cwd // empty')
  case "$cmd" in git\ *|*typecheck-queue.sh*|*"ot-auto-log.sh type"*) return 0 ;; esac
  {
    printf '%s\n' "$cmd" | awk '!d && /<<-?[[:space:]]*["'\'']?[A-Za-z_]+/ { print; match($0, /<<-?[[:space:]]*["'\'']?[A-Za-z_]+/); d=substr($0, RSTART, RLENGTH); gsub(/[<"'\''[:space:]-]/, "", d); next } d && $0==d { d=""; next } !d { print }' \
      | sed -E "s/'[^']*'/Q/g; s/\"[^\"]*\"/Q/g" \
      | grep -oE '(^|[^0-9&>=-])>>?[[:space:]]*[^[:space:]&;|<>()]+|tee([[:space:]]+-a)?[[:space:]]+[^[:space:]&;|<>()-][^[:space:]&;|<>()]*|(sed|perl)[[:space:]][^;&|]*-i[^;&|]*' \
      | sed -E 's/^[^>]*>>?[[:space:]]*//; s/^tee([[:space:]]+-a)?[[:space:]]+//; s/^(sed|perl)[[:space:]].*[[:space:]]//'
    printf '%s\n' "$cmd" | grep -oE "(open\(|writeFileSync\(|writeFile\(|Path\()[[:space:]]*['\"][^'\"]+['\"][[:space:]]*(,[[:space:]]*['\"][wa]|\)\.write_)" \
      | sed -E "s/^[^'\"]*['\"]//; s/['\"].*//"
  } | while read -r t; do
    case "$t" in ''|Q|\$*|/dev/*|[0-9]*|\{\}) continue ;; esac
    case "$t" in "~/"*) t="$HOME/${t#\~/}" ;; /*) ;; *) t="$cwd/$t" ;; esac
    is_project_path "$t" && printf '%s\n' "$t"
  done
}

if [ "$TOOL" = Bash ]; then
  TARGETS=$(bash_targets)
  [ -n "$TARGETS" ] || exit 0
  FP=$(printf '%s' "$TARGETS" | head -1)
fi
# streamline: non-project writes (scratchpad/tmp, ~/.claude config+memory)
# aren't code edits to route — flow free
is_project_path "$FP" || exit 0
SID=$(printf '%s' "$IN" | jq -r '.session_id // "nosession"')
MARK="/tmp/claude-edit-routing-$SID"
[ -f "$MARK" ] && { rm -f "$MARK"; exit 0; }

# DRY: shared decision JSON (hook-lib) — jq also escapes FP (old heredoc didn't)
pretool_decision deny "EDIT ROUTING (main-loop$( [ "$TOOL" = Bash ] && printf ', Bash write to %s' "$FP")). Shared/called code → impact check FIRST (trace_path/search_graph callers, or LSP references). Assess tier. Light ONLY (typo/text/comment/format/config/rename/1-line) → 'touch $MARK' then retry; ack covers ONE edit. Mid (1-2 file logic)→sonnet agent. Implement (multi-file/nontrivial/architecture)→opus agent. Ambiguous→opus. Delegated subagent edits need no ack."
