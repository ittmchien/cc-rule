#!/bin/bash
# PreToolUse hook (Bash): Next-server gate (global CLAUDE.md) — branch switch
# rewrites the tree → Next dev/start server in the SAME repo recompiles
# everything, and a running typecheck in the SAME repo goes stale mid-run.
# Auto-kill in-hook, no ask, no deny (user consented 2026-07-16 — old
# ask-flow dropped, AskUserQuestion timeout focus-gated): kill matched pids
# directly, report via systemMessage, let the checkout proceed same command.
# Other-repo processes ignored.
# ponytail: skips -/. first arg (create/restore forms); `git -C`, `cd x &&`,
# `-q`, bare `-` not resolved — add if it ever bites
set -u
IN=$(cat)
CMD=$(printf '%s' "$IN" | jq -r '.tool_input.command // empty')
[ -z "$CMD" ] && exit 0

NEXT_PAT='[n]ext dev|[n]ext start|[n]ext-server'
TC_PAT='[t]sc([^a-zA-Z]|$)|[t]ype-?check'

# VS Code's own tsserver/typecheck instances survive branch switches fine;
# never kill them (is_from_vscode from shared lib)
. "$HOME/.claude/hooks/hook-lib.sh"

in_root() {
  local scwd
  scwd=$(lsof -a -p "$1" -d cwd -Fn 2>/dev/null | sed -n 's/^n//p' | tail -1)
  case "$scwd" in "$ROOT"|"$ROOT"/*) return 0 ;; esac
  return 1
}

if printf '%s' "$CMD" | grep -qE '(^|[;&|][[:space:]]*)git[[:space:]]+(checkout|switch)[[:space:]]+[^-.[:space:]]'; then
  ROOT=$(git -C "$(printf '%s' "$IN" | jq -r '.cwd // "."')" rev-parse --show-toplevel 2>/dev/null)
  NPIDS=""; TPIDS=""
  if [ -n "$ROOT" ]; then
    for npid in $(pgrep -f "$NEXT_PAT"); do
      in_root "$npid" && NPIDS="$NPIDS $npid"
    done
    # typecheck in same repo: switch rewrites tree under it → result stale.
    # Same skip list as heavy-queue-guard: waiters/monitors, Next servers
    # (handled above), VS Code-parented instances.
    for tpid in $(pgrep -f "$TC_PAT"); do
      tcmd=$(ps -ww -o command= -p "$tpid" 2>/dev/null | tr '\n' ' ')
      [ -z "${tcmd// /}" ] && continue
      case "$tcmd" in *"while pgrep"*|*"do sleep"*|*"next dev"*|*"next start"*|*"next-server"*) continue ;; esac
      is_from_vscode "$tpid" && continue
      in_root "$tpid" && TPIDS="$TPIDS $tpid"
    done
  fi
  if [ -n "${NPIDS// /}" ] || [ -n "${TPIDS// /}" ]; then
    WHAT=""
    [ -n "${NPIDS// /}" ] && WHAT="Next server pids:$NPIDS (would full-recompile)"
    [ -n "${TPIDS// /}" ] && WHAT="$WHAT${WHAT:+; }typecheck pids:$TPIDS (would go stale)"
    # by-pid kill only — never pattern pkill
    kill $NPIDS $TPIDS 2>/dev/null
    jq -cn --arg m "Next-server gate: branch switch in $ROOT — auto-killed $WHAT." '{systemMessage:$m}'
    exit 0
  fi
fi
exit 0
