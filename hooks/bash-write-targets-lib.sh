# DRY (sourced; edit-routing-gate.sh, old-project-readonly-gate.sh): bash_write_targets <command> <cwd> prints
# the absolute paths the command writes to; caller filters. Quoted text blanked first (whole command, so
# multi-line `-m "..."` messages with `<x>` aren't read as redirects); heredoc bodies only
# feed python/node literal-path writes.
# ponytail: no cd tracking, quoted redirect targets missed — false negatives over false positives.

# Drop heredoc bodies (shared by bash_write_targets + bash_inplace_edit_blocked).
bash_strip_heredocs() {
  printf '%s\n' "$1" | awk '!d && /<<-?[[:space:]]*["'\'']?[A-Za-z_]+/ { print; match($0, /<<-?[[:space:]]*["'\'']?[A-Za-z_]+/); d=substr($0, RSTART, RLENGTH); gsub(/[<"'\''[:space:]-]/, "", d); next } d && $0==d { d=""; next } !d { print }'
}

bash_write_targets() {
  local cmd=$1 cwd=$2 t
  case "$cmd" in git\ *|*typecheck-queue.sh*|*"ot-auto-log.sh type"*) return 0 ;; esac
  {
    bash_strip_heredocs "$cmd" \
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

# bash_inplace_edit_blocked <command> <cwd> → 0 when sed/perl -i targets a project path or an unresolvable
# one (loop var, xargs, `bash -c '…'`); literal tmp targets pass. Needs is_project_path (hook-lib.sh).
# Detect on quote-blanked text (commit messages/patterns naming `sed -i` stay free); raw text only for
# nested shell payloads. ponytail: last word of each sed/perl segment = target.
INPLACE_EDIT_RE='(^|[^[:alnum:]_.-])(sed|perl)[[:space:]]([^;&|]*[[:space:]])?(-[[:alnum:]]*i|--in-place)'
bash_inplace_edit_blocked() {
  local cmd=$1 cwd=$2 code blanked t
  case "$cmd" in git\ *|*typecheck-queue.sh*) return 1 ;; esac
  code=$(bash_strip_heredocs "$cmd")
  blanked=$(printf '%s\n' "$code" | perl -0pe "s/'[^']*'/Q/g; s/\"[^\"]*\"/Q/g")
  if ! printf '%s\n' "$blanked" | grep -qE "$INPLACE_EDIT_RE"; then
    # In-place edit inside `bash -c '…'` / eval → target unresolvable → block.
    printf '%s\n' "$blanked" | grep -qE '(^|[;&|([:space:]])((ba|z)?sh[[:space:]]+-c|eval)([[:space:]]|$)' &&
      printf '%s\n' "$code" | grep -qE "$INPLACE_EDIT_RE"
    return
  fi
  while read -r t; do
    case "$t" in ''|Q|\$*|\{\}|-*) return 0 ;; esac
    case "$t" in "~/"*) t="$HOME/${t#\~/}" ;; /*) ;; *) t="$cwd/$t" ;; esac
    is_project_path "$t" && return 0
  done < <(printf '%s\n' "$blanked" \
    | grep -oE '(sed|perl)[[:space:]][^;&|]*(-[[:alnum:]]*i|--in-place)[^;&|]*' \
    | sed -E 's/[0-9]*>>?[[:space:]]*[^[:space:]]+//g; s/[[:space:]]+$//; s/.*[[:space:]]//')
  return 1
}
