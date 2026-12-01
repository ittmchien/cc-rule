#!/bin/bash
# MR link resend (CLAUDE.md MR Title & Description 7): a sent MR link is re-sent in every later reply's
# Summary line until its source branch is merged into the target.
#   mr-link.sh save <repo-root> <source-branch> <target> <markdown-link>   main loop, own Bash call after a send
#   mr-link.sh check                                                     UserPromptSubmit hook (stdin = hook JSON)
# State: one TSV file per session (repo, source, target, link); same repo+source+target → replaced.
# check: per entry fetch target + source (short timeout; failure → local refs) → source tip ancestor of
# origin/<target> or source deleted on origin → entry dropped; else link injected. Fails open, never blocks.
# ponytail: ancestry test misses squash/rebase merges (kept until the source branch is deleted on origin).
set -u
STATE_DIR=${MR_LINK_STATE_DIR:-$HOME/.claude/hooks/state/mr-link}
FETCH_SECS=${MR_LINK_FETCH_SECS:-4} # per fetch; whole check stays under MR_LINK_BUDGET_SECS
BUDGET_SECS=${MR_LINK_BUDGET_SECS:-5}

case "${1:-}" in
  save)
    SID=${CLAUDE_CODE_SESSION_ID:?mr-link save: CLAUDE_CODE_SESSION_ID unset}
    [ $# -eq 5 ] || { echo "usage: mr-link.sh save <repo-root> <source-branch> <target> <markdown-link>" >&2; exit 2; }
    ROOT=$(git -C "$2" rev-parse --show-toplevel 2>/dev/null) || { echo "mr-link save: not a git repo: $2" >&2; exit 2; }
    mkdir -p "$STATE_DIR"
    F="$STATE_DIR/$SID"
    # Replace an older link for the same MR (re-derived title) instead of stacking duplicates.
    { [ -f "$F" ] && awk -F'\t' -v r="$ROOT" -v s="$3" -v t="$4" '!($1 == r && $2 == s && $3 == t)' "$F"
      printf '%s\t%s\t%s\t%s\n' "$ROOT" "$3" "$4" "$5"; } > "$F.tmp" && mv "$F.tmp" "$F"
    echo "saved: $3 → $4"
    ;;
  check)
    SID=$(jq -r '.session_id // empty' 2>/dev/null) || exit 0
    F="$STATE_DIR/$SID"
    [ -n "$SID" ] && [ -s "$F" ] || exit 0
    TIMEOUT=$(command -v timeout || command -v gtimeout) # absent → no fetch, local refs only
    DEADLINE=$(( $(date +%s) + BUDGET_SECS ))
    KEEP="" LINKS=""
    # fd 3: git/ssh inside the loop must not swallow the state file from stdin
    while IFS=$'\t' read -r ROOT SRC TGT LINK <&3; do
      [ -n "$LINK" ] && [ -d "$ROOT" ] || continue # malformed / repo gone → dropped
      LEFT=$(( DEADLINE - $(date +%s) )); [ "$LEFT" -gt "$FETCH_SECS" ] && LEFT=$FETCH_SECS
      if [ -n "$TIMEOUT" ] && [ "$LEFT" -gt 0 ]; then
        # One round-trip for both refs; a deleted source branch fails the fetch with "couldn't find remote ref".
        ERR=$(GIT_TERMINAL_PROMPT=0 "$TIMEOUT" "$LEFT" git -C "$ROOT" fetch -q origin "$TGT" "$SRC" 2>&1 >/dev/null)
        [[ "$ERR" == *"couldn't find remote ref $SRC"* ]] && continue
      fi
      TIP=$(git -C "$ROOT" rev-parse -q --verify "refs/remotes/origin/$SRC" 2>/dev/null ||
        git -C "$ROOT" rev-parse -q --verify "refs/heads/$SRC" 2>/dev/null)
      # Merged (pushed tip already in the target) → dropped for good. No tip/target locally → keep (fail open).
      [ -n "$TIP" ] && git -C "$ROOT" merge-base --is-ancestor "$TIP" "refs/remotes/origin/$TGT" 2>/dev/null && continue
      KEEP="$KEEP$ROOT	$SRC	$TGT	$LINK
"
      # Repo name tells same-target MRs apart (FE + BE both `dev`).
      LINKS="$LINKS $LINK (${ROOT##*/})"
    done 3< "$F"
    if [ -z "$KEEP" ]; then rm -f "$F"; exit 0; fi
    printf '%s' "$KEEP" > "$F.tmp" && mv "$F.tmp" "$F"
    jq -cn --arg l "$LINKS" '{hookSpecificOutput:{hookEventName:"UserPromptSubmit",
      additionalContext:("MR link pending (not merged yet, CLAUDE.md MR Title & Description 7) → append to the **Summary:** line of this reply (no Summary → add one), same link, no re-derive:" + $l)}}'
    ;;
  *) echo "usage: mr-link.sh save <repo-root> <source-branch> <target> <markdown-link> | check" >&2; exit 2 ;;
esac
exit 0
