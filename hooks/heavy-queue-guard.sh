#!/bin/bash
# PreToolUse hook (Bash): Typecheck Queue rule (global CLAUDE.md).
# Hard block: repo whose husky pre-commit already typechecks → deny ALL
# typecheck runs, wrapper-routed included — commit covers it, go straight to
# commit. TYPECHECK_FORCE=1 escapes. Repos without pre-commit typecheck:
# typechecks must serialize via typecheck-queue.sh (machine-wide lock).
# v3 2026-07-17: git commit in husky-typecheck repos now also gated — the
# commit's own husky typecheck IS the heavy task; parallel chats committing
# at once stampeded typechecks (observed live). Commits serialize through
# typecheck-queue.sh with timeout >= 600000 (10min) from the first attempt
# so a mid-typecheck Bash timeout doesn't kill and rerun the work.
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

# Normalize: strip ALL quotes (dodges + single-arg wrapper payloads like
# 'git commit …' must still land in command position); drop wrapper path so
# its payload sits in command position for detection below.
CMD_NORM=$(printf '%s' "$CMD" | sed "s/['\"]//g; s/[^[:space:];&|]*typecheck-queue\.sh/;/g")

ROOT=$(git -C "$(printf '%s' "$IN" | jq -r '.cwd // "."')" rev-parse --show-toplevel 2>/dev/null)
husky_typechecks() {
  [ -n "$ROOT" ] && grep -qE 'tsc|type-?check' "$ROOT/.husky/pre-commit" 2>/dev/null
}

# --- commit gate: husky typecheck inside commit is the heavy task ---
if printf '%s' "$CMD_NORM" | grep -qE '(^|[;&|][[:space:]]*)git([[:space:]]+-C[[:space:]]+[^[:space:]]+)?[[:space:]]+commit([[:space:]]|$)' \
   && ! printf '%s' "$CMD" | grep -q -- '--no-verify' && husky_typechecks; then
  if printf '%s' "$CMD" | grep -q 'typecheck-queue\.sh'; then
    # wrapped → must run in background: queue wait + husky typecheck exceed
    # any foreground timeout, and a timeout kill wastes the whole run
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
