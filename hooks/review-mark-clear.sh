#!/bin/bash
# PostToolUse hook (Bash): after a successful `git commit`, clear the reviewed
# marker so the NEXT commit requires a fresh review of its own diff.
set -u
IN=$(cat)
CMD=$(printf '%s' "$IN" | jq -r '.tool_input.command // empty')
# DRY: same commit matcher as commit-gates.sh (hook-lib) — `git -C <path>
# commit` / wrapped commits clear, `git log --grep commit` no longer does
. "$(dirname "$0")/hook-lib.sh"
is_git_commit "$CMD" || exit 0
# Bash results carry no exit code: a failed run arrives as an error string, success as an object
# (stdout/stderr/…) → failed commit (pre-commit/commitlint reject) keeps the review valid.
# compat: an explicit non-zero exit_code is still honored.
printf '%s' "$IN" | jq -e '.tool_response | type == "object" and ((.exit_code // 0) | tostring) == "0"' >/dev/null || exit 0
# Queued commit runs in the background: this hook fires at launch, before the result → the queue wrapper
# clears on success (CLAUDE_CODE_SESSION_ID). Without that env var the wrapper can't → clear at launch.
if printf '%s' "$IN" | jq -e '.tool_response.backgroundTaskId // empty' >/dev/null \
   && [[ "$CMD" == *typecheck-queue.sh* ]] && [ -n "${CLAUDE_CODE_SESSION_ID:-}" ]; then
  exit 0
fi
clear_commit_markers "$(printf '%s' "$IN" | jq -r '.session_id // empty')"
exit 0
