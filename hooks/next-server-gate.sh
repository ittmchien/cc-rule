#!/bin/bash
# PreToolUse hook (Bash + Edit|Write|MultiEdit): Next-server gate (global CLAUDE.md). Branch switch
# rewrites the tree, commit runs husky typecheck, a code edit hot-reloads into a long-running
# Turbopack that panics — either way a Next server in the SAME repo is killed in-hook, no ask
# (consented 2026-07-16 for switch/commit, 2026-10-20 for code edits), tool proceeds.
# Heavy run (typecheck/lint) in the same repo on switch/commit: never killed — deny once so the
# command reruns through typecheck-queue.sh, which waits it out. Other repos ignored.
# ponytail: skips -/. first arg (create/restore forms); `git -C`, `cd x &&`,
# `-q`, bare `-` not resolved — add if it ever bites
set -u
IN=$(cat)
TOOL=$(printf '%s' "$IN" | jq -r '.tool_name // empty')

NEXT_PAT='[n]ext dev|[n]ext start|[n]ext-server'
. "$HOME/.claude/hooks/hook-lib.sh"

in_root() {
  local scwd
  scwd=$(lsof -a -p "$1" -d cwd -Fn 2>/dev/null | sed -n 's/^n//p' | tail -1)
  case "$scwd" in "$ROOT"|"$ROOT"/*) return 0 ;; esac
  return 1
}

TRIGGER=""; ROOT=""; CMD=""
case "$TOOL" in
  Edit | Write | MultiEdit)
    # Code edit: repo = the edited file's repo (nearest existing parent — Write may create dirs).
    # Markdown never feeds the bundler → no kill.
    FILE=$(printf '%s' "$IN" | jq -r '.tool_input.file_path // empty')
    case "$FILE" in "" | *.md | *.mdx) exit 0 ;; esac
    DIR=$(dirname "$FILE")
    while [ ! -d "$DIR" ] && [ "$DIR" != / ]; do DIR=$(dirname "$DIR"); done
    ROOT=$(git -C "$DIR" rev-parse --show-toplevel 2>/dev/null)
    TRIGGER="code edit"
    ;;
  *)
    CMD=$(printf '%s' "$IN" | jq -r '.tool_input.command // empty')
    [ -z "$CMD" ] && exit 0
    CMD_NORM=$(normalize_cmd "$CMD")
    if printf '%s' "$CMD_NORM" | grep -qE '(^|[;&|][[:space:]]*)git[[:space:]]+(checkout|switch)[[:space:]]+[^-.[:space:]]'; then
      TRIGGER="branch switch"
    elif printf '%s' "$CMD_NORM" | grep -qE "$GIT_COMMIT_RE"; then
      TRIGGER="commit"
    fi
    [ -n "$TRIGGER" ] && ROOT=$(git -C "$(printf '%s' "$IN" | jq -r '.cwd // "."')" rev-parse --show-toplevel 2>/dev/null)
    ;;
esac
[ -n "$TRIGGER" ] && [ -n "$ROOT" ] || exit 0

NPIDS=""; TPIDS=""
for npid in $(pgrep -f "$NEXT_PAT"); do
  in_root "$npid" && NPIDS="$NPIDS $npid"
done
# Heavy-run wait applies to switch/commit only; an edit doesn't compete with typecheck.
if [ "$TRIGGER" != "code edit" ]; then
  for tpid in $(pgrep -f "$HEAVY_PAT"); do
    tcmd=$(ps -ww -o command= -p "$tpid" 2>/dev/null | tr '\n' ' ')
    [ -z "${tcmd// /}" ] && continue
    is_bg_proc "$tcmd" && continue
    is_editor_service "$tpid" && continue
    in_root "$tpid" && TPIDS="$TPIDS $tpid"
  done
fi
KILLED=""
# by-pid kill only, never pattern pkill
if [ -n "${NPIDS// /}" ]; then
  kill $NPIDS 2>/dev/null
  KILLED="auto-killed Next server pids:$NPIDS."
fi
if [ -n "${TPIDS// /}" ] && ! printf '%s' "$CMD" | grep -q 'typecheck-queue\.sh'; then
  # DRY: shared decision JSON (hook-lib)
  pretool_decision deny "Next-server gate: $TRIGGER in $ROOT — ${KILLED:+$KILLED }Heavy run still going (pids:$TPIDS): do NOT kill it, wait. Rerun the SAME command as ~/.claude/hooks/typecheck-queue.sh '<full command>' with run_in_background: true — the wrapper waits it out, then runs yours. Report queued, read task output."
  exit 0
fi
[ -n "$KILLED" ] && jq -cn --arg m "Next-server gate: $TRIGGER in $ROOT — $KILLED Browser test later → start the server again (Spawned Process Cleanup)." '{systemMessage:$m}'
exit 0
