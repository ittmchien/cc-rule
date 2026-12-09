#!/bin/bash
# Local offload runner: headless `claude --bare -p` on the j97 Gemini gateway → no Claude sub quota.
# Usage: local-exec.sh review|ask <dir> <out-file> (brief on stdin) | --check
# Prints `exit=<n>` + reply; stderr → <out-file>.log, sent brief → <out-file>.brief.
# Exit: 0 ok; 3 unavailable (no claude/timeout/DEVTIFY_API_KEY, timeout, empty reply); 2 bad usage; other = failed.
# `review` = commit review round (review-snapshot.sh counts it; `git diff HEAD` appended); `ask` = anything else.
set -u
unavailable() { echo "exit=3"; echo "local-exec: $1 → local offload unavailable, use the Claude step" >&2; exit 3; }
usage() { echo "usage: local-exec.sh review|ask <dir> <out-file> (brief on stdin) | --check" >&2; exit 2; }
timeout_cmd() { command -v timeout 2>/dev/null || command -v gtimeout 2>/dev/null; }
available() { command -v claude >/dev/null 2>&1 && timeout_cmd >/dev/null && [ -n "${DEVTIFY_API_KEY:-}" ]; }
# Gateway quota exhausted → marker holds today's date; offload skipped (exit 3) till the date changes, then retried.
QUOTA_MARK=${LOCAL_QUOTA_MARK:-$HOME/.claude/hooks/state/local-exec/quota-exhausted}
TODAY=$(date +%F)
# Stale marker (earlier date) → deleted on read, so the gateway is retried and no file lingers.
quota_out_today() {
  [ -f "$QUOTA_MARK" ] || return 1
  [ "$(cat "$QUOTA_MARK")" = "$TODAY" ] && return 0
  rm -f "$QUOTA_MARK"; return 1
}

MODE=${1:-}
case "$MODE" in
  --check) available && ! quota_out_today && exit 0; exit 3 ;;
  review | ask) [ $# -eq 3 ] && [ -d "$2" ] && [ -n "$3" ] || usage ;;
  *) usage ;;
esac
DIR=$2 OUT=$3 TIMEOUT=${LOCAL_TIMEOUT:-900}
available || unavailable "claude CLI, timeout/gtimeout or DEVTIFY_API_KEY missing"
quota_out_today && unavailable "gateway quota exhausted today ($QUOTA_MARK)"

# Read/Grep/Glob only: in -p mode a Bash allowlist still let other commands run (tested) → runner feeds git data.
# Diff unfenced: diffs can hold ```.
PREAMBLE='Read-only static analysis: use Read/Grep/Glob only. Never ask questions; state assumptions and report. Answer in English, terse.'
rm -f "$OUT"
{
  printf '%s\n\n' "$PREAMBLE"
  cat
  if [ "$MODE" = review ]; then printf '\n\n## Pending diff (git diff HEAD)\n\n'; git -C "$DIR" diff HEAD; fi
} >"$OUT.brief"
# Redirects outside the subshell: a relative <out-file> resolves against the caller's cwd, not <dir>.
(cd "$DIR" && env -u ANTHROPIC_AUTH_TOKEN ANTHROPIC_BASE_URL="https://j97.devtify.com/gw" \
  ANTHROPIC_API_KEY="$DEVTIFY_API_KEY" "$(timeout_cmd)" "$TIMEOUT" claude --bare -p --no-session-persistence \
  --permission-mode default --model "${LOCAL_MODEL:-gemini-4-hydrogen}" --tools "Read,Grep,Glob" \
  --allowedTools "Read,Grep,Glob") <"$OUT.brief" >"$OUT" 2>"$OUT.log"
RC=$?

[ "$RC" -eq 124 ] && unavailable "timeout after ${TIMEOUT}s (log $OUT.log)"
if [ "$RC" -ne 0 ]; then
  # 403 "Token quota exhausted" (reply lands on stdout) → arm today's marker so later calls skip the gateway.
  if grep -qi 'quota exhausted' "$OUT" "$OUT.log" 2>/dev/null; then
    mkdir -p "$(dirname "$QUOTA_MARK")" && echo "$TODAY" >"$QUOTA_MARK"
    unavailable "gateway quota exhausted (log $OUT.log)"
  fi
  echo "exit=$RC"
  echo "local-exec: claude failed (log $OUT.log) → use the Claude step" >&2
  exit "$RC"
fi
grep -q '[^[:space:]]' "$OUT" 2>/dev/null || unavailable "empty reply (log $OUT.log)"
echo "exit=0"
cat "$OUT"
