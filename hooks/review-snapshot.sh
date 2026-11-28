#!/bin/bash
# PreToolUse (Skill|Agent|Bash): review start (Skill code-review, review Agent, `codex-exec.sh review`) →
# snapshot pending code diff to /tmp/claude-review-snap-$SID (pre-review state) for commit-gates.sh's
# post-review-change check. Cleanup gate: main-loop Skill simplify records done;
# review start with pending code and no done marker → deny asking for simplify (one-shot skip marker waives it).
# ponytail: Agent = `[review]` prefix, or /review/i on type/description minus /plan|spec|doc/i, during a
# commit-flow turn — a non-commit "…review…" agent spawned in that turn still moves it.
set -u
IN=$(cat)
# Cheap pre-check (runs on every Bash call): no codex-exec.sh in a Bash payload → exit before jq/hook-lib.
case "$IN" in *codex-exec.sh*) ;; *'"tool_name":"Bash"'*) exit 0 ;; esac
. "$(dirname "$0")/hook-lib.sh"
TOOL=$(printf '%s' "$IN" | jq -r '.tool_name // empty')
SID=$(printf '%s' "$IN" | jq -r '.session_id // empty')
BCMD=""
case "$TOOL" in
  Bash)
    # Codex commit review = `codex-exec.sh review` at command position (env prefix, quote/path prefix like
    # `~/…`, `"$HOME"/…`, after `cd <repo> &&`); quoted mention never matches, `ask` never counts.
    # ponytail: separator inside quotes (`echo "a; codex-exec.sh review"`) still matches, like is_git_commit.
    BCMD=$(printf '%s' "$IN" | jq -r '.tool_input.command // empty')
    CODEX_REVIEW_RE="(^|[;&|(])[[:space:]]*([A-Za-z_][A-Za-z0-9_]*=[^[:space:];&|]*[[:space:]]+)*[^[:space:];&|]*codex-exec\\.sh[\"']?[[:space:]]+[\"']?review([\"'[:space:]]|\$)"
    [[ "$BCMD" =~ $CODEX_REVIEW_RE ]] || exit 0
    [ -n "$SID" ] && commit_turn_active "$SID" || exit 0 ;;
  Skill)
    SKILL=$(printf '%s' "$IN" | jq -r '.tool_input.skill // empty')
    SKILL="${SKILL#/}"
    # Cleanup pass (commit-flow) = Skill simplify: record done at load.
    if [[ "$SKILL" == simplify || "$SKILL" == *:simplify ]]; then
      [ -n "$SID" ] && ! is_subagent "$IN" && touch "$(cleanup_marker done "$SID")"
      exit 0
    fi
    [[ "$SKILL" == code-review || "$SKILL" == *:code-review ]] || exit 0 ;;
  Agent)
    DESC=$(printf '%s' "$IN" | jq -r '.tool_input.description // empty')
    # Commit review only: commit-flow flag active (skill-trigger-gate, hook-lib TTL) and not a plan/spec/doc review —
    # plan reviews and file reviews outside a commit must not burn rounds or move the snapshot.
    # `[review]` = the commit reviewer (skill commit-flow) even when its summary names a plan/spec/doc.
    AGENT_TEXT=$(printf '%s' "$IN" | jq -r '"\(.tool_input.subagent_type // "") \(.tool_input.description // "")"')
    printf '%s' "$AGENT_TEXT" | grep -qi review || exit 0
    if [[ "$DESC" != "[review]"* ]]; then
      printf '%s' "$AGENT_TEXT" | grep -qiE '(^|[^[:alpha:]])(plan|specs?|docs?)([^[:alpha:]]|$)' && exit 0
    fi
    [ -n "$SID" ] && commit_turn_active "$SID" || exit 0 ;;
  *) exit 0 ;;
esac
[ -z "$SID" ] && exit 0
CWD=$(printf '%s' "$IN" | jq -r '.cwd // empty')
[ -z "$CWD" ] && exit 0
CMD="$BCMD" # gate-lib resolves `cd <repo> && codex-exec.sh review …` to that repo; empty → cwd
. "$(dirname "$0")/gate-lib.sh"
[ "$IN_SCOPE" -eq 0 ] && exit 0
# Cleanup gate: review needs the cleanup leftover pass first (marker lives until the commit, so re-reviews pass).
# Merge in progress → no cleanup: conflict resolutions are not new code to sweep.
CLEANUP_DONE=$(cleanup_marker done "$SID"); CLEANUP_SKIP=$(cleanup_marker skip "$SID")
if ! is_subagent "$IN" && [ ! -e "$CLEANUP_DONE" ] && ! is_merging "$REPO_ROOT" && [ -n "$(pending_code_files "$REPO_ROOT")" ]; then
  if ! marker_fresh "$CLEANUP_SKIP"; then # skip = one-shot user waiver, TTL (hook-lib); done lives until commit
    pretool_decision deny "Commit flow: run the cleanup pass first: Skill \`simplify\` (args = skill commit-flow cleanup checklist), finish its fixes, then review. Cleanup OK'd skipped by the user → \`touch $CLEANUP_SKIP\` (own Bash call, waives it for this commit), retry."
    exit 0
  fi
  rm -f "$CLEANUP_SKIP"; touch "$CLEANUP_DONE" # skip = waived for this commit, re-reviews pass
fi
HASH=$(pending_code_hash "$REPO_ROOT")
# Review rounds (commit-flow): new round = review start on a changed pending-code state; round > REVIEW_MAX_ROUNDS → deny. Round start tree kept → review-delta.sh lists the next delta.
ROUND_FILE=$(review_round_file "$SID")
R_ROOT="" R_HASH="" R_N=0 R_TREE=""
[ -f "$ROUND_FILE" ] && IFS=$'\t' read -r R_ROOT R_HASH R_N R_TREE < "$ROUND_FILE"
[ "$R_ROOT" = "$REPO_ROOT" ] && [[ "$R_N" =~ ^[0-9]+$ ]] || R_N=0
if [ "$R_N" -eq 0 ] || [ "$R_HASH" != "$HASH" ]; then
  if [ $((R_N + 1)) -gt "${REVIEW_MAX_ROUNDS:-3}" ] && ! is_subagent "$IN"; then
    pretool_decision deny "Review cap: ${REVIEW_MAX_ROUNDS:-3} review rounds done for this commit — no more re-review. Fix remaining CONFIRMED findings yourself (verify by test/self-check). Critical (Correctness/Security/Data loss) still open or its fix unverified → STOP, NO commit, report it + ASK the user. Else \`touch /tmp/claude-rereview-ok-$SID\` (own Bash call), commit; report unfixed findings grouped by type, note the cap."
    exit 0
  fi
  R_N=$((R_N + 1))
  R_TREE=$(worktree_tree "$REPO_ROOT" "$(git -C "$REPO_ROOT" rev-parse --absolute-git-dir)") || R_TREE=""
fi
printf '%s\t%s\t%s\t%s\n' "$REPO_ROOT" "$HASH" "$R_N" "$R_TREE" > "$ROUND_FILE"
# repo root stored with the hash: a review in repo A must not gate repo B
printf '%s\t%s\n' "$REPO_ROOT" "$HASH" > "/tmp/claude-review-snap-$SID"
exit 0
