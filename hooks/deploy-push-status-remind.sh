#!/bin/bash
# PostToolUse (Bash), main loop, Deploy Prod always-on rule: successful `git push` of
# `deploy/*` in a ~/company repo → remind to move every ticket merged into it to
# `In Progress Prod` (covers re-merges outside a deploy-prod run). Never blocks, fails open.
# ponytail: tickets = my merge commits in origin/release..origin/<branch> in last 24h; older merges missed —
# upgrade: diff against a PreToolUse pre-push tip snapshot.
set -u
IN=$(cat)
. "$(dirname "$0")/hook-lib.sh" 2>/dev/null || exit 0
is_subagent "$IN" && exit 0
CMD=$(printf '%s' "$IN" | jq -r '.tool_input.command // empty' 2>/dev/null)
CWD=$(printf '%s' "$IN" | jq -r '.cwd // empty' 2>/dev/null)
[ -z "$CWD" ] && exit 0

# Push segment at command position (same matcher as mr-size-gate.sh): shared
# GIT_SUB, so `git stash push` is not a push; wrapper payloads unwrapped.
SEG=$(normalize_cmd "$CMD" | grep -oE "(^|[;&|(])[[:space:]]*${GIT_SUB}push([[:space:]][^;&|]*)?" | head -1)
[ -z "$SEG" ] && exit 0

# Failed push (non-zero exit) → nothing was published. exit_code absent → remind anyway.
EC=$(printf '%s' "$IN" | jq -r '.tool_response.exit_code // empty' 2>/dev/null)
[ -n "$EC" ] && [ "$EC" != "0" ] && exit 0

ARGS=$(printf '%s' "$SEG" | sed -E 's/^.*[[:space:]]push([[:space:]]|$)//')
# Branch deletes are not a deploy push
printf ' %s ' "$ARGS" | grep -qE '[[:space:]](-d|--delete)[[:space:]]|[[:space:]]:[^[:space:]]' && exit 0

. "$(dirname "$0")/gate-lib.sh" 2>/dev/null || exit 0
[ "$IN_SCOPE" -eq 0 ] && exit 0

# Pushed branch: 2nd positional arg (after the remote) → name from dst of
# `src:dst`; else current branch.
REFSPEC=$(printf '%s' "$ARGS" | tr ' \t' '\n\n' | grep -vE '^(-|$)' | sed -n 2p)
if [ -n "$REFSPEC" ]; then
  NAME="${REFSPEC#*:}"; NAME="${NAME#refs/heads/}"
else
  NAME=$(git -C "$TARGET_DIR" branch --show-current 2>/dev/null)
fi
case "$NAME" in deploy/*) ;; *) exit 0 ;; esac

# Merged DP IDs, minus the deploy ticket's own ID(s) from the branch name.
# Range origin/release..origin/<branch>: only merges not yet on prod — a fresh deploy
# branch cut from release must not list the previous deploy's merges. No origin/release
# in this repo -> plain origin/<branch> (old behavior).
OWN=$(printf '%s' "$NAME" | grep -oiE 'dp-[0-9]+' | tr '[:lower:]' '[:upper:]')
RANGE="origin/$NAME"
git -C "$TARGET_DIR" rev-parse --verify --quiet origin/release >/dev/null && RANGE="origin/release..origin/$NAME"
IDS=$(git -C "$TARGET_DIR" log "$RANGE" --merges --author=chien.tm --since=24.hours --format=%s 2>/dev/null |
  grep -oiE 'dp-[0-9]+' | tr '[:lower:]' '[:upper:]' | sort -u | grep -vxF "${OWN:-__none__}")
[ -z "$IDS" ] && exit 0

LIST=$(printf '%s' "$IDS" | paste -sd, - | sed 's/,/, /g')
jq -cn --arg b "$NAME" --arg l "$LIST" '{hookSpecificOutput:{hookEventName:"PostToolUse",additionalContext:("Deploy branch " + $b + " pushed. Tickets merged into it (last 24h, mine): " + $l + " → per Deploy Prod rule: fresh get_issue each, move to `In Progress Prod` unless already `In Progress Prod`/`Prod`/`Done`; report moved/skipped.")}}'
exit 0
