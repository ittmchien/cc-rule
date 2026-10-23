#!/bin/bash
# SubagentStop: a `[trim]` agent (rule-repo trim pass) finished → stamp the hook-only rule-trim-done proof
# (mtime = finish time) that rule-trim-gate.sh requires for commits staging rule text. Only hooks write it
# (marker-guard.sh denies Bash writes, edit-routing-gate.sh Write/Edit), so the main loop can't skip the agent.
# Description: SubagentStop carries agent_id/agent_type/agent_transcript_path but not the Agent description
# (CC hook types) → read it from the transcript's sibling <agent>.meta.json.
# ponytail: meta.json is an observed CC layout, not documented hook API; it moves → no proof → gate keeps
# denying (fail closed) and its deny message says to tell the user.
set -u
IN=$(cat)
. "$(dirname "$0")/hook-lib.sh" 2>/dev/null || exit 0
SID=$(jq -r '.session_id // empty' <<< "$IN" 2>/dev/null)
[ -n "$SID" ] || exit 0
TP=$(jq -r '.agent_transcript_path // empty' <<< "$IN" 2>/dev/null)
# Fallback: <session transcript minus .jsonl>/subagents/agent-<agent_id>.meta.json (same observed layout).
FALLBACK=$(jq -r 'if (.transcript_path // "") != "" and (.agent_id // "") != ""
  then "\(.transcript_path | sub("\\.jsonl$"; ""))/subagents/agent-\(.agent_id).meta.json" else "" end' <<< "$IN" 2>/dev/null)
for META in ${TP:+"${TP%.jsonl}.meta.json"} ${FALLBACK:+"$FALLBACK"}; do
  DESC=$(jq -r '.description // empty' "$META" 2>/dev/null) || continue
  case "$DESC" in "[trim]"*) touch "$(rule_trim_marker "$SID" done)" ;; esac
  exit 0
done
exit 0
