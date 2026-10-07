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

# Bash: project paths the command writes to (DRY: extractor in bash-write-targets-lib.sh).
. "$(dirname "$0")/bash-write-targets-lib.sh"
bash_targets() {
  local t
  bash_write_targets "$(printf '%s' "$IN" | jq -r '.tool_input.command // empty')" "$(printf '%s' "$IN" | jq -r '.cwd // empty')" |
    while read -r t; do is_project_path "$t" && printf '%s\n' "$t"; done
}

if [ "$TOOL" = Bash ]; then
  # Route on the first non-.md target: a .md write must not carry code writes past the gate (all .md → free).
  FP=$(bash_targets | grep -v '\.md$' | head -1)
  [ -n "$FP" ] || exit 0
fi
# streamline: non-project writes (scratchpad/tmp, ~/.claude config+memory)
# aren't code edits to route — flow free
is_project_path "$FP" || exit 0
# Doc/spec/plan text (.md) is opus work — main loop (opus) writes it inline, no marker; Completion Check still re-verifies.
case "$FP" in *.md) exit 0 ;; esac
SID=$(printf '%s' "$IN" | jq -r '.session_id // "nosession"')
MARK="/tmp/claude-edit-routing-$SID"
[ -f "$MARK" ] && { rm -f "$MARK"; exit 0; }

# DRY: shared decision JSON (hook-lib) — jq also escapes FP (old heredoc didn't)
pretool_decision deny "EDIT ROUTING (main-loop$( [ "$TOOL" = Bash ] && printf ', Bash write to %s' "$FP")). Shared/called code → impact check FIRST (trace_path/search_graph callers, or LSP references). Code known (exact change decided, no more reading to confirm; any size) → 'touch $MARK' then retry; ack covers ONE edit. Spec/plan only (still needs reading/exploring/drafting) → agent: small→sonnet; multi-file/nontrivial/ambiguous→default sonnet (user names opus → [model:user] prefix). Delegated subagent edits need no ack."
