#!/bin/bash
# PreToolUse hook (Bash git commit): CLAUDE.md "i18n Mandatory" — keys a commit
# ADDS to one locale JSON must exist in every sibling locale file of the same
# namespace. Layouts: <dir>/<lang>/<ns>.json and <dir>/<lang>.json under an
# i18n/ or locale(s)/ path. Compares staged content only; pre-existing gaps and
# siblings with no file for that namespace are not this commit's problem.
# ponytail: JSON only — .ts locale modules (apps/mobile/src/i18n/*.ts) unchecked.
set -u
IN=$(cat)
CMD=$(printf '%s' "$IN" | jq -r '.tool_input.command // empty')
[ -z "$CMD" ] && exit 0
. "$(dirname "$0")/hook-lib.sh"
# DRY: shared commit matcher (also catches queue-wrapped commits)
is_git_commit "$CMD" || exit 0
CWD=$(printf '%s' "$IN" | jq -r '.cwd // empty')
[ -z "$CWD" ] && exit 0
. "$(dirname "$0")/gate-lib.sh"
[ "$IN_SCOPE" -eq 0 ] && exit 0
# Merge commit: incoming keys aren't this commit's work (DRY: hook-lib is_merging)
is_merging "$TARGET_DIR" && exit 0
SID=$(printf '%s' "$IN" | jq -r '.session_id // "nosession"')
MARK="/tmp/claude-i18n-ok-$SID"

cd "$REPO_ROOT" || exit 0
LANG_RE='^[a-z]{2}(-[A-Za-z]{2,4})?$'
# Leaf key paths of a JSON blob on stdin ("a.b.c"), empty on invalid JSON.
keys() { jq -r '[paths(scalars) | map(tostring) | join(".")] | .[]' 2>/dev/null | sort -u; }

MISSING=""
while read -r f; do
  dir=${f%/*} base=${f##*/} ns=${base%.json}
  parent=${dir##*/} grand=${dir%/*}
  if [[ "$parent" =~ $LANG_RE ]]; then           # <dir>/<lang>/<ns>.json
    lang=$parent
    sibs=$(git ls-files -- "$grand/*/$base" | grep -vxF "$f")
  elif [[ "$ns" =~ $LANG_RE ]]; then             # <dir>/<lang>.json
    lang=$ns
    sibs=$(git ls-files -- "$dir/*.json" | grep -E "/[a-z]{2}(-[A-Za-z]{2,4})?\.json$" | grep -vxF "$f")
  else
    continue
  fi
  added=$(comm -23 <(git show ":$f" | keys) <(git show "HEAD:$f" 2>/dev/null | keys))
  [ -n "$added" ] || continue
  for s in $sibs; do
    gap=$(comm -23 <(printf '%s\n' "$added") <(git show ":$s" | keys) | head -5 | paste -sd, -)
    [ -n "$gap" ] && MISSING+="$s (from $lang): $gap; "
  done
done < <(git diff --cached --name-only --diff-filter=AM | grep -E '/(i18n|locales?)/.*\.json$')
[ -n "$MISSING" ] || exit 0
marker_fresh "$MARK" && { rm -f "$MARK"; exit 0; } # one-shot, TTL (hook-lib)

# DRY: decision JSON from hook-lib pretool_decision
pretool_decision deny "CLAUDE.md i18n Mandatory: keys added in this commit are missing from sibling locale files — ${MISSING%; }. Add them to EVERY locale (translate; reuse existing keys first), stage, retry. Only if the user explicitly OKs skipping → touch $MARK (one commit)."
