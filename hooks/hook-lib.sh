#!/bin/bash
# Shared helpers for CLAUDE.md gate hooks (sourced, not executed).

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

# Strip quotes and drop the queue-wrapper path, so a wrapped payload
# (`typecheck-queue.sh 'git add … && git commit …'`) matches command-position
# regexes the same as the bare command.
normalize_cmd() {
  printf '%s' "$1" | sed "s/['\"]//g; s/[^[:space:];&|]*typecheck-queue\.sh/;/g"
}

# DRY: the one git-commit test for all commit gates ($1 = raw command).
# ponytail: quotes stripped by normalize_cmd, so a separator inside a quoted
# string (`echo "a; git commit"`) matches — a false positive only re-runs a
# gate, never skips one.
is_git_commit() { normalize_cmd "$1" | grep -qE "$GIT_COMMIT_RE"; }

# DRY: the one PreToolUse decision JSON. $1 = deny|ask|allow, $2 = reason.
# Prints only — callers decide whether to exit.
pretool_decision() {
  jq -cn --arg d "$1" --arg r "$2" \
    '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:$d,permissionDecisionReason:$r}}'
}

# DRY: cheap Agent models (usage-limit-gate sonnet-only rule + review-snapshot
# reviewer-model gate). $1 = tool_input.model, $2 = tool_input.subagent_type (optional).
# True for a cheap model name, or an EMPTY model with agent sonnet-high (frontmatter
# sonnet, so the spawn carries no model param). Empty model + any other agent
# (opus-medium, general-purpose, fork) inherits opus → false.
is_cheap_model() {
  case "$1" in sonnet|haiku|claude-sonnet-*|claude-haiku-*) return 0 ;; esac
  [ -z "${1:-}" ] && [ "${2:-}" = sonnet-high ]
}

# DRY: Usage Limit snapshot reader (usage-limit-gate + usage-resume-wait). $1 = snapshot, $2 = min %.
# One line per window at >= $2 with reset in the future: "<label> <pct> <resets_at> <secs-left>",
# e.g. "7d 92 1790000000 5400". Unreadable/bad JSON → non-zero, nothing printed.
USAGE_SNAP_DEFAULT="$HOME/.claude/state/rate-limits.json"
usage_windows() {
  jq -r --argjson now "$(date +%s)" --argjson min "$2" '
    [["5h", .five_hour], ["7d", .seven_day]][]
    | select((.[1].used_percentage // 0) >= $min and (.[1].resets_at // 0) > $now)
    | "\(.[0]) \(.[1].used_percentage | floor) \(.[1].resets_at | floor) \(.[1].resets_at - $now | floor)"' "$1" 2>/dev/null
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

# DRY: Stop payload ($1) lists a running subagent/workflow (background_tasks).
# shell/monitor entries never count (dev servers would defer forever); missing
# field or invalid JSON → false.
has_running_agents() {
  jq -e '[(.background_tasks // [])[]? | select((.type // "") == "subagent" or (.type // "") == "workflow")] | length > 0' <<< "$1" >/dev/null 2>&1
}

# DRY: merge in progress (MERGE_HEAD) in the repo at $1. --absolute-git-dir so
# a linked worktree (.git is a file) works; no repo → false.
is_merging() {
  local g
  g=$(git -C "$1" rev-parse --absolute-git-dir 2>/dev/null) && [ -f "$g/MERGE_HEAD" ]
}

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
MARKER_NAMES='reviewed|docsync|branch-ok|edit-routing|verified|edit-dirty|rebase-ok|worktree-ok|destroy-ok|hotfix-sync|debug-ok|type-ok|usage-override|usage-near-ok|rereview-ok|review-snap|mr-size-ok|browser-main-ok|dev-port-ok|i18n-ok|opus-ok|review-sonnet-ok'
MARKER_TMP_RE="/tmp/claude-($MARKER_NAMES)-"
MARKER_STATE_RE='(\.claude|cc-rule)/hooks/state/'
MARKER_RE="$MARKER_TMP_RE|$MARKER_STATE_RE"
# marker-guard: bare marker name too — `cd /tmp && touch claude-reviewed-x` / `find -name` skip the /tmp/ prefix.
MARKER_CMD_RE="claude-($MARKER_NAMES)-|$MARKER_STATE_RE"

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
  return 0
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
