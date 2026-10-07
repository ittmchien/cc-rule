# DRY (sourced; edit-routing-gate.sh, old-project-readonly-gate.sh): bash_write_targets <command> <cwd> prints
# the absolute paths the command writes to; caller filters. Quoted text blanked first (whole command, so
# multi-line `-m "..."` messages with `<x>` aren't read as redirects); heredoc bodies only
# feed python/node literal-path writes.
# ponytail: no cd tracking, quoted redirect targets missed — false negatives over false positives.
bash_write_targets() {
  local cmd=$1 cwd=$2 t
  case "$cmd" in git\ *|*typecheck-queue.sh*|*"ot-auto-log.sh type"*) return 0 ;; esac
  {
    printf '%s\n' "$cmd" | awk '!d && /<<-?[[:space:]]*["'\'']?[A-Za-z_]+/ { print; match($0, /<<-?[[:space:]]*["'\'']?[A-Za-z_]+/); d=substr($0, RSTART, RLENGTH); gsub(/[<"'\''[:space:]-]/, "", d); next } d && $0==d { d=""; next } !d { print }' \
      | perl -0pe "s/'[^']*'/Q/g; s/\"[^\"]*\"/Q/g" \
      | grep -oE '(^|[^0-9&>=-])>>?[[:space:]]*[^[:space:]&;|<>()]+|tee([[:space:]]+-a)?[[:space:]]+[^[:space:]&;|<>()-][^[:space:]&;|<>()]*|(sed|perl)[[:space:]][^;&|]*-i[^;&|]*' \
      | sed -E 's/^[^>]*>>?[[:space:]]*//; s/^tee([[:space:]]+-a)?[[:space:]]+//; s/^(sed|perl)[[:space:]].*[[:space:]]//'
    printf '%s\n' "$cmd" | grep -oE "(open\(|writeFileSync\(|writeFile\(|Path\()[[:space:]]*['\"][^'\"]+['\"][[:space:]]*(,[[:space:]]*['\"][wa]|\)\.write_)" \
      | sed -E "s/^[^'\"]*['\"]//; s/['\"].*//"
  } | while read -r t; do
    case "$t" in ''|Q|\$*|/dev/*|[0-9]*|\{\}) continue ;; esac
    case "$t" in "~/"*) t="$HOME/${t#\~/}" ;; /*) ;; *) t="$cwd/$t" ;; esac
    printf '%s\n' "$t"
  done
}
