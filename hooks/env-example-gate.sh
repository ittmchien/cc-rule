#!/bin/bash
# PreToolUse hook (Bash git commit): core.md Code Quality "New env var → update .env.example same task".
# Env names ADDED by the staged diff (process.env.X, process.env["X"], import.meta.env.X, Deno.env.get("X"),
# code files only) must appear in some .env.example* of the repo (staged content). Repo with no .env.example*
# → skipped; merge commits exempt; one-shot skip marker like i18n-parity-gate.
# ponytail: textual match — the name may sit in ANY .env.example* (monorepo: another app's file passes) and in
# a comment; commit -a / pathspec commits are unseen (staged diff only); dynamic keys (process.env[name]) missed.
set -u
IN=$(cat)
CMD=$(printf '%s' "$IN" | jq -r '.tool_input.command // empty')
[ -z "$CMD" ] && exit 0
. "$(dirname "$0")/hook-lib.sh"
is_git_commit "$CMD" || exit 0
CWD=$(printf '%s' "$IN" | jq -r '.cwd // empty')
[ -z "$CWD" ] && exit 0
. "$(dirname "$0")/gate-lib.sh"
[ "$IN_SCOPE" -eq 0 ] && exit 0
is_merging "$TARGET_DIR" && exit 0
SID=$(printf '%s' "$IN" | jq -r '.session_id // "nosession"')
MARK="/tmp/claude-env-ok-$SID"

cd "$REPO_ROOT" || exit 0
EXAMPLES=$(git ls-files -c | grep -E '(^|/)\.env\.example[^/]*$')
[ -n "$EXAMPLES" ] || exit 0

# Provided by the runtime/OS/framework/platform, never configured in .env.example.
BUILTIN_RE='^(NODE_ENV|CI|MODE|DEV|PROD|SSR|BASE_URL|NEXT_RUNTIME|NEXT_PHASE|VERCEL|VERCEL_ENV|VERCEL_URL|JEST_WORKER_ID|VITEST|HOME|PATH|PWD|USER|SHELL|TERM|TZ|HOSTNAME|LANG)$|^npm_'
ENV_RE='process\.env\.[A-Z_][A-Z0-9_]*|process\.env\[["'\''][A-Za-z_][A-Za-z0-9_]*["'\'']\]|import\.meta\.env\.[A-Z_][A-Z0-9_]*|Deno\.env\.get\(["'\''][A-Za-z_][A-Za-z0-9_]*["'\'']\)'

# "<name> <first file>" per distinct env name added in code files.
ADDED=$(git diff --cached -U0 --no-color 2>/dev/null | CODE_RE="$CODE_FILE_RE" ENV_RE="$ENV_RE" awk '
  /^\+\+\+ /{f=substr($0,7); code=(f ~ ENVIRON["CODE_RE"]); next}
  /^\+/ && code { s=$0
    while (match(s, ENVIRON["ENV_RE"])) {
      t=substr(s, RSTART, RLENGTH); s=substr(s, RSTART+RLENGTH)
      n=split(t, p, /[^A-Za-z0-9_]+/); t=(p[n] != "" ? p[n] : p[n-1])
      if (!(t in seen)) { seen[t]=1; print t, f } } }')

DOCUMENTED=$(while read -r f; do git show ":$f" 2>/dev/null; done <<< "$EXAMPLES")
MISSING=""
while read -r name file; do
  [ -n "$name" ] || continue
  grep -qE "$BUILTIN_RE" <<< "$name" && continue
  grep -qwF -- "$name" <<< "$DOCUMENTED" || MISSING+="$name ($file), "
done <<< "$ADDED"
[ -n "$MISSING" ] || exit 0
marker_fresh "$MARK" && { rm -f "$MARK"; exit 0; } # one-shot, TTL (hook-lib)

pretool_decision deny "core.md Code Quality: new env var(s) in this commit are missing from .env.example — ${MISSING%, }. Not a secret / unreleased-feature flag → drop the env, use a constant or existing config. Else add each to the matching file ($(paste -sd' ' - <<< "$EXAMPLES")) with a placeholder value, stage it, retry. Not a configurable var (false positive) and the user OKs skipping → touch $MARK (one commit)."
