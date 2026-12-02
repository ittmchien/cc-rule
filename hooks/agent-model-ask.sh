#!/bin/bash
# PreToolUse (Agent, main loop): model per spawn — CLAUDE.md "Subagent Model". Model + effort are the main
# loop's call (haiku|sonnet|opus); this hook only enforces floors. Forced opus: risky review / [sdd] /
# [opus] (rule-named opus step) / [trim] (rule-repo trim) / Plan agent or doc/spec/plan description. No
# model/effort picked, or haiku on judgment work → deny (pick again).
# A reroute keeps the chosen effort (grid suffix or `effort` param), clamped to the user effort cap. `[model:user] ` passes through. Fails open.
set -u
IN=$(cat)
. "$(dirname "$0")/hook-lib.sh" 2>/dev/null || exit 0
exec 2>/dev/null # fail open, no stderr noise
is_subagent "$IN" && exit 0
[ "$(jq -r '.tool_name // empty' <<< "$IN")" = Agent ] || exit 0
TOOL_IN=$(jq -c '.tool_input // empty' <<< "$IN") && [ -n "$TOOL_IN" ] || exit 0
STYPE=$(jq -r '.subagent_type // empty' <<< "$TOOL_IN")
# Fixed model: fork = parent model; browser-tester / tdd-tester / tdd-coder = sonnet frontmatter.
case "$STYPE" in fork | browser-tester | tdd-tester | tdd-coder) exit 0 ;; esac
DESC=$(jq -r '.description // empty' <<< "$TOOL_IN")
# The user named the model: skip everything.
case "$DESC" in "[model:user]"*) exit 0 ;; esac

# updatedInput replaces the ENTIRE input → $1 = jq filter applied to the original, $2 = context.
emit() {
  jq -cn --argjson i "$(jq -c "$1" <<< "$TOOL_IN")" --arg c "$2" \
    '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:"allow",updatedInput:$i,additionalContext:$c}}' || exit 0
  exit 0
}

# General types get the model+effort grid agent (agents/<model>-<effort>.md); specialized types only get `model`
# (their effort: own agent file, or the `effort` param the main loop passed).
GRID_RE='^(haiku|sonnet|opus)-(low|medium|high|xhigh|max)$'
case "$STYPE" in '' | general-purpose | haiku-* | opus-* | sonnet-*) IS_GENERAL=1 ;; *) IS_GENERAL=0 ;; esac
# Main loop's choices: model = `model` param, else grid prefix; effort = `effort` param, else grid suffix → high.
MODEL=$(jq -r '.model // empty' <<< "$TOOL_IN")
EFFORT=$(jq -r '.effort // empty' <<< "$TOOL_IN")
if [[ "$STYPE" =~ $GRID_RE ]]; then
  [ -n "$MODEL" ] || MODEL=${BASH_REMATCH[1]}
  [ -n "$EFFORT" ] || EFFORT=${BASH_REMATCH[2]}
fi
[[ "$EFFORT" =~ ^(low|medium|high|xhigh|max)$ ]] || EFFORT=high
ORIG_EFFORT=$EFFORT
# User effort cap = high (CLAUDE.md Subagent Model); `[review]` effort set in keep_or_route.
[[ "$EFFORT" =~ ^(xhigh|max)$ ]] && EFFORT=high
DOC_RE='(^|[^a-z])(docs?|specs?|plans?|planning|readme|adr)([^a-z]|$)'

# DRY: route to model $1 ($2 = context) — general → grid agent, specialized → `model`. Exits.
route() {
  local e=$EFFORT # capped above
  local eff="if .effort then .effort = \"$e\" else . end" # keep a passed effort param in sync with the clamp
  [ "$IS_GENERAL" = 1 ] && emit "del(.model) | .subagent_type = \"$1-$e\" | $eff" "$2 → $1-$e"
  emit ".model = \"$1\" | $eff" "$2 → $1"
}

# DRY: keep the chosen model when it already sits in a grid agent / `model` param, else route ($1 = model,
# $2 = context). Exits.
keep_or_route() {
  # Commit code review effort (user): sonnet → low, opus (risky) → medium.
  if [[ "$DESC" == "[review]"* ]]; then [ "$1" = opus ] && EFFORT=medium || EFFORT=low; fi
  # Changed effort (clamp / `[review]`) → reroute so it lands; grid kept only when its suffix equals the final effort.
  [ "$MODEL" = "$1" ] && [ "$EFFORT" = "$ORIG_EFFORT" ] && { [ "$STYPE" = "$1-$EFFORT" ] || [ "$IS_GENERAL" = 0 ]; } && exit 0
  route "$1" "$2"
}

# `[sdd]` (tdd-split spec writer/reviewer), `[opus]` (any other rule-named opus step), `[trim]` (rule-repo
# trim pass, doc work; rule-trim-gate.sh) → always opus.
case "$DESC" in "[sdd]"* | "[opus]"* | "[trim]"*) keep_or_route opus "SDD/opus/trim" ;; esac

# Doc/spec/plan work → opus (user rule): Plan agent, or doc/spec/plan named in the description.
# `[review]` (commit-flow reviewer) is code review sized by risk below, even when its summary names a doc/plan.
[ "$STYPE" = Plan ] && keep_or_route opus "plan agent"
[[ "$DESC" != "[review]"* ]] && grep -qiE "$DOC_RE" <<< "$DESC" && keep_or_route opus "doc/spec/plan"

# Code Review rule: risky review/verify → opus. The user's one-shot sonnet-ok marker skips the force.
SID=$(jq -r '.session_id // empty' <<< "$IN")
SONNET_OK="${REVIEW_SONNET_MARK_DIR:-/tmp}/claude-review-sonnet-ok-$SID"
if REASON=$(review_needs_opus "$IN"); then
  # one-shot sonnet-ok, TTL (hook-lib marker_fresh)
  if marker_fresh "$SONNET_OK"; then rm -f "$SONNET_OK"; else keep_or_route opus "risky review ($REASON)"; fi
fi

# Guard against skipping the Subagent Model table: no silent default — an unpicked model/effort, or haiku on
# judgment work, is denied so the main loop picks consciously. ponytail: keyword match on the description;
# a mechanical task worded "fix typo" trips it once (reword or use sonnet).
deny_pick() {
  pretool_decision deny "CLAUDE.md Subagent Model: $1. Pick model + effort for THIS task: haiku = read-only/mechanical with checkable output (locate, gather data, run commands, clear-spec text edit/rename); sonnet = all code work, debug, test/lint fix, non-risky review, cleanup, browser; opus = risky review/verify, docs/spec/plan, unsettled architecture/design. Effort low|medium|high sized to difficulty (never xhigh/max; code review → sonnet low, opus medium). General type → subagent_type '<model>-<effort>'; specialized (Explore, cavecrew-*…) → model + effort params. Retry."
  exit 0
}
HAIKU_NO_RE='(^|[^a-z])(review|debug|fix(es|ing)?|bugs?|verify|refactor|implement|clean ?up|browser|tests?|design|architect)([^a-z]|$)'
case "$MODEL" in
  haiku) grep -qiE "$HAIKU_NO_RE" <<< "$DESC" && deny_pick "haiku picked for judgment work ('$DESC') — use sonnet or opus" ;;
  sonnet | opus) ;;
  *) deny_pick "no model picked" ;;
esac
# Specialized types carry effort only via the param (grid names always carry it).
[[ "$STYPE" =~ $GRID_RE ]] || [ -n "$(jq -r '.effort // empty' <<< "$TOOL_IN")" ] || deny_pick "no effort picked"
keep_or_route "$MODEL" "chosen"
