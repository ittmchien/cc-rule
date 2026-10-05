#!/bin/bash
# PreToolUse hook (Skill|Agent|Bash), two jobs:
# 1. Snapshot: when a code review starts, snapshot the pending code diff to
#    /tmp/claude-review-snap-$SID so commit-gates.sh can deny a commit whose
#    code changed after the review (post-review fixes). PreToolUse timing =
#    snapshot is the state BEFORE the reviewer runs, so a background/forked
#    review still snapshots what it reviews. Never denies. Review starts: Bash
#    `codex-review.sh review|adversarial-review`, Skill code-review, review Agent
#    (parallel A+B launch snapshots twice — same pre-review state).
# 2. Reviewer model gate (Code Review rule, Agent only = Claude B/fallback
#    reviewers): a review/verify agent
#    on sonnet/haiku is DENIED when the work is risky (verify agent, >300
#    changed code lines, or a critical-area path) → opus. One-shot marker
#    claude-review-sonnet-ok-$SID (user OK'd sonnet) lets ONE spawn through.
#    Empty/opus model passes (inherits opus); empty model + sonnet-high counts as sonnet.
# ponytail: snapshot match = /review/i on subagent_type or description — a
# non-review agent described "...review..." also moves the snapshot (pre-spawn
# state, so its own edits are still caught); tighten if that gets abused.
# ponytail: critical-path match = whole path-segment names (`auth/`, `auth.ts`,
# `auth-x`), so `author.ts` no longer hits `auth`; `authorize`/`oauth` miss —
# add names when a real critical area slips.
set -u
IN=$(cat)
. "$(dirname "$0")/hook-lib.sh"
TOOL=$(printf '%s' "$IN" | jq -r '.tool_name // empty')
IS_REVIEW=0; IS_VERIFY=0; BCMD=""
case "$TOOL" in
  Bash)
    # Codex review start at command position (optional quote + path prefix); every
    # other Bash exits here. `echo "codex-review.sh review"` must not move the snapshot.
    # ponytail: separator inside quotes (`echo "a; codex-review.sh review"`) still
    # matches, like is_git_commit; real shell parse if abused.
    BCMD=$(printf '%s' "$IN" | jq -r '.tool_input.command // empty')
    CODEX_REVIEW_RE="(^|[;&|(])[[:space:]]*[\"']?[^[:space:];&|\"']*codex-review\.sh[\"']?[[:space:]]+[\"']?(review|adversarial-review)([\"'[:space:]]|\$)"
    [[ "$BCMD" =~ $CODEX_REVIEW_RE ]] || exit 0
    IS_REVIEW=1 ;;
  Skill)
    SKILL=$(printf '%s' "$IN" | jq -r '.tool_input.skill // empty')
    SKILL="${SKILL#/}"
    [[ "$SKILL" == code-review || "$SKILL" == *:code-review ]] || exit 0
    IS_REVIEW=1 ;;
  Agent)
    AGENT_TEXT=$(printf '%s' "$IN" | jq -r '"\(.tool_input.subagent_type // "") \(.tool_input.description // "")"')
    printf '%s' "$AGENT_TEXT" | grep -qi review && IS_REVIEW=1
    printf '%s' "$AGENT_TEXT" | grep -qi verif && IS_VERIFY=1
    [ $((IS_REVIEW + IS_VERIFY)) -gt 0 ] || exit 0 ;;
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
[ "$IS_REVIEW" -eq 1 ] && printf '%s\t%s\n' "$REPO_ROOT" "$(pending_code_hash "$REPO_ROOT")" > "/tmp/claude-review-snap-$SID"

# Reviewer model gate: only cheap models on an Agent spawn are checked.
[ "$TOOL" = Agent ] || exit 0
# sonnet-high spawns carry an EMPTY model, so pass subagent_type too (else it skips the gate).
is_cheap_model "$(printf '%s' "$IN" | jq -r '.tool_input.model // empty')" \
  "$(printf '%s' "$IN" | jq -r '.tool_input.subagent_type // empty')" || exit 0
BIG_DIFF_LINES=300
# Segment start + name + segment end/separator (see header ponytail), or any .sql file.
CRITICAL_PATH_RE='(^|/)(auth|payments?|billing|checkout|stripe|migrations?|permissions?|rbac|security|api|schema)(/|\.|-|_|$)|\.sql$'
REASON=""
if [ "$IS_VERIFY" -eq 1 ]; then
  REASON="verify agent"
else
  LINES=$(pending_code_lines "$REPO_ROOT")
  # regex anchors on ^ too, so root-level dirs (api/) match without a "/" prefix
  CRITICAL=$(pending_code_files "$REPO_ROOT" | grep -iEm1 "$CRITICAL_PATH_RE")
  if [ "$LINES" -gt "$BIG_DIFF_LINES" ]; then REASON="$LINES changed code lines"
  elif [ -n "$CRITICAL" ]; then REASON="critical path $CRITICAL"
  fi
fi
[ -z "$REASON" ] && exit 0
MARK="${REVIEW_SONNET_MARK_DIR:-/tmp}/claude-review-sonnet-ok-$SID"
[ -e "$MARK" ] && { rm -f "$MARK"; exit 0; }
# Deny text mirrors usage-limit-gate: 5h/7d ≥70% only lets opus-medium through with the opus-ok marker.
pretool_decision deny "Code Review rule: reviewer on sonnet but $REASON → use opus. 5h/7d usage ≥70% blocks opus → ASK user sonnet vs opus; user picks opus → touch the opus-ok marker (/tmp/claude-opus-ok-$SID, usage-limit-gate), then re-spawn with subagent_type: \"opus-medium\" (no model param); off-peak (<70%) → model: \"opus\"; user OKs sonnet → touch $MARK (own call, ONE spawn)."
exit 0
