#!/bin/bash
# PreToolUse hook (EnterWorktree|Agent): Task Hygiene — single checkout, no
# worktrees unless the user explicitly asked. Denies EnterWorktree and Agent
# calls with isolation "worktree" while cwd is under ~/company/. Same session
# marker as the `git worktree add` check in git-rules-guard.sh (kept once set).
set -u
# DRY: shared decision JSON + payload path normalization (hook-lib)
. "$(dirname "$0")/hook-lib.sh"
IN=$(cat)
norm_payload # Windows: payload paths C:\… → /c/… (hook-lib)
case "$(printf '%s' "$IN" | jq -r '.cwd // empty')" in
  "$HOME/company"/*|"$HOME/company") ;;
  *) exit 0 ;;
esac
TOOL=$(printf '%s' "$IN" | jq -r '.tool_name // empty')
[ "$TOOL" = Agent ] && [ "$(printf '%s' "$IN" | jq -r '.tool_input.isolation // empty')" != worktree ] && exit 0
SID=$(printf '%s' "$IN" | jq -r '.session_id // "nosession"')
WT_MARK="/tmp/claude-worktree-ok-$SID"
[ -f "$WT_MARK" ] && exit 0
pretool_decision deny "CLAUDE.md Task Hygiene: single checkout, no worktrees ($TOOL). Agent -> drop isolation:\"worktree\". User explicitly asked for a worktree -> touch $WT_MARK ; retry (no re-ask)."
exit 0
