#!/bin/bash
# PreToolUse hook (Bash): per-repo turn lock — two chats sharing one checkout
# must not mutate it concurrently (chat 2 switching branches would clobber
# chat 1's review-fix mid-flight). First mutating git command of a turn
# acquires the lock; any later git command by the owner refreshes it; the
# Stop hook (repo-lock-clear.sh) releases it. Foreign fresh lock -> deny with
# a queue instruction. Stale lock (>30 min, crashed chat) -> take over.
# Read-only git (status/diff/log/blame) never blocks.
set -u
IN=$(cat)
CMD=$(printf '%s' "$IN" | jq -r '.tool_input.command // empty')
# only git commands matter; keeps gate-lib off the hot path for other Bash
# (quote before git too: `bash -lc 'git …'`)
printf '%s' "$CMD" | grep -qE "(^|[[:space:]&;|('\"])git([[:space:]]|$)" || exit 0
# quoted messages/heredocs are data, not git invocations (hook-lib strip_data)
. "$(dirname "$0")/hook-lib.sh"
CMD_NORM=$(normalize_cmd "$CMD")
SID=$(printf '%s' "$IN" | jq -r '.session_id // "nosession"')
CWD=$(printf '%s' "$IN" | jq -r '.cwd // empty')
[ -z "$CWD" ] && exit 0
. "$HOME/.claude/hooks/gate-lib.sh"
[ "$IN_SCOPE" -eq 0 ] && exit 0

# DRY: lock path shared with repo-lock-clear / typecheck-queue hold (hook-lib repo_lock_file)
LOCK=$(repo_lock_file "$REPO_ROOT")
mkdir -p "$(dirname "$LOCK")"

# scoped `git stash push` stays FREE under a foreign lock — it's how a normal
# task on another branch parks its fix without waiting (Repo Lock rule);
# pop/apply/drop DO mutate the shared tree, so they count as mutating.
# Strip "stash push" first so its `push` doesn't hit the generic push branch.
MUTATING=0
printf '%s' "$CMD_NORM" | sed -E 's/stash[[:space:]]+push//g' \
  | grep -qE 'git([[:space:]]+[^[:space:]]+)*[[:space:]]+(commit|push|checkout|switch|merge|rebase|reset|restore|cherry-pick|revert|add|rm|mv|clean|stash[[:space:]]+(pop|apply|drop|clear|branch))([[:space:]]|$)' && MUTATING=1

write_lock() {
  printf '%s %s\n' "$SID" "$(git -C "$REPO_ROOT" branch --show-current 2>/dev/null)" > "$LOCK"
}

if [ -f "$LOCK" ]; then
  OWNER=$(awk '{print $1}' "$LOCK" 2>/dev/null)
  if [ "$OWNER" = "$SID" ]; then
    write_lock; exit 0
  fi
  # Fresh = touched <30 min ago, or its queued commit still pending (live hold) however old.
  if [ "$MUTATING" -eq 1 ] && { [ -n "$(find "$LOCK" -mmin -30 2>/dev/null)" ] || repo_hold_live "$LOCK"; }; then
    OBRANCH=$(awk '{print $2}' "$LOCK" 2>/dev/null)
    pretool_decision deny "Repo Lock: another chat is mid-task on this checkout (branch '${OBRANCH:-?}'; or its queued commit is still pending). Never rm the lock. Do NOT wait and do NOT poll it in chat — any task, code review included: fix on the current tree (this task's files only), then git stash push -u -m '<target-branch>' -- <files> and report; resume per the Repo Lock rule once the lock is free."
    exit 0
  fi
  # foreign but read-only, or stale: reads pass, stale mutating takes over below
  [ "$MUTATING" -eq 0 ] && exit 0
fi
[ "$MUTATING" -eq 1 ] && write_lock
exit 0
