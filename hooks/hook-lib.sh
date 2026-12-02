#!/bin/bash
# Shared helpers for CLAUDE.md gate hooks (sourced, not executed).

# Agent display name (dialog titles, banner sender app); written by bin/setup-agent.sh, "Claude" when absent.
# `read` builtin, not $(head): sourcing this lib forks nothing, so hooks may source it before early exits.
AGENT_NAME=
{ IFS= read -r AGENT_NAME <"${AGENT_NAME_FILE:-$HOME/.claude/agent-name}"; } 2>/dev/null
AGENT_NAME=${AGENT_NAME:-Claude}

# Native Windows = Git Bash / MSYS2 / Cygwin. $OSTYPE is a bash variable: no uname fork per hook.
case "${OSTYPE:-}" in msys* | cygwin*) CC_WIN=1 ;; *) CC_WIN=0 ;; esac

# Windows path (C:\a\b, C:/a/b) → Git Bash form /c/a/b so prefix checks against $HOME (/c/Users/…) match; else as is.
# ponytail: only the drive letter is lowercased — other case differences vs $HOME still miss; case-fold if seen.
norm_path() {
  local p=$1
  [ "$CC_WIN" = 1 ] || { printf '%s' "$p"; return; }
  p=${p//\\//}
  case "$p" in [A-Za-z]:/* | [A-Za-z]:) p="/$(printf '%s' "${p:0:1}" | tr '[:upper:]' '[:lower:]')${p:2}" ;; esac
  printf '%s' "$p"
}

# Windows: payload path fields in IN (cwd, scratchpad_dir, tool_input file/notebook/script path, bashEditDiff files)
# → norm_path form, in place. Other OS: no-op, no fork. Bad JSON / jq error → IN unchanged (fail open).
NORM_PAYLOAD_JQ='def np: gsub("\\\\"; "/") | sub("^(?<d>[A-Za-z]):(?=/|$)"; "/\(.d | ascii_downcase)");
  reduce (paths(type == "string") | select(. == ["cwd"] or . == ["scratchpad_dir"]
    or (length == 2 and .[0] == "tool_input" and (.[1] | IN("file_path", "notebook_path", "path", "scriptPath")))
    or (.[0:2] == ["tool_response", "bashEditDiff"] and (.[-1] == "filePath" or .[-2] == "changedFiles"))))
  as $p (.; setpath($p; getpath($p) | np))'
norm_payload() {
  local out
  [ "$CC_WIN" = 1 ] || return 0
  out=$(jq -c "$NORM_PAYLOAD_JQ" <<< "$IN" 2>/dev/null) && [ -n "$out" ] && IN=$out
  return 0
}

# DRY: repo toplevel of dir $1 in norm_path form (Git for Windows prints C:/…). Other OS: the plain git call, no extra fork.
git_toplevel() {
  [ "$CC_WIN" = 1 ] || { git -C "$1" rev-parse --show-toplevel 2>/dev/null; return; }
  local t
  t=$(git -C "$1" rev-parse --show-toplevel 2>/dev/null) || return 1
  norm_path "$t"
}

# DRY: shasum (macOS, Perl) else coreutils sha<N>sum (Git for Windows); $1 = 1 | 256, rest = files (none = stdin).
# Same "<hex>  <name>" output either way.
sha_hash() {
  local a=$1
  shift
  if command -v shasum >/dev/null 2>&1; then shasum -a "$a" "$@"; else "sha${a}sum" "$@"; fi
}

# Heavy-run process pattern + git-commit matcher, shared by the queue wrapper
# and the gates so all three agree on what counts as heavy.
# 2026-08-11: widened past typecheck/lint — builds and test suites hog the same
# CPU/RAM and slipped the gate. Finite runs only; watchers go in is_bg_proc.
HEAVY_PAT='[t]sc([^a-zA-Z]|$)|[t]ype-?check|[e]slint|[n]ext build|[e]xpo (prebuild|export|run)|[v]ite build|[w]ebpack|[r]ollup|[j]est|[v]itest|[m]ocha|[p]laywright test|[c]ypress run|[x]codebuild|[g]radlew?([^a-zA-Z]|$)|[p]od install|[c]argo (build|test)|[y]arn install|[n]pm (ci|install)|[p]npm install|[b]un install|[t]urbo[^;&|]*(build|test)'

# DRY: ONE git-subcommand prefix for every gate — `git` + only global flags
# (each optionally taking a value) before the subcommand, so `git stash push`
# is not a push and `git log --grep commit` is not a commit. Append the
# subcommand to use it. GIT_COMMIT_RE = commit at command position.
GIT_SUB='git([[:space:]]+-[^;&|[:space:]]*([[:space:]]+[^-;&|[:space:]][^;&|[:space:]]*)?)*[[:space:]]+'
GIT_COMMIT_RE="(^|[;&|(][[:space:]]*)${GIT_SUB}commit([[:space:]]|$)"

# Data, not commands (gate false positives, 2026-10-14): heredoc bodies (unless
# fed to a shell) and multi-word quoted strings blanked to Q; newlines → `;`;
# quoted single words unquoted (`git add "-A"` still caught). Queue-wrapper,
# `sh -c`/`bash -lc` and eval payloads ARE commands → returned untouched.
SH_PAYLOAD_RE='(^|[[:space:];&|(])((ba|z)?sh[[:space:]]+-[a-zA-Z]*c|eval)[[:space:]]'
strip_data() {
  if printf '%s' "$1" | grep -qE "(^|[;&|(][[:space:]]*)([A-Z_]+=[^[:space:]]*[[:space:]]+)*[^[:space:];&|'\"]*typecheck-queue\.sh|$SH_PAYLOAD_RE"; then
    printf '%s' "$1"
    return
  fi
  printf '%s\n' "$1" | awk -v q="'" '
    term != "" { if ($0 ~ "^[[:space:]]*" term "[[:space:]]*$") term = ""; next }
    { print }
    $0 !~ /(^|[[:space:];&|(])(ba|z)?sh([[:space:]]|$)/ && match($0, "(^|[^<])<<-?[[:space:]]*[\"" q "]?[A-Za-z_][A-Za-z0-9_]*") {
      term = substr($0, RSTART, RLENGTH); sub(".*<<-?[[:space:]]*[\"" q "]?", "", term) }
  ' | paste -sd ';' - |
    sed -E "s/\"([^\"[:space:];&|\\\\]*)\"/\1/g; s/'([^'[:space:];&|]*)'/\1/g" |
    blank_quotes
}

# Quoted text → $1 (default Q), ONE left-to-right pass: the first quote opens the span, so a `"`
# inside '…' (or `'` inside "…") can't pair with a later quote and swallow real args (rg path).
blank_quotes() { perl -0pe "s/\"(?:[^\"\\\\]|\\\\.)*\"|'[^']*'/${1:-Q}/g"; }

# Data stripped (strip_data), quotes dropped, queue-wrapper path and `sh -c`/
# eval → `;`, env prefixes (`HUSKY=0 git commit`) dropped, so a payload
# (`typecheck-queue.sh 'git add … && git commit …'`, `bash -lc 'git commit …'`)
# matches command-position regexes like the bare command.
normalize_cmd() {
  strip_data "$1" | sed -E "s/['\"]//g; s/[^[:space:];&|]*typecheck-queue\.sh/;/g; s/(ba|z)?sh[[:space:]]+-[a-zA-Z]*c[[:space:]]+|eval[[:space:]]+/;/g" |
    sed -E 's/(^|[;&|(][[:space:]]*)([A-Za-z_][A-Za-z0-9_]*=[^[:space:];&|]*[[:space:]]+)+/\1/g'
}

# DRY: the one git-commit test for all commit gates ($1 = raw command).
is_git_commit() { normalize_cmd "$1" | grep -qE "$GIT_COMMIT_RE"; }

# Rule-repo trim markers ($1 = sid, $2 = ok (default) | done). ok = main-loop one-shot for non-rule-text
# commits (rule-trim-gate.sh checks, review-mark-clear.sh clears per commit). done = hook-only proof that a
# `[trim]` agent finished (rule-trim-done.sh stamps at SubagentStop; mtime = finish time). RULE_TRIM_MARKER_DIR = test seam.
rule_trim_marker() {
  printf '%s/claude-rule-trim-%s-%s' "${RULE_TRIM_MARKER_DIR:-/tmp}" "${2:-ok}" "$1"
}

# One-shot approval markers expire: a touch from an earlier task must not silently pass a gate.
# $1 = marker path, $2 = ttl secs (default MARKER_TTL_SECS, 900 = 15 min). Exists + younger → true;
# stale → deleted, false. Turn/commit/session-scoped state (reviewed, review-snap, worktree-ok…) never uses it.
MARKER_TTL_SECS=${MARKER_TTL_SECS:-900}
marker_fresh() {
  [ -e "$1" ] || return 1
  [ $(( $(date +%s) - $(mtime "$1") )) -lt "${2:-$MARKER_TTL_SECS}" ] && return 0
  rm -f "$1"
  return 1
}

# Cleanup-pass markers ($1 = done|skip, $2 = sid): review-snapshot.sh writes done on Skill simplify, gates
# review start on it, consumes skip; review-mark-clear.sh clears both per commit. CLEANUP_MARKER_DIR = test seam.
cleanup_marker() {
  printf '%s/claude-cleanup-%s-%s' "${CLEANUP_MARKER_DIR:-/tmp}" "$1" "$2"
}

# Review rounds (commit-flow): "<repo root>\t<pending code hash>\t<round>\t<worktree tree at round start>",
# written by review-snapshot.sh, read by review-delta.sh, cleared per commit. REVIEW_ROUND_DIR = test seam.
review_round_file() {
  printf '%s/claude-review-round-%s' "${REVIEW_ROUND_DIR:-/tmp}" "$1"
}

# DRY: one landed commit ends its review for session $1 — reviewed/docs-sync/snapshot/round, rule-trim approval
# and cleanup markers go. Called by review-mark-clear.sh (foreground commit) and typecheck-queue.sh (queued commit).
# Commit-flow flag: marked landed, not removed — the same turn may still run its batch typecheck after a
# HUSKY=0 commit; skill-trigger-gate drops a landed flag on the next user prompt.
clear_commit_markers() {
  [ -n "$1" ] || return 0
  rm -f "/tmp/claude-reviewed-$1" "/tmp/claude-docsync-$1" "/tmp/claude-review-snap-$1" \
    "/tmp/claude-rereview-ok-$1" "$(review_round_file "$1")" "$(rule_trim_marker "$1")" \
    "$(cleanup_marker done "$1")" "$(cleanup_marker skip "$1")"
  [ -e "$(commit_turn_flag "$1")" ] && touch "$(commit_turn_flag "$1").landed"
  return 0
}

# Worktree tree hash (tracked + untracked, gitignore respected) of repo $1 (toplevel), git dir $2. Throwaway
# index copy (keeps stat cache → only changed files rehashed); the real index is never touched.
# cp -p: keep index mtime so git's racy check rehashes same-second same-size edits (else stale tree).
worktree_tree() {
  local idx rc
  idx=$(mktemp) || return 1
  cp -p "$2/index" "$idx" 2>/dev/null
  GIT_INDEX_FILE=$idx git -C "$1" add -A >/dev/null 2>&1 &&
    GIT_INDEX_FILE=$idx git -C "$1" write-tree
  rc=$?
  rm -f "$idx"
  return $rc
}

# DRY: the one PreToolUse decision JSON. $1 = deny|ask|allow, $2 = reason.
# Prints only — callers decide whether to exit.
pretool_decision() {
  jq -cn --arg d "$1" --arg r "$2" \
    '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:$d,permissionDecisionReason:$r}}'
}

# Alert the user before a live macOS dialog: sound (DIALOG_SOUND=<name in /System/Library/Sounds>,
# default Glass, `none` = off) + Notification Center banner (text cut to 150 chars). DIALOG_NOTIFY=0
# disables both. Both run fully detached (`( … ) >/dev/null 2>&1 &`) so the caller's captured stdout
# pipe is never held open. Callers skip this on DRY paths.
dialog_notify() {
  [ "${DIALOG_NOTIFY:-1}" = 0 ] && return 0
  local sound="${DIALOG_SOUND:-Glass}"
  # `if`, not `a || b &`: that form backgrounds the whole list, whose subshell keeps the caller's pipe open.
  if [ "$sound" != none ]; then ( afplay "/System/Library/Sounds/$sound.aiff" ) >/dev/null 2>&1 </dev/null & fi
  # terminal-notifier → dialog icon image as the banner thumbnail (macOS can't override the app icon itself).
  local img="${DIALOG_ICON:-$HOME/.claude/dialog-icon.png}"
  # Not installed / not allowed in System Settings → Notifications (exit ≠ 0) → osascript banner.
  # Click → bring the waiting dialog (osascript process) to front (first click: macOS asks Automation access).
  local args=(-title "$1" -message "${2:0:150}" -group agent-dialog
    -execute "osascript -e 'tell application \"System Events\" to set frontmost of every process whose name is \"osascript\" to true'")
  [ -f "$img" ] && args+=(-contentImage "$img")
  # ~/Applications/<AGENT_NAME>.app = terminal-notifier clone with the avatar icon + agent name (banner icon/name).
  local tn="$HOME/Applications/$AGENT_NAME.app/Contents/MacOS/terminal-notifier"
  [ -x "$tn" ] || tn=terminal-notifier
  ( "$tn" "${args[@]}" || osascript -e 'on run argv' -e 'display notification (item 2 of argv) with title (item 1 of argv)' \
      -e 'end run' -- "$1" "${2:0:150}" ) >/dev/null 2>&1 </dev/null &
  return 0
}

# Every dialog: user at the Mac = HID idle < DIALOG_IDLE_MAX s (120) and screen unlocked; away (remote) → chat.
# Test seams: DIALOG_FORCE=1, DIALOG_IDLE_OVERRIDE=<secs>. Idle unreadable → present.
# ponytail: locked-state output of CGSSessionScreenIsLocked unverified; idle alone covers an untouched locked screen.
user_at_mac() {
  [ "${DIALOG_FORCE:-0}" = 1 ] && return 0
  command -v osascript >/dev/null 2>&1 || return 1 # no macOS dialogs (Windows/Linux) → chat
  local idle=${DIALOG_IDLE_OVERRIDE:-}
  [ -n "$idle" ] || idle=$(ioreg -c IOHIDSystem 2>/dev/null | awk '/HIDIdleTime/ {print int($NF/1000000000); exit}')
  case "$idle" in '' | *[!0-9]*) ;; *) [ "$idle" -lt "${DIALOG_IDLE_MAX:-120}" ] || return 1 ;; esac
  ioreg -n Root -d1 -a 2>/dev/null | grep -A1 CGSSessionScreenIsLocked | grep -q '<true/>' && return 1
  return 0
}

# DRY: the ONE runner for every nsalert.js dialog ($@ = mode + args; mac_button_dialog, mac_tabs_dialog,
# checkbox-dialog.sh). Waits for the user (no timeout) but polls user_at_mac every DIALOG_POLL_SEC s (5): user
# left (idle/locked) while it is open → kills that osascript by its own pid, prints nothing, returns
# DIALOG_AWAY_RC so the caller falls back to chat (remote). Else stdout + exit code are osascript's.
DIALOG_AWAY_RC=99
run_nsalert() {
  local out pid rc=0 ticks=0 every=$((${DIALOG_POLL_SEC:-5} * 5))
  [ "$every" -gt 0 ] || every=1
  out=$(mktemp) || return 1
  osascript -l JavaScript "$(dirname "${BASH_SOURCE[0]}")/nsalert.js" "$@" >"$out" 2>/dev/null &
  pid=$!
  # 0.2s ticks notice a closed dialog fast; the (slower) away check runs every `every` ticks.
  while kill -0 "$pid" 2>/dev/null; do
    sleep 0.2
    ticks=$((ticks + 1))
    [ $((ticks % every)) -eq 0 ] || continue
    user_at_mac && continue
    kill "$pid" 2>/dev/null
    wait "$pid" 2>/dev/null
    rm -f "$out"
    return "$DIALOG_AWAY_RC"
  done
  wait "$pid" || rc=$?
  cat "$out"
  rm -f "$out"
  return "$rc"
}

# DRY: macOS button dialog (ask-dialog.sh, usage-limit-gate.sh) as a JXA NSAlert: one full-width button per
# option, stacked vertically (bold label + wrapped description; nothing truncated). $1 title, $2 text,
# $3 default option label ("" = none; gets Return), $4.. option pairs `<label> <description>` (description may
# be ""); the alert's own "Answer in chat" button is always added. Always waits for the user.
# env DIALOG_FREE_TEXT=1 (ask-dialog.sh) adds an "Other" text field: Send / Return there prints the typed text.
# Prints the clicked option label, `chat`, or `away` (user left while it was open; exit 0); osascript failure
# (no GUI) → non-zero, nothing printed. Text goes via argv: no escaping. The alert itself lives in nsalert.js.
mac_button_dialog() {
  local title=$1 text=$2 default=$3 chat="Answer in chat" opts=()
  user_at_mac || return 1 # away → no dialog (callers treat non-zero as chat)
  shift 3
  # Chat is the alert's own button: drop a caller-passed option pair for it (avoids a duplicate).
  while [ "$#" -ge 2 ]; do
    [ "$1" = "$chat" ] || opts+=("$1" "$2")
    shift 2
  done
  dialog_notify "$title" "$text"
  local rc=0
  run_nsalert buttons "$text" "$title" "$default" ${opts[@]+"${opts[@]}"} || rc=$?
  [ "$rc" -eq "$DIALOG_AWAY_RC" ] && { echo away; return 0; }
  return "$rc"
}

# DRY: ONE macOS dialog with a tab per AskUserQuestion question (ask-dialog.sh, 2+ questions) via nsalert.js
# `tabs`. $1 = AskUserQuestion tool_input JSON. Buttons "Submit" + "Answer in chat". Prints one answer line per
# question, in order (multi-select joined ", "; each tab has an "Other" radio/checkbox + text field: typing checks
# it, its text counts only while checked). Non-zero (nothing printed) = chat, a question left unanswered,
# no GUI, or user left while open (run_nsalert). Always waits for the user.
mac_tabs_dialog() {
  local spec
  user_at_mac || return 1 # away → no dialog (chat)
  spec=$(jq -c '[.questions[] | {header: (.header // ""), question: .question, multi: (.multiSelect // false),
    default: ([.options[].label | select(contains("(Recommended)"))][0] // ""),
    options: [.options[] | {label: .label, description: ((.description // "") | gsub("\\s+"; " "))}]}]' <<< "$1") || return 1
  dialog_notify "$AGENT_NAME" "$(jq -r '.questions[0].question' <<< "$1")"
  run_nsalert tabs "$AGENT_NAME" "$spec"
}

# DRY: Agent payload $1 runs in a git repo under ~/company (gate-lib IN_SCOPE) with a session id + cwd. Non-zero
# otherwise. Side effect: sources gate-lib (REPO_ROOT, IN_SCOPE, pending_code_*) — call it directly, not in $(...).
payload_in_company_scope() {
  local sid CWD CMD=""
  sid=$(jq -r '.session_id // empty' <<< "$1")
  CWD=$(jq -r '.cwd // empty' <<< "$1")
  [ -n "$sid" ] && [ -n "$CWD" ] || return 1
  . "$(dirname "${BASH_SOURCE[0]}")/gate-lib.sh"
  [ "$IN_SCOPE" -eq 1 ]
}

# Pending diff of Agent payload $1 risky enough for opus (critical-area path / .sql file, or >300 changed code
# lines) → prints reason ("critical path X" / "N changed code lines"), returns 0; else 1, silent. For review_needs_opus.
# ponytail: critical-path match = whole path-segment names (`auth/`, `auth.ts`, `auth-x`), so
# `author.ts` no longer hits `auth`; `authorize`/`oauth` miss — add names when a real critical area slips.
pending_diff_opus_reason() {
  local lines critical
  local big_diff_lines=300
  local critical_re='(^|/)(auth|payments?|billing|checkout|stripe|migrations?|permissions?|rbac|security|api|schema)(/|\.|-|_|$)|\.sql$'
  payload_in_company_scope "$1" || return 1
  critical=$(pending_code_files "$REPO_ROOT" | grep -iEm1 "$critical_re")
  if [ -n "$critical" ]; then printf 'critical path %s' "$critical"; return 0; fi
  lines=$(pending_code_lines "$REPO_ROOT")
  [ "$lines" -gt "$big_diff_lines" ] || return 1
  printf '%s changed code lines' "$lines"
}

# Code Review rule: Agent payload $1 is a review/verify agent doing risky work → prints the reason
# (verify agent, critical-area path, >300 changed code lines), returns 0; else returns 1, prints
# nothing. Used by agent-model-ask.sh to force opus. Only repos under ~/company (gate-lib IN_SCOPE).
# ponytail: review/verify detection = /review|verif/i on subagent_type or description.
review_needs_opus() {
  local text desc
  text=$(jq -r '"\(.tool_input.subagent_type // "") \(.tool_input.description // "")"' <<< "$1" 2>/dev/null) || return 1
  grep -qiE 'review|verif' <<< "$text" || return 1
  if grep -qi verif <<< "$text"; then
    payload_in_company_scope "$1" || return 1
    printf 'verify agent'
    return 0
  fi
  # Untagged fix/apply/implement/address desc = code work on review findings → no opus floor (verify checked first)
  desc=$(jq -r '.tool_input.description // ""' <<< "$1")
  [[ "$desc" != "["* ]] && grep -qiE '(^|[^a-z])(fix(es|ing)?|apply|implement|address)([^a-z]|$)' <<< "$desc" && return 1
  pending_diff_opus_reason "$1"
}

# DRY: Usage Limit snapshot reader (usage-limit-gate + usage-resume-wait). $1 = snapshot, $2 = min %.
# One line per window at >= $2 with reset in the future: "<label> <pct> <resets_at> <secs-left>",
# e.g. "7d 92 1790000000 5400". Unreadable/bad JSON → non-zero, nothing printed.
# Snapshot path for session $1: cc-statusline writes rate-limits/<sid>.json from THAT session's
# rate_limits. The shared rate-limits.json was last-writer-wins across sessions on different accounts
# (old account's 98% after a switch). No file yet (first turn) → unreadable → fail open.
usage_snap() { printf '%s' "${USAGE_LIMIT_SNAPSHOT:-$HOME/.claude/state/rate-limits/$1.json}"; }
# NEAR threshold (%) for 5h + 7d: at/above it the usage gate asks + arms auto-resume; 100 = HIT.
# Override: env, else ~/.claude/state/usage-near-pct (read per hook call → applies mid-session).
USAGE_NEAR_PCT=${USAGE_NEAR_PCT:-$(cat "$HOME/.claude/state/usage-near-pct" 2>/dev/null)}
[[ "$USAGE_NEAR_PCT" =~ ^[0-9]+$ ]] || USAGE_NEAR_PCT=99

# Live account usage (undocumented /api/oauth/usage, as /usage) → snapshot-format file, 60s cache; prints path.
# No token/network/bad reply → non-zero (fail open). Fake USAGE_LIMIT_SNAPSHOT w/o USAGE_REAL_SNAP → no network.
usage_real_snap() {
  local f=${USAGE_REAL_SNAP:-$HOME/.claude/state/rate-limits/oauth-usage.json} tok tmp
  [ -s "$f" ] && [ $(($(date +%s) - $(mtime "$f"))) -lt 60 ] && { printf '%s' "$f"; return 0; }
  [ -n "${USAGE_LIMIT_SNAPSHOT:-}" ] && [ -z "${USAGE_REAL_SNAP:-}" ] && return 1
  tok=$({ security find-generic-password -s "Claude Code-credentials" -w 2>/dev/null ||
    cat "$HOME/.claude/.credentials.json" 2>/dev/null; } | jq -r '.claudeAiOauth.accessToken // empty' 2>/dev/null)
  [ -n "$tok" ] || return 1
  tmp=$(mktemp "$f.XXXXXX" 2>/dev/null) || return 1
  # Token via stdin header (-H @-) → never in argv/ps.
  printf 'Authorization: Bearer %s\nanthropic-beta: oauth-2025-04-20\n' "$tok" |
    curl -sf -m 3 -H @- https://api.anthropic.com/api/oauth/usage |
    jq -e 'def w: if (.utilization // null) == null then {used_percentage: null, resets_at: null}
        else {used_percentage: .utilization, resets_at: (.resets_at | sub("\\.[0-9]+"; "") | sub("\\+00:00$"; "Z") | fromdateiso8601)} end;
      {five_hour: (.five_hour | w), seven_day: (.seven_day | w), updated_at: now | floor}' >"$tmp" 2>/dev/null &&
    mv -f "$tmp" "$f" && { printf '%s' "$f"; return 0; }
  rm -f "$tmp"
  return 1
}

# Non-Anthropic gateway session (mycc --local → j97; hooks inherit env) spends no Claude sub quota → nothing to guard.
usage_gateway_session() { [ -n "${ANTHROPIC_BASE_URL:-}" ] && [[ "$ANTHROPIC_BASE_URL" != *api.anthropic.com* ]]; }

# Snapshot for session $1: statusline one; NEAR+ there → live usage instead (stale % never blocks).
# Gateway session → prints nothing (callers fail open).
usage_checked_snap() {
  local snap real
  usage_gateway_session && return 0
  snap=$(usage_snap "$1")
  [ -n "$(usage_windows "$snap" "$USAGE_NEAR_PCT")" ] && real=$(usage_real_snap) && snap=$real
  printf '%s' "$snap"
}

# DRY: "Next server stopped on purpose" mark for repo root $1 — next-server-gate writes it on kill
# (blocks a `.next`/`.turbo` wipe that treats the stop as a crash), dev-server-port-gate clears it on start.
root_key() { printf '%s' "$1" | sha_hash 1 | cut -c1-16; }
next_kill_mark() { printf '%s/next-killed/%s' "${NEXT_KILL_DIR:-$HOME/.claude/hooks/state}" "$(root_key "$1")"; }

# DRY: per-repo turn lock for repo root $1 — repo-lock-guard acquires, repo-lock-clear releases at Stop.
REPO_LOCK_DIR=${REPO_LOCK_DIR:-$HOME/.claude/hooks/state/repo-lock}
repo_lock_file() { printf '%s/%s' "$REPO_LOCK_DIR" "$(root_key "$1")"; }
# Lock file $1 held past turn end: typecheck-queue.sh writes "$1.hold" = "<pid> <sid>" while a queued commit
# waits/runs. Live = pid alive and still the wrapper (pid reuse / crashed wrapper → not held).
repo_hold_live() {
  local pid
  [ -f "$1.hold" ] && read -r pid _ < "$1.hold" && [ -n "$pid" ] &&
    ps -o command= -p "$pid" 2>/dev/null | grep -q 'typecheck-queue\.sh'
}

# Next server on code edit — mode file (`/next-mode`, next-edit-mode.sh): absent/`kill` = kill (default,
# start again later; frees RAM), `pause` = next-server-gate SIGSTOPs the process tree, records pids per repo
# root; next-resume.sh SIGCONTs them (turn end, browser test, server start, session start) → one reload.
NEXT_EDIT_MODE_FILE="${NEXT_KILL_DIR:-$HOME/.claude/hooks/state}/next-edit-mode"
NEXT_PAUSE_DIR="${NEXT_KILL_DIR:-$HOME/.claude/hooks/state}/next-paused"
proc_tree() { local p; echo "$1"; for p in $(pgrep -P "$1"); do proc_tree "$p"; done; } # pid + descendants
# $1 = repo root, empty = every paused repo. Stale pids are harmless (kill fails silently).
next_resume() {
  local f p
  for f in "$NEXT_PAUSE_DIR"/${1:+$(root_key "$1")}*; do
    [ -f "$f" ] || continue
    for p in $(cat "$f"); do kill -CONT "$p" 2>/dev/null; done
    rm -f "$f"
  done
}

# DRY: "commit/push flow in progress" flag for session $1 — skill-trigger-gate sets it when a commit-type
# skill loads; heavy-queue-guard only lets typecheck / test suites run while it is active (user rule
# 2026-10-20: no self-started checks outside commit/push). It survives user prompts (flow paused on a
# question) until a commit lands (clear_commit_markers marks it, the next prompt drops it) or it ages out.
COMMIT_FLOW_SKILLS='commit-flow|merge-branch|deploy-prod|sync-release|hotfix-flow|mr-prep'
commit_turn_flag() { printf '%s/commit-turn-%s' "${SKILL_TRIGGER_STATE_DIR:-$HOME/.claude/hooks/state/skill-trigger}" "$1"; }
# Active = flag younger than COMMIT_TURN_TTL_SECS (4h): an abandoned flow must not leave checks open for good.
COMMIT_TURN_TTL_SECS=${COMMIT_TURN_TTL_SECS:-14400}
commit_turn_active() { marker_fresh "$(commit_turn_flag "$1")" "$COMMIT_TURN_TTL_SECS"; }

# Typecheck stamp fresh for repo root $1 (typecheck-stamp.sh) → husky's yarn shim skips the typecheck,
# a commit there runs lint-staged only (no queue, no Next kill). No stamp file → false without hashing the tree.
typecheck_fresh() {
  [ -n "$1" ] && [ -f "$(git -C "$1" rev-parse --absolute-git-dir 2>/dev/null)/claude-typecheck-ok" ] &&
    (cd "$1" 2>/dev/null && "$(dirname "${BASH_SOURCE[0]}")/typecheck-stamp.sh" fresh >/dev/null 2>&1)
}
usage_windows() {
  jq -r --argjson now "$(date +%s)" --argjson min "$2" '
    [["5h", .five_hour], ["7d", .seven_day]][]
    | select((.[1].used_percentage // 0) >= $min and (.[1].resets_at // 0) > $now)
    | "\(.[0]) \(.[1].used_percentage | floor) \(.[1].resets_at | floor) \(.[1].resets_at - $now | floor)"' "$1" 2>/dev/null
}

# DRY: near-ok marker per window period, shared by all sessions (one Continue = every chat).
# $1 = label, $2 = resets_at. Dir: USAGE_LIMIT_MARKER_DIR (test seam), default /tmp.
usage_near_ok_marker() {
  printf '%s/claude-usage-near-ok-%s-%s' "${USAGE_LIMIT_MARKER_DIR:-/tmp}" "$1" "$2"
}

# Usage override (user OK'd extra usage) for session $1: valid only on the calendar day it was touched
# (user rule 2026-11-02) — survives Stop, a stale day's marker is removed. True = override active.
usage_override_ok() {
  local f="${USAGE_LIMIT_MARKER_DIR:-/tmp}/claude-usage-override-$1" s day
  [ -e "$f" ] || return 1
  s=$(mtime "$f")
  day=$(date -r "$s" +%F 2>/dev/null || date -d "@$s" +%F)
  [ "$day" = "$(date +%F)" ] && return 0
  rm -f -- "$f"
  return 1
}

# True when the usage gate currently denies every tool for session $1: no override marker AND a window
# is >=100%, or in [USAGE_NEAR_PCT,100) without its near-ok marker. Used by usage-limit-gate (limit_ended_turn)
# and hotfix-sync-gate + completion-check-gate (Stop yields while the model cannot act).
# No/bad snapshot → false (gate fails open).
# Env seams: USAGE_LIMIT_SNAPSHOT, USAGE_LIMIT_MARKER_DIR.
usage_tools_blocked() {
  local sid=$1 snap label pct reset secs
  usage_override_ok "$sid" && return 1
  snap=$(usage_checked_snap "$sid")
  [ -r "$snap" ] || return 1
  while read -r label pct reset secs; do
    [ -n "$label" ] || continue
    [ "$pct" -ge 100 ] && return 0
    [ -e "$(usage_near_ok_marker "$label" "$reset")" ] || return 0
  done <<< "$(usage_windows "$snap" "$USAGE_NEAR_PCT")"
  return 1
}

# Usage Limit auto-resume: per-session checkpoint <sid>.md + loop pid <sid>.pid.
RESUME_DIR="${USAGE_RESUME_DIR:-$HOME/.claude/state/resume}"
# Prints the live resume-loop pid of session $1, else false. Cmdline must be OUR loop for that
# sid — a recycled pid is never trusted or killed.
resume_loop_pid() {
  local pid cmd
  pid=$(cat "$RESUME_DIR/$1.pid" 2>/dev/null) || return 1
  case "$pid" in '' | *[!0-9]*) return 1 ;; esac
  kill -0 "$pid" 2>/dev/null || return 1
  cmd=$(ps -ww -o command= -p "$pid" 2>/dev/null)
  case "$cmd" in *usage-resume-wait.sh*"$1"*) printf '%s' "$pid" ;; *) return 1 ;; esac
}

# DRY: main-loop guard for every hook. $1 = hook payload JSON. True when it
# carries a non-empty agent_type or agent_id. Docs (hooks "common input
# fields"): agent_id is present only inside a subagent, where agent_type is
# present too — so this equals the old agent_type-only checks. Invalid JSON →
# false (main loop), like the old `// empty` checks.
is_subagent() {
  jq -e '((.agent_type // "") != "") or ((.agent_id // "") != "")' <<< "$1" >/dev/null 2>&1
}

# DRY: Stop payload ($1) background_tasks has a running subagent/workflow or `codex-exec.sh` run (reviews like an
# agent); other shell/monitor entries never count (dev servers would defer forever). Missing/invalid JSON → false.
has_running_agents() {
  jq -e '[(.background_tasks // [])[]? | select((.type // "") == "subagent" or (.type // "") == "workflow"
    or ((.command // "") | test("codex-exec\\.sh")))] | length > 0' <<< "$1" >/dev/null 2>&1
}

# Codex available = `codex` + timeout/gtimeout on PATH, no quota flag <24h old (codex-exec.sh writes it on a quota
# hit; marker_fresh drops a stale one; rm = reset). CODEX_QUOTA_FLAG = test seam.
CODEX_QUOTA_FLAG=${CODEX_QUOTA_FLAG:-$HOME/.claude/hooks/state/codex-quota-out}
CODEX_QUOTA_RE='quota exhausted|insufficient_quota|exceeded your current quota|hit your usage limit'
codex_timeout_cmd() { command -v timeout 2>/dev/null || command -v gtimeout 2>/dev/null; }
codex_available() {
  command -v codex >/dev/null 2>&1 && codex_timeout_cmd >/dev/null && ! marker_fresh "$CODEX_QUOTA_FLAG" 86400
}

# DRY: merge in progress (MERGE_HEAD) in the repo at $1. --absolute-git-dir so
# a linked worktree (.git is a file) works; no repo → false.
is_merging() {
  local g
  g=$(git -C "$1" rev-parse --absolute-git-dir 2>/dev/null) && [ -f "$g/MERGE_HEAD" ]
}

# Test surface (tdd-role-guard, codex-test-gate): test/spec files, test dirs, snapshots/mocks, test runner
# config. Delimiters cover paths embedded in Bash commands (space/quote/=).
TEST_PATH_RE='(^|[/[:space:]"'"'"'=])(__tests__|__mocks__|__snapshots__|tests?|e2e)(/|[[:space:]"'"'"']|$)|[._-](test|spec)\.[[:alnum:]]+|(^|[/[:space:]"'"'"'=])test_[^/[:space:]]*\.py|(jest|vitest|playwright|cypress)\.config\.|setupTests\.'

# Long-lived / editor-owned processes: never wait on them, never kill them.
# $1 = full cmdline. Queue waiters and Next servers included (handled apart).
is_bg_proc() {
  case "$1" in
    *"typecheck-queue.sh"*|*"while pgrep"*|*"do sleep"*|*"next dev"*|*"next start"*|*"next-server"*) return 0 ;;
    *tsserver*|*"--watch"*|*" -w "*|*eslintServer*|*vscode-eslint*|*eslint_d*|*"--stdin"*) return 0 ;;
    # dev servers / daemons / watchers: long-lived, waiting on them = deadlock
    *"expo start"*|*metro*|*nodemon*|*"vite dev"*|*"vite serve"*|*"jest --watchAll"*) return 0 ;;
    *GradleDaemon*|*"--daemon"*|*KotlinCompileDaemon*|*"webpack serve"*|*"webpack-dev-server"*) return 0 ;;
  esac
  return 1
}

# Gate markers (/tmp/claude-<name>-<sid>…) + hook state are main-loop authority:
# marker-guard.sh denies subagent Bash refs, edit-routing-gate.sh denies Write/Edit.
# ONE list so the two can't drift — a new marker in any hook → add its name here.
# cc-rule/hooks/state: real path behind the ~/.claude/hooks symlink.
MARKER_NAMES='reviewed|docsync|branch-ok|branch-name-ok|edit-routing|verified|edit-dirty|rebase-ok|dev-ok|worktree-ok|destroy-ok|hotfix-sync|debug-ok|comment-ok|type-ok|usage-override|usage-near-ok|rereview-ok|review-snap|review-round|mr-size-ok|browser-main-ok|browser-keep|browser-close|dev-port-ok|i18n-ok|review-sonnet-ok|rule-trim-ok|rule-trim-done|cleanup-done|cleanup-skip|skill-ok|env-ok|next-rm-ok|check-ok|ui-ok|deploy-merge-ok|cicd-ok|codex-test-ok|codex-draft'
MARKER_TMP_RE="/tmp/claude-($MARKER_NAMES)-"
MARKER_STATE_RE='(\.claude|cc-rule)/hooks/state/'
MARKER_RE="$MARKER_TMP_RE|$MARKER_STATE_RE"
# marker-guard: bare marker name too — `cd /tmp && touch claude-reviewed-x` / `find -name` skip the /tmp/ prefix.
MARKER_CMD_RE="claude-($MARKER_NAMES)-|$MARKER_STATE_RE"
# Hook-only proofs (subset of MARKER_NAMES): written by hooks alone — marker-guard.sh denies Bash writes by the
# main loop too (it would self-approve the gate, e.g. skip the `[trim]` agent).
HOOK_ONLY_MARKER_NAMES='rule-trim-done|codex-draft'

# Subagent denies never reach the main loop: log them for subagent-blocked-gate.sh
# (Stop hook). One TSV line per block: ts, agent_type, tag, cmd (one line, ≤200).
# $1=session_id $2=agent_type $3=tag (marker path(s) / ot-type) $4=command
SUBAGENT_BLOCK_DIR="$HOME/.claude/hooks/state/subagent-blocked"
log_subagent_block() {
  mkdir -p "$SUBAGENT_BLOCK_DIR"
  printf '%s\t%s\t%s\t%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$2" "$3" \
    "$(printf '%s' "$4" | tr '\n' ' ' | cut -c1-200)" >> "$SUBAGENT_BLOCK_DIR/${1:-nosession}"
}

# Edit Model Routing scope: tmp/scratchpad and ~/.claude config aren't project
# code — except ~/.claude/CLAUDE.md + ~/.claude/hooks/ (symlinks into cc-rule).
is_project_path() {
  case "$1" in
    "$HOME/.claude/CLAUDE.md"|"$HOME/.claude/hooks/"*) return 0 ;;
    /tmp/*|/private/tmp/*|/var/folders/*|/dev/*|"$HOME/.claude/"*) return 1 ;;
  esac
  [ "$CC_WIN" = 1 ] && is_win_tmp "$1" && return 1
  return 0
}

# Windows temp roots ($1 under one → true), norm_path form: payload paths name C:\…\AppData\Local\Temp, not /tmp.
is_win_tmp() {
  local r
  for r in "${CLAUDE_CODE_TMPDIR:-}" "${TEMP:-}" "${LOCALAPPDATA:+$LOCALAPPDATA/Temp}"; do
    [ -n "$r" ] || continue
    r=$(norm_path "$r")
    case "$1" in "$r"/*) return 0 ;; esac
  done
  return 1
}

# Dev-server ownership = APP DIR (dev-server-port-gate.sh + dev-server-idle-kill.sh):
# physical path; cwd of a pid; same app = one dir nested in the other.
real_dir() { (cd "$1" 2>/dev/null && pwd -P) || printf '%s' "$1"; }
pid_cwd() { lsof -a -p "$1" -d cwd -Fn 2>/dev/null | sed -n 's/^n//p' | head -1; }
is_same_app() {
  case "$1/" in "$2"/*) return 0 ;; esac
  case "$2/" in "$1"/*) return 0 ;; esac
  return 1
}
# Dev-server cap (Spawned Process Cleanup): max DEV_SERVER_MAX app dirs served machine-wide.
# Default fits 16GB RAM; bigger machine → ~/.claude/settings.json "env".
# "vite( |$)|bin/vite" so a vitest watcher is not mistaken for a dev server.
DEV_SERVER_PAT='next dev|vite( |$)|bin/vite|expo start|next-server'
DEV_SERVER_MAX=${DEV_SERVER_MAX:-2}
# Served apps as "dir<TAB>port" lines. Listener pids only → yarn/next parents of one app count once.
dev_server_list() {
  local pid port
  for pid in $(pgrep -f "$DEV_SERVER_PAT" 2>/dev/null); do
    port=$(lsof -nP -a -p "$pid" -iTCP -sTCP:LISTEN -Fn 2>/dev/null | sed -n 's/^n.*:\([0-9][0-9]*\)$/\1/p' | head -1)
    [ -n "$port" ] || continue
    printf '%s\t%s\n' "$(real_dir "$(pid_cwd "$pid")")" "$port"
  done | sort -u
}
dev_server_dirs() { dev_server_list | cut -f1 | sort -u; }
# Deploy/release test priority: checkout on deploy/* or release.
is_priority_app() {
  case "$(git -C "$1" branch --show-current 2>/dev/null)" in deploy/*|release) return 0 ;; esac
  return 1
}
# Preempt notice (dev-server-port-gate.sh writes it when a deploy test kills other servers):
# line 1 = deploy app dir. Active while that dir is served, or 5 min boot grace after writing.
DEV_PREEMPT_FILE=${DEV_PREEMPT_FILE:-/tmp/claude-dev-preempt}
dev_preempt_active() {
  local app d
  [ -f "$DEV_PREEMPT_FILE" ] || return 1
  [ $(( $(date +%s) - $(mtime "$DEV_PREEMPT_FILE") )) -lt 300 ] && return 0
  app=$(head -1 "$DEV_PREEMPT_FILE")
  while IFS= read -r d; do
    [ -n "$d" ] && is_same_app "$app" "$d" && return 0
  done <<< "$(dev_server_dirs)"
  rm -f "$DEV_PREEMPT_FILE"
  return 1
}
# Non-priority start must wait? 0 = blocked, reason in DEV_SLOT_WHY.
dev_slot_blocked() {
  local served
  if dev_preempt_active; then
    DEV_SLOT_WHY="deploy/release test running in $(head -1 "$DEV_PREEMPT_FILE") has priority (other dev servers were killed for it)"
    return 0
  fi
  served=$(dev_server_dirs)
  [ "$(printf '%s' "$served" | grep -c .)" -lt "$DEV_SERVER_MAX" ] && return 1
  DEV_SLOT_WHY="$DEV_SERVER_MAX dev servers already running machine-wide ($(printf '%s' "$served" | tr '\n' ' '))"
  return 0
}

# File mtime, epoch secs. macOS/BSD: BSD stat (GNU fallback); else GNU stat only — GNU `stat -f %m` exits 0
# with filesystem info, which marker_fresh would read as an age and delete every approval marker.
mtime() {
  case "${OSTYPE:-}" in
    darwin* | *bsd*) stat -f %m "$1" 2>/dev/null || stat -c %Y "$1" ;;
    *) stat -c %Y "$1" ;;
  esac
}

# Type Safety banned patterns (type-safety-gate.sh + bash-edit-guard.sh).
# ponytail: `\bany\b` skips "company"/"anything"; "any" after `:` in strings/
# comments can still false-positive — accepted.
TYPE_BAN_RE='(:|<|,|\||&|\(|\bas)[[:space:]]*any\b|\bany\[\]|@ts-ignore|@ts-expect-error|as[[:space:]]+unknown[[:space:]]+as'

# Editor language servers (VS Code/Cursor extension host): background churn, not
# competition. Walk stops at first shell — a run from an integrated terminal has
# a shell ancestor and IS competition (why plain is_from_vscode died 2026-07-16).
is_editor_service() {
  local pid="$1" ppid comm depth=0
  while [ -n "$pid" ] && [ "$pid" -gt 1 ] && [ "$depth" -lt 12 ]; do
    comm=$(ps -o comm= -p "$pid" 2>/dev/null)
    case "${comm##*/}" in
      zsh|bash|sh|fish|dash|login|tmux*|screen) return 1 ;;
    esac
    case "$comm" in
      *"Visual Studio Code"*|*"Code Helper"*|*"Code - Insiders"*|*VSCodium*|*Cursor*|*Windsurf*) return 0 ;;
    esac
    ppid=$(ps -o ppid= -p "$pid" 2>/dev/null | tr -d ' ')
    { [ -z "$ppid" ] || [ "$ppid" = "$pid" ]; } && return 1
    pid="$ppid"
    depth=$((depth+1))
  done
  return 1
}
