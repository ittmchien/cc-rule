#!/bin/bash
# PreToolUse (Bash): gate markers are MAIN-LOOP authority. A subagent touching
# claude-reviewed-/claude-docsync-/etc would self-approve past the review/docs/
# branch/completion gates without the work being done — deny any subagent Bash
# command that references a gate-marker path, UNLESS provably read-only (see
# is_read_only_cmd); else deny, fail closed. Main loop (no agent_type) flows free.
set -u
# shared marker list: MARKER_CMD_RE + log_subagent_block live in hook-lib.sh
. "$(dirname "$0")/hook-lib.sh"
IN=$(cat)
AGENT_TYPE=$(printf '%s' "$IN" | jq -r '.agent_type // empty')
[ -z "$AGENT_TYPE" ] && exit 0
CMD=$(printf '%s' "$IN" | jq -r '.tool_input.command // empty')
printf '%s' "$CMD" | grep -qE "$MARKER_CMD_RE" || exit 0

# Read-only = no redirect/heredoc/`<(`/`$(`/backtick AND every ;&| newline segment starts
# with an allow-listed read-only command (write commands are denied as segment heads).
# ponytail: token-based, not a shell parser; `;&|` inside quotes split too → may deny, fine (fail closed).
READONLY_CMDS=' test [ [[ ls cat stat head tail wc grep echo printf '
is_read_only_cmd() {
  local cmd="$1" segs seg first
  printf '%s' "$cmd" | grep -qF -e '>' -e '<<' -e '<(' -e '$(' -e '`' && return 1
  segs=$(printf '%s' "$cmd" | tr ';&|' '\n\n\n')
  while IFS= read -r seg; do
    set -f; set -- $seg; set +f # word-split without globbing
    first="${1:-}"
    [ -z "$first" ] && continue
    case "$READONLY_CMDS" in *" $first "*) ;; *) return 1 ;; esac
  done <<< "$segs"
  return 0
}
is_read_only_cmd "$CMD" && exit 0

# SBG: main loop can't see this deny (subagent's own tool result), so log it
# for subagent-blocked-gate.sh (Stop hook) to surface. One line per block.
# ponytail: whitespace-split match, not a real shell tokenizer — quoted paths
# with spaces won't isolate cleanly, good enough for the marker-path case.
SID=$(printf '%s' "$IN" | jq -r '.session_id // "nosession"')
MATCH=$(printf '%s' "$CMD" | tr ' ' '\n' | grep -E "$MARKER_CMD_RE" | tr '\n' ',' | sed 's/,$//')
log_subagent_block "$SID" "$AGENT_TYPE" "$MATCH" "$CMD"

# DRY: shared decision JSON (hook-lib)
pretool_decision deny 'Gate markers are main-loop authority. Only EDITING file text that merely mentions a marker name (python/sed/heredoc rewrite)? Redo it with the Edit/Write tool — allowed, not a workaround — and carry on. Otherwise do NOT retry or work around: stop this step, finish what you can, and make the FIRST line of your final report: `BLOCKED: <marker> needed — <why/what you were doing>`. Main loop is notified automatically.'
exit 0
