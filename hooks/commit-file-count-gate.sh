#!/bin/bash
# PreToolUse hook (Bash git commit): enforce CLAUDE.md "Commit Messages" rule —
# max 50 files per commit. Big single-task changes must be split into logical
# commits so review/revert stays workable. Company-repo scope via gate-lib.sh.
set -u
MAX=50
IN=$(cat)
CMD=$(printf '%s' "$IN" | jq -r '.tool_input.command // empty')
[ -z "$CMD" ] && exit 0
printf '%s' "$CMD" | grep -qE '(^|[[:space:]&;|(])git([[:space:]]+-C[[:space:]]+[^[:space:]]+)?[[:space:]]+([^[:space:]]+[[:space:]]+)*commit([[:space:]]|$)' || exit 0
CWD=$(printf '%s' "$IN" | jq -r '.cwd // empty')
[ -z "$CWD" ] && exit 0

decide() {
  jq -cn --arg d "$1" --arg r "$2" \
    '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:$d,permissionDecisionReason:$r}}'
  exit 0
}

. "$HOME/.claude/hooks/gate-lib.sh"
[ "$IN_SCOPE" -eq 0 ] && exit 0

# A merge commit carries the whole incoming diff and cannot be split into
# smaller commits, so the 50-file ceiling can never be met — skip it, the same
# way commit-gates.sh skips a merge. Resolutions typed during the merge stay
# covered by the review gate there, which does NOT skip once the edit-dirty
# marker is set. `--absolute-git-dir` rather than "$TARGET_DIR/.git" so this
# holds in a linked worktree, where .git is a file.
GITDIR=$(git -C "$TARGET_DIR" rev-parse --absolute-git-dir 2>/dev/null)
[ -n "$GITDIR" ] && [ -f "$GITDIR/MERGE_HEAD" ] && exit 0

# Files this commit would carry: staged set, plus tracked modifications when
# -a/--all is used. Path-arg commits (`git commit -- a b`) aren't parsed here —
# they are explicit and small by construction.
FILES=$(git -C "$TARGET_DIR" diff --cached --name-only 2>/dev/null)
if printf '%s' "$CMD" | grep -qE '(^|[[:space:]])(-a|--all|-[a-zA-Z]*a[a-zA-Z]*)([[:space:]]|$)'; then
  FILES=$(printf '%s\n%s\n' "$FILES" "$(git -C "$TARGET_DIR" diff --name-only 2>/dev/null)" | sort -u)
fi
COUNT=$(printf '%s\n' "$FILES" | grep -c . )
[ "$COUNT" -le "$MAX" ] && exit 0

decide deny "CLAUDE.md Commit Messages: $COUNT files in this commit — max $MAX. Split into logical commits (per feature/area/layer), each staged explicitly with 'git add <paths>' and committed separately. Same ticket ID footer on every commit."
