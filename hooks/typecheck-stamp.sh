#!/bin/bash
# Typecheck stamp (CLAUDE.md Heavy Run Queue): state of the last PASSED full
# `yarn typecheck` → husky shim skips it on an unchanged tree, wrapper skips queue.
#   fresh            print fingerprint; exit 0 if it matches the stamp (or differs only in .md/.mdx)
#   save <fp>        record <fp> as passed (+ $CLAUDE_TC_RUN token)
#   restamp <token>  after commit: shim saved under <token> and only HEAD's files
#                    changed since (lint-staged fixes) → stamp current tree
# Fingerprint = worktree tree hash (tracked + untracked) + node_modules install
# state hash; index/HEAD-independent. Reset: rm <git-dir>/claude-typecheck-ok
set -u
GD=$(git rev-parse --absolute-git-dir 2>/dev/null) || exit 1
TOP=$(git rev-parse --show-toplevel) || exit 1
STAMP="$GD/claude-typecheck-ok"
RUN="$GD/claude-typecheck-run"
. "$(dirname "$0")/hook-lib.sh" # DRY: worktree_tree shared with review rounds
# deps = pm install-state file content hash (mtime churns on no-op/A→B→A reinstall)
deps_state() {
  local f
  f=$("$(dirname "$0")/deps-install.sh" state)
  [ -n "$f" ] && [ -f "$f" ] || { echo none; return; }
  sha_hash 1 <"$f" | cut -d' ' -f1 # shasum or sha1sum (hook-lib)
}
fingerprint() {
  local tree
  tree=$(worktree_tree "$TOP" "$GD") || return 1
  echo "$tree:$(deps_state)"
}

case "${1:-}" in
  fresh)
    fp=$(fingerprint) || exit 1
    echo "$fp"
    old=$(cat "$STAMP" 2>/dev/null)
    [ "$fp" = "$old" ] && exit 0
    # Same deps + only Markdown changed since the stamp (docs-sync edit after the checks) → still fresh.
    # Allowlist, not CODE_FILE_RE: json/yaml/config/lockfiles can affect tsc → any of them invalidates.
    [ -n "$old" ] && [ "${old#*:}" = "${fp#*:}" ] || exit 1
    changed=$(git diff-tree -r --name-only "${old%%:*}" "${fp%%:*}" 2>/dev/null) || exit 1
    ! printf '%s\n' "$changed" | grep -qvE '\.(md|mdx)$'
    exit
    ;;
  save)
    [ -n "${2:-}" ] || exit 1
    printf '%s\n' "$2" >"$STAMP"
    # token = which wrapper run saved it (env flows wrapper → git → husky → shim)
    printf '%s\n' "${CLAUDE_TC_RUN:-}" >"$RUN"
    ;;
  restamp)
    # Only when the shim stamped THIS commit (skip or pass) — a --no-verify
    # commit never reaches the shim and must not inherit an older stamp.
    [ -n "${2:-}" ] && [ "$(cat "$RUN" 2>/dev/null)" = "$2" ] || exit 0
    old=$(cat "$STAMP") && fp=$(fingerprint) || exit 0
    [ "${old#*:}" = "${fp#*:}" ] || exit 0
    # ponytail: lint-staged (eslint --fix / prettier) on committed files is
    # trusted type-neutral — husky itself typechecks before lint-staged runs.
    committed=$(git diff-tree --no-commit-id --name-only -r HEAD)
    extra=$(git diff --name-only "${old%%:*}" "${fp%%:*}" | grep -vxF -e "$committed")
    [ -z "$extra" ] && printf '%s\n' "$fp" >"$STAMP"
    ;;
  *)
    echo "usage: typecheck-stamp.sh fresh | save <fp> | restamp <token>" >&2
    exit 2
    ;;
esac
exit 0
