#!/bin/bash
# PreToolUse (Skill|Agent|Bash): review start (codex-review.sh, Skill code-review, review Agent) →
# snapshot pending code diff to /tmp/claude-review-snap-$SID (pre-review state) for commit-gates.sh's
# post-review-change check. Cleanup gate: main-loop `[cleanup]` spawn records done; review start with pending
# code and no done marker → deny (one-shot skip marker waives it); small diff → deny asks inline cleanup + done touch.
# ponytail: /review/i on agent type/description — a non-review "…review…" agent also moves it.
set -u
IN=$(cat)
. "$(dirname "$0")/hook-lib.sh"
CLEANUP_INLINE_MAX_LINES=${CLEANUP_INLINE_MAX_LINES:-100} # pending code lines at/below → inline cleanup, no agent
TOOL=$(printf '%s' "$IN" | jq -r '.tool_name // empty')
SID=$(printf '%s' "$IN" | jq -r '.session_id // empty')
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
    # Cleanup pass (CLAUDE.md Code Review): record done at spawn; never a review start even if its text says "review".
    if [[ "$(printf '%s' "$IN" | jq -r '.tool_input.description // empty')" == "[cleanup]"* ]]; then
      [ -n "$SID" ] && ! is_subagent "$IN" && touch "$(cleanup_marker done "$SID")"
      exit 0
    fi
    AGENT_TEXT=$(printf '%s' "$IN" | jq -r '"\(.tool_input.subagent_type // "") \(.tool_input.description // "")"')
    printf '%s' "$AGENT_TEXT" | grep -qi review || exit 0 ;;
  *) exit 0 ;;
esac
[ -z "$SID" ] && exit 0
CWD=$(printf '%s' "$IN" | jq -r '.cwd // empty')
[ -z "$CWD" ] && exit 0
CMD="$BCMD" # gate-lib resolves `cd <repo> && codex-review.sh …` to that repo
. "$(dirname "$0")/gate-lib.sh"
[ "$IN_SCOPE" -eq 0 ] && exit 0
# Cleanup gate: review needs the cleanup leftover pass first (marker lives until the commit, so re-reviews pass).
CLEANUP_DONE=$(cleanup_marker done "$SID"); CLEANUP_SKIP=$(cleanup_marker skip "$SID")
if ! is_subagent "$IN" && [ ! -e "$CLEANUP_DONE" ] && [ -n "$(pending_code_files "$REPO_ROOT")" ]; then
  if [ ! -e "$CLEANUP_SKIP" ]; then
    # Token cost: small diff is already in main context — cleanup inline, an agent would re-read it.
    if [ "$(pending_code_lines "$REPO_ROOT")" -le "$CLEANUP_INLINE_MAX_LINES" ]; then
      pretool_decision deny "Commit flow: small diff (≤$CLEANUP_INLINE_MAX_LINES code lines) → cleanup pass inline, no agent: remove leftover dead code/unused imports/debug/commented-out code/duplicated logic from the pending diff (behavior kept), then \`touch $CLEANUP_DONE\` (own Bash call), retry."
      exit 0
    fi
    pretool_decision deny "Commit flow: run the cleanup pass first: spawn Agent description \`[cleanup] <summary>\` (hook sets the model: opus if >300 code lines or a critical path, else sonnet; removes leftover dead code/unused imports/debug/commented-out code/duplicated logic from the pending diff, reports file:line), wait for it, then review. Cleanup OK'd skipped by the user → \`touch $CLEANUP_SKIP\` (own Bash call, waives it for this commit), retry."
    exit 0
  fi
  rm -f "$CLEANUP_SKIP"; touch "$CLEANUP_DONE" # skip = waived for this commit, re-reviews pass
fi
# repo root stored with the hash: a review in repo A must not gate repo B
printf '%s\t%s\n' "$REPO_ROOT" "$(pending_code_hash "$REPO_ROOT")" > "/tmp/claude-review-snap-$SID"
exit 0
