#!/bin/bash
# Shared helpers for CLAUDE.md gate hooks (sourced, not executed).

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
