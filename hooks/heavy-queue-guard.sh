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

deny() {
  jq -cn --arg r "$1" \
    '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:"deny",permissionDecisionReason:$r}}'
}

# process mgmt (pkill/pgrep/kill, whole command only) → allow
printf '%s' "$CMD" | grep -qE '^[[:space:]]*(pkill|pgrep|kill)[[:space:]][^;&|]*$' && exit 0

. "$HOME/.claude/hooks/hook-lib.sh"
CMD_NORM=$(normalize_cmd "$CMD")

ROOT=$(git -C "$(printf '%s' "$IN" | jq -r '.cwd // "."')" rev-parse --show-toplevel 2>/dev/null)
husky_typechecks() {
  [ -n "$ROOT" ] && grep -qE 'tsc|type-?check' "$ROOT/.husky/pre-commit" 2>/dev/null
}

# --- commit gate: husky typecheck inside commit is the heavy task ---
if printf '%s' "$CMD_NORM" | grep -qE "$GIT_COMMIT_RE" \
   && ! printf '%s' "$CMD" | grep -q -- '--no-verify' && husky_typechecks; then
  if printf '%s' "$CMD" | grep -q 'typecheck-queue\.sh'; then
    BG=$(printf '%s' "$IN" | jq -r '.tool_input.run_in_background // false')
    if [ "$BG" != "true" ]; then
      deny "Commit queue: rerun SAME command with run_in_background: true (queue wait + husky typecheck exceed foreground timeout; a timeout kill wastes the whole run). Report commit as queued to user, then read the task output for the commit result."
      exit 0
    fi
    exit 0
  fi
  deny "Commit queue (global CLAUDE.md): husky pre-commit runs typecheck — serialize machine-wide (parallel chats). Rerun as: ~/.claude/hooks/typecheck-queue.sh <your full command> with run_in_background: true. Compound command (&& or ;) → pass it as ONE quoted arg: ~/.claude/hooks/typecheck-queue.sh 'git add ... && git commit ...'. Wrapper waits for running typechecks/commits, then runs yours; report queued, read task output for result."
  exit 0
fi

# --- whole-repo lint gate: heavy like typecheck, must serialize ---
# Scoped lint (`eslint src/foo.ts`) is light → passes. Full-repo lint (pm
# `lint` script, or bare `eslint` with no path / `.`) goes through the queue.
is_full_lint() {
  printf '%s' "$CMD_NORM" | grep -qE '(yarn|npm|pnpm|bun|npx|turbo)([[:space:]]+run)?[[:space:]]+([a-z:-]+:)?lint([^a-zA-Z]|$)' && return 0
  # runner prefix (`npx eslint .`, `yarn eslint .`) still means eslint runs
  local bare
  bare=$(printf '%s' "$CMD_NORM" | sed -E 's/(^|[;&|][[:space:]]*)(npx|yarn|npm[[:space:]]+exec|pnpm|bun|bunx|[a-z]+[[:space:]]+dlx)[[:space:]]+/\1/g')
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

# does this command spawn a typecheck? Command-position only — `grep typecheck`
# / `echo "typecheck done"` must not trigger. Covers bare tsc, path tsc
# (node_modules/.bin/tsc), and pm runners (yarn/npm/pnpm/bun/npx/turbo).
printf '%s' "$CMD_NORM" | grep -qE '(^|[;&|][[:space:]]*)([^;&|[:space:]]*/)?tsc([[:space:]]|$)|(yarn|npm|pnpm|bun|npx|turbo)([[:space:]]+run)?[[:space:]]+(tsc([^a-zA-Z]|$)|[^;&|]*type-?check)' || exit 0

# hard block: husky pre-commit already typechecks → commit covers it
if ! printf '%s' "$CMD" | grep -q 'TYPECHECK_FORCE=1' && husky_typechecks; then
  deny "Typecheck BLOCKED (global CLAUDE.md): $ROOT husky pre-commit typechecks on commit — do NOT run typecheck, proceed straight to commit (commit itself routes through the commit queue). Genuinely needed (type-error debugging / user explicitly asked) → rerun as: TYPECHECK_FORCE=1 ~/.claude/hooks/typecheck-queue.sh <your command>"
  exit 0
fi

# allowed, already routed through the serializer wrapper → pass
printf '%s' "$CMD" | grep -q 'typecheck-queue\.sh' && exit 0

# allowed but must serialize via wrapper (machine-wide atomic lock)
deny "Typecheck Queue (global CLAUDE.md): rerun serialized — ~/.claude/hooks/typecheck-queue.sh <your command> — with run_in_background (may wait for another typecheck to finish). Tell user it is queued if it does not start immediately."
exit 0
