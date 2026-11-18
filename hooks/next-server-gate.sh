#!/bin/bash
# PreToolUse hook (Bash + Edit|Write|MultiEdit): Next-server gate (global CLAUDE.md). Branch switch
# rewrites the tree, commit runs husky typecheck → a Next server in the SAME repo is killed in-hook,
# no ask (consented 2026-07-16); commit on a fresh typecheck stamp (no husky typecheck) leaves it running. A code edit would hot-reload into a long-running Turbopack that
# panics → killed too (default), or PAUSED (SIGSTOP, resumed by next-resume.sh) in `pause` mode
# (`/next-mode`, hook-lib NEXT_EDIT_MODE_FILE).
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
    # Cache wipe right after this gate stopped the server: refused/down is NOT a crash → restart and keep
    # the Turbopack/turbo cache (agents read "connection refused" as a panic and wiped .next every edit).
    # ponytail: root = session cwd's repo; an absolute path into another repo isn't resolved.
    if printf '%s' "$CMD_NORM" | grep -qE 'rm[[:space:]]+-[a-zA-Z]*[rR][a-zA-Z]*[[:space:]]+[^;&|]*\.(next|turbo)([[:space:]/]|$|[;&|])'; then
      RM_ROOT=$(git -C "$(printf '%s' "$IN" | jq -r '.cwd // "."')" rev-parse --show-toplevel 2>/dev/null)
      if [ -n "$RM_ROOT" ] && [ -f "$(next_kill_mark "$RM_ROOT")" ]; then
        RM_OK="/tmp/claude-next-rm-ok-$(printf '%s' "$IN" | jq -r '.session_id // "nosession"')"
        if marker_fresh "$RM_OK"; then # one-shot, TTL (hook-lib)
          rm -f "$RM_OK"
        else
          pretool_decision deny "Next-server gate stopped the server in $RM_ROOT on purpose ($(cat "$(next_kill_mark "$RM_ROOT")")) — connection refused/down is NOT a crash. Do NOT wipe .next/.turbo: just start the server again (cache = fast warm start). Real panic/stale code AFTER a fresh start (server log shows it) → main loop: touch $RM_OK (own call), retry; subagent → report BLOCKED: next-rm-ok."
          exit 0
        fi
      fi
    fi
    if printf '%s' "$CMD_NORM" | grep -qE '(^|[;&|][[:space:]]*)git[[:space:]]+(checkout|switch)[[:space:]]+[^-.[:space:]]'; then
      TRIGGER="branch switch"
    elif printf '%s' "$CMD_NORM" | grep -qE "$GIT_COMMIT_RE"; then
      TRIGGER="commit"
    fi
    [ -n "$TRIGGER" ] && ROOT=$(git -C "$(printf '%s' "$IN" | jq -r '.cwd // "."')" rev-parse --show-toplevel 2>/dev/null)
    # Stamped tree → husky skips typecheck, commit runs lint-staged only → server kept (hook-lib typecheck_fresh).
    [ "$TRIGGER" = commit ] && typecheck_fresh "$ROOT" && exit 0
    ;;
esac
[ -n "$TRIGGER" ] && [ -n "$ROOT" ] || exit 0
# `live` mode: the user watches the dev server while code changes → edits never touch it.
[ "$TRIGGER" = "code edit" ] && [ "$(cat "$NEXT_EDIT_MODE_FILE" 2>/dev/null)" = live ] && exit 0

NPIDS=""; TPIDS=""
for npid in $(pgrep -f "$NEXT_PAT"); do
  in_root "$npid" && NPIDS="$NPIDS $npid"
done
# Heavy-run wait applies to switch/commit only; an edit doesn't compete with typecheck.
if [ "$TRIGGER" != "code edit" ]; then
  for tpid in $(pgrep -f "$HEAVY_PAT"); do
    tcmd=$(ps -ww -o command= -p "$tpid" 2>/dev/null | tr '\n' ' ')
    [ -z "${tcmd// /}" ] && continue
    # macOS pgrep -f also scans env (NODE_OPTIONS …tsc-incremental…) → re-match args only
    [[ $tcmd =~ $HEAVY_PAT ]] || continue
    is_bg_proc "$tcmd" && continue
    is_editor_service "$tpid" && continue
    in_root "$tpid" && TPIDS="$TPIDS $tpid"
  done
fi
# Code edit in `pause` mode → SIGSTOP the whole tree instead of kill: no hot-reload churn mid-edit,
# Turbopack's in-memory cache survives; next-resume.sh SIGCONTs later → every edit, one reload.
# Default mode (`kill`) falls through to the kill below, like switch/commit.
if [ "$TRIGGER" = "code edit" ] && [ "$(cat "$NEXT_EDIT_MODE_FILE" 2>/dev/null)" = pause ]; then
  [ -n "${NPIDS// /}" ] || exit 0
  PAUSE_PIDS=$(for p in $NPIDS; do proc_tree "$p"; done)
  kill -STOP $PAUSE_PIDS 2>/dev/null
  PAUSE_FILE="$NEXT_PAUSE_DIR/$(root_key "$ROOT")"
  mkdir -p "$NEXT_PAUSE_DIR" && { cat "$PAUSE_FILE" 2>/dev/null; printf '%s\n' $PAUSE_PIDS; } | sort -u > "$PAUSE_FILE.$$" && mv "$PAUSE_FILE.$$" "$PAUSE_FILE"
  exit 0
fi
KILLED=""
# by-pid kill only, never pattern pkill
if [ -n "${NPIDS// /}" ]; then
  # A paused (SIGSTOPped) server holds SIGTERM until continued → resume it first, then kill.
  next_resume "$ROOT"
  kill $NPIDS 2>/dev/null
  KILLED="auto-killed Next server pids:$NPIDS (on purpose — not a crash, keep .next)."
  # Mark the purposeful stop so a later "refused → crash → wipe cache" misread is denied
  KILL_MARK=$(next_kill_mark "$ROOT")
  mkdir -p "${KILL_MARK%/*}" && printf '%s at %s\n' "$TRIGGER" "$(date '+%F %T')" > "$KILL_MARK"
fi
if [ -n "${TPIDS// /}" ] && ! printf '%s' "$CMD" | grep -q 'typecheck-queue\.sh'; then
  # DRY: shared decision JSON (hook-lib)
  pretool_decision deny "Next-server gate: $TRIGGER in $ROOT — ${KILLED:+$KILLED }Heavy run still going (pids:$TPIDS): do NOT kill it, wait. Rerun the SAME command as ~/.claude/hooks/typecheck-queue.sh '<full command>' with run_in_background: true — the wrapper waits it out, then runs yours. Report queued, read task output."
  exit 0
fi
[ -n "$KILLED" ] && jq -cn --arg m "Next-server gate: $TRIGGER in $ROOT — $KILLED Browser test later → start the server again (Spawned Process Cleanup)." '{systemMessage:$m}'
exit 0
