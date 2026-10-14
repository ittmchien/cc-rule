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
TRIGGERS='commit-flow :: \b(commit|push)\b|(^|[[:space:]])đẩy([[:space:]]|$) :: !push notification
merge-branch :: \bpull [a-z0-9]|\bfix conflict|\bconflict [a-z0-9] :: !pull request
daily-report :: daily report
deploy-prod :: \b(chuẩn bị|deploy) :: \b(prod|release) :: !chuẩn bị mr
deploy-prod :: \bmerge\b.*\bdeploy\b
hotfix-flow :: tạo hotfix|\bhotfix dp-[0-9]+|\bmr (public-app|admin-portal) dev\b
mr-prep :: chuẩn bị mr|viết mr|\bmr (dev|release|main|master|uat|staging|deploy/[^ ]+)([^a-z0-9]|$)|^[[:space:]]*mr [a-z0-9._]*[/_0-9.-][a-z0-9/_.-]* :: !\bmr (public-app|admin-portal) dev\b
mr-review-feedback :: code review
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

# Skills whose every regex matches prompt $1, one per line.
due_skills() {
  local line skill rest pat ok
  while IFS= read -r line; do
    skill=${line%% :: *}; rest=${line#* :: }; ok=1
    while :; do
      pat=${rest%% :: *}
      if [ "${pat:0:1}" = '!' ]; then grep -qiE -- "${pat:1}" <<< "$1" && ok=0
      else grep -qiE -- "$pat" <<< "$1" || ok=0; fi
      [ "$rest" = "$pat" ] && break
      rest=${rest#* :: }
    done
    # A `/skill` slash command already loads it.
    grep -qiE -- "^[[:space:]]*/([a-z-]+:)?$skill([[:space:]]|\$)" <<< "$1" && ok=0
    [ "$ok" -eq 1 ] && echo "$skill"
  done <<< "$TRIGGERS"
}

if [ "$MODE" = stop ]; then
  is_subagent "$IN" || rm -f "$STATE" "$SKIP"
  exit 0
fi

if [ "$MODE" = prompt ]; then
  rm -f "$STATE" "$SKIP" # a new prompt starts a fresh turn
  # Harness-injected blocks (agent task notifications, system reminders) are not the user's words: drop them.
  PROMPT=$(perl -pe 's/<(task-notification|system-reminder)>.*?<\/\1>//g' <<< "$PROMPT")
  DUE=$(due_skills "$PROMPT" | awk '!seen[$0]++') # one skill may have several trigger lines
  [ -n "$DUE" ] || exit 0
  mkdir -p "$(dirname "$STATE")" && printf '%s\n' "$DUE" > "$STATE"
  grep -qxF commit-flow <<< "$DUE" && touch "$CLOSE"
  CTX=$(while read -r s; do printf 'Skill trigger: load skill `%s` (Skill tool) FIRST and follow it exactly. ' "$s"; done <<< "$DUE")
  jq -cn --arg c "$CTX" '{hookSpecificOutput:{hookEventName:"UserPromptSubmit",additionalContext:$c}}'
  exit 0
fi

# gate
[ -s "$STATE" ] || exit 0
is_subagent "$IN" && exit 0
case "$TOOL" in ToolSearch|AskUserQuestion) exit 0 ;; esac
if [ -e "$SKIP" ]; then rm -f "$SKIP" "$STATE"; exit 0; fi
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
