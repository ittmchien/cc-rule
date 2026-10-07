#!/bin/bash
# PreToolUse (Agent, main loop): model per spawn — CLAUDE.md "Subagent Model". Forced opus: risky review / [sdd] /
# [cleanup] / [opus] (rule-named opus step); else default sonnet. Explicit sonnet and `[model:user] ` pass through. Fails open.
set -u
IN=$(cat)
. "$(dirname "$0")/hook-lib.sh" 2>/dev/null || exit 0
exec 2>/dev/null # fail open, no stderr noise
is_subagent "$IN" && exit 0
[ "$(jq -r '.tool_name // empty' <<< "$IN")" = Agent ] || exit 0
TOOL_IN=$(jq -c '.tool_input // empty' <<< "$IN") && [ -n "$TOOL_IN" ] || exit 0
STYPE=$(jq -r '.subagent_type // empty' <<< "$TOOL_IN")
# Fixed model: fork = parent model; browser-tester / tdd-tester = sonnet frontmatter.
case "$STYPE" in fork | browser-tester | tdd-tester) exit 0 ;; esac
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
# (their effort is fixed by their own agent file).
case "$STYPE" in '' | general-purpose | opus-* | sonnet-*) IS_GENERAL=1 ;; *) IS_GENERAL=0 ;; esac
DEFAULT_EFFORT=high

# DRY: route to model $1 ($2 = context) — general → grid agent, specialized → `model`. Exits.
route() {
  [ "$IS_GENERAL" = 1 ] && emit "del(.model) | .subagent_type = \"$1-$DEFAULT_EFFORT\"" "$2 → $1-$DEFAULT_EFFORT"
  emit ".model = \"$1\"" "$2 → $1"
}

# `[sdd]` (tdd-split spec writer/reviewer), `[cleanup]` (commit-flow pass), `[opus]` (any other rule-named opus
# step) → always opus.
case "$DESC" in "[sdd]"* | "[cleanup]"* | "[opus]"*) route opus "SDD/cleanup/opus" ;; esac

# Code Review rule: risky review/verify → opus. The user's one-shot sonnet-ok marker skips the force.
SID=$(jq -r '.session_id // empty' <<< "$IN")
SONNET_OK="${REVIEW_SONNET_MARK_DIR:-/tmp}/claude-review-sonnet-ok-$SID"
if REASON=$(review_needs_opus "$IN"); then
  if [ -e "$SONNET_OK" ]; then rm -f "$SONNET_OK"; else route opus "risky review ($REASON)"; fi
fi

# Already sonnet (Mid tier, small/mechanical review, normal tdd-coder slice) → leave as is (after the risky-review force).
[ "$(jq -r '.model // empty' <<< "$TOOL_IN")" = sonnet ] && exit 0
case "$STYPE" in sonnet-*) exit 0 ;; esac

# Default sonnet (user overrides via the `[model:user] ` prefix).
route sonnet "default"
