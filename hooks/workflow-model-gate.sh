#!/bin/bash
# PreToolUse (Workflow): CLAUDE.md "Workflow Subagent Models" — every agent() call in a Workflow script
# passes an explicit model (sonnet|opus, per stage) and an explicit effort (low|medium|high|xhigh,
# the main loop's per-stage call; max banned). Script = tool_input.script, or the file at tool_input.scriptPath; a
# named workflow (no script) is skipped. Denies with the stage table.
# ponytail: textual counts, not a JS parse — agent( calls vs literal `model: 'x'` vs literal `effort: 'x'`; a
# model held in a variable, an agent( inside a comment/string, or meta.phases `model:` entries skew it. Upgrade
# path: parse with node --check + AST if a real script slips through or trips it.
set -u
. "$(dirname "$0")/hook-lib.sh"
IN=$(cat)
norm_payload # Windows: payload paths C:\… → /c/… (hook-lib)
SCRIPT=$(jq -r '.tool_input.script // empty' <<< "$IN" 2>/dev/null)
if [ -z "$SCRIPT" ]; then
  FILE=$(jq -r '.tool_input.scriptPath // empty' <<< "$IN" 2>/dev/null)
  [ -n "$FILE" ] || exit 0 # named workflow: its own script was vetted when saved
  case "$FILE" in /*) ;; *) FILE="$(jq -r '.cwd // empty' <<< "$IN")/$FILE" ;; esac
  SCRIPT=$(cat "$FILE" 2>/dev/null) || exit 0
fi
[ -n "$SCRIPT" ] || exit 0

# Occurrences of ERE $1 in the script.
count() { grep -oE -- "$1" <<< "$SCRIPT" | wc -l | tr -d ' '; }
AGENTS=$(count '(^|[^[:alnum:]_$])agent\(')
[ "$AGENTS" -gt 0 ] || exit 0
MODELS=$(count "model[[:space:]]*:[[:space:]]*['\"\`](haiku|sonnet|opus)['\"\`]")
# User effort cap: max banned here; xhigh-vs-high per stage = rule text only, unchecked.
EFFORTS=$(count "effort[[:space:]]*:[[:space:]]*['\"\`](low|medium|high|xhigh)['\"\`]")
EFFORT_ANY=$(count 'effort[[:space:]]*:')

PROBLEMS=""
[ "$MODELS" -ge "$AGENTS" ] || PROBLEMS+="$AGENTS agent() call(s) but $MODELS literal model: haiku|sonnet|opus; "
[ "$EFFORTS" -ge "$AGENTS" ] || PROBLEMS+="$AGENTS agent() call(s) but $EFFORTS literal effort; "
[ "$EFFORT_ANY" -le "$EFFORTS" ] || PROBLEMS+="$((EFFORT_ANY - EFFORTS)) effort: value(s) not a literal low|medium|high|xhigh (max banned); "
[ -n "$PROBLEMS" ] || exit 0

pretool_decision deny "CLAUDE.md Workflow Subagent Models: ${PROBLEMS%; }. Every agent() call needs {model, effort} literals — no session-model inherit. Effort = your call per stage (low|medium|high|xhigh, sized to the stage's difficulty; code stages ≤ high, xhigh only planning/spec/review, never max). Model per stage: Mechanical (extract/transform/dedup/label, gather) → 'haiku'; Content (drafting, finding, single-dimension review) → 'sonnet'; Hard (adversarial verify, judge, synthesis; verify agents; Claude review agents per Code Review risk rule) → 'opus'. Fix the script and re-run."
