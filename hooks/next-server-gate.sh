#!/bin/bash
# PreToolUse hook (Bash): Next-server gate (global CLAUDE.md). Branch switch
# rewrites the tree, commit runs husky typecheck — either way a Next server in
# the SAME repo recompiles / fights for RAM. Server: killed in-hook, no ask
# (consented 2026-07-16, ask-flow dropped), command proceeds. Heavy run
# (typecheck/lint) in the same repo: never killed — deny once so the command
# reruns through typecheck-queue.sh, which waits it out. Other repos ignored.
# ponytail: skips -/. first arg (create/restore forms); `git -C`, `cd x &&`,
# `-q`, bare `-` not resolved — add if it ever bites
set -u
IN=$(cat)
CMD=$(printf '%s' "$IN" | jq -r '.tool_input.command // empty')
[ -z "$CMD" ] && exit 0

NEXT_PAT='[n]ext dev|[n]ext start|[n]ext-server'
. "$HOME/.claude/hooks/hook-lib.sh"

in_root() {
  local scwd
  scwd=$(lsof -a -p "$1" -d cwd -Fn 2>/dev/null | sed -n 's/^n//p' | tail -1)
  case "$scwd" in "$ROOT"|"$ROOT"/*) return 0 ;; esac
  return 1
}

CMD_NORM=$(normalize_cmd "$CMD")
TRIGGER=""
if printf '%s' "$CMD" | grep -qE '(^|[;&|][[:space:]]*)git[[:space:]]+(checkout|switch)[[:space:]]+[^-.[:space:]]'; then
  TRIGGER="branch switch"
elif printf '%s' "$CMD_NORM" | grep -qE "$GIT_COMMIT_RE"; then
  TRIGGER="commit"
fi

if [ -n "$TRIGGER" ]; then
  ROOT=$(git -C "$(printf '%s' "$IN" | jq -r '.cwd // "."')" rev-parse --show-toplevel 2>/dev/null)
  NPIDS=""; TPIDS=""
  if [ -n "$ROOT" ]; then
    for npid in $(pgrep -f "$NEXT_PAT"); do
      in_root "$npid" && NPIDS="$NPIDS $npid"
    done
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
    jq -cn --arg r "Next-server gate: $TRIGGER in $ROOT — ${KILLED:+$KILLED }Heavy run still going (pids:$TPIDS): do NOT kill it, wait. Rerun the SAME command as ~/.claude/hooks/typecheck-queue.sh '<full command>' with run_in_background: true — the wrapper waits it out, then runs yours. Report queued, read task output." \
      '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:"deny",permissionDecisionReason:$r}}'
    exit 0
  fi
  [ -n "$KILLED" ] && jq -cn --arg m "Next-server gate: $TRIGGER in $ROOT — $KILLED" '{systemMessage:$m}'
fi
exit 0
