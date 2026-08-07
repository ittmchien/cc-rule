#!/bin/bash
# Shared helpers for CLAUDE.md gate hooks (sourced, not executed).

# Heavy-run process pattern + git-commit matcher, shared by the queue wrapper
# and the gates so all three agree on what counts as heavy.
HEAVY_PAT='[t]sc([^a-zA-Z]|$)|[t]ype-?check|[e]slint'
GIT_COMMIT_RE='(^|[;&|][[:space:]]*)git([[:space:]]+-C[[:space:]]+[^[:space:]]+)?[[:space:]]+commit([[:space:]]|$)'

# Strip quotes and drop the queue-wrapper path, so a wrapped payload
# (`typecheck-queue.sh 'git add … && git commit …'`) matches command-position
# regexes the same as the bare command.
normalize_cmd() {
  printf '%s' "$1" | sed "s/['\"]//g; s/[^[:space:];&|]*typecheck-queue\.sh/;/g"
}

# Long-lived / editor-owned processes: never wait on them, never kill them.
# $1 = full cmdline. Queue waiters and Next servers included (handled apart).
is_bg_proc() {
  case "$1" in
    *"typecheck-queue.sh"*|*"while pgrep"*|*"do sleep"*|*"next dev"*|*"next start"*|*"next-server"*) return 0 ;;
    *tsserver*|*"--watch"*|*" -w "*|*eslintServer*|*vscode-eslint*|*eslint_d*|*"--stdin"*) return 0 ;;
  esac
  return 1
}

# VS Code runs its own tsserver/typecheck instances constantly — those don't
# compete with terminal work; skip matches whose parent chain hits VS Code.
is_from_vscode() {
  local pid="$1" ppid comm depth=0
  while [ -n "$pid" ] && [ "$pid" -gt 1 ] && [ "$depth" -lt 12 ]; do
    comm=$(ps -o comm= -p "$pid" 2>/dev/null)
    case "$comm" in
      *"Visual Studio Code"*|*"Code Helper"*|*"Code - Insiders"*|*"VSCodium"*) return 0 ;;
    esac
    ppid=$(ps -o ppid= -p "$pid" 2>/dev/null | tr -d ' ')
    [ -z "$ppid" ] || [ "$ppid" = "$pid" ] && return 1
    pid="$ppid"
    depth=$((depth+1))
  done
  return 1
}
