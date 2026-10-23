#!/bin/bash
# PreToolUse hook (Bash git push): enforce CLAUDE.md "MR Title & Description"
# step 2b — an MR to dev carries max 50 files; bigger ones go out as stacked
# MRs (`<x>-test-1` -> dev, `-2` -> `-1`, ...). Dev MRs are recognized by
# branch name (`*-test`/`*_test` per Hotfix Flow, or stacked `*-test-<N>`);
# release MRs etc. pass untouched. Company-repo scope via gate-lib.sh.
# Fails OPEN on any error — a broken check must never brick pushes.
set -u
MAX=50
IN=$(cat)
CMD=$(printf '%s' "$IN" | jq -r '.tool_input.command // empty' 2>/dev/null)
[ -z "$CMD" ] && exit 0
SID=$(printf '%s' "$IN" | jq -r '.session_id // "nosession"' 2>/dev/null)
CWD=$(printf '%s' "$IN" | jq -r '.cwd // empty' 2>/dev/null)
[ -z "$CWD" ] && exit 0

# Override: user explicitly OK'd pushing one oversized MR (main loop touches it;
# marker-guard.sh blocks subagents). Single-use: consumed below on the push it
# lets through. Dir env-overridable for hook tests only.
MARK="${MR_SIZE_MARK_DIR:-/tmp}/claude-mr-size-ok-$SID"

. "$HOME/.claude/hooks/hook-lib.sh" 2>/dev/null || exit 0
# Push segment at command position (wrapper payloads unwrapped by
# normalize_cmd); shared hook-lib GIT_SUB (`git + global flags`), so
# `git stash push` is not a push.
SEG=$(normalize_cmd "$CMD" | grep -oE "(^|[;&|(])[[:space:]]*${GIT_SUB}push([[:space:]][^;&|]*)?" | head -1)
[ -z "$SEG" ] && exit 0
ARGS=$(printf '%s' "$SEG" | sed -E 's/^.*[[:space:]]push([[:space:]]|$)//')
# Deletes / tag / bulk pushes are not an MR branch push
printf ' %s ' "$ARGS" | grep -qE '[[:space:]](-d|--delete|--tags|--all|--mirror)[[:space:]]|[[:space:]]:[^[:space:]]' && exit 0

. "$HOME/.claude/hooks/gate-lib.sh" 2>/dev/null || exit 0
[ "$IN_SCOPE" -eq 0 ] && exit 0
g() { git -C "$TARGET_DIR" "$@" 2>/dev/null; }

# Pushed branch: 2nd positional arg (after the remote), else current branch.
# `src:dst` -> name from dst, content from src.
# ponytail: first refspec only, flags taking a separate value (-o x) not
# skipped — multi-refspec pushes of dev MRs haven't shown up in the flow.
REFSPEC=$(printf '%s' "$ARGS" | tr ' \t' '\n\n' | grep -vE '^(-|$)' | sed -n 2p)
if [ -n "$REFSPEC" ]; then
  NAME="${REFSPEC#*:}"; REV="${REFSPEC%%:*}"
  [ -z "$REV" ] && exit 0
  NAME="${NAME#refs/heads/}"
else
  NAME=$(g branch --show-current); REV=HEAD
fi
[ "$REV" = HEAD ] || REV="${REV#refs/heads/}"
[ -z "$NAME" ] && exit 0

# Dev base per Hotfix Flow: public-app / admin-portal branches MR into <app>/dev
DEV_BASE=origin/dev
case "$NAME" in
  */public-app/*) DEV_BASE=origin/public-app/dev ;;
  */admin-portal/*) DEV_BASE=origin/admin-portal/dev ;;
esac
ref_ok() { g rev-parse --verify -q "$1^{commit}" >/dev/null; }

# Stacked part N>1 compares against part N-1 (remote, else local, else dev);
# part 1 and a plain -test branch compare against dev. STEM = stack prefix
# for the split hint (an oversized part re-splits under the same prefix).
STEM="$NAME"
if [[ "$NAME" =~ ^(.*[-_]test-)([0-9]+)$ ]]; then
  N=$((10#${BASH_REMATCH[2]}))
  STEM="${BASH_REMATCH[1]%-}"
  BASE="$DEV_BASE"
  if [ "$N" -gt 1 ]; then
    PREV="${BASH_REMATCH[1]}$((N-1))"
    if ref_ok "refs/remotes/origin/$PREV"; then BASE="origin/$PREV"
    elif ref_ok "refs/heads/$PREV"; then BASE="$PREV"
    fi
  fi
elif [[ "$NAME" =~ [-_]test$ ]]; then
  BASE="$DEV_BASE"
else
  exit 0
fi
ref_ok "$BASE" && ref_ok "$REV" || exit 0
# MR flow pushes the branch BEFORE merging dev (desc/link drafted meanwhile):
# first push without dev merged → three-dot counts release-only commits → skip;
# the merge-commit push (branch now on origin) is checked.
if ! ref_ok "refs/remotes/origin/$NAME" && ! g merge-base --is-ancestor "$BASE" "$REV"; then
  exit 0
fi

# Three-dot = exactly what the MR diff shows
FILES=$(g diff --name-only "$BASE...$REV") || exit 0
COUNT=$(printf '%s\n' "$FILES" | grep -c .)
[ "$COUNT" -le "$MAX" ] && exit 0

# Single-use override: this oversized push passes, the next one asks again
marker_fresh "$MARK" && { rm -f "$MARK"; exit 0; } # one-shot, TTL (hook-lib)

# DRY: decision JSON from hook-lib pretool_decision
pretool_decision deny "CLAUDE.md MR step 2b: '$NAME' MR would carry $COUNT files vs $BASE — max $MAX. Split into stacked MRs: ${STEM}-1 -> $DEV_BASE, ${STEM}-2 built on -1 (MR -> -1), ..., each <=$MAX files, grouped by related files. User explicitly OKs pushing it as ONE MR -> main loop: touch /tmp/claude-mr-size-ok-$SID (own call) ; retry."
exit 0
