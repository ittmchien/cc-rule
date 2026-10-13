#!/bin/bash
# PreToolUse hook (Bash): Typecheck Queue rule (global CLAUDE.md). Heavy runs
# must serialize machine-wide through typecheck-queue.sh (atomic lock):
#   - typecheck, unless husky pre-commit already does it → then it's a hard
#     block (commit covers it); TYPECHECK_FORCE=1 escapes
#   - whole-repo lint (scoped `eslint <path>` stays free)
#   - git commit in a husky-typecheck repo (v3 2026-07-17: the husky typecheck
#     IS the heavy task; parallel chats stampeded it). Background required —
#     a foreground timeout kill would waste the whole run.
set -u
IN=$(cat)
CMD=$(printf '%s' "$IN" | jq -r '.tool_input.command // empty')
[ -z "$CMD" ] && exit 0

# DRY: JSON shape lives in hook-lib (sourced below, before any deny); prints only
deny() { pretool_decision deny "$1"; }

# process mgmt (pkill/pgrep/kill, whole command only) → allow
printf '%s' "$CMD" | grep -qE '^[[:space:]]*(pkill|pgrep|kill)[[:space:]][^;&|]*$' && exit 0

. "$HOME/.claude/hooks/hook-lib.sh"
CMD_NORM=$(normalize_cmd "$CMD")
# Scan form for lint/build/typecheck detection: drop quoted search patterns
# (space or `|` inside: `rg 'yarn typecheck'`, `pgrep -f 'turbo|tsc'`) and
# `turbo … --dry` (hash only); quoted single word (`yarn "build"`) still caught.
# Wrapper payloads / `sh -c` / eval keep CMD_NORM. ponytail: per-line sed.
if printf '%s' "$CMD" | grep -qE 'typecheck-queue\.sh|(^|[[:space:];&|(])((ba|z)?sh[[:space:]]+-c|eval)[[:space:]]'; then
  CMD_SCAN=$CMD_NORM
else
  CMD_SCAN=$(printf '%s' "$CMD" | sed -E "s/'[^']*[[:space:]|][^']*'//g; s/\"[^\"]*[[:space:]|][^\"]*\"//g" | tr -d "'\"")
fi
CMD_SCAN=$(printf '%s' "$CMD_SCAN" | sed -E 's/[^;&|]*turbo[^;&|]*[[:space:]]--dry[^;&|]*//g')

# Repo of the COMMAND, not just the session cwd: `git -C <path> commit` and
# `cd <path> && git commit` from a non-repo cwd resolved to empty ROOT, so
# husky_typechecks said false and those commits skipped the queue (2026-08-11).
CWD=$(printf '%s' "$IN" | jq -r '.cwd // "."')
TARGET=$(printf '%s' "$CMD_NORM" | sed -nE 's/.*git[[:space:]]+-C[[:space:]]+([^[:space:];&|]+).*/\1/p' | head -1)
[ -z "$TARGET" ] && TARGET=$(printf '%s' "$CMD_NORM" | sed -nE 's/(^|[;&|][[:space:]]*)cd[[:space:]]+([^[:space:];&|]+).*/\2/p' | head -1)
case "$TARGET" in "~"*) TARGET="$HOME${TARGET#\~}" ;; esac
case "$TARGET" in "") TARGET="$CWD" ;; /*) ;; *) TARGET="$CWD/$TARGET" ;; esac
ROOT=$(git -C "$TARGET" rev-parse --show-toplevel 2>/dev/null)
[ -z "$ROOT" ] && ROOT=$(git -C "$CWD" rev-parse --show-toplevel 2>/dev/null)
husky_typechecks() {
  [ -n "$ROOT" ] && grep -qE 'tsc|type-?check' "$ROOT/.husky/pre-commit" 2>/dev/null
}

# --- commit gate: husky typecheck inside commit is the heavy task ---
if printf '%s' "$CMD_NORM" | grep -qE "$GIT_COMMIT_RE" \
   && ! printf '%s' "$CMD" | grep -q -- '--no-verify' && husky_typechecks; then
  # Merge-deps install: conflict-resolution commit of a merge that changes
  # package.json/yarn.lock typechecks against stale node_modules (TS2307) →
  # require `yarn install &&` before the commit in the same command, unless an
  # install already ran after the merge started (.yarn-state.yml newer).
  # ponytail: yarn repos only; add npm/pnpm when a non-yarn repo needs it.
  GITDIR=$(git -C "$ROOT" rev-parse --absolute-git-dir 2>/dev/null)
  if [ -n "$GITDIR" ] && [ -f "$GITDIR/MERGE_HEAD" ] && [ -f "$ROOT/yarn.lock" ] \
     && ! [ "$ROOT/node_modules/.yarn-state.yml" -nt "$GITDIR/MERGE_HEAD" ] \
     && git -C "$ROOT" diff --cached --name-only HEAD 2>/dev/null | grep -qE '(^|/)(package\.json|yarn\.lock)$' \
     && ! printf '%s' "$CMD_NORM" | grep -qE '(^|[;&|][[:space:]]*)yarn([[:space:]]+install[^;&|]*)?[[:space:]]*&&.*git([[:space:]]+-C[[:space:]]+[^[:space:]]+)?[[:space:]]+commit([[:space:]]|$)'; then
    deny "Merge deps (global CLAUDE.md Merge Branch rule): this merge changes package.json/yarn.lock — husky typecheck would run against stale node_modules (TS2307). Install first, same queue slot: ~/.claude/hooks/typecheck-queue.sh 'yarn install && git commit --no-edit' with run_in_background: true (keep your own commit flags if any)."
    exit 0
  fi
  if printf '%s' "$CMD" | grep -q 'typecheck-queue\.sh'; then
    BG=$(printf '%s' "$IN" | jq -r '.tool_input.run_in_background // false')
    if [ "$BG" != "true" ]; then
      deny "Commit queue: rerun SAME command with run_in_background: true (queue wait + husky typecheck exceed foreground timeout; a timeout kill wastes the whole run). Report commit as queued to user, then read the task output for the commit result."
      exit 0
    fi
    exit 0
  fi
  deny "Commit queue (global CLAUDE.md): husky pre-commit runs typecheck — serialize machine-wide (parallel chats). Rerun as: ~/.claude/hooks/typecheck-queue.sh <your full command> with run_in_background: true. Compound command (&& or ;) → pass it as ONE quoted arg, e.g. ~/.claude/hooks/typecheck-queue.sh 'yarn install && git commit ...' (git add stays its own call BEFORE the wrapper — add+commit chains are denied). Wrapper waits for running typechecks/commits, then runs yours; report queued, read task output for result."
  exit 0
fi

# --- whole-repo lint gate: heavy like typecheck, must serialize ---
# Scoped lint (`eslint src/foo.ts`) is light → passes. Full-repo lint (pm
# `lint` script, or bare `eslint` with no path / `.`) goes through the queue.
is_full_lint() {
  printf '%s' "$CMD_SCAN" | grep -qE '(yarn|npm|pnpm|bun|npx|turbo)([[:space:]]+run)?[[:space:]]+([a-z:-]+:)?lint([^a-zA-Z]|$)' && return 0
  # runner prefix (`npx eslint .`, `yarn eslint .`) still means eslint runs
  local bare
  bare=$(printf '%s' "$CMD_SCAN" | sed -E 's/(^|[;&|][[:space:]]*)(npx|yarn|npm[[:space:]]+exec|pnpm|bun|bunx|[a-z]+[[:space:]]+dlx)[[:space:]]+/\1/g')
  printf '%s' "$bare" | grep -qE '(^|[;&|][[:space:]]*)([^;&|[:space:]]*/)?eslint([[:space:]]|$)' || return 1
  # flags (-x) and dot-extension args (`.`, `.ts,.tsx`) don't scope the run;
  # any real path token does → scoped, let it through
  local t
  for t in $(printf '%s' "$CMD_NORM" | sed -nE 's/.*([^;&|[:space:]]*\/)?eslint[[:space:]]+([^;&|]*).*/\2/p'); do
    case "$t" in -*|.|.[a-z,]*) continue ;; *) return 1 ;; esac
  done
  return 0
}
if is_full_lint; then
  printf '%s' "$CMD" | grep -q 'typecheck-queue\.sh' && exit 0
  deny "Heavy queue (global CLAUDE.md): whole-repo lint is a heavy run — serialize machine-wide. Rerun as: ~/.claude/hooks/typecheck-queue.sh <your command> with run_in_background: true. Compound (&& or ;) → ONE quoted arg. Report queued, read task output for the result."
  exit 0
fi

# --- build / bundle / test-suite gate (2026-08-11) ---
# Same CPU+RAM class as typecheck; these slipped the gate and raced queued
# typechecks. Scoped single-file test runs stay free (a path arg = scoped).
is_heavy_build() {
  local hit="" t
  # pm script: `yarn build`, `yarn build:web`, `npm run test`, `yarn test:unit`.
  # Runner required here so the `test` shell builtin (`test -f x`) stays free.
  printf '%s' "$CMD_SCAN" | grep -qE '(yarn|npm|pnpm|bun|turbo)([[:space:]]+run)?[[:space:]]+([a-z-]+:)?(build|test)[:a-z-]*([[:space:]]|$)' && hit=1
  # binaries, bare or behind any runner (`npx vitest run`, node_modules/.bin/jest)
  printf '%s' "$CMD_SCAN" | grep -qE '(^|[;&|/[:space:]])(xcodebuild|gradlew?|jest|vitest|mocha|webpack|rollup)([[:space:]]|$)' && hit=1
  printf '%s' "$CMD_SCAN" | grep -qE '(^|[;&|/[:space:]])((next|vite)[[:space:]]+build|expo[[:space:]]+(prebuild|export|run(:[a-z]+)?)|playwright[[:space:]]+test|cypress[[:space:]]+run|cargo[[:space:]]+(build|test)|pod[[:space:]]+install)([[:space:]]|$)' && hit=1
  # dependency install: native rebuild + heavy IO, same class
  printf '%s' "$CMD_SCAN" | grep -qE '(^|[;&|][[:space:]]*)(yarn[[:space:]]*($|[;&|])|(yarn|pnpm|bun)[[:space:]]+(install|add|remove|up(grade)?)([[:space:]]|$)|npm[[:space:]]+(ci|install)([[:space:]]|$))' && hit=1
  [ -n "$hit" ] || return 1
  # a path/file arg means one target, not the whole repo → light, let it through
  for t in $(printf '%s' "$CMD_NORM" | sed -nE 's/.*(build|test|jest|vitest)[:a-z-]*[[:space:]]+(.*)/\2/p'); do
    case "$t" in */*|*.ts|*.tsx|*.js|*.jsx|*.mjs|*.json) return 1 ;; esac
  done
  return 0
}
if is_heavy_build; then
  printf '%s' "$CMD" | grep -q 'typecheck-queue\.sh' && exit 0
  deny "Heavy queue (global CLAUDE.md): build/bundle/test-suite is a heavy run — serialize machine-wide. Rerun as: ~/.claude/hooks/typecheck-queue.sh <your command> with run_in_background: true. Compound (&& or ;) → ONE quoted arg. Report queued, read task output for the result."
  exit 0
fi

# does this command spawn a typecheck? Command-position only — `grep typecheck`
# / `echo "typecheck done"` must not trigger. Covers bare tsc, path tsc
# (node_modules/.bin/tsc), and pm runners (yarn/npm/pnpm/bun/npx/turbo).
printf '%s' "$CMD_SCAN" | grep -qE '(^|[;&|][[:space:]]*)([^;&|[:space:]]*/)?tsc([[:space:]]|$)|(yarn|npm|pnpm|bun|npx|turbo)([[:space:]]+run)?[[:space:]]+(tsc([^a-zA-Z]|$)|[^;&|]*type-?check)' || exit 0

# hard block: husky pre-commit already typechecks → commit covers it
if ! printf '%s' "$CMD" | grep -q 'TYPECHECK_FORCE=1' && husky_typechecks; then
  deny "Typecheck BLOCKED (global CLAUDE.md): $ROOT husky pre-commit typechecks on commit — do NOT run typecheck, proceed straight to commit (commit itself routes through the commit queue). Genuinely needed (type-error debugging / user explicitly asked) → rerun as: TYPECHECK_FORCE=1 ~/.claude/hooks/typecheck-queue.sh <your command> (a passing full \`yarn typecheck\` at repo root stamps the tree → the next commit on the same tree skips husky typecheck + queue)"
  exit 0
fi

# allowed, already routed through the serializer wrapper → pass
printf '%s' "$CMD" | grep -q 'typecheck-queue\.sh' && exit 0

# allowed but must serialize via wrapper (machine-wide atomic lock)
deny "Typecheck Queue (global CLAUDE.md): rerun serialized — ~/.claude/hooks/typecheck-queue.sh <your command> — with run_in_background (may wait for another typecheck to finish). Tell user it is queued if it does not start immediately."
exit 0
