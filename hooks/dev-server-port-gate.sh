#!/bin/bash
# PreToolUse hook (Bash): Spawned Process Cleanup rule — a web dev server I start
# takes the lowest free TCP port from 3000 ascending, set explicitly (next -p,
# vite --port, CRA PORT=), so parallel chats never race for the same default;
# escape via DEV_PORT_SKIP=1 (turbo multi-server `yarn dev`, non-web servers).
# Also enforces: a Next start must clear `.next` in the same command (never via
# package.json edits) — stale `.next` causes stuck/slow dev compiles. ponytail:
# raw command matched (quotes kept so `pgrep -f "next dev"` passes); `yarn
# workspace x dev` / `--cwd` forms not matched — add if they bite
set -u
IN=$(cat)
CMD=$(printf '%s' "$IN" | jq -r '.tool_input.command // empty')
[ -z "$CMD" ] && exit 0

ANCHOR='(^|[;&|(][[:space:]]*)'
ENVS='([A-Za-z_][A-Za-z0-9_]*=[^[:space:]]*[[:space:]]+)*'
END='([[:space:]]|$|[;&|)])'
BIN="((npx|bunx|yarn|pnpm)[[:space:]]+)?(next[[:space:]]+(dev|start)$END|vite([[:space:]]*($|[;&|)])|[[:space:]]+(dev|serve|preview)$END|[[:space:]]+-)|craco[[:space:]]+start|react-scripts[[:space:]]+start)"
SCRIPT="((yarn|pnpm|bun)([[:space:]]+run)?[[:space:]]+|npm[[:space:]]+(run[[:space:]]+)?)(dev|start)(:[^[:space:];&|]+)?$END"
printf '%s' "$CMD" | grep -qE "$ANCHOR$ENVS($BIN|$SCRIPT)" || exit 0
printf '%s' "$CMD" | grep -q 'DEV_PORT_SKIP=1' && exit 0

deny() {
  jq -cn --arg r "Dev-server rule: $1 App dir already served (pgrep -f 'next dev' + ps cwd) → reuse it, don't start a 2nd (Spawned Process Cleanup rule)." \
    '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:"deny",permissionDecisionReason:$r}}'
  exit 0
}

# .next rule: a Next start clears .next in the same command (never via
# package.json). Next = literal `next dev|start`, or target dir (last `cd`,
# relative to .cwd) holds next.config.*
CWD=$(printf '%s' "$IN" | jq -r '.cwd // "."')
DIR=$(printf '%s' "$CMD" | grep -oE "${ANCHOR}cd[[:space:]]+[^;&|[:space:]]+" | tail -1 | sed -E "s/.*cd[[:space:]]+//; s#^~#$HOME#")
case "$DIR" in "") DIR=$CWD ;; /*) ;; *) DIR="$CWD/$DIR" ;; esac
if printf '%s' "$CMD" | grep -qE "$ANCHOR$ENVS((npx|bunx|yarn|pnpm)[[:space:]]+)?next[[:space:]]+(dev|start)$END" \
  || ls "$DIR"/next.config.* >/dev/null 2>&1; then
  printf '%s' "$CMD" | grep -qE 'rm[[:space:]]+-(rf|fr)[[:space:]]+[^;&|]*\.next([[:space:]]|$|[;&|])' \
    || deny "Next start must clear .next first in the same command: \`rm -rf .next && <start>\` (never edit package.json)."
fi

FREE=""
for p in $(seq 3000 3099); do
  [ -z "$(lsof -nP -iTCP:"$p" -sTCP:LISTEN -t 2>/dev/null)" ] && { FREE=$p; break; }
done
[ -z "$FREE" ] && deny "no free TCP port in 3000-3099 — ask the user which server to stop."

GIVEN=$(printf '%s' "$CMD" | grep -oE '(-p|--port)[[:space:]=]+[0-9]+|(^|[^A-Za-z0-9_])PORT=[0-9]+' | head -1 | grep -oE '[0-9]+$')
[ -z "$GIVEN" ] && deny "add explicit port $FREE — next: \`-p $FREE\`, vite: \`--port $FREE\`, CRA/craco: \`PORT=$FREE\`; turbo/multi-server or non-web → prefix \`DEV_PORT_SKIP=1\`."
[ "$GIVEN" = "$FREE" ] || deny "port $GIVEN: use lowest free port $FREE (3000 ascending)."
exit 0
