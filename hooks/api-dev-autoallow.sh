#!/bin/bash
# PreToolUse (WebFetch|Bash): auto-approve HTTP calls whose every URL host contains
# "dev" but not "devtify". Never denies — no match = normal permission flow.
set -euo pipefail

INPUT=$(cat)
TOOL=$(printf '%s' "$INPUT" | jq -r '.tool_name // empty')

# Host matches when it contains "dev" and not "devtify" (case-insensitive).
is_dev_host() {
  local h
  h=$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]')
  [[ $h == *dev* && $h != *devtify* ]]
}

# Every http(s) URL in $1 must hit a dev host; at least one URL required.
# Authority is cut whole, then userinfo + port stripped (`dev:pw@evil.com` → evil.com).
all_urls_dev() {
  local hosts h
  hosts=$(printf '%s' "$1" | grep -oiE 'https?://[^/[:space:]"'\''?#]+' | sed -E 's#^[a-zA-Z]+://##; s#^.*@##; s#:[0-9]*$##') || return 1
  [[ -n $hosts ]] || return 1
  while IFS= read -r h; do is_dev_host "$h" || return 1; done <<<"$hosts"
}

allow() {
  jq -n --arg r "$1" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "allow", permissionDecisionReason: $r}}'
  exit 0
}

case "$TOOL" in
  WebFetch)
    URL=$(printf '%s' "$INPUT" | jq -r '.tool_input.url // empty')
    all_urls_dev "$URL" && allow "dev API domain auto-approved"
    ;;
  Bash)
    CMD=$(printf '%s' "$INPUT" | jq -r '.tool_input.command // empty')
    # Only a lone curl (optionally piped into read-only filters): chaining, substitution,
    # redirects, file uploads (@file, -T) or config files (-K) fall back to the prompt.
    [[ $CMD == *$'\n'* ]] && exit 0
    printf '%s' "$CMD" | grep -qE '[;&<>`]|\$\(|(^|[[:space:]])(-T|--upload-file|-K|--config)([[:space:]=]|$)|(^|[[:space:]=])["'\'']?@' && exit 0
    IFS='|' read -ra SEGS <<<"$CMD"
    [[ ${SEGS[0]} =~ ^[[:space:]]*curl[[:space:]] ]] || exit 0
    for seg in "${SEGS[@]:1}"; do
      [[ $seg =~ ^[[:space:]]*(jq|head|tail|grep|rg|wc)([[:space:]]|$) ]] || exit 0
    done
    all_urls_dev "${SEGS[0]}" && allow "curl to dev API domain auto-approved"
    ;;
esac
exit 0
