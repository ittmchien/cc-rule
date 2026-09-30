#!/bin/bash
# PreToolUse hook (Skill|Agent): when a code review starts, snapshot the
# pending code diff to /tmp/claude-review-snap-$SID so commit-gates.sh can
# deny a commit whose code changed after the review (post-review fixes).
# Never denies. PreToolUse timing = snapshot is the state BEFORE the reviewer
# runs, so a background/forked review still snapshots what it reviews.
# ponytail: Agent match = /review/i on subagent_type or description — a
# non-review agent described "...review..." also moves the snapshot (pre-spawn
# state, so its own edits are still caught); tighten if that gets abused.
set -u
IN=$(cat)
case "$(printf '%s' "$IN" | jq -r '.tool_name // empty')" in
  Skill)
    SKILL=$(printf '%s' "$IN" | jq -r '.tool_input.skill // empty')
    SKILL="${SKILL#/}"
    [[ "$SKILL" == code-review || "$SKILL" == *:code-review ]] || exit 0 ;;
  Agent)
    printf '%s' "$IN" | jq -r '"\(.tool_input.subagent_type // "") \(.tool_input.description // "")"' |
      grep -qi review || exit 0 ;;
  *) exit 0 ;;
esac
SID=$(printf '%s' "$IN" | jq -r '.session_id // empty')
[ -z "$SID" ] && exit 0
CWD=$(printf '%s' "$IN" | jq -r '.cwd // empty')
[ -z "$CWD" ] && exit 0
CMD=""
. "$HOME/.claude/hooks/gate-lib.sh"
[ "$IN_SCOPE" -eq 0 ] && exit 0
# repo root stored with the hash: a review in repo A must not gate repo B
printf '%s\t%s\n' "$REPO_ROOT" "$(pending_code_hash "$REPO_ROOT")" > "/tmp/claude-review-snap-$SID"
exit 0
