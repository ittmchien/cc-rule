#!/bin/bash
# Stop hook (main loop only): core.md "Language" (long prose with almost no Vietnamese letters) and
# "Linear Ticket Links" (bare DP-/CU- ID outside code) on the final reply → block the stop once.
# Applies everywhere (rules are global, not ~/company only).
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

# perl (Unicode): strip code (copy-paste text, commit footers), URLs, paths; lang = >=200 prose chars
# with <3 Vietnamese letters; links = DP-/CU- ID not opening a `[ID](` link.
# ponytail: heuristics; 3+ stray Vietnamese letters pass, `[fix DP-1](…)` counts as bare — loosen if it bites.
VERDICT=$(printf '%s' "$MSG" | perl -CS -Mutf8 -0777 -ne '
  s/```.*?```//gs; s/~~~.*?~~~//gs; s/```.*\z//s;
  s/`[^`]*`//g;
  s{\bhttps?://\S+}{}g;
  s{(?:^|(?<=\s))(?:~|\.{0,2})?/[\w.@/-]+}{}g;
  s{\b[\w.@-]+(?:/[\w.@-]+)+}{}g;
  my %seen; my @bare = grep { !$seen{$_}++ } /(?<!\[)\b(DP-\d+|CU-[0-9a-z]+)\b(?!\]\()/g;
  s/\s+/ /g;
  my $len = length $_;
  my $vi = () = /[àáảãạăắằẳẵặâấầẩẫậèéẻẽẹêếềểễệìíỉĩịòóỏõọôốồổỗộơớờởỡợùúủũụưứừửữựỳýỷỹỵđ]/gi;
  print "lang\n" if $len >= 200 && $vi < 3;
  print "links @bare\n" if @bare;
')
[ -n "$VERDICT" ] || exit 0

REASON=""
grep -q '^lang' <<< "$VERDICT" && REASON="Reply must be Vietnamese (core.md Language). Rewrite the final report in Vietnamese; keep code/commits/paths English. "
BARE=$(sed -n 's/^links //p' <<< "$VERDICT")
[ -n "$BARE" ] && REASON="${REASON}Bare ticket ID(s) $BARE (core.md Linear Ticket Links): write [DP-XXXX](https://linear.app/diaflow/issue/DP-XXXX) / [CU-<id>](https://app.clickup.com/t/<id>); copy-paste text and commit footers go in a code block."
jq -cn --arg r "$REASON" '{decision:"block",reason:$r}'
exit 0
