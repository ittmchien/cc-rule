#!/bin/bash
# PreToolUse (Bash): gate markers are MAIN-LOOP authority — a subagent writing a REAL marker would
# self-approve past the gates. Main loop flows free; a subagent is denied only when, after (a) dropping
# cat/tee heredoc data bodies: (b) it names an absolute real marker location (MARKER_RE) and is not
# read-only, or (c) a write destination is a cwd-relative bare marker name. Bare mentions and fake
# markers under other dirs (test fixtures) pass.
# ponytail: token heuristics, not a shell parser. Missed: `D=/tmp; touch $D/claude-reviewed-x`, relative
# writes inside interpreter code, sudo/wrapper writes, a cat/tee-written file run later. Upgrade: real
# shell parse (shfmt AST) resolving vars + cwd.
set -u
# shared marker list: MARKER_NAMES/MARKER_RE/MARKER_CMD_RE + log_subagent_block live in hook-lib.sh
. "$(dirname "$0")/hook-lib.sh"
IN=$(cat)
AGENT_TYPE=$(printf '%s' "$IN" | jq -r '.agent_type // empty')
CMD=$(printf '%s' "$IN" | jq -r '.tool_input.command // empty')
# Main loop flows free except hook-only proof markers (HOOK_ONLY_MARKER_NAMES, checked below).
[ -z "$AGENT_TYPE" ] && ! printf '%s' "$CMD" | grep -qE "claude-($HOOK_ONLY_MARKER_NAMES)-" && exit 0
# cheap pre-filter: nothing marker-ish anywhere → allow
printf '%s' "$CMD" | grep -qE "$MARKER_CMD_RE" || exit 0

# (a) Drop bodies of heredocs consumed by cat/tee/codex-exec.sh (data, not commands). The `<<'EOF'`
# line stays. Kept (fail closed): heredocs fed to interpreters, `$(`/backtick before the
# `<<` (`bash -c "$(cat <<EOF`), here-strings.
strip_data_heredocs() {
  awk -v q="'" '
    skip { t = $0; if (tabs) sub(/^\t+/, "", t); if (t == delim) skip = 0; next }
    {
      print
      idx = index($0, "<<")
      if (!idx || substr($0, idx, 3) == "<<<") next
      pre = substr($0, 1, idx - 1); rest = substr($0, idx + 2)
      tabs = 0; if (substr(rest, 1, 1) == "-") { tabs = 1; rest = substr(rest, 2) }
      sub("^[ \t]*[\"" q "]?", "", rest)
      if (!match(rest, /^[A-Za-z0-9_]+/)) next
      delim = substr(rest, 1, RLENGTH); tail = substr(rest, RLENGTH + 1)
      if (pre !~ /(^|[^A-Za-z0-9_.\/-])(cat|tee)([ \t]|$)/ && pre !~ /codex-exec\.sh/) next
      if (pre ~ /\$\(|`/) next
      interp = "(^|[|;&(][ \t]*)(bash|sh|zsh|dash|ksh|python[0-9.]*|node|perl|ruby|php|osascript|deno|bun)([ \t]|$)"
      if (pre ~ interp || tail ~ interp) next
      skip = 1
    }'
}
CHK=$(printf '%s\n' "$CMD" | strip_data_heredocs)

# (c) cwd-relative write of a bare marker name: destination of `>`/`>>`, any arg of
# touch/tee, last arg of cp/mv/ln/install. Exit 0 = found. $1 = marker names (default MARKER_NAMES).
has_bare_marker_write() {
  awk -v names="${1:-$MARKER_NAMES}" -v q="'" '
    function bare(w) {
      sub("^[\"" q "(]+", "", w)
      return w ~ ("^claude-(" names ")-") && w !~ /\//
    }
    BEGIN { RS = "[;&|\n]+" }
    {
      line = $0; gsub(/>+/, " & ", line)
      n = split(line, f, /[ \t]+/)
      s = 1
      while (s <= n && (f[s] == "" || f[s] ~ /^(then|do|else|time|nohup|command|!)$/)) s++
      head = f[s]
      for (i = s; i < n; i++) if (f[i] ~ /^>+$/ && bare(f[i + 1])) { found = 1 }
      if (head == "touch" || head == "tee") { for (i = s + 1; i <= n; i++) if (bare(f[i])) found = 1 }
      else if (head ~ /^(cp|mv|ln|install)$/ && bare(f[n])) found = 1
    }
    END { exit !found }'
}

# Read-only = no redirect/heredoc/`<(`/`$(`/backtick AND every ;&| newline segment starts
# with an allow-listed read-only command (write commands are denied as segment heads).
# ponytail: token-based, not a shell parser; `;&|` inside quotes split too → may deny, fine (fail closed).
READONLY_CMDS=' test [ [[ ls cat stat head tail wc grep echo printf '
is_read_only_cmd() {
  local cmd="$1" segs seg first
  printf '%s' "$cmd" | grep -qF -e '>' -e '<<' -e '<(' -e '$(' -e '`' && return 1
  segs=$(printf '%s' "$cmd" | tr ';&|' '\n\n\n')
  while IFS= read -r seg; do
    set -f; set -- $seg; set +f # word-split without globbing
    first="${1:-}"
    [ -z "$first" ] && continue
    case "$READONLY_CMDS" in *" $first "*) ;; *) return 1 ;; esac
  done <<< "$segs"
  return 0
}

# Main loop: hook-only proof (HOOK_ONLY_MARKER_NAMES) — real /tmp location or bare relative write, not read-only → deny.
# Fake markers under other dirs (hook tests) pass, like (b)/(c).
if [ -z "$AGENT_TYPE" ]; then
  if { printf '%s' "$CHK" | grep -qE "/tmp/claude-($HOOK_ONLY_MARKER_NAMES)-" && ! is_read_only_cmd "$CHK"; } ||
     printf '%s\n' "$CHK" | has_bare_marker_write "$HOOK_ONLY_MARKER_NAMES"; then
    # Per marker: which hook records it + the legit path.
    case "$(printf '%s' "$CHK" | grep -oE "claude-($HOOK_ONLY_MARKER_NAMES)-" | head -1)" in
      claude-rule-trim-done-) HOW='only the SubagentStop hook writes it when a `[trim]` agent finishes. Spawn the `[trim]` agent the rule-trim gate names, wait for it, retry the commit.' ;;
      claude-codex-draft-) HOW='recorded by codex-test-gate.sh after a real `codex exec` / codex-companion draft by the writing agent (pending-* = its auto-backgrounded run). Run Codex per ~/.claude/agents/tdd-tester.md step 2, or use the codex-test-ok escape the gate names.' ;;
      *) HOW='only its hook records it.' ;;
    esac
    pretool_decision deny "Hook-only proof marker: never create, copy or touch it yourself — $HOW"
  fi
  exit 0
fi

# (b) absolute real marker location (checked after (a)), not read-only → deny
if printf '%s' "$CHK" | grep -qE "$MARKER_RE"; then
  is_read_only_cmd "$CHK" || DENY=1
fi
# (c) bare relative marker write (never read-only: it is a write by construction)
[ -z "${DENY:-}" ] && printf '%s\n' "$CHK" | has_bare_marker_write && DENY=1
[ -z "${DENY:-}" ] && exit 0

# SBG: main loop can't see this deny (subagent's own tool result), so log it
# for subagent-blocked-gate.sh (Stop hook) to surface. One line per block.
# ponytail: whitespace-split match, not a real shell tokenizer — quoted paths
# with spaces won't isolate cleanly, good enough for the marker-path case.
SID=$(printf '%s' "$IN" | jq -r '.session_id // "nosession"')
MATCH=$(printf '%s' "$CHK" | tr ' ' '\n' | grep -E "$MARKER_CMD_RE" | tr '\n' ',' | sed 's/,$//')
log_subagent_block "$SID" "$AGENT_TYPE" "$MATCH" "$CMD"

# DRY: shared decision JSON (hook-lib)
pretool_decision deny 'Gate markers are main-loop authority. Only EDITING file text that merely mentions a marker name (python/sed/heredoc rewrite)? Redo it with the Edit/Write tool — allowed, not a workaround — and carry on. Otherwise do NOT retry or work around: stop this step, finish what you can, and make the FIRST line of your final report: `BLOCKED: <marker> needed — <why/what you were doing>`. Main loop is notified automatically.'
exit 0
