#!/bin/bash
# core.md "Answer Questions": a user question gets a short summary of the answer at the END
# of the final report, labelled `Summary:`.
#   answer-repeat-gate.sh prompt  UserPromptSubmit: prompt looks like a question → flag sid;
#                                 checkout far behind deployed ref → print a verify-on-ref reminder
#   answer-repeat-gate.sh stop    Stop (main loop): flagged and the reply tail lacks
#                                 `Summary:` → block once; flag cleared either way
# ponytail: question = `?` or a sentence ending in a Vietnamese question particle;
# a task phrased "…không" may be flagged — costs one extra line, accepted.
set -u
export LC_ALL=en_US.UTF-8
MODE="${1:-prompt}"
IN=$(cat)
SID=$(printf '%s' "$IN" | jq -r '.session_id // empty' 2>/dev/null)
[ -n "$SID" ] || exit 0
FLAG="$HOME/.claude/hooks/state/answer-repeat/$SID"

if [ "$MODE" = prompt ]; then
  # Drop fenced code, pasted blocks and URLs before looking for question marks.
  TEXT=$(printf '%s' "$IN" | jq -r '.prompt // empty' | perl -0pe 's/```.*?```//gs; s/<pasted_content.*?<\/pasted_content>//gs; s{https?://\S+}{}g')
  P='(không|ko|chưa|sao|gì|nào|à|hả|nhỉ|đâu|mấy|bao nhiêu|thế nào|ra sao|được không|phải không)'
  if printf '%s' "$TEXT" | grep -q '?' || printf '%s' "$TEXT" | tr '.!;\n' '\n\n\n\n' | grep -qiE "(^|[[:space:]])$P[[:space:]]*$"; then
    mkdir -p "${FLAG%/*}"; : > "$FLAG"
    # Checkout far behind deployed ref → remind to answer from that ref (core.md No Fabrication).
    # ponytail: last-fetched refs only, no fetch (prompt hook must stay fast).
    BEHIND_MIN=20
    CWD=$(printf '%s' "$IN" | jq -r '.cwd // empty'); CWD=${CWD:-.}
    for REF in origin/release origin/main origin/master; do
      git -C "$CWD" rev-parse -q --verify "$REF" >/dev/null 2>&1 && break
      REF=
    done
    N=0; [ -n "$REF" ] && N=$(git -C "$CWD" rev-list --count "HEAD..$REF" 2>/dev/null || echo 0)
    [ "$N" -ge "$BEHIND_MIN" ] && echo "core.md No Fabrication: checkout $N commits behind $REF (last fetch). Current/prod-behavior question → fetch, search $REF (git grep/show/log), not the tree; not found ≠ other team's code."
  else
    rm -f "$FLAG"
  fi
  exit 0
fi

# Stop: main loop only (DRY: shared hook-lib guard); the continuation after our own block always passes.
. "$(dirname "$0")/hook-lib.sh" || exit 0
is_subagent "$IN" && exit 0
[ -f "$FLAG" ] || exit 0
rm -f "$FLAG"
[ "$(printf '%s' "$IN" | jq -r '.stop_hook_active // false')" = true ] && exit 0
# compat: `Trả lời:` still passes for chats that loaded the old rule text before the rename
printf '%s' "$IN" | jq -r '.last_assistant_message // empty' | tail -c 2000 | grep -qE 'Summary:|Trả lời:' && exit 0
jq -cn '{decision:"block",reason:"core.md Answer Questions: the user asked a question this turn. End the final report with a `**Summary:**` line: short summary of the answer (Vietnamese)."}'
