#!/bin/bash
# PreToolUse (Bash): Search/Check Tool Priority — deny recursive/fan-out grep
# (`grep -r|-R|--recursive|-d recurse`, e/fgrep, `xargs grep`, `find -exec grep`) → rg.
# Piped/herestring grep free (tiny input: rg no faster, startup dominates).
# Fails OPEN: no rg / parse error → allow.
set -u
IN=$(cat)
command -v rg >/dev/null 2>&1 || exit 0
CMD=$(printf '%s' "$IN" | jq -r '.tool_input.command // empty' 2>/dev/null) || exit 0
[ -z "$CMD" ] && exit 0
# DRY: shared normalize_cmd + decision JSON (hook-lib); lib missing → fail open
. "$(dirname "$0")/hook-lib.sh" 2>/dev/null || exit 0
# Newline = command separator → `;`, so a multi-line quoted string (commit body) is one
# line for sed. Quoted text is data (an rg/commit pattern naming `xargs grep`) → blank it.
# Exception: queue-wrapper / `sh -c` payloads ARE commands → strip quotes only (normalize_cmd).
FLAT=$(printf '%s' "$CMD" | tr '\n' ';')
if printf '%s' "$FLAT" | grep -qE 'typecheck-queue\.sh|(^|[[:space:];&|(])(ba|z)?sh[[:space:]]+-c'; then
  NORM=$(normalize_cmd "$FLAT")
else
  NORM=$(printf '%s' "$FLAT" | sed -E "s/\"([^\"\\\\]|\\\\.)*\"/Q/g; s/'[^']*'/Q/g")
fi

# grep at command position (optionally sudo/command/abs path), then a recursive flag
# before the next separator. ponytail: regex, not a shell parser — an unquoted `-r`
# pattern (`grep -c -- -r f`) or quoted text inside a wrapper payload false-positives;
# the skip marker covers it.
GREP_AT='(^|[;&|(][[:space:]]*|-c[[:space:]]+)(sudo[[:space:]]+|command[[:space:]]+)?([^[:space:];&|]*/)?[ef]?grep'
RECURSIVE_RE="${GREP_AT}([[:space:]]+[^;&|]*)?[[:space:]]+(-[a-zA-Z]*[rR][a-zA-Z]*|--recursive|--dereference-recursive|--directories=recurse|-d[[:space:]]*recurse)([[:space:]]|$)"
FANOUT_RE='(xargs([[:space:]]+-[^[:space:];&|]*)*|-exec)[[:space:]]+([^[:space:];&|]*/)?[ef]?grep([[:space:]]|$)'
printf '%s' "$NORM" | grep -qE -- "$RECURSIVE_RE|$FANOUT_RE" || exit 0

SID=$(printf '%s' "$IN" | jq -r '.session_id // "nosession"' 2>/dev/null)
MARK="${RG_SKIP_MARKER_DIR:-/tmp}/claude-rg-skip-$SID"
if [ -f "$MARK" ]; then
  rm -f -- "$MARK"
  exit 0
fi
pretool_decision deny "CLAUDE.md Search/Check Tool Priority: file-tree text search -> ripgrep, not recursive/fan-out grep. Rewrite with rg: \`grep -rn PAT dir\` -> \`rg -n PAT dir\`; \`grep -rni\` -> \`rg -ni\`; \`--include='*.ts'\` -> \`-g '*.ts'\`; \`--exclude-dir=X\` -> \`-g '!X'\`; \`-l\` same; \`find … | xargs grep PAT\` -> \`rg PAT -g GLOB\`. rg skips .gitignore'd/hidden/binary files by default -> add \`-uu\` (or \`-uuu\`) to search node_modules/ignored/hidden. Genuinely need grep (GNU/BSD-only flag) -> touch $MARK (own call, one-shot) ; retry."
exit 0
