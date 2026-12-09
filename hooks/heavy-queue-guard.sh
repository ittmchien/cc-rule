#!/bin/bash
# PreToolUse hook (Bash): Heavy Run Queue rule (global CLAUDE.md). Heavy runs
# must serialize machine-wide through typecheck-queue.sh (atomic lock):
#   - typecheck, unless husky pre-commit already does it → then it's a hard
#     block (commit covers it); TYPECHECK_FORCE=1 escapes
#   - whole-repo lint (scoped `eslint <path>` stays free)
#   - git commit in a husky-typecheck repo (v3 2026-07-17: the husky typecheck
#     IS the heavy task; parallel chats stampeded it). Background required —
#     a foreground timeout kill would waste the whole run. Fresh typecheck stamp
#     (husky skips typecheck) → plain foreground commit allowed.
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
# Scan form for lint/build/typecheck detection: CMD_NORM (quoted search patterns
# already blanked) minus `turbo … --dry` segments (hash only, no run).
CMD_SCAN=$(printf '%s' "$CMD_NORM" | sed -E 's/[^;&|]*turbo[^;&|]*[[:space:]]--dry[^;&|]*//g')
# Spawns a typecheck? Command-position only — `grep typecheck` / `echo "typecheck done"` must not
# trigger. Covers bare tsc, path tsc (node_modules/.bin/tsc), and pm runners (yarn/npm/pnpm/bun/npx/turbo).
TC_RE='(^|[;&|][[:space:]]*)([^;&|[:space:]]*/)?tsc([[:space:]]|$)|(yarn|npm|pnpm|bun|npx|turbo)([[:space:]]+run)?[[:space:]]+(tsc([^a-zA-Z]|$)|[^;&|]*type-?check)'
# Any test run (pm test script or runner binary); scoped vs suite decided by has_target_arg.
TEST_RE='(yarn|npm|pnpm|bun|turbo)([[:space:]]+run)?[[:space:]]+([a-z-]+:)?test[:a-z-]*([[:space:]]|$)|(^|[;&|/[:space:]])(jest|vitest|mocha|playwright[[:space:]]+test|cypress[[:space:]]+run|cargo[[:space:]]+test)([[:space:]]|$)'
# A path/file arg after build/test/jest/vitest = one target, not the whole repo → light.
has_target_arg() {
  local t
  for t in $(printf '%s' "$CMD_NORM" | sed -nE 's/.*(build|test|jest|vitest)[:a-z-]*[[:space:]]+(.*)/\2/p'); do
    case "$t" in */*|*.ts|*.tsx|*.js|*.jsx|*.mjs|*.json) return 0 ;; esac
  done
  return 1
}

# --- delegated work: typecheck + test suites run ONCE by the main loop after every agent finished ---
# (user rule 2026-10-20: per-agent runs repeat the same heavy check N times). Scoped single-file test
# stays free (debug repro). TDD agents exempt — red/green runs are their job.
if is_subagent "$IN"; then
  case "$(printf '%s' "$IN" | jq -r '.agent_type // empty')" in tdd-tester | tdd-coder) ;; *)
    if printf '%s' "$CMD_SCAN" | grep -qE "$TC_RE" ||
       { printf '%s' "$CMD_SCAN" | grep -qE "$TEST_RE" && ! has_target_arg; }; then
      deny "Subagent: do NOT run typecheck or a test suite (global CLAUDE.md Completion Check) — the main loop runs them ONCE after all agents finish. A single test file (path arg) is fine. Finish your edits, then say in your report: typecheck/test suite not run, left to main."
      exit 0
    fi
    ;;
  esac
# --- main loop: typecheck / test suites only inside a commit/push flow (user rule 2026-10-20: self-started
# checks cost minutes of waiting each turn). Flag = commit-type skill loaded, flow not landed (skill-trigger-gate);
# user asked for a check THIS message → one-shot check-ok marker.
elif printf '%s' "$CMD_SCAN" | grep -qE "$TC_RE" ||
     { printf '%s' "$CMD_SCAN" | grep -qE "$TEST_RE" && ! has_target_arg; }; then
  SID=$(printf '%s' "$IN" | jq -r '.session_id // "nosession"')
  CHECK_OK="/tmp/claude-check-ok-$SID"
  # flag active = commit-type skill loaded and its flow not yet landed/aged out (hook-lib)
  if ! commit_turn_active "$SID"; then
    if marker_fresh "$CHECK_OK"; then # one-shot, TTL (hook-lib)
      rm -f "$CHECK_OK"
    else
      deny "Typecheck/test suite runs ONLY in a commit/push flow (global CLAUDE.md Heavy Run Queue) — not on your own initiative. Skip it; the commit flow runs it (single test file with a path arg stays free). User explicitly asked for this check THIS message → touch $CHECK_OK (own call), retry."
      exit 0
    fi
  fi
fi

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
# HUSKY=0 = husky v9 skips every hook → no typecheck, like --no-verify
HUSKY_OFF=""
printf '%s' "$CMD" | grep -qE '(^|[[:space:];&|(])HUSKY=0[[:space:]]' && HUSKY_OFF=1
HOOKS_OFF="$HUSKY_OFF"
printf '%s' "$CMD" | grep -q -- '--no-verify' && HOOKS_OFF=1
GD=""
[ -n "$ROOT" ] && GD=$(git -C "$ROOT" rev-parse --absolute-git-dir 2>/dev/null)
CONT_RE="(^|[;&|(][[:space:]]*)${GIT_SUB}(cherry-pick|revert|merge)[[:space:]]+--continue"
TC_DUE="$GD/claude-typecheck-due"

# --- batch gates (CLAUDE.md Heavy Run Queue): picks/reverts/HUSKY=0 commits
# land untypechecked → mark typecheck due; push waits for ONE passing typecheck
# (fresh stamp). HUSKY=0 also drops lint-staged → it runs in the same command.
if husky_typechecks && [ -n "$GD" ]; then
  if [ -n "$HUSKY_OFF" ] && printf '%s' "$CMD_NORM" | grep -qE "$GIT_COMMIT_RE|$CONT_RE"; then
    if grep -q 'lint-staged' "$ROOT/.husky/pre-commit" 2>/dev/null && ! printf '%s' "$CMD_NORM" | grep -q 'lint-staged'; then
      deny "Hooks off (global CLAUDE.md Heavy Run Queue): HUSKY=0 skips lint-staged too — run it on the staged files first, same command: \`npx lint-staged && HUSKY=0 <your git command>\`."
      exit 0
    fi
    touch "$TC_DUE"
  fi
  printf '%s' "$CMD_NORM" | grep -qE "(^|[;&|(][[:space:]]*)${GIT_SUB}(cherry-pick|revert)[[:space:]]+[^-;&|[:space:]]" && touch "$TC_DUE"
  if [ -f "$TC_DUE" ] && printf '%s' "$CMD_NORM" | grep -qE "(^|[;&|(][[:space:]]*)${GIT_SUB}push([[:space:]]|$)"; then
    # ponytail: stamp covers the worktree (HEAD + uncommitted) — clean tree before push = exact
    if typecheck_fresh "$ROOT"; then # DRY: stamp check shared with the commit gate + next-server-gate
      rm -f "$TC_DUE"
    else
      deny "Push blocked (global CLAUDE.md Heavy Run Queue): commits made with hooks off (cherry-pick/revert/HUSKY=0) are not typechecked. Run ONE \`TYPECHECK_FORCE=1 ~/.claude/hooks/typecheck-queue.sh 'yarn typecheck'\` at the repo root with run_in_background; pass → push. User OK'd pushing without it → rm $TC_DUE"
      exit 0
    fi
  fi
fi

# --- cherry-pick/revert gate: a conflict-resolved pick commits through husky →
# full typecheck PER pick (clean picks run no hook). Hooks off while picking,
# ONE typecheck after the last pick (CLAUDE.md Heavy Run Queue).
if [ -z "$HOOKS_OFF" ] && husky_typechecks; then
  if printf '%s' "$CMD_NORM" | grep -qE "(^|[;&|(][[:space:]]*)${GIT_SUB}(cherry-pick|revert)[[:space:]]+--continue" \
     || { printf '%s' "$CMD_NORM" | grep -qE "$GIT_COMMIT_RE" \
          && { [ -f "$GD/CHERRY_PICK_HEAD" ] || [ -f "$GD/REVERT_HEAD" ]; }; }; then
    deny "Cherry-pick (global CLAUDE.md Heavy Run Queue): resolved pick commits through husky = full typecheck per pick. Continue with hooks off: \`npx lint-staged && HUSKY=0 git cherry-pick --continue\` (revert: same with \`git revert --continue\`). After the LAST pick: ONE \`TYPECHECK_FORCE=1 ~/.claude/hooks/typecheck-queue.sh 'yarn typecheck'\` with run_in_background (pass stamps the tree)."
    exit 0
  fi
  # merge --continue = husky commit that slipped the commit queue (not a `commit` word)
  if printf '%s' "$CMD_NORM" | grep -qE "(^|[;&|(][[:space:]]*)${GIT_SUB}merge[[:space:]]+--continue"; then
    deny "Merge conclude (global CLAUDE.md Heavy Run Queue): \`git merge --continue\` runs husky typecheck outside the commit queue. Single merge → ~/.claude/hooks/typecheck-queue.sh 'git commit --no-edit' with run_in_background. Batch (several merges/picks before one push) → \`npx lint-staged && HUSKY=0 git commit --no-edit\`, ONE typecheck after the last op."
    exit 0
  fi
fi

# --- commit gate: husky typecheck inside commit is the heavy task ---
if printf '%s' "$CMD_NORM" | grep -qE "$GIT_COMMIT_RE" \
   && [ -z "$HOOKS_OFF" ] && husky_typechecks; then
  # Merge changing package.json/lockfile → commit needs `deps-install.sh &&`/`<pm> install &&` first
  # (stale node_modules → TS2307), unless pm state file newer than merge or deps stamp fresh.
  GITDIR=$(git -C "$ROOT" rev-parse --absolute-git-dir 2>/dev/null)
  DEPS_SH="$HOME/.claude/hooks/deps-install.sh"
  if [ -n "$GITDIR" ] && [ -f "$GITDIR/MERGE_HEAD" ] \
     && [ -n "$(cd "$ROOT" && "$DEPS_SH" pm)" ] \
     && ! { DEPS_STATE=$(cd "$ROOT" && "$DEPS_SH" state); [ -n "$DEPS_STATE" ] && [ "$DEPS_STATE" -nt "$GITDIR/MERGE_HEAD" ]; } \
     && git -C "$ROOT" diff --cached --name-only HEAD 2>/dev/null | grep -qE '(^|/)(package\.json|yarn\.lock|pnpm-lock\.yaml|package-lock\.json|bun\.lockb?)$' \
     && ! (cd "$ROOT" && "$DEPS_SH" fresh) \
     && ! printf '%s' "$CMD_NORM" | grep -qE '(^|[;&|][[:space:]]*)(yarn([[:space:]]+install[^;&|]*)?|(pnpm|npm|bun)[[:space:]]+(install|ci)[^;&|]*|[^;&|[:space:]]*deps-install\.sh)[[:space:]]*&&.*git([[:space:]]+-C[[:space:]]+[^[:space:]]+)?[[:space:]]+commit([[:space:]]|$)'; then
    deny "Merge deps (skill merge-branch): this merge changes package.json/lockfile — husky typecheck would run against stale node_modules (TS2307). Install first, same queue slot: ~/.claude/hooks/typecheck-queue.sh '~/.claude/hooks/deps-install.sh && git commit --no-edit' with run_in_background: true (keep your own commit flags if any)."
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
  # Stamped tree: husky's yarn shim skips typecheck, only lint-staged runs → plain foreground commit, no queue.
  # Falls through to the remaining gates (a chained `deps-install.sh &&` still queues as a heavy build).
  # ponytail: no restamp after a foreground commit — lint-staged fixes re-queue the next group's commit.
  if ! typecheck_fresh "$ROOT"; then
    deny "Commit queue (global CLAUDE.md): husky pre-commit runs typecheck — serialize machine-wide (parallel chats). Rerun as: ~/.claude/hooks/typecheck-queue.sh <your full command> with run_in_background: true. Compound command (&& or ;) → pass it as ONE quoted arg, e.g. ~/.claude/hooks/typecheck-queue.sh '~/.claude/hooks/deps-install.sh && git commit ...' (git add stays its own call BEFORE the wrapper — add+commit chains are denied). Wrapper waits for running typechecks/commits, then runs yours; report queued, read task output for result."
    exit 0
  fi
fi

# --- whole-repo lint gate: heavy like typecheck, must serialize ---
# Scoped lint (`eslint src/foo.ts`) is light → passes. Full-repo lint (pm
# `lint` script, or bare `eslint` with no path / `.`) goes through the queue.
is_full_lint() {
  # `lint-staged` = staged files only → light (`-` excluded after lint)
  printf '%s' "$CMD_SCAN" | grep -qE '(yarn|npm|pnpm|bun|npx|turbo)([[:space:]]+run)?[[:space:]]+([a-z:-]+:)?lint([^a-zA-Z-]|$)' && return 0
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
  local hit=""
  # pm script: `yarn build`, `yarn build:web`, `npm run test`, `yarn test:unit`.
  # Runner required here so the `test` shell builtin (`test -f x`) stays free.
  printf '%s' "$CMD_SCAN" | grep -qE '(yarn|npm|pnpm|bun|turbo)([[:space:]]+run)?[[:space:]]+([a-z-]+:)?(build|test)[:a-z-]*([[:space:]]|$)' && hit=1
  # binaries, bare or behind any runner (`npx vitest run`, node_modules/.bin/jest)
  printf '%s' "$CMD_SCAN" | grep -qE '(^|[;&|/[:space:]])(xcodebuild|gradlew?|jest|vitest|mocha|webpack|rollup)([[:space:]]|$)' && hit=1
  printf '%s' "$CMD_SCAN" | grep -qE '(^|[;&|/[:space:]])((next|vite)[[:space:]]+build|expo[[:space:]]+(prebuild|export|run(:[a-z]+)?)|playwright[[:space:]]+test|cypress[[:space:]]+run|cargo[[:space:]]+(build|test)|pod[[:space:]]+install)([[:space:]]|$)' && hit=1
  # dependency install: native rebuild + heavy IO, same class
  printf '%s' "$CMD_SCAN" | grep -qE '(^|[;&|][[:space:]]*)(yarn[[:space:]]*($|[;&|])|(yarn|pnpm|bun)[[:space:]]+(install|add|remove|up(grade)?)([[:space:]]|$)|npm[[:space:]]+(ci|install)([[:space:]]|$))' && hit=1
  # deps-install.sh may run `<pm> install` (`fresh`/`pm`/`state` = check only, light);
  # command position only — `bash -n …/deps-install.sh` / `cat` stay free
  printf '%s' "$CMD_SCAN" | grep -qE '(^|[;&|][[:space:]]*)([^;&|[:space:]]*/)?deps-install\.sh[[:space:]]*($|[;&|])' && hit=1
  [ -n "$hit" ] || return 1
  # a path/file arg means one target, not the whole repo → light, let it through
  ! has_target_arg
}
if is_heavy_build; then
  printf '%s' "$CMD" | grep -q 'typecheck-queue\.sh' && exit 0
  deny "Heavy queue (global CLAUDE.md): build/bundle/test-suite is a heavy run — serialize machine-wide. Rerun as: ~/.claude/hooks/typecheck-queue.sh <your command> with run_in_background: true. Compound (&& or ;) → ONE quoted arg. Report queued, read task output for the result."
  exit 0
fi

# does this command spawn a typecheck? (TC_RE above)
printf '%s' "$CMD_SCAN" | grep -qE "$TC_RE" || exit 0

# hard block: husky pre-commit already typechecks → commit covers it
if ! printf '%s' "$CMD" | grep -q 'TYPECHECK_FORCE=1' && husky_typechecks; then
  # deny hints name the repo's own script runner (yarn fallback inside deps-install.sh)
  RUN=$(cd "$ROOT" && "$HOME/.claude/hooks/deps-install.sh" run)
  # commit-flow turn: its checks slot IS the wanted typecheck (stamps tree → husky skips) → ask for the force flag
  if ! is_subagent "$IN" && commit_turn_active "$(printf '%s' "$IN" | jq -r '.session_id // "nosession"')"; then
    deny "Typecheck in commit flow (skill commit-flow checks slot): $ROOT husky pre-commit typechecks, so this run needs the force flag. Rerun as: TYPECHECK_FORCE=1 ~/.claude/hooks/typecheck-queue.sh '~/.claude/hooks/deps-install.sh && $RUN typecheck && <tests>' (<tests> = tests related to the changed files, skill commit-flow) at the repo root with run_in_background: true (pass stamps the tree → the commit skips husky typecheck + queue)."
    exit 0
  fi
  deny "Typecheck BLOCKED (global CLAUDE.md): $ROOT husky pre-commit typechecks on commit — do NOT run typecheck, proceed straight to commit (commit itself routes through the commit queue). Genuinely needed (type-error debugging / user explicitly asked) → rerun as: TYPECHECK_FORCE=1 ~/.claude/hooks/typecheck-queue.sh <your command> (a passing full \`$RUN typecheck\` at repo root stamps the tree → the next commit on the same tree skips husky typecheck + queue)"
  exit 0
fi

# allowed, already routed through the serializer wrapper → pass
printf '%s' "$CMD" | grep -q 'typecheck-queue\.sh' && exit 0

# allowed but must serialize via wrapper (machine-wide atomic lock)
deny "Heavy Run Queue (global CLAUDE.md): rerun serialized — ~/.claude/hooks/typecheck-queue.sh <your command> — with run_in_background (may wait for another typecheck to finish). Tell user it is queued if it does not start immediately."
exit 0
