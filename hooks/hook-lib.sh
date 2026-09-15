#!/bin/bash
# Shared helpers for CLAUDE.md gate hooks (sourced, not executed).

# Heavy-run process pattern + git-commit matcher, shared by the queue wrapper
# and the gates so all three agree on what counts as heavy.
# 2026-08-11: widened past typecheck/lint — builds and test suites hog the same
# CPU/RAM and slipped the gate. Finite runs only; watchers go in is_bg_proc.
HEAVY_PAT='[t]sc([^a-zA-Z]|$)|[t]ype-?check|[e]slint|[n]ext build|[e]xpo (prebuild|export|run)|[v]ite build|[w]ebpack|[r]ollup|[j]est|[v]itest|[m]ocha|[p]laywright test|[c]ypress run|[x]codebuild|[g]radlew?([^a-zA-Z]|$)|[p]od install|[c]argo (build|test)|[y]arn install|[n]pm (ci|install)|[p]npm install|[b]un install|[t]urbo[^;&|]*(build|test)'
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
    # dev servers / daemons / watchers: long-lived, waiting on them = deadlock
    *"expo start"*|*metro*|*nodemon*|*"vite dev"*|*"vite serve"*|*"jest --watchAll"*) return 0 ;;
    *GradleDaemon*|*"--daemon"*|*KotlinCompileDaemon*|*"webpack serve"*|*"webpack-dev-server"*) return 0 ;;
  esac
  return 1
}

# Editor language servers (VS Code/Cursor extension host): background churn, not
# competition. Walk stops at first shell — a run from an integrated terminal has
# a shell ancestor and IS competition (why plain is_from_vscode died 2026-07-16).
is_editor_service() {
  local pid="$1" ppid comm depth=0
  while [ -n "$pid" ] && [ "$pid" -gt 1 ] && [ "$depth" -lt 12 ]; do
    comm=$(ps -o comm= -p "$pid" 2>/dev/null)
    case "${comm##*/}" in
      zsh|bash|sh|fish|dash|login|tmux*|screen) return 1 ;;
    esac
    case "$comm" in
      *"Visual Studio Code"*|*"Code Helper"*|*"Code - Insiders"*|*VSCodium*|*Cursor*|*Windsurf*) return 0 ;;
    esac
    ppid=$(ps -o ppid= -p "$pid" 2>/dev/null | tr -d ' ')
    { [ -z "$ppid" ] || [ "$ppid" = "$pid" ]; } && return 1
    pid="$ppid"
    depth=$((depth+1))
  done
  return 1
}
