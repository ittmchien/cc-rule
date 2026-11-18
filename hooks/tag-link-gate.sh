#!/bin/bash
# CLAUDE.md MR Title & Description item 6 (tag links): a prefilled new-tag link (GitLab `/-/tags/new?…&ref=`,
# GitHub `/releases/new?…&target=`) must point at the BRANCH (`release`, `<p>/release`), never a
# commit SHA — the user tags from the branch they just merged into.
#   tag-link-gate.sh   Stop (main loop): reply holds such a link whose ref/target is a hex SHA
#                      → block once with the fix
# ponytail: SHA = 7-40 hex chars; a branch literally named like hex would be flagged — accepted.
set -u
IN=$(cat)
. "$(dirname "$0")/hook-lib.sh" || exit 0
is_subagent "$IN" && exit 0
[ "$(printf '%s' "$IN" | jq -r '.stop_hook_active // false')" = true ] && exit 0

LINKS=$(printf '%s' "$IN" | jq -r '.last_assistant_message // empty' \
  | grep -oE 'https?://[^[:space:])>`"]*/(-/tags/new|releases/new)\?[^[:space:])>`"]*')
[ -n "$LINKS" ] || exit 0
printf '%s\n' "$LINKS" | grep -qE '[?&](ref|target)=[0-9a-fA-F]{7,40}(&|$)' || exit 0

jq -cn '{decision:"block",reason:"Tag link rule (global CLAUDE.md MR Title & Description 6): a new-tag link in the reply uses a commit SHA as ref/target. Rewrite every tag link with the branch name (`ref=release` / `ref=<p>/release`, GitHub `target=<branch>`), tell the user to create from that branch, and mention the branch head SHA only as info."}'
