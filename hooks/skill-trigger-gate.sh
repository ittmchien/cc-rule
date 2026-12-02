#!/bin/bash
# CLAUDE.md skill triggers ("load skill X FIRST"). Modes: prompt (UserPromptSubmit), gate (PreToolUse *),
# stop (Stop). prompt: match the user's text against TRIGGERS, record the due skills, tell the model.
# gate: while a skill is due only Skill(<due>), ToolSearch, AskUserQuestion and the skip-marker touch run;
# every other tool is denied. stop: clear. Subagents are exempt. Skip marker (false positive: the user only
# mentioned the words) = one shot, main-loop touch.
# Test seams: SKILL_TRIGGER_STATE_DIR, SKILL_TRIGGER_MARKER_DIR.
set -u
export LC_ALL=en_US.UTF-8 # UTF-8 so -i folds Vietnamese capitals (CHUẨN BỊ)
. "$(dirname "$0")/hook-lib.sh"

# One line per trigger: `skill :: regex [:: regex ...]`. Matched case-insensitively (grep -iE) on the prompt;
# every regex must match, a leading `!` = must NOT match.
# ponytail: substring regexes — prose like "an MR dev" or "code review rule" is a false positive (skip marker);
# NFD-typed Vietnamese (decomposed diacritics) misses the literals; add words per real miss.
# commit-flow: request phrases only — bare word in prose ("push notification", "đẩy nút lên header") isn't one;
# typos/paraphrases ("comiit push") → model self-loads from the skill description.
# read-task: đọc/xem + ≤3 words + "task(s)", plus a ticket ID or task link ("xem task list" alone isn't one);
# or the whole prompt is one Linear/ClickUp issue link (a link inside another request isn't one).
TRIGGERS='commit-flow :: \bcommit\W+((and|và|rồi)\W+)?push\b|\b(commit|push)\W+(code|lên|đi|di|hết|dần|all)\b|\bđẩy\W+(code|dev|lên dev)\b
merge-branch :: \bpull [a-z0-9]|\bfix conflict|\bconflict [a-z0-9] :: !pull request
daily-report :: daily report
deploy-prod :: \b(chuẩn bị|deploy) :: \b(prod|release) :: !chuẩn bị mr
deploy-prod :: \bmerge\b.*\bdeploy\b
hotfix-flow :: tạo hotfix|\bhotfix dp-[0-9]+|\bmr (public-app|admin-portal) dev\b
mr-prep :: chuẩn bị mr|viết mr|\bmr (dev|release|main|master|uat|staging|deploy/[^ ]+)([^a-z0-9]|$)|^[[:space:]]*mr [a-z0-9._]*[/_0-9.-][a-z0-9/_.-]* :: !\bmr (public-app|admin-portal) dev\b
mr-review-feedback :: code review :: !\bcode review (this|the|my|branch|diff|pr|mr|nhánh|cho|giúp|giùm|lại|đi)\b
read-task :: \b(đọc|xem)(\s+\S+){0,3}\s+tasks?\b :: \b(dp-[0-9]+|cu-[0-9a-z]+)\b|linear\.app/|clickup\.com/t/
read-task :: ^\s*https?://(linear\.app/\S+/issue/|app\.clickup\.com/t/)\S+\s*$
sync-release :: sync release vào
tdd-split :: \b(tdd|sdd|test-driven|spec-driven|red-green-refactor)\b
ot-report :: \b(report|tổng hợp) ot([^a-z0-9]|$)'

MODE="${1:-prompt}"
IN=$(cat)
IFS=$'\x1f' read -r SID TOOL PROMPT < <(jq -r '[.session_id // "", .tool_name // "", (.prompt // "" | gsub("[\\n\\r]"; " "))] | join("\u001f")' <<< "$IN" 2>/dev/null)
[ -n "$SID" ] || exit 0
STATE="${SKILL_TRIGGER_STATE_DIR:-$HOME/.claude/hooks/state/skill-trigger}/due-$SID"
SKIP="${SKILL_TRIGGER_MARKER_DIR:-/tmp}/claude-skill-ok-$SID"
# Browser MCP: the user asked commit/push → browser-close-stop.sh closes this session's Chrome at turn end (consumes
# it; persists while deferred). Skip marker (words only mentioned) cancels it.
CLOSE="${SKILL_TRIGGER_MARKER_DIR:-/tmp}/claude-browser-close-$SID"

# Skills whose every regex matches prompt $1, one per line, deduped (a skill may have several
# trigger lines). ONE perl process: a grep per regex (~35 spawns) blew the 5s hook timeout
# under swap thrash (2026-10-14). Harness-injected blocks (agent task notifications, system
# reminders) are not the user's words → dropped first. A `/skill` slash command already loads it.
due_skills() {
  TRIGGERS="$TRIGGERS" perl -CSA -Mutf8 -e '
    my $p = $ARGV[0];
    $p =~ s/<(task-notification|system-reminder)>.*?<\/\1>//gs;
    my $t = $ENV{TRIGGERS}; utf8::decode($t);
    my %seen;
    for my $line (split /\n/, $t) {
      my ($skill, @pats) = split / :: /, $line;
      my $ok = 1;
      for my $pat (@pats) {
        if ($pat =~ s/^!//) { $ok = 0 if $p =~ /$pat/im } else { $ok = 0 unless $p =~ /$pat/im }
      }
      $ok = 0 if $p =~ /^\s*\/([a-z-]+:)?\Q$skill\E(\s|$)/im;
      print "$skill\n" if $ok && !$seen{$skill}++;
    }' "$1"
}

if [ "$MODE" = stop ]; then
  is_subagent "$IN" || rm -f "$STATE" "$SKIP"
  exit 0
fi

if [ "$MODE" = prompt ]; then
  rm -f "$STATE" "$SKIP" # a new prompt starts a fresh turn
  # Commit-flow flag outlives the prompt (the flow may have paused to ask) unless its commit already landed.
  FLAG=$(commit_turn_flag "$SID")
  [ -e "$FLAG.landed" ] && rm -f "$FLAG" "$FLAG.landed"
  DUE=$(due_skills "$PROMPT")
  [ -n "$DUE" ] || exit 0
  mkdir -p "$(dirname "$STATE")" && printf '%s\n' "$DUE" > "$STATE"
  grep -qxF commit-flow <<< "$DUE" && touch "$CLOSE"
  CTX=$(while read -r s; do printf 'Skill trigger: load skill `%s` (Skill tool) FIRST and follow it exactly. ' "$s"; done <<< "$DUE")
  jq -cn --arg c "$CTX" '{hookSpecificOutput:{hookEventName:"UserPromptSubmit",additionalContext:$c}}'
  exit 0
fi

# gate
is_subagent "$IN" && exit 0
# Commit-type skill loading (prompt-triggered or rule-invoked) opens the commit/push flow — heavy-queue-guard
# lets typecheck/test suites run only then. Fresh flag (new flow, landed mark reset) kept across user prompts
# until a commit lands + the next prompt arrives, or COMMIT_TURN_TTL_SECS passes (hook-lib commit_turn_active).
if [ "$TOOL" = Skill ] && [[ "$(jq -r '.tool_input.skill // empty' <<< "$IN" | sed 's/.*://')" =~ ^($COMMIT_FLOW_SKILLS)$ ]]; then
  FLAG=$(commit_turn_flag "$SID")
  mkdir -p "$(dirname "$FLAG")" && touch "$FLAG" && rm -f "$FLAG.landed"
fi
[ -s "$STATE" ] || exit 0
case "$TOOL" in ToolSearch|AskUserQuestion) exit 0 ;; esac
if marker_fresh "$SKIP"; then rm -f "$SKIP" "$STATE"; exit 0; fi # one-shot, TTL (hook-lib)
if [ "$TOOL" = Skill ]; then
  NAME=$(jq -r '.tool_input.skill // empty' <<< "$IN")
  NAME=${NAME##*:} # plugin:skill → skill
  if grep -qxF -- "$NAME" "$STATE"; then
    grep -vxF -- "$NAME" "$STATE" > "$STATE.tmp"; mv "$STATE.tmp" "$STATE"
    [ -s "$STATE" ] || rm -f "$STATE"
    exit 0
  fi
fi
# The marker touch must run, else the escape would be gated too.
if [ "$TOOL" = Bash ]; then
  CMD=$(jq -r '.tool_input.command // empty' <<< "$IN")
  # Words only mentioned → no commit/push asked: cancel the Chrome close here (the touch may be the turn's last call).
  [ "$CMD" = "touch $SKIP" ] && { rm -f "$CLOSE"; exit 0; }
fi
pretool_decision deny "CLAUDE.md skill trigger: load skill $(paste -sd, - < "$STATE" | sed 's/,/, /g') (Skill tool) FIRST and follow it exactly — every other tool is denied until then. The user only mentioned the words (not a request for that procedure) → \`touch $SKIP\` (own Bash call, skips all due skills this turn, one-shot)."
exit 0
