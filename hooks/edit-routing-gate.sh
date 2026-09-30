#!/usr/bin/env bash
# PreToolUse (Edit|Write): Edit Model Routing enforcement.
# Subagent edits (payload has agent_type) flow free — they ARE the delegated
# workers. Main-loop edits need a marker that is CONSUMED per edit, so the loop
# can't ack once then batch a whole implementation inline. Tier isn't
# machine-detectable; the subagent boundary is.
set -u
IN=$(cat)
FP=$(printf '%s' "$IN" | jq -r '.tool_input.file_path // empty')
# marker-guard: gate markers move only via sanctioned Bash touch — writing one
# via Write/Edit is a gate bypass, deny for main loop and subagents alike.
# guard fix: branch-guard state files covered too (same authority as markers)
# rereview-ok/review-snap: post-review change gate — snapshot is hook-written only
if printf '%s' "$FP" | grep -qE '^(/private)?/tmp/claude-(reviewed|docsync|branch-ok|edit-routing|verified|edit-dirty|rereview-ok|review-snap)-|\.claude/hooks/state/'; then
  cat <<'DENY'
{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"Gate markers move only via the Bash touch named in the gate's own deny message, after doing what it asks — never via Write/Edit."}}
DENY
  exit 0
fi
[ -n "$(printf '%s' "$IN" | jq -r '.agent_type // empty')" ] && exit 0
# streamline: non-project writes (scratchpad/tmp, ~/.claude config+memory)
# aren't code edits to route — flow free
case "$FP" in /tmp/*|/private/tmp/*|"$HOME/.claude/"*) exit 0 ;; esac
SID=$(printf '%s' "$IN" | jq -r '.session_id // "nosession"')
MARK="/tmp/claude-edit-routing-$SID"
[ -f "$MARK" ] && { rm -f "$MARK"; exit 0; }

cat <<EOF
{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"EDIT ROUTING (main-loop). Shared/called code → impact check FIRST (trace_path/search_graph callers, or LSP references). Assess tier. Light ONLY (typo/text/comment/format/config/rename/1-line) → 'touch $MARK' then retry; ack covers ONE edit. Mid (1-2 file logic)→sonnet agent. Implement (multi-file/nontrivial/architecture)→opus agent. Ambiguous→opus. Delegated subagent edits need no ack."}}
EOF
