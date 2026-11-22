#!/bin/bash
# PreToolUse (Edit|Write|MultiEdit|NotebookEdit|Bash): core.md "Old Project Reference" — ~/company/diaflow-admin
# is a read-only reference. A session whose cwd is OUTSIDE it must not write inside it: Edit/Write/NotebookEdit
# target, or a Bash write target (bash-write-targets-lib.sh). A session whose cwd is inside it flows free.
# Applies to subagents too. No override marker: start the session from inside diaflow-admin to edit it.
# ponytail: Bash detection is the shared textual extractor — `cd <old> && sed -i rel/path`, quoted redirect
# targets and git commands that rewrite the tree (checkout/pull/reset) are not seen.
set -u
. "$(dirname "$0")/hook-lib.sh"
. "$(dirname "$0")/bash-write-targets-lib.sh"
IN=$(cat)
norm_payload # Windows: payload paths C:\… → /c/… (hook-lib)
OLD="$HOME/company/diaflow-admin"
[ -d "$OLD" ] || exit 0
OLD_PHYS=$(cd "$OLD" && pwd -P)
IFS=$'\x1f' read -r TOOL CWD < <(jq -r '[.tool_name // "", .cwd // ""] | join("\u001f")' <<< "$IN" 2>/dev/null)

# True when path $1 (absolute, may not exist yet; dir part canonicalized) lies inside the old project.
in_old() {
  local d=$1 phys
  case "$d" in "$OLD"|"$OLD"/*|"$OLD_PHYS"|"$OLD_PHYS"/*) return 0 ;; esac
  phys=$(cd "$(dirname "$d")" 2>/dev/null && pwd -P) || return 1
  case "$phys" in "$OLD_PHYS"|"$OLD_PHYS"/*) return 0 ;; esac
  return 1
}

in_old "$CWD/x" && exit 0 # session lives in the old project: allowed

case "$TOOL" in
  Edit|Write|MultiEdit) TARGETS=$(jq -r '.tool_input.file_path // empty' <<< "$IN") ;;
  NotebookEdit) TARGETS=$(jq -r '.tool_input.notebook_path // empty' <<< "$IN") ;;
  Bash) TARGETS=$(bash_write_targets "$(jq -r '.tool_input.command // empty' <<< "$IN")" "$CWD") ;;
  *) exit 0 ;;
esac

while read -r t; do
  [ -n "$t" ] || continue
  case "$t" in "~/"*) t="$HOME/${t#\~/}" ;; /*) ;; *) t="$CWD/$t" ;; esac
  in_old "$t" || continue
  pretool_decision deny "core.md Old Project Reference: ~/company/diaflow-admin is a read-only reference ('src cũ'/'project cũ') — target $t is inside it. Do NOT edit it; make the change in the current project instead (read the old code, port it)."
  exit 0
done <<< "$TARGETS"
exit 0
