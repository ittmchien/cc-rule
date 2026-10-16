#!/bin/bash
# Deps install stamp (commit-flow / merge-branch): `yarn install` only when
# dep manifests changed since last install (branch checkout, merge/pull).
#   deps-install.sh        install if stale, then stamp; exit = yarn's
#   deps-install.sh fresh  exit 0 = up to date
# Stamp = sha of yarn.lock + .yarnrc.yml + every non-ignored package.json →
# <git-dir>/claude-deps-ok. Content hash, not mtime (A→B→A checkout safe).
set -u
GD=$(git rev-parse --absolute-git-dir 2>/dev/null) || exit 1
TOP=$(git rev-parse --show-toplevel) || exit 1
STAMP="$GD/claude-deps-ok"

# ponytail: yarn repos only; add npm/pnpm when a non-yarn repo needs it.
[ -f "$TOP/yarn.lock" ] || { echo "[deps] no yarn.lock — skip install"; exit 0; }

deps_hash() {
  git -C "$TOP" ls-files -co --exclude-standard -z -- yarn.lock .yarnrc.yml '*package.json' |
    (cd "$TOP" && xargs -0 shasum) | shasum | cut -d' ' -f1
}
is_fresh() {
  [ -d "$TOP/node_modules" ] && [ "$(deps_hash)" = "$(cat "$STAMP" 2>/dev/null)" ]
}

if [ "${1:-}" = fresh ]; then
  is_fresh
  exit
fi
if is_fresh; then
  echo "[deps] yarn.lock/package.json unchanged since last install — skip"
  exit 0
fi
(cd "$TOP" && yarn install) || exit
# hash AFTER install: yarn may rewrite yarn.lock itself
deps_hash >"$STAMP"
