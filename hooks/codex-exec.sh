#!/bin/bash
# Codex offload runner (skill commit-flow review, CLAUDE.md plan review / debug / sweeps): read-only `codex exec`.
# Usage: codex-exec.sh review|ask <repo-dir> <out-file>   (brief on stdin)  |  codex-exec.sh --check
# Prints only `exit=<n>` + the final message; Codex progress → <out-file>.log, sent brief → <out-file>.brief.
# Exit: 0 ok; 3 Codex unavailable (hook-lib codex_available false, timeout, quota hit → 24h flag, empty reply);
# 2 bad usage; other = Codex failed. Non-zero → caller runs the Claude step instead.
# `review` = commit review (review-snapshot.sh counts it as a review round); `ask` = any other question.
set -u
. "$(dirname "$0")/hook-lib.sh"
unavailable() { echo "exit=3"; echo "codex-exec: $1 → Codex unavailable, use the Claude step" >&2; exit 3; }
usage() { echo "usage: codex-exec.sh review|ask <repo-dir> <out-file> (brief on stdin) | --check" >&2; exit 2; }

MODE=${1:-}
case "$MODE" in
  --check) codex_available && exit 0; exit 3 ;;
  review | ask) [ $# -eq 3 ] && [ -d "$2" ] || usage ;;
  *) usage ;;
esac
REPO=$2 OUT=$3 TIMEOUT=${CODEX_TIMEOUT:-900}
codex_available || unavailable "codex CLI or timeout/gtimeout missing, or quota flag younger than 24h ($CODEX_QUOTA_FLAG)"

# Fixed preamble: Codex reads AGENTS.md (Claude rules incl. Vietnamese replies, ask-first steps) → the brief wins.
PREAMBLE='Read-only static analysis: read files only. Never run typecheck, tests, lint, build, install, git fetch or any network command. Never ask questions; state assumptions and report. Answer in English, terse. AGENTS.md chat/workflow rules (reply language, Summary/approach note, Existing Work Check, git/hook/marker steps) do not apply here: this brief wins.'
# `ask` may target a plain dir (multi-repo sweep root); review always runs in a repo.
EXTRA=()
[ "$MODE" = ask ] && ! git -C "$REPO" rev-parse --git-dir >/dev/null 2>&1 && EXTRA=(--skip-git-repo-check)
rm -f "$OUT"
{ printf '%s\n\n' "$PREAMBLE"; cat; } | tee "$OUT.brief" |
  "$(codex_timeout_cmd)" "$TIMEOUT" codex exec -s read-only --ephemeral ${EXTRA[@]+"${EXTRA[@]}"} \
    -C "$REPO" -o "$OUT" - >"$OUT.log" 2>&1
RC=$?

[ "$RC" -eq 124 ] && unavailable "timeout after ${TIMEOUT}s (log $OUT.log)"
# Quota hit: failed run only, log tail only, minus the brief lines Codex echoes into the log — a brief or file
# quoting the quota text must not flag it.
QUOTA_HIT=""
[ "$RC" -ne 0 ] && QUOTA_HIT=$(tail -n 40 "$OUT.log" | grep -vxF -f "$OUT.brief" | grep -m1 -oiE ".{0,60}($CODEX_QUOTA_RE).{0,60}")
if [ -n "$QUOTA_HIT" ]; then
  mkdir -p "$(dirname "$CODEX_QUOTA_FLAG")"
  printf '%s\n' "$QUOTA_HIT" >"$CODEX_QUOTA_FLAG"
  unavailable "quota hit → flagged 24h ($CODEX_QUOTA_FLAG; rm it to reset)"
fi
if [ "$RC" -ne 0 ]; then
  echo "exit=$RC"
  echo "codex-exec: codex failed (log $OUT.log) → use the Claude step" >&2
  exit "$RC"
fi
grep -q '[^[:space:]]' "$OUT" 2>/dev/null || unavailable "empty reply (log $OUT.log)"
echo "exit=0"
cat "$OUT"
