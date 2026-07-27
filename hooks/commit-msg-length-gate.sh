#!/bin/bash
# PreToolUse hook (Bash git commit): enforce CLAUDE.md "Commit Messages" rule —
# subject <100 chars (overflow -> body). Company-repo scope via gate-lib.sh.
# Deterministic gate so the rule fires without relying on Claude recalling it
# mid-session (mirrors why code-review gate "runs" but this rule got skipped).
set -u
IN=$(cat)
CMD=$(printf '%s' "$IN" | jq -r '.tool_input.command // empty')
[ -z "$CMD" ] && exit 0
# self-filter: only git commit commands reach the scope resolution
printf '%s' "$CMD" | grep -qE '(^|[[:space:]&;|(])git([[:space:]]+-C[[:space:]]+[^[:space:]]+)?[[:space:]]+([^[:space:]]+[[:space:]]+)*commit([[:space:]]|$)' || exit 0
CWD=$(printf '%s' "$IN" | jq -r '.cwd // empty')
[ -z "$CWD" ] && exit 0

decide() {
  jq -cn --arg d "$1" --arg r "$2" \
    '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:$d,permissionDecisionReason:$r}}'
  exit 0
}

. "$HOME/.claude/hooks/gate-lib.sh"
[ "$IN_SCOPE" -eq 0 ] && exit 0

# Extract the commit subject. Two shapes Claude actually emits:
#  1. heredoc:  git commit -m "$(cat <<'EOF'\n<subject>\n...\nEOF\n)"
#     -> subject is the first line after the heredoc opener
#  2. inline:   git commit -m "<subject>" [-m "<body>"]
#     -> subject is the first -m value, up to the closing quote
if printf '%s' "$CMD" | grep -qE '<<-?['\''"]?[A-Za-z_]'; then
  SUBJECT=$(printf '%s' "$CMD" | awk '
    !found && /<<-?['\''"]?[A-Za-z_][A-Za-z0-9_]*['\''"]?/ {found=1; next}
    found {print; exit}')
else
  SUBJECT=$(printf '%s' "$CMD" \
    | grep -oE "(-m|--message)[[:space:]=]+['\"][^'\"]*" \
    | head -1 \
    | sed -E "s/^(-m|--message)[[:space:]=]+['\"]//")
fi

# Can't parse a subject (editor commit, --amend w/o -m, exotic quoting) -> allow;
# never block a commit we didn't actually measure.
[ -z "$SUBJECT" ] && exit 0

LEN=${#SUBJECT}
if [ "$LEN" -ge 100 ]; then
  decide deny "CLAUDE.md Commit Messages: subject is $LEN chars — must be <100 (else commitlint fails). Shorten the subject; move detail to the body. Subject: '$SUBJECT'"
fi
exit 0
