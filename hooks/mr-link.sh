#!/bin/bash
# MR link pin (CLAUDE.md MR Title & Description): a sent MR link stays pinned in the statusline
# (cc-statusline `mr` section reads the state file) until its source branch is merged into the target.
#   mr-link.sh save <repo-root> <source-branch> <target> <markdown-link>   main loop, own Bash call after a send
#   mr-link.sh check                                                     UserPromptSubmit hook (stdin = hook JSON)
#   mr-link.sh autosave                                                  Stop hook: pins links the reply sent but never saved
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
  autosave)
    # Stop backstop: a reply carried a prefilled GitLab MR link whose `save` was skipped → statusline kept the old MR.
    # Each link → repo root (origin path = link project; prefers the checkout on the source branch) → `save`.
    # Rows already pinned are left alone (a resend must not supersede its siblings).
    # ponytail: GitLab `/-/merge_requests/new` links only; no matching local clone → skipped.
    IN=$(cat)
    . "$(dirname "$0")/hook-lib.sh" || exit 0
    is_subagent "$IN" && exit 0
    TRANSCRIPT=$(jq -r '.transcript_path // empty' <<<"$IN" 2>/dev/null)
    SID=$(jq -r '.session_id // empty' <<<"$IN" 2>/dev/null)
    CWD_ROOT=$(git -C "$(jq -r '.cwd // empty' <<<"$IN" 2>/dev/null)" rev-parse --show-toplevel 2>/dev/null)
    [ -r "$TRANSCRIPT" ] && [ -n "$SID" ] || exit 0
    # Final reply only: assistant text after the last user entry (tool results count as user entries).
    TEXT=$(jq -rs '(map(.type == "user") | rindex(true) // -1) as $u
      | [ .[$u+1:][] | select(.type == "assistant") | .message.content
          | if type == "array" then .[] | select(.type == "text") | .text else empty end ] | join("\n")' \
      "$TRANSCRIPT" 2>/dev/null) || exit 0
    F="$STATE_DIR/$SID"
    origin_path() { git -C "$1" remote get-url origin 2>/dev/null | sed -E 's#^[a-z+]+://[^/]*/##; s#^[^/@]+@[^:/]+:##; s#\.git$##'; }
    decode() { printf '%b' "$(sed 's/%/\\x/g' <<<"$1")"; }
    while IFS= read -r MD; do
      [ -n "$MD" ] || continue
      URL=${MD#*](}; URL=${URL%)}
      PROJ=${URL%%/-/merge_requests/new*}; PROJ=${PROJ#*://*/}
      SRC=$(decode "$(sed -nE 's/.*merge_request\[source_branch\]=([^&]*).*/\1/p' <<<"$URL")")
      TGT=$(decode "$(sed -nE 's/.*merge_request\[target_branch\]=([^&]*).*/\1/p' <<<"$URL")")
      [ -n "$SRC" ] && [ -n "$TGT" ] || continue
      BEST=""
      for C in "$CWD_ROOT" $(cut -f1 "$F" 2>/dev/null) "$HOME"/company/*/; do
        [ -e "$C/.git" ] && [ "$(origin_path "$C")" = "$PROJ" ] || continue
        [ "$(git -C "$C" symbolic-ref -q --short HEAD 2>/dev/null)" = "$SRC" ] && { BEST=$C; break; }
        BEST=${BEST:-$C}
      done
      [ -n "$BEST" ] || continue
      ROOT=$(git -C "$BEST" rev-parse --show-toplevel 2>/dev/null) || continue
      awk -F'\t' -v r="$ROOT" -v s="$SRC" -v t="$TGT" '$1 == r && $2 == s && $3 == t { f = 1 } END { exit !f }' "$F" 2>/dev/null && continue
      CLAUDE_CODE_SESSION_ID=$SID "$0" save "$ROOT" "$SRC" "$TGT" "$MD" >/dev/null 2>&1
    done < <(grep -oE '\[[^]]*\]\([^)]*/-/merge_requests/new\?[^)]*\)' <<<"$TEXT")
    ;;
  *) echo "usage: mr-link.sh save <repo-root> <source-branch> <target> <markdown-link> | check | autosave (Stop hook)" >&2; exit 2 ;;
esac
exit 0
