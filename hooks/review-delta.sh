#!/bin/bash
# Re-review delta (commit-flow Review rounds): code changed since the last review round started, as
# `path:start-end` lines for the re-review focus. Run inside the repo. Exit 1 = no round yet → full review.
# ponytail: round file = newest one for this repo (sid unknown to the caller); per-sid arg if chats collide.
set -u
. "$(dirname "$0")/hook-lib.sh"
TOP=$(git rev-parse --show-toplevel 2>/dev/null) || { echo "review-delta: not a git repo" >&2; exit 1; }
GD=$(git rev-parse --absolute-git-dir)
ROUND_FILE=""
for f in $(ls -t "$(review_round_file '')"* 2>/dev/null); do
  [ "$(cut -f1 "$f")" = "$TOP" ] && { ROUND_FILE=$f; break; }
done
[ -n "$ROUND_FILE" ] || { echo "review-delta: no review round for $TOP → full review" >&2; exit 1; }
IFS=$'\t' read -r _ _ N TREE < "$ROUND_FILE"
[ -n "$TREE" ] || { echo "review-delta: round $N has no tree → full review" >&2; exit 1; }
CUR=$(worktree_tree "$TOP" "$GD") || exit 1
echo "# round $((N + 1)) delta (changed since round $N started) — review ONLY these ranges:"
git -C "$TOP" diff -U0 --no-renames "$TREE" "$CUR" | awk '
  /^\+\+\+ /  { f = ($2 == "/dev/null") ? "" : substr($2, 3) }
  /^--- a\//  { old = substr($2, 3) }
  /^@@/       { split($3, a, ","); s = substr(a[1], 2); c = (a[2] == "") ? 1 : a[2]
                if (f == "") printf "%s (deleted)\n", old
                else if (c > 0) printf "%s:%d-%d\n", f, s, s + c - 1
                else printf "%s:%d (lines removed)\n", f, s }'
