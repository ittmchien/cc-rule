#!/bin/bash
# PreToolUse hook (Skill|Agent|Bash): when a code review starts, snapshot the pending code diff to
# /tmp/claude-review-snap-$SID so commit-gates.sh can deny a commit whose code changed after the
# review (post-review fixes). PreToolUse timing = snapshot is the state BEFORE the reviewer runs, so
# a background/forked review still snapshots what it reviews. Never denies. Review starts: Bash
# `codex-review.sh review|adversarial-review`, Skill code-review, review Agent (parallel A+B launch
# snapshots twice — same pre-review state). Reviewer MODEL rule lives in agent-model-ask.sh.
# ponytail: snapshot match = /review/i on subagent_type or description — a
# non-review agent described "...review..." also moves the snapshot (pre-spawn
# state, so its own edits are still caught); tighten if that gets abused.
set -u
IN=$(cat)
. "$(dirname "$0")/hook-lib.sh"
TOOL=$(printf '%s' "$IN" | jq -r '.tool_name // empty')
BCMD=""
case "$TOOL" in
  Bash)
    # Codex review start at command position (optional quote + path prefix); every
    # other Bash exits here. `echo "codex-review.sh review"` must not move the snapshot.
    # ponytail: separator inside quotes (`echo "a; codex-review.sh review"`) still
    # matches, like is_git_commit; real shell parse if abused.
    BCMD=$(printf '%s' "$IN" | jq -r '.tool_input.command // empty')
    CODEX_REVIEW_RE="(^|[;&|(])[[:space:]]*[\"']?[^[:space:];&|\"']*codex-review\.sh[\"']?[[:space:]]+[\"']?(review|adversarial-review)([\"'[:space:]]|\$)"
    [[ "$BCMD" =~ $CODEX_REVIEW_RE ]] || exit 0 ;;
  Skill)
    SKILL=$(printf '%s' "$IN" | jq -r '.tool_input.skill // empty')
    SKILL="${SKILL#/}"
    [[ "$SKILL" == code-review || "$SKILL" == *:code-review ]] || exit 0 ;;
  Agent)
    AGENT_TEXT=$(printf '%s' "$IN" | jq -r '"\(.tool_input.subagent_type // "") \(.tool_input.description // "")"')
    printf '%s' "$AGENT_TEXT" | grep -qi review || exit 0 ;;
  *) exit 0 ;;
esac
SID=$(printf '%s' "$IN" | jq -r '.session_id // empty')
[ -z "$SID" ] && exit 0
CWD=$(printf '%s' "$IN" | jq -r '.cwd // empty')
[ -z "$CWD" ] && exit 0
CMD="$BCMD" # gate-lib resolves `cd <repo> && codex-review.sh …` to that repo
. "$(dirname "$0")/gate-lib.sh"
[ "$IN_SCOPE" -eq 0 ] && exit 0
# repo root stored with the hash: a review in repo A must not gate repo B
printf '%s\t%s\n' "$REPO_ROOT" "$(pending_code_hash "$REPO_ROOT")" > "/tmp/claude-review-snap-$SID"
exit 0
