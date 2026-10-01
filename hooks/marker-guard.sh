#!/bin/bash
# PreToolUse (Bash): gate markers are MAIN-LOOP authority. A subagent touching
# claude-reviewed-/claude-docsync-/etc would self-approve past the review/docs/
# branch/completion gates without the work being done — deny any subagent Bash
# command referencing a gate-marker path. Main loop (no agent_type) flows free.
set -u
IN=$(cat)
AGENT_TYPE=$(printf '%s' "$IN" | jq -r '.agent_type // empty')
[ -z "$AGENT_TYPE" ] && exit 0
CMD=$(printf '%s' "$IN" | jq -r '.tool_input.command // empty')
# guard fix: also cover branch-guard state files — a subagent rewriting the
# recorded original branch would bypass the branch rule same as a marker touch
# rebase-ok also unlocks force-push; worktree/destroy/hotfix-sync/debug/type added with their gates
# usage-override: only the main loop may lift the usage-limit stop (usage-limit-gate.sh)
# usage-near-ok: same for the user-OK'd 90% near-limit gate (usage-limit-gate.sh)
# rereview-ok/review-snap: post-review change gate (commit-gates.sh + review-snapshot.sh)
# mr-size-ok: user-OK'd oversized dev MR push (mr-size-gate.sh)
# browser-main-ok: main-loop-only browser use justification (browser-delegate-gate.sh)
MARKER_RE='/tmp/claude-(reviewed|docsync|branch-ok|edit-routing|verified|edit-dirty|browser-profile|rebase-ok|worktree-ok|destroy-ok|hotfix-sync|debug-ok|type-ok|usage-override|usage-near-ok|rereview-ok|review-snap|mr-size-ok|browser-main-ok)-|\.claude/hooks/state/'
printf '%s' "$CMD" | grep -qE "$MARKER_RE" || exit 0

# SBG: main loop can't see this deny (subagent's own tool result), so log it
# for subagent-blocked-gate.sh (Stop hook) to surface. One line per block.
# ponytail: whitespace-split match, not a real shell tokenizer — quoted paths
# with spaces won't isolate cleanly, good enough for the marker-path case.
SID=$(printf '%s' "$IN" | jq -r '.session_id // "nosession"')
MATCH=$(printf '%s' "$CMD" | tr ' ' '\n' | grep -E "$MARKER_RE" | tr '\n' ',' | sed 's/,$//')
CMDLINE=$(printf '%s' "$CMD" | tr '\n' ' ' | cut -c1-200)
TS=$(date -u +%Y-%m-%dT%H:%M:%SZ)
LOGDIR="$HOME/.claude/hooks/state/subagent-blocked"
mkdir -p "$LOGDIR"
printf '%s\t%s\t%s\t%s\n' "$TS" "$AGENT_TYPE" "$MATCH" "$CMDLINE" >> "$LOGDIR/$SID"

jq -cn '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:"deny",permissionDecisionReason:"Gate markers are main-loop authority — do NOT retry or work around. Stop this step, finish what you can, and make the FIRST line of your final report: `BLOCKED: <marker> needed — <why/what you were doing>`. Main loop is notified automatically."}}'
exit 0
