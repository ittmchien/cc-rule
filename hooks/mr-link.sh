#!/bin/bash
# MR link pin (CLAUDE.md MR Title & Description): a sent MR link stays pinned in the statusline
# (cc-statusline `mr` section reads the state file) until its source branch is merged into the target.
#   mr-link.sh save <repo-root> <source-branch> <target> <markdown-link>   main loop, own Bash call after a send
#   mr-link.sh check                                                     UserPromptSubmit hook (stdin = hook JSON)
# State: one TSV file per session (repo, source, target, link, turn); old 4-column rows count as turn 0.
# check: per entry, source tip ancestor of origin/<target> (local refs) or source in <sid>.gone → dropped;
# every MR_LINK_CHECK_EVERY (3) prompts a detached fetch refreshes refs (SSH outlasts a hook budget).
# No output, never blocks.
# ponytail: ancestry test misses squash/rebase merges (kept until the source branch is deleted on origin).
set -u
STATE_DIR=${MR_LINK_STATE_DIR:-$HOME/.claude/hooks/state/mr-link}
FETCH_SECS=${MR_LINK_FETCH_SECS:-10} # detached fetch cap (hung SSH); gitlab SSH handshake ~4.5s

case "${1:-}" in
  save)
    SID=${CLAUDE_CODE_SESSION_ID:?mr-link save: CLAUDE_CODE_SESSION_ID unset}
    [ $# -eq 5 ] || { echo "usage: mr-link.sh save <repo-root> <source-branch> <target> <markdown-link>" >&2; exit 2; }
    ROOT=$(git -C "$2" rev-parse --show-toplevel 2>/dev/null) || { echo "mr-link save: not a git repo: $2" >&2; exit 2; }
    mkdir -p "$STATE_DIR"
    F="$STATE_DIR/$SID"
    # A send supersedes this repo's links from earlier turns (split → merged MR, retitle); links sent in
    # the same turn (dev + admin-portal/dev) stay together. Turn = prompt count in <sid>.n.
    # ponytail: a later turn resending only one of two live same-repo MRs drops the other.
    TURN=$(cat "$F.n" 2>/dev/null || echo 0)
    { [ -f "$F" ] && awk -F'\t' -v r="$ROOT" -v s="$3" -v t="$4" -v n="$TURN" \
        '!($1 == r && (($2 == s && $3 == t) || $5 == "" || $5 + 0 < n + 0))' "$F"
      printf '%s\t%s\t%s\t%s\t%s\n' "$ROOT" "$3" "$4" "$5" "$TURN"; } > "$F.tmp" && mv "$F.tmp" "$F"
    echo "saved: $3 → $4"
    ;;
  check)
    SID=$(jq -r '.session_id // empty' 2>/dev/null) || exit 0
    F="$STATE_DIR/$SID"
    [ -n "$SID" ] && [ -s "$F" ] || exit 0
    N=$(( $(cat "$F.n" 2>/dev/null || echo 0) + 1 )); echo "$N" > "$F.n"
    IS_FETCH_TURN=$(( N % ${MR_LINK_CHECK_EVERY:-3} == 1 ))
    TIMEOUT=$(command -v timeout || command -v gtimeout)
    KEEP=""
    # fd 3: git/ssh inside the loop must not swallow the state file from stdin
    while IFS=$'\t' read -r ROOT SRC TGT LINK TURN <&3; do
      [ -n "$LINK" ] && [ -d "$ROOT" ] || continue # malformed / repo gone → dropped
      # Source deleted on origin (seen by an earlier background fetch) → MR closed/merged.
      grep -qxF "$ROOT	$SRC" "$F.gone" 2>/dev/null && continue
      TIP=$(git -C "$ROOT" rev-parse -q --verify "refs/remotes/origin/$SRC" 2>/dev/null ||
        git -C "$ROOT" rev-parse -q --verify "refs/heads/$SRC" 2>/dev/null)
      # Merged (pushed tip already in the target) → dropped for good. No tip/target locally → keep (fail open).
      [ -n "$TIP" ] && git -C "$ROOT" merge-base --is-ancestor "$TIP" "refs/remotes/origin/$TGT" 2>/dev/null && continue
      KEEP="$KEEP$ROOT	$SRC	$TGT	$LINK	$TURN
"
      [ "$IS_FETCH_TURN" -eq 1 ] || continue
      # One round-trip for both refs; a deleted source fails with "couldn't find remote ref" → gone list.
      ( ERR=$(GIT_TERMINAL_PROMPT=0 ${TIMEOUT:+$TIMEOUT "$FETCH_SECS"} git -C "$ROOT" fetch -q origin "$TGT" "$SRC" 2>&1 >/dev/null)
        [[ "$ERR" == *"couldn't find remote ref $SRC"* ]] && printf '%s\t%s\n' "$ROOT" "$SRC" >> "$F.gone"
      ) </dev/null >/dev/null 2>&1 &
    done 3< "$F"
    if [ -z "$KEEP" ]; then rm -f "$F" "$F.n" "$F.gone"; exit 0; fi
    printf '%s' "$KEEP" > "$F.tmp" && mv "$F.tmp" "$F"
    ;;
  *) echo "usage: mr-link.sh save <repo-root> <source-branch> <target> <markdown-link> | check" >&2; exit 2 ;;
esac
exit 0
