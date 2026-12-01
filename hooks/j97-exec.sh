#!/bin/bash
# Read-only `claude --bare -p` offload via devtify j97 gateway (Gemini), off the main Claude login.
# Usage: ask <dir> <out-file> (brief on stdin) | --check. Prints `exit=<n>` + reply; stderr → <out>.log, brief → <out>.brief.
set -u
. "$(dirname "$0")/hook-lib.sh"
J97_BASE_URL=https://j97.devtify.com/gw
# Exit: 0 ok, 3 unavailable (claude/timeout/DEVTIFY_API_KEY missing, timeout, empty reply), 2 usage, else failed.
unavailable() { echo "exit=3"; echo "j97-exec: $1 → j97 unavailable, use the Claude step" >&2; exit 3; }
usage() { echo "usage: j97-exec.sh ask <dir> <out-file> (brief on stdin) | --check" >&2; exit 2; }
# Key from shell env only; --bare skips OAuth/keychain → main login untouched
j97_available() { command -v claude >/dev/null 2>&1 && codex_timeout_cmd >/dev/null && [ -n "${DEVTIFY_API_KEY:-}" ]; }

case "${1:-}" in
  --check) j97_available && exit 0; exit 3 ;;
  ask) [ $# -eq 3 ] && [ -d "$2" ] || usage ;;
  *) usage ;;
esac
DIR=$2 OUT=$3 TIMEOUT=${J97_TIMEOUT:-900} MODEL=${J97_MODEL:-gemini-4-neon}
j97_available || unavailable "claude CLI, timeout/gtimeout or DEVTIFY_API_KEY missing"

# --bare skips hooks/CLAUDE.md → read-only contract = preamble + tool allowlist
PREAMBLE='Read-only static analysis: read files only. Never ask questions; state assumptions and report. Answer in English, terse.'
rm -f "$OUT"
{ printf '%s\n\n' "$PREAMBLE"; cat; } >"$OUT.brief"
(cd "$DIR" && env -u ANTHROPIC_AUTH_TOKEN ANTHROPIC_BASE_URL="$J97_BASE_URL" ANTHROPIC_API_KEY="$DEVTIFY_API_KEY" \
  "$(codex_timeout_cmd)" "$TIMEOUT" claude --bare -p --no-session-persistence --model "$MODEL" \
  --tools "Read,Grep,Glob" <"$OUT.brief" >"$OUT" 2>"$OUT.log")
RC=$?

[ "$RC" -eq 124 ] && unavailable "timeout after ${TIMEOUT}s (log $OUT.log)"
if [ "$RC" -ne 0 ]; then
  echo "exit=$RC"
  echo "j97-exec: claude failed (log $OUT.log) → use the Claude step" >&2
  exit "$RC"
fi
grep -q '[^[:space:]]' "$OUT" 2>/dev/null || unavailable "empty reply (log $OUT.log)"
echo "exit=0"
cat "$OUT"
