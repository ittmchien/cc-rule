#!/bin/bash
# PreToolUse hook (Bash git commit): enforce CLAUDE.md "Commit Messages" rule —
# subject <100 chars (overflow -> body), body lines <=100, bare DP-XXXX or
# CU-<id> ticket footer. Company-repo scope via gate-lib.sh.
# Deterministic gate so the rule fires without relying on Claude recalling it
# mid-session (mirrors why code-review gate "runs" but this rule got skipped).
set -u
IN=$(cat)
CMD=$(printf '%s' "$IN" | jq -r '.tool_input.command // empty')
[ -z "$CMD" ] && exit 0
# self-filter: only git commit commands reach the scope resolution
# (DRY: shared command-position matcher + decision JSON from hook-lib)
. "$(dirname "$0")/hook-lib.sh"
is_git_commit "$CMD" || exit 0
CWD=$(printf '%s' "$IN" | jq -r '.cwd // empty')
[ -z "$CWD" ] && exit 0

decide() { pretool_decision "$1" "$2"; exit 0; }

. "$HOME/.claude/hooks/gate-lib.sh"
[ "$IN_SCOPE" -eq 0 ] && exit 0

# Extract the commit subject. Two shapes Claude actually emits:
#  1. heredoc:  git commit -m "$(cat <<'EOF'\n<subject>\n...\nEOF\n)"
#     -> subject is the first line after the heredoc opener
#  2. inline:   git commit -m "<subject>" [-m "<body>"]
#     -> each -m value up to its matching closing quote (may span lines);
#        values joined by a blank line, as git joins -m paragraphs
# ponytail: escaped quotes inside a value (\") cut it short; add a real
# parser if that shows up in practice.
if printf '%s' "$CMD" | grep -qE '<<-?['\''"]?[A-Za-z_]'; then
  MARKER=$(printf '%s' "$CMD" | grep -oE "<<-?['\''\"]?[A-Za-z_][A-Za-z0-9_]*" | head -1 | sed -E "s/^<<-?['\''\"]?//")
  MSG=$(printf '%s' "$CMD" | awk -v m="$MARKER" '
    !found && /<<-?['\''"]?[A-Za-z_][A-Za-z0-9_]*['\''"]?/ {found=1; next}
    found && $0 == m {exit}
    found')
else
  MSG=$(printf '%s' "$CMD" | tr '\n' '\001' \
    | grep -oE "(-m|--message)[[:space:]=]+(\"[^\"]*\"|'[^']*')" \
    | sed -E "s/^(-m|--message)[[:space:]=]+['\"]//; s/['\"]\$//" \
    | awk 'NR>1{print ""} 1' | tr '\001' '\n')
fi

# Can't parse a message (editor commit, --amend w/o -m, exotic quoting) -> allow;
# never block a commit we didn't actually measure.
[ -z "$MSG" ] && exit 0

SUBJECT=$(printf '%s\n' "$MSG" | head -1)
LEN=${#SUBJECT}
if [ "$LEN" -ge 100 ]; then
  decide deny "CLAUDE.md Commit Messages: subject is $LEN chars — must be <100 (else commitlint fails). Shorten the subject; move detail to the body. Subject: '$SUBJECT'"
fi

# Conventional subject (Commit Messages rule): type(scope)!: text. Merge commits
# (MERGE_HEAD pending or git's "Merge ..." text) and git's default `Revert "..."`
# subjects are exempt.
IS_MERGE=0
is_merging "$REPO_ROOT" && IS_MERGE=1 # DRY: shared MERGE_HEAD test (hook-lib)
if [ "$IS_MERGE" -eq 0 ] && ! printf '%s' "$SUBJECT" | grep -qE '^(Merge |Revert ")' &&
   ! printf '%s' "$SUBJECT" | grep -qE '^(feat|fix|chore|docs|refactor|test|perf|style|build|ci|revert)(\([^)]+\))?!?: .+'; then
  decide deny "CLAUDE.md Commit Messages: subject must be conventional — '<type>(<scope>)?: <text>' with type in feat|fix|chore|docs|refactor|test|perf|style|build|ci|revert (e.g. 'fix(builder): keep popover on caret'). Subject: '$SUBJECT'"
fi

# commitlint body-max-line-length: every body line must be <=100 chars too —
# subject-only checking let long bullets through and commitlint kept failing
LONG=$(printf '%s\n' "$MSG" | awk 'NR>1 && length($0)>100 {printf "line %d (%d chars): %s\n", NR, length($0), substr($0,1,70); exit}')
if [ -n "$LONG" ]; then
  decide deny "CLAUDE.md Commit Messages: body line over 100 chars (commitlint body-max-line-length fails). Wrap or split it into shorter bullets. $LONG"
fi

# Ticket footer: last non-empty line is a bare ticket ID after a blank line, never
# in the subject. DP = Linear "diaflow platform" → diaflow repos (origin remote
# has "diaflow") only; other repos track work in ClickUp (CU-<id>, lowercase alnum).
# Merge commits exempt (git-generated message). Repos the user said have no
# tracker yet are listed (one root path per line) in ~/.claude/no-ticket-repos
# (user config, not a marker) and skip the footer check.
if git -C "$REPO_ROOT" remote get-url origin 2>/dev/null | grep -qi 'diaflow'; then
  TICKET_RE='DP-[0-9]+'; TICKET_FMT='`DP-XXXX` (Linear, diaflow repo)'
else
  TICKET_RE='CU-[0-9a-z]+'; TICKET_FMT='`CU-<id>` (ClickUp, non-diaflow repo)'
fi
NO_TICKET_REPOS="$HOME/.claude/no-ticket-repos"
IS_NO_TICKET_REPO=0
grep -qxF "$REPO_ROOT" "$NO_TICKET_REPOS" 2>/dev/null && IS_NO_TICKET_REPO=1
if [ "$IS_MERGE" -eq 0 ] && [ "$IS_NO_TICKET_REPO" -eq 0 ]; then
  HAS_FOOTER=$(printf '%s\n' "$MSG" | awk -v re="^($TICKET_RE)\$" '{l[NR]=$0} NF{n=NR} END{print (n>2 && l[n] ~ re && l[n-1] !~ /[^[:space:]]/)}')
  # Subject bans both trackers' IDs, not only this repo's.
  if [ "$HAS_FOOTER" != 1 ] || printf '%s' "$SUBJECT" | grep -qE 'DP-[0-9]+|CU-[0-9a-z]+'; then
    HINT=$(git -C "$REPO_ROOT" branch --show-current 2>/dev/null | grep -oiE 'DP-[0-9]+' | head -1 | tr '[:lower:]' '[:upper:]')
    decide deny "CLAUDE.md Commit Messages: last line must be bare ticket ID $TICKET_FMT after a blank line, never in subject. Source: user's message > Linear/ClickUp task being worked > branch name (task done on another task's branch → that task's ID); none → ASK user.${HINT:+ Branch suggests $HINT.}"
  fi
fi
exit 0
