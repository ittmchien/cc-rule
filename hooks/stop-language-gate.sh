#!/bin/bash
# Stop hook (main loop only): enforce global CLAUDE.md "Language" rule — replies
# are Vietnamese; code/commits/docs stay English. Blocks the stop once when the
# final message's prose (code, URLs, paths stripped) is long and has almost no
# Vietnamese letters. Applies everywhere (rule is global, not ~/company only).
set -u
IN=$(cat)
# Already continuing from a stop hook -> never loop.
[ "$(printf '%s' "$IN" | jq -r '.stop_hook_active // false')" = true ] && exit 0
# Main loop only: subagent payloads carry agent_type/agent_id (DRY: shared hook-lib guard).
. "$(dirname "$0")/hook-lib.sh" || exit 0
is_subagent "$IN" && exit 0

# Stop payload carries the final text directly (docs: last_assistant_message);
# fall back to the last assistant text block in the transcript JSONL.
MSG=$(printf '%s' "$IN" | jq -r '.last_assistant_message // empty')
if [ -z "$MSG" ]; then
  TP=$(printf '%s' "$IN" | jq -r '.transcript_path // empty')
  [ -f "$TP" ] && MSG=$(jq -rs '[.[] | select(.type=="assistant")] | last | .message.content // [] | if type=="array" then map(select(.type=="text") | .text) | join("\n") else . end' "$TP" 2>/dev/null)
fi
[ -z "$MSG" ] && exit 0

# perl handles Unicode: strip fenced/inline code, URLs, paths; then require
# >=200 prose chars with <3 Vietnamese-specific letters to block.
# ponytail: heuristic only; prose of 200+ chars with 3+ stray Vietnamese
# letters (e.g. a quoted word) passes — raise the threshold if it bites.
VERDICT=$(printf '%s' "$MSG" | perl -CS -Mutf8 -0777 -ne '
  s/```.*?```//gs; s/~~~.*?~~~//gs; s/```.*\z//s;
  s/`[^`]*`//g;
  s{\bhttps?://\S+}{}g;
  s{(?:^|(?<=\s))(?:~|\.{0,2})?/[\w.@/-]+}{}g;
  s{\b[\w.@-]+(?:/[\w.@-]+)+}{}g;
  s/\s+/ /g;
  my $len = length $_;
  my $vi = () = /[àáảãạăắằẳẵặâấầẩẫậèéẻẽẹêếềểễệìíỉĩịòóỏõọôốồổỗộơớờởỡợùúủũụưứừửữựỳýỷỹỵđ]/gi;
  print(($len >= 200 && $vi < 3) ? "block" : "ok");
')
[ "$VERDICT" = block ] || exit 0

jq -cn '{decision:"block",reason:"Reply must be Vietnamese (global CLAUDE.md Language rule). Rewrite the final report in Vietnamese; keep code/commits/paths English."}'
exit 0
