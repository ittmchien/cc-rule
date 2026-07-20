#!/bin/bash
# PostToolUse hook (Bash): after a successful `git commit`/`pull`/`merge`,
# incrementally re-index the repo with codebase-memory-mcp so its graph stays
# current (pull/merge bring in other people's code, not just own commits).
# Only re-indexes repos that are ALREADY indexed (a per-repo .db exists in the
# cache) — never indexes a new repo just because a commit happened there.
# index_repository is incremental (content-hash skip), so an unchanged tree
# costs ~0.3s; fired in the background with low priority regardless.
set -u
IN=$(cat)
CMD=$(printf '%s' "$IN" | jq -r '.tool_input.command // empty')
# gate-bypass fix: regex, not substring — catches `git -C <path> commit` too
printf '%s' "$CMD" | grep -qE 'git([[:space:]]+[^[:space:]]+)*[[:space:]]+(commit|pull|merge)([[:space:]]|$)' || exit 0
CWD=$(printf '%s' "$IN" | jq -r '.cwd // empty')
[ -z "$CWD" ] && exit 0

BIN="$HOME/.local/bin/codebase-memory-mcp"
[ -x "$BIN" ] || exit 0

# Reuse shared target-dir resolution (handles `cd`/`git -C`), skip the scoping.
. "$HOME/.claude/hooks/gate-lib.sh"

# Cache DB name = repo root with leading "/" stripped and "/" -> "-", plus .db
DBNAME="$(printf '%s' "${REPO_ROOT#/}" | tr '/' '-').db"
[ -f "$HOME/.cache/codebase-memory-mcp/$DBNAME" ] || exit 0

nohup nice -n 19 "$BIN" cli index_repository --repo-path "$REPO_ROOT" >/dev/null 2>&1 &
exit 0
