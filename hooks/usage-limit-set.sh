#!/bin/bash
# usage-limit-set.sh [50-100|reset]: set/show/reset the usage gate NEAR threshold file (hook-lib),
# live for every chat; 100 = only HIT blocks. usage-limit-gate.sh lets this bare command through.
set -u
. "$(dirname "$0")/hook-lib.sh"
FILE="$HOME/.claude/state/usage-near-pct"
case "${1:-}" in
  "") echo "usage limit: ask at ${USAGE_NEAR_PCT}%" ;;
  reset) rm -f -- "$FILE"; echo "usage limit: reset to default 99%" ;;
  *)
    [[ "$1" =~ ^[0-9]+$ ]] && [ "$1" -ge 50 ] && [ "$1" -le 100 ] || { echo "usage: usage-limit-set.sh [50-100|reset]" >&2; exit 2; }
    mkdir -p "${FILE%/*}" && echo "$1" > "$FILE" && echo "usage limit: ask at $1%"
    ;;
esac
