#!/bin/bash
# mr-desc-copy: Stop hook. If the last assistant reply contains an MR description block
# ("## Changes" + bullets), copy it to the macOS clipboard (pbcopy).
# Never blocks Stop, prints nothing, fails open. MR_DESC_NO_COPY=1 -> print block to stdout (tests).
# Dedupe: sha of last copied block per session in $MR_DESC_STATE_DIR/mr-desc-<sid>.
set -u
IN=$(cat)
# Main loop only (DRY: shared hook-lib guard); lib missing → fail open.
. "$(dirname "$0")/hook-lib.sh" || exit 0
is_subagent "$IN" && exit 0
TRANSCRIPT=$(printf '%s' "$IN" | jq -r '.transcript_path // empty' 2>/dev/null)
[ -r "$TRANSCRIPT" ] || exit 0
SID=$(printf '%s' "$IN" | jq -r '.session_id // empty' 2>/dev/null)
[ -z "$SID" ] && SID=$(basename "$TRANSCRIPT" .jsonl)
if [ "${MR_DESC_NO_COPY:-}" != 1 ]; then command -v pbcopy >/dev/null 2>&1 || exit 0; fi

# Text parts of the assistant entries after the last user entry (tool_result entries count as user,
# so this is the final reply only, not mid-turn narration).
TEXT=$(jq -rs '
  (map(.type == "user") | rindex(true) // -1) as $u
  | [ .[$u+1:][] | select(.type == "assistant") | .message.content
      | if type == "array" then .[] | select(.type == "text") | .text else empty end ]
  | join("\n")' "$TRANSCRIPT" 2>/dev/null) || exit 0
[ -z "$TEXT" ] && exit 0

# Last "## Changes" block: header, then bullets / indented continuations / blank lines.
# Ends at a code fence, a heading or any other line. Needs >=1 bullet; trailing blanks trimmed.
BLOCK=$(printf '%s\n' "$TEXT" | awk '
  function flush() { if (inb && bullets) last = buf; inb = 0; bullets = 0; buf = ""; blanks = "" }
  /^[[:space:]]*## Changes[[:space:]]*$/ { flush(); inb = 1; buf = $0; next }
  !inb { next }
  /^[[:space:]]*$/ { blanks = blanks "\n"; next }
  /^[[:space:]]*[-*][[:space:]]/ { buf = buf blanks "\n" $0; blanks = ""; bullets = 1; next }
  # Dash dropped by the model: a bare inline-code line is still one change → restore "- ".
  /^[[:space:]]*`[^`].*`[[:space:]]*$/ { line = $0; sub(/^[[:space:]]+/, "", line); buf = buf blanks "\n- " line; blanks = ""; bullets = 1; next }
  /^[[:space:]]+[^[:space:]]/ && bullets { buf = buf blanks "\n" $0; blanks = ""; next }
  { flush() }
  END { flush(); if (last != "") print last }
') || exit 0
[ -z "$BLOCK" ] && exit 0
# Chat bullets are inline-code spans → unwrap before copy.
BLOCK=$(printf '%s\n' "$BLOCK" | sed -E 's/^([[:space:]]*[-*][[:space:]]+)`(.*)`[[:space:]]*$/\1\2/')

STATE_DIR=${MR_DESC_STATE_DIR:-$HOME/.claude/hooks/state}
STATE_FILE="$STATE_DIR/mr-desc-$SID"
HASH=$(printf '%s' "$BLOCK" | shasum -a 256 | cut -d' ' -f1)
[ "$(cat "$STATE_FILE" 2>/dev/null)" = "$HASH" ] && exit 0

if [ "${MR_DESC_NO_COPY:-}" = 1 ]; then
  printf '%s\n' "$BLOCK"
else
  printf '%s' "$BLOCK" | pbcopy 2>/dev/null || exit 0
fi
mkdir -p "$STATE_DIR" 2>/dev/null && printf '%s' "$HASH" > "$STATE_FILE" 2>/dev/null
exit 0
