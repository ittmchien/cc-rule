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
flatten_cmd() {
  local flat
  flat=$(printf '%s' "$1" | tr '\n' ';')
  if printf '%s' "$flat" | grep -qE 'typecheck-queue\.sh|(^|[[:space:];&|(])(ba|z)?sh[[:space:]]+-c'; then
    normalize_cmd "$flat"
  else
    printf '%s' "$flat" | blank_quotes # one pass: `"` inside '…' must not eat the path
  fi
}
NORM=$(flatten_cmd "$CMD")

# grep at command position (optionally sudo/command/abs path), then a recursive flag
# before the next separator. ponytail: regex, not a shell parser — an unquoted `-r`
# pattern (`grep -c -- -r f`) or quoted text inside a wrapper payload false-positives;
# the skip marker covers it.
GREP_AT='(^|[;&|(][[:space:]]*|-c[[:space:]]+)(sudo[[:space:]]+|command[[:space:]]+)?([^[:space:];&|]*/)?[ef]?grep'
RECURSIVE_RE="${GREP_AT}([[:space:]]+[^;&|]*)?[[:space:]]+(-[a-zA-Z]*[rR][a-zA-Z]*|--recursive|--dereference-recursive|--directories=recurse|-d[[:space:]]*recurse)([[:space:]]|$)"
FANOUT_RE='(xargs([[:space:]]+-[^[:space:];&|]*)*|-exec)[[:space:]]+([^[:space:];&|]*/)?[ef]?grep([[:space:]]|$)'

# rg option check (2026-10-15: pathless agent rg hung 13h/16h on never-closed stdin). Flags validated
# against THIS rg's `rg --help` (no hand list); pathless search denied unless stdin is real.
# ponytail: `xargs rg` / `-exec rg` not parsed; bash 3.2 → space-joined lists, no assoc arrays.
rg_option_issues() {
  local help short="" shortv="" long="" longv="" kind name val seg t c i n need stdin_ok skip dd has_r issues=""
  help=$(rg --help 2>/dev/null) || return 0
  while read -r kind name val; do
    case "$kind$val" in S1) shortv+=" $name " ;; L1) longv+=" $name " ;; esac
    case "$kind" in S) short+=" $name " ;; L) long+=" $name " ;; esac
  done < <(printf '%s\n' "$help" | awk '/^    -/ { l=$0; sub(/^ +/,"",l); n=split(l,p,", ");
      for (i=1;i<=n;i++) { v=(p[i] ~ /[ =]/); if (p[i] ~ /^--/) { s=p[i]; sub(/^--/,"",s); sub(/[ =].*/,"",s); print "L", s, v } else print "S", substr(p[i],2,1), v } }'
    printf '%s\n' "$help" | grep -oE -- '--no-[a-z0-9-]+' | sed 's/^--/L /; s/$/ 0/')
  while IFS= read -r seg; do
    stdin_ok=0; case "$seg" in '|'*) stdin_ok=1; seg=${seg#|} ;; esac
    set -f; set -- $seg; set +f
    while [ $# -gt 0 ]; do
      case "$1" in
        *=*|sudo|command|exec|time) shift ;;
        sh|bash|zsh) [ "${2:-}" = -c ] && shift 2 || break ;;
        *) break ;;
      esac
    done
    case "${1:-}" in rg|*/rg) shift ;; *) continue ;; esac
    n=0; need=2; skip=0; dd=0; has_r=0
    for t in "$@"; do
      [ "$skip" = 1 ] && { skip=0; continue; }
      [ "$dd" = 1 ] && { n=$((n+1)); continue; }
      case "$t" in
        --) dd=1 ;;
        *'<'*) stdin_ok=1 ;;
        *'>'*) case "$t" in *'>') skip=1 ;; esac ;;
        --*)
          name=${t#--}; name=${name%%=*}
          case "$long" in *" $name "*) ;; *) issues+="unknown flag --$name; "; continue ;; esac
          case "$name" in regexp|file) need=1 ;; files|type-list|version|help|generate|pcre2-version) need=0 ;; replace) has_r=1 ;; esac
          case "$t" in *=*) ;; *) case "$longv" in *" $name "*) skip=1 ;; esac ;; esac ;;
        -?*)
          i=1
          while [ "$i" -lt "${#t}" ]; do
            c=${t:$i:1}; i=$((i+1))
            case "$short" in *" $c "*) ;; *) issues+="unknown flag -$c (in $t); "; break ;; esac
            case "$c" in V|h) need=0 ;; r) has_r=1 ;; esac
            case "$shortv" in *" $c "*) case "$c" in e|f) need=1 ;; esac; [ "$i" -ge "${#t}" ] && skip=1; break ;; esac
          done ;;
        *) n=$((n+1)) ;;
      esac
    done
    [ "$stdin_ok" = 0 ] && [ "$n" -lt "$need" ] && {
      issues+="no path → rg reads stdin, never closes in the Bash tool (hang) — add a path, e.g. \`.\`"
      [ "$has_r" = 1 ] && issues+=" (\`-r\` = --replace, rg already recurses)"
      issues+="; "
    }
  done < <(printf '%s\n' "$1" | perl -pe 's/\|\|/;/g; s/\|&?/\n|/g; s/[;&()`]/\n/g')
  printf '%s' "$issues"
}
. "$(dirname "$0")/bash-write-targets-lib.sh" 2>/dev/null || exit 0
case "$NORM" in *rg*) RG_ISSUES=$(rg_option_issues "$(flatten_cmd "$(bash_strip_heredocs "$CMD")")") ;; *) RG_ISSUES="" ;; esac
GREP_HIT=0; printf '%s' "$NORM" | grep -qE -- "$RECURSIVE_RE|$FANOUT_RE" && GREP_HIT=1
[ "$GREP_HIT" = 0 ] && [ -z "$RG_ISSUES" ] && exit 0

SID=$(printf '%s' "$IN" | jq -r '.session_id // "nosession"' 2>/dev/null)
MARK="${RG_SKIP_MARKER_DIR:-/tmp}/claude-rg-skip-$SID"
if marker_fresh "$MARK"; then # one-shot, TTL (hook-lib)
  rm -f -- "$MARK"
  exit 0
fi
[ -n "$RG_ISSUES" ] && {
  pretool_decision deny "CLAUDE.md Search/Check Tool Priority — rg options checked against \`rg --help\` ($(rg --version | head -1)): ${RG_ISSUES%; }. Fix the command (check \`rg --help\`, never guess a flag) and retry. Parser wrong → touch $MARK (own call, one-shot) ; retry."
  exit 0
}
pretool_decision deny "CLAUDE.md Search/Check Tool Priority: file-tree text search -> ripgrep, not recursive/fan-out grep. Rewrite with rg: \`grep -rn PAT dir\` -> \`rg -n PAT dir\`; \`grep -rni\` -> \`rg -ni\`; \`--include='*.ts'\` -> \`-g '*.ts'\`; \`--exclude-dir=X\` -> \`-g '!X'\`; \`-l\` same; \`find … | xargs grep PAT\` -> \`rg PAT -g GLOB .\` (rg always needs a path). rg skips .gitignore'd/hidden/binary files by default -> add \`-uu\` (or \`-uuu\`) to search node_modules/ignored/hidden. Genuinely need grep (GNU/BSD-only flag) -> touch $MARK (own call, one-shot) ; retry."
exit 0
