#!/bin/bash
# Deps install stamp (commit-flow / merge-branch): `<pm> install` only when
# dep manifests changed since last install (branch checkout, merge/pull).
#   deps-install.sh        install if stale, then stamp; exit = pm's
#   deps-install.sh fresh  exit 0 = up to date
#   deps-install.sh pm     print repo's package manager (empty = none)
#   deps-install.sh run    print script runner (`yarn`, `pnpm`, `npm run`, `bun run`)
#   deps-install.sh state  print pm's install-state file (empty = none known)
# PM = root package.json `packageManager` (corepack), else lockfile.
# Stamp = sha of lockfiles + pm config + every non-ignored package.json →
# <git-dir>/claude-deps-ok. Content hash, not mtime (A→B→A checkout safe).
set -u
GD=$(git rev-parse --absolute-git-dir 2>/dev/null) || exit 1
TOP=$(git rev-parse --show-toplevel) || exit 1
STAMP="$GD/claude-deps-ok"

# packageManager wins (repo may keep a stale foreign lockfile); lockfile order = most specific first
detect_pm() {
  local pm
  pm=$(jq -r '.packageManager // empty' "$TOP/package.json" 2>/dev/null)
  pm=${pm%%@*}
  case "$pm" in yarn|pnpm|npm|bun) echo "$pm"; return ;; esac
  if [ -f "$TOP/pnpm-lock.yaml" ]; then echo pnpm
  elif [ -f "$TOP/yarn.lock" ]; then echo yarn
  elif [ -f "$TOP/bun.lock" ] || [ -f "$TOP/bun.lockb" ]; then echo bun
  elif [ -f "$TOP/package-lock.json" ]; then echo npm
  fi
}
# File the pm rewrites on every real install (typecheck stamp + merge-deps guard read it).
# ponytail: bun writes none → callers treat deps as unknown (stamp/chained install still work)
state_file() {
  case "$1" in
    yarn) [ -f "$TOP/node_modules/.yarn-integrity" ] && echo "$TOP/node_modules/.yarn-integrity" ||
            echo "$TOP/node_modules/.yarn-state.yml" ;;
    pnpm) echo "$TOP/node_modules/.pnpm/lock.yaml" ;;
    npm) echo "$TOP/node_modules/.package-lock.json" ;;
  esac
}
# Only the detected pm's lockfile + config: a file it ignores (.npmrc in a yarn
# repo) must not invalidate existing stamps.
deps_files() {
  case "$1" in
    yarn) echo yarn.lock .yarnrc.yml ;;
    pnpm) echo pnpm-lock.yaml pnpm-workspace.yaml .npmrc ;;
    npm) echo package-lock.json .npmrc ;;
    bun) echo bun.lock bun.lockb bunfig.toml ;;
  esac
}
# shasum (macOS) else coreutils sha1sum (Git for Windows): a command name, so xargs can run it.
SHA1=shasum
command -v shasum >/dev/null 2>&1 || SHA1=sha1sum
deps_hash() {
  # shellcheck disable=SC2046 # word-split file list on purpose
  git -C "$TOP" ls-files -co --exclude-standard -z -- $(deps_files "$PM") '*package.json' |
    (cd "$TOP" && xargs -0 "$SHA1") | "$SHA1" | cut -d' ' -f1
}
is_fresh() {
  [ -d "$TOP/node_modules" ] && [ "$(deps_hash)" = "$(cat "$STAMP" 2>/dev/null)" ]
}

PM=$(detect_pm)
case "${1:-}" in
  pm) echo "$PM"; exit 0 ;;
  # script runner: bare `yarn typecheck` kept (husky yarn shim matches it exactly); npm/bun need `run`
  run) case "$PM" in npm|bun) echo "$PM run" ;; *) echo "${PM:-yarn}" ;; esac; exit 0 ;;
  state) state_file "$PM"; exit 0 ;;
esac
[ -n "$PM" ] || { echo "[deps] no packageManager/lockfile — skip install"; exit 0; }

if [ "${1:-}" = fresh ]; then
  is_fresh
  exit
fi
if is_fresh; then
  echo "[deps] lockfile/package.json unchanged since last install — skip"
  exit 0
fi
echo "[deps] $PM install"
(cd "$TOP" && "$PM" install) || exit
# hash AFTER install: pm may rewrite its lockfile itself
deps_hash >"$STAMP"
