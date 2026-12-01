#!/bin/bash
# Codex test-draft gate (CLAUDE.md Task Routing "Write/edit test files"): outside TDD, Codex drafts tests first.
#   codex-test-gate.sh        PreToolUse Edit|Write|MultiEdit|NotebookEdit: test file under ~/company → deny unless
#                             this agent has a fresh Codex stamp (30 min) or the main-loop escape marker (TTL) exists.
#   codex-test-gate.sh stamp  PostToolUse Bash: real `codex exec` / codex-companion task run → stamp
#                             /tmp/claude-codex-draft-<sid>-<agent_id|main>; then test files a file-writing command
#                             wrote (bashEditDiff) without stamp/escape → block feedback.
# bashEditDiff exists only in auto/bypass mode or with bashEditDiffEnabled (bash-edit-guard.sh) → otherwise Bash
# writes aren't gated. Skips: TDD agents (tdd-tester drafts via Codex itself, tdd-coder never edits tests), Codex
# agents (codex:*), merge/cherry-pick/revert/rebase in progress, docs (.md/.mdx, *-spec.yaml/json not under a test
# dir), snapshots, test config/setup, fixture data.
set -u
IN=$(cat)
. "$(dirname "$0")/hook-lib.sh"
norm_payload # Windows: payload paths C:\… → /c/… (hook-lib)
SID=$(jq -r '.session_id // "nosession"' <<< "$IN")
AGENT=$(jq -r '.agent_id // "main"' <<< "$IN")
AGENT_TYPE=$(jq -r '.agent_type // empty' <<< "$IN")
# CODEX_GATE_DIR = test seam (marker-guard denies tests touching real /tmp marker names).
STAMP="${CODEX_GATE_DIR:-/tmp}/claude-codex-draft-$SID-$AGENT"
# Auto-backgrounded Codex run awaiting its output; `codex-draft-` prefix keeps it hook-only (marker-guard).
PENDING="${CODEX_GATE_DIR:-/tmp}/claude-codex-draft-pending-$SID-$AGENT"
ESCAPE="${CODEX_GATE_DIR:-/tmp}/claude-codex-test-ok-$SID"
STAMP_TTL_SECS=1800

case "$AGENT_TYPE" in tdd-tester | tdd-coder | codex:*) exit 0 ;; esac
# Codex is optional per machine: unavailable (no CLI/timeout, quota flag) → writer drafts, nothing gated.
codex_available || exit 0

# `codex exec`/`codex e` at a command position: line start or after ;&|( (covers `$(`), optional env
# assignments and `timeout N`. A quoted mention (`echo 'codex exec'`) never matches.
ASSIGN_RE='([A-Za-z_][A-Za-z0-9_]*=[^[:space:];&|]*[[:space:]]+)*'
CODEX_CMD_RE="(^|[;&|(])[[:space:]]*$ASSIGN_RE(g?timeout([[:space:]]+(-[^[:space:]]+|[0-9.]+[smhd]?))+[[:space:]]+)?${ASSIGN_RE}codex[[:space:]]+(exec|e)([[:space:]]|$)"
# Not a draft run: help/version flags, or a short-circuit that skips the call (`false && codex exec`).
CODEX_NORUN_RE='codex[[:space:]]+(exec|e)([[:space:]][^;&|]*)?[[:space:]](-h|--help|-V|--version)([[:space:]]|$)|(false[[:space:]]*&&|true[[:space:]]*\|\|)[^;]*codex[[:space:]]+(exec|e)'
# codex:codex-rescue forwards to `node …/codex-companion.mjs task …` (foreground; --background only queues a job).
COMPANION_RE="(^|[;&|(])[[:space:]]*${ASSIGN_RE}node[[:space:]]+[^[:space:];&|]*codex-companion\\.mjs\"?[[:space:]]+task([[:space:]]|$)"
# tdd-tester step 2 prints `exit=<code>`, Codex's own header + session id lines (grep'd from its log), then the reply.
# ponytail: a Codex CLI format change stops stamping → agents fall back to the escape marker; update the regex then.
UUID_RE='[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}'
CODEX_OUT_RE="(^|\n)exit=0\nOpenAI Codex v[0-9][^\n]*\nsession id: $UUID_RE\n[\\s\\S]*\\S"

lc() { printf '%s' "$1" | tr '[:upper:]' '[:lower:]'; }

# ponytail: stdout is agent/model-controlled (a printf can fake the header) → a stamp proves compliance with the
# Codex step, not a real run. Upgrade path: verify the session id against ~/.codex/sessions if forging shows up.
is_codex_run() { grep -qE "$CODEX_CMD_RE" <<< "$1" && ! grep -qE "$CODEX_NORUN_RE" <<< "$1"; }
is_companion_run() { grep -qE "$COMPANION_RE" <<< "$1" && ! grep -qE -- '--background' <<< "$1"; }
codex_out_ok() { jq -Rse --arg re "$CODEX_OUT_RE" 'test($re)' >/dev/null 2>&1; } # stdin = command output

# $1 = background task id → its output file. ponytail: path layout seen in Bash "running in background" messages
# (<tmp>/claude-<uid>/<project>/<sid>/tasks/<id>.output), not a documented contract; CODEX_TASKS_ROOT = test seam.
# Payload scratchpad_dir (<…>/<sid>/scratchpad) names that <sid> dir on any OS (Windows temp root too); mac glob after.
task_output_path() {
  local f sp
  if [ -z "${CODEX_TASKS_ROOT:-}" ]; then
    sp=$(jq -r '.scratchpad_dir // empty' <<< "$IN" 2>/dev/null)
    f="$(dirname "$sp")/tasks/$1.output"
    [ -n "$sp" ] && [ -r "$f" ] && { printf '%s' "$f"; return 0; }
  fi
  for f in "${CODEX_TASKS_ROOT:-/private/tmp/claude-$(id -u)}"/*/"$SID"/tasks/"$1".output; do
    [ -r "$f" ] && { printf '%s' "$f"; return 0; }
  done
  return 1
}

# Pending background Codex run: its output file passes the same check → stamp now (partial output lacks `exit=`).
pending_draft_ok() {
  local path tid=""
  marker_fresh "$PENDING" "$STAMP_TTL_SECS" || return 1
  IFS= read -r tid < "$PENDING"
  path=$(task_output_path "$tid") && codex_out_ok < "$path" || return 1
  touch "$STAMP" && rm -f "$PENDING"
}

# Bash commands that write files themselves: redirect to a path, tee/cp/mv/…, in-place sed/perl, git apply/patch,
# interpreter one-liners. Mirrors tdd-role-guard.sh's verb+path heuristic.
WRITE_CMD_RE='>{1,2}[[:space:]]*[^[:space:]&>=]|(^|[[:space:];&|(])(tee|cp|mv|install|dd|truncate|patch|rsync)[[:space:]]|(^|[[:space:];&|(])(sed|perl)([[:space:]][^;&|]*)?[[:space:]](-[[:alnum:]]*i|--in-place)|git[[:space:]]+([^;&|[:space:]]+[[:space:]]+)*apply([[:space:]]|$)|(^|[[:space:];&|(])(python[0-9.]*|node|ruby|perl|deno|bun)[[:space:]]+(-[[:alnum:]]*[ce]|-)([[:space:]]|$)'
# Leading command on the first line (after an optional `cd dir &&` and env assignments).
LEAD_RE="^[[:space:]]*(cd[[:space:]]+[^;&|]*(&&|;)[[:space:]]*)?$ASSIGN_RE"
# Side-effect writers (git restore/pull, test runners' snapshots, formatters, package scripts) never count — the
# revert the block asks for included. git apply stays a write.
is_file_write_cmd() {
  local c first
  c=$(sed -E 's/[0-9]*>{1,2}[[:space:]]*\/dev\/null//g' <<< "$1")
  first=${c%%$'\n'*}
  if grep -qE "${LEAD_RE}git[[:space:]]" <<< "$first"; then
    grep -qE 'git[[:space:]]+(-C[[:space:]]+[^[:space:]]+[[:space:]]+)?apply([[:space:]]|$)' <<< "$first" || return 1
  fi
  grep -qE "${LEAD_RE}((npx|yarn|pnpm|bunx|npm)[[:space:]]|(jest|vitest|playwright|cypress|mocha|prettier|eslint|biome|dprint)([[:space:]]|$))" <<< "$first" && return 1
  grep -qE "$WRITE_CMD_RE" <<< "$c"
}

# $1 = file path → true + sets REL (repo-relative) and DIR (nearest existing dir) when it is a gated test file.
# Physical path (cd -P) compared case-insensitively: the macOS FS accepts /users/… for /Users/….
gated_test_path() {
  local file=$1 phys company root chk base n=0 t
  case "$file" in *.md | *.mdx) return 1 ;; esac
  # A file symlink is gated by where it points (cd -P only resolves dirs).
  while [ -L "$file" ] && [ $n -lt 20 ]; do
    t=$(readlink "$file")
    case "$t" in /*) file=$t ;; *) file="$(dirname "$file")/$t" ;; esac
    n=$((n + 1))
  done
  DIR=$(dirname "$file")
  while [ ! -d "$DIR" ]; do DIR=$(dirname "$DIR"); done
  phys="$(cd -P "$DIR" && pwd)/${file#"$DIR"/}"
  company=$(cd -P "$HOME/company" 2>/dev/null && pwd) || company="$HOME/company"
  case "$(lc "$phys")" in "$(lc "$company")/"*) ;; *) return 1 ;; esac
  # Repo-relative match: a `test/` dir above the repo root must not gate every file.
  REL=${phys:${#company}+1}
  root=$(git_toplevel "$DIR") && [[ "$phys" == "$root/"* ]] && REL=${phys#"$root/"}
  # Generated snapshots, runner config/setup and fixture data aren't test drafts (gate-only: TEST_PATH_RE stays
  # wide for tdd-role-guard).
  base=${REL##*/}
  case "$REL" in */__snapshots__/* | __snapshots__/* | *.snap | *fixtures/*.json | *fixtures/*.txt) return 1 ;; esac
  case "$base" in
    *[._-]test.* | *[._-]spec.*) ;;
    *.config.* | setupTests* | jest.setup*) return 1 ;;
  esac
  # API/doc specs (api-spec.yaml, x.spec.json) aren't tests: drop the spec suffix, keep the dir check.
  chk=$REL
  [[ "$REL" =~ ^(.*)[._-]spec\.(ya?ml|json)$ ]] && chk=${BASH_REMATCH[1]}
  grep -qE "$TEST_PATH_RE" <<< "$chk"
}

# Conflict resolution (merge/cherry-pick/revert/rebase) edits incoming tests, not new drafts. Local check: hook-lib
# is_merging (MERGE_HEAD only) has commit-gate callers whose behavior must not change.
in_conflict_op() {
  local g
  g=$(git -C "$1" rev-parse --absolute-git-dir 2>/dev/null) || return 1
  [ -f "$g/MERGE_HEAD" ] || [ -f "$g/CHERRY_PICK_HEAD" ] || [ -f "$g/REVERT_HEAD" ] ||
    [ -f "$g/REBASE_HEAD" ] || [ -d "$g/rebase-merge" ] || [ -d "$g/rebase-apply" ]
}

has_draft_or_escape() { marker_fresh "$STAMP" "$STAMP_TTL_SECS" || marker_fresh "$ESCAPE" || pending_draft_ok; }

# Net new lines ≤ CODEX_SMALL_LINES (40) into an EXISTING test file → writer drafts it: a Codex round-trip costs
# minutes. ponytail: per call, so many small edits add up unchecked; sum per agent if that gets abused.
small_test_edit() {
  local added
  [ -f "$FILE" ] || return 1
  added=$(jq -r --argjson cur "$(wc -l < "$FILE")" '
    def n: if . == null or . == "" then 0 else split("\n") | length end;
    .tool_name as $t | .tool_input
    | if $t == "Edit" then (.new_string | n) - (.old_string | n)
      elif $t == "MultiEdit" then [.edits[]? | (.new_string | n) - (.old_string | n)] | add // 0
      elif $t == "Write" then (.content | n) - $cur
      else 999999 end' <<< "$IN" 2>/dev/null) || return 1
  [[ "$added" =~ ^-?[0-9]+$ ]] && [ "$added" -le "${CODEX_SMALL_LINES:-40}" ]
}

HOWTO="1) The agent that writes the file runs Codex itself (stamps are per agent — another agent's or the main loop's run doesn't count): \`codex exec\` per ~/.claude/agents/tdd-tester.md step 2 — ONE Bash call, brief on stdin via quoted heredoc; no spec → case list = what the change must prove. Source edits left → start it FIRST with run_in_background, edit non-test files meanwhile (also under a repo test-first rule), tests after its completion notification, then prove RED: \`git stash push -- <source files>\` → new tests fail → \`git stash pop\` → pass; else foreground (Bash timeout 600000). ≤${CODEX_SMALL_LINES:-40} net new lines into an existing test file need no draft. 2) Review the draft vs the case list, then write (a successful run stamps THIS agent for $((STAMP_TTL_SECS / 60)) min). Codex failed (non-zero exit, timeout, quota, CLI missing, empty reply) or trivial rename → main loop: \`touch $ESCAPE\` (own Bash call; session-wide escape for EVERY agent for $((MARKER_TTL_SECS / 60)) min), report \`Codex unavailable: <reason>\`; subagent: stop, first report line \`BLOCKED: codex-test-ok — <why>\` (only when Codex itself failed). cavecrew-builder has no Bash → route test edits to a sonnet-<effort> agent."

# PostToolUse Bash: stamp a Codex draft run, then check test files a file-writing command wrote.
if [ "${1:-}" = stamp ]; then
  CMD=$(jq -r '.tool_input.command // empty' <<< "$IN")
  BG_ID=$(jq -r '.tool_response.backgroundTaskId? // empty' <<< "$IN" 2>/dev/null)
  if is_codex_run "$CMD"; then
    if [ -n "$BG_ID" ]; then
      # Backgrounded (Bash timeout cap / user): tool_response carries only backgroundTaskId → PreToolUse reads its output file later.
      printf '%s\n' "$BG_ID" > "$PENDING"
    else
      # Output > ~30k chars is truncated in stdout and saved whole to persistedOutputPath → read that when present.
      OUT_FILE=$(jq -r '.tool_response.persistedOutputPath? // empty' <<< "$IN" 2>/dev/null)
      if [ -n "$OUT_FILE" ] && [ -r "$OUT_FILE" ]; then cat "$OUT_FILE"; else jq -r '.tool_response.stdout // empty' <<< "$IN"; fi |
        codex_out_ok && touch "$STAMP"
    fi
    exit 0 # files Codex itself wrote (-s workspace-write) are Codex-authored
  fi
  if is_companion_run "$CMD"; then
    # ponytail: PostToolUse fires for finished calls only; no exit code in tool_response → non-empty, uninterrupted
    # foreground stdout = success evidence.
    jq -e '.tool_response | type == "object" and ((.backgroundTaskId // "") == "") and ((.interrupted // false) | not) and ((.stdout // "") | test("\\S"))' <<< "$IN" >/dev/null 2>&1 &&
      touch "$STAMP"
    exit 0
  fi

  # ponytail: gitOperation seen in transcripts for git push results; the leading-git check covers the rest.
  jq -e '.tool_response.gitOperation? // empty' <<< "$IN" >/dev/null 2>&1 && exit 0
  is_file_write_cmd "$CMD" || exit 0
  BAD=""
  while IFS= read -r f; do
    [ -n "$f" ] && [ -e "$f" ] || continue # ponytail: deleted tests aren't drafts
    gated_test_path "$f" && ! in_conflict_op "$DIR" && BAD+="$REL "
  done < <(jq -r '.tool_response.bashEditDiff? // {} | ((.changedFiles // []) + [(.files // [])[]?.filePath]) | unique | .[]' <<< "$IN" 2>/dev/null)
  [ -n "$BAD" ] || exit 0
  has_draft_or_escape && exit 0
  is_subagent "$IN" && log_subagent_block "$SID" "$AGENT_TYPE" "codex-test-ok" "$CMD"
  jq -cn --arg r "Codex test-draft gate: this Bash command wrote test file(s) ${BAD% } without a Codex draft (PostToolUse can't undo it). Revert those changes now (git restore / delete new files), then: $HOWTO" '{decision:"block",reason:$r}'
  exit 0
fi

FILE=$(jq -r '.tool_input.file_path // .tool_input.notebook_path // empty' <<< "$IN")
[ -n "$FILE" ] || exit 0
gated_test_path "$FILE" || exit 0
in_conflict_op "$DIR" && exit 0
has_draft_or_escape && exit 0
small_test_edit && exit 0
# Pending background draft without `exit=` yet → wait, no second run. Finished + failed → HOWTO below.
if marker_fresh "$PENDING" "$STAMP_TTL_SECS"; then
  TID=$(head -1 "$PENDING")
  OUT=$(task_output_path "$TID") && grep -q '^exit=' "$OUT" || {
    pretool_decision deny "Codex test-draft gate: this agent's Codex draft (task $TID) still running → edit non-test files meanwhile, $REL after its completion notification; no second Codex run."
    exit 0
  }
fi

# Self-recoverable deny: no subagent-blocked log (it would block main Stop and nudge the escape); a subagent
# reports BLOCKED itself only when Codex fails (HOWTO).
pretool_decision deny "Codex test-draft gate: test file $REL → Codex drafts first. $HOWTO Hooks on this event may run in parallel: an edit-routing ack consumed by this denied call must be re-touched before the retry."
exit 0
