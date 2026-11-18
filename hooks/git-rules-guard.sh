#!/bin/bash
# PreToolUse hook (Bash git/glab/gh): enforce the deterministic git rules from
# global CLAUDE.md + skill merge-branch (Task Hygiene branch rule, no `git add -A`, merge
# direction, MR-is-text-only, no add/commit/push chaining, no worktrees,
# confirmed deletes, hotfix-sync marker). Company-repo scope via gate-lib.sh;
# rebase/force-push checks run machine-wide before it.
set -u
IN=$(cat)
CMD=$(printf '%s' "$IN" | jq -r '.tool_input.command // empty')
[ -z "$CMD" ] && exit 0
# streamline: the settings `if` filter is gone (glob missed compound commands
# like `cd x && git ...`) — self-filter here so non-git Bash skips gate-lib
# quote before the tool too: `bash -lc 'git add -A'` slipped this early exit
printf '%s' "$CMD" | grep -qE "(^|[[:space:]&;|('\"])(git|glab|gh|curl)([[:space:]]|$)" || exit 0
SID=$(printf '%s' "$IN" | jq -r '.session_id // "nosession"')
CWD=$(printf '%s' "$IN" | jq -r '.cwd // empty')
[ -z "$CWD" ] && exit 0

# DRY: hook-lib (helpers only) sourced up front — GIT_SUB (`git` + global
# flags before the subcommand), normalize_cmd and the decision JSON live there
. "$HOME/.claude/hooks/hook-lib.sh"
decide() { pretool_decision "$1" "$2"; exit 0; }

# Merge Never Rebase rule: integrate with merge, never rebase — machine-wide,
# so this runs BEFORE the ~/company/ scope filter below. One-shot marker lets
# the user's explicit "rebase" / "force-push" request through.
RB_MARK="/tmp/claude-rebase-ok-$SID"
rebase_gate() { # $1 = what was matched
  if marker_fresh "$RB_MARK"; then rm -f "$RB_MARK"; return 0; fi # one-shot, TTL (hook-lib)
  decide deny "core.md Merge Never Rebase: $1 — use merge instead (git pull / git merge origin/<base>), resolve conflicts inside the merge. User explicitly asked for it THIS message -> touch $RB_MARK ; retry (no re-ask)."
}
# Match against a copy with quoted segments blanked: `git commit -m "... git
# rebase ..."` is prose, not an invocation, and the raw regex denied it.
RB_CMD=$(printf '%s' "$CMD" | blank_quotes) # one pass (hook-lib): mixed quotes pair correctly
if printf '%s' "$RB_CMD" | grep -qE "${GIT_SUB}rebase([[:space:]]|$)" &&
   ! printf '%s' "$RB_CMD" | grep -qE 'rebase[^;&|]*[[:space:]]--(abort|quit|continue|skip)([[:space:]]|$)'; then
  rebase_gate "'git rebase' rewrites history"
fi
if printf '%s' "$RB_CMD" | grep -qE "${GIT_SUB}pull([[:space:]]|$)" &&
   printf '%s' "$RB_CMD" | grep -qE '(--rebase([[:space:]=]|$)|[[:space:]]-r([[:space:]]|$))'; then
  rebase_gate "'git pull --rebase' rebases local commits"
fi
if printf '%s' "$RB_CMD" | grep -qE "${GIT_SUB}config[^;&|]*pull\.rebase[[:space:]=]*(true|interactive|merges)"; then
  rebase_gate "setting pull.rebase makes every pull a rebase"
fi
# Merge Never Rebase: force-push (--force, -f in a flag cluster,
# --force-with-lease, +refspec) overwrites remote history — same marker.
if printf '%s' "$RB_CMD" | grep -qE "${GIT_SUB}push[^;&|]*[[:space:]](--force(-with-lease)?([=[:space:]]|$)|-[a-zA-Z]*f[a-zA-Z]*([[:space:]]|$)|\+[^[:space:]])"; then
  rebase_gate "force-push overwrites remote history"
fi

. "$HOME/.claude/hooks/gate-lib.sh"
[ "$IN_SCOPE" -eq 0 ] && exit 0

# Code Review rule: never chain add+commit or commit+push in one command — a
# gate denial kills the whole compound, so the retry commits without the
# staged files. Wrapper payloads count (normalize_cmd unwraps them; quoted
# messages/heredocs are data, blanked).
CMD_NORM=$(normalize_cmd "$CMD")
has_git_sub() { printf '%s' "$CMD_NORM" | grep -qE "(^|[;&|(][[:space:]]*)${GIT_SUB}$1([[:space:]]|$)"; }
if { has_git_sub add && has_git_sub commit; } || { has_git_sub commit && has_git_sub push; }; then
  decide deny "CLAUDE.md Code Review rule: never chain git add+commit or commit+push in one command (a gate denial kills the whole compound). Separate calls: git add <paths> -> git status --porcelain (confirm) -> git commit -> git push."
fi

# Task Hygiene: no worktrees unless the user explicitly asked (session marker,
# kept — covers the rest of the session; worktree-gate.sh reads the same one)
WT_MARK="/tmp/claude-worktree-ok-$SID"
if printf '%s' "$RB_CMD" | grep -qE "${GIT_SUB}worktree[[:space:]]+add([[:space:]]|$)" && [ ! -f "$WT_MARK" ]; then
  decide deny "CLAUDE.md Task Hygiene: single checkout, no worktrees. User explicitly asked for a worktree -> touch $WT_MARK ; retry (no re-ask)."
fi

# Skill daily-report step 7 / Task Switch step 3: branch deletes and stash
# drop/clear need a user-confirmed marker, consumed here — one command each
DESTROY_MARK="/tmp/claude-destroy-ok-$SID"
destroy_gate() { # $1 = deny reason
  if marker_fresh "$DESTROY_MARK"; then rm -f "$DESTROY_MARK"; return 0; fi # one-shot, TTL (hook-lib)
  decide deny "$1 Then: touch $DESTROY_MARK (own call) ; retry. Marker covers ONE command."
}
if printf '%s' "$RB_CMD" | grep -qE "${GIT_SUB}branch[^;&|]*[[:space:]](-[a-zA-Z]*[dD][a-zA-Z]*|--delete)([[:space:]]|$)" ||
   printf '%s' "$RB_CMD" | grep -qE "${GIT_SUB}push[^;&|]*[[:space:]](-d|--delete|:[^[:space:]]+)([[:space:]]|$)"; then
  # hotfix-flow -test freshness: stale local -test (origin gone, no local-only commits) is an auto delete
  destroy_gate "Skill daily-report step 7: delete a branch only after the user picked it via AskUserQuestion (local-only -test, no commits outside origin/dev → auto). Hotfix Flow -test freshness: origin/<x>-test gone + no local-only commits → auto."
fi
if printf '%s' "$RB_CMD" | grep -qE "${GIT_SUB}stash[[:space:]]+(drop|clear)([[:space:]]|$)"; then
  destroy_gate "CLAUDE.md Task Switch step 3: drop a stash only after re-verifying right before (git stash list + git stash show <ref>: label/files match)."
fi

# core.md MRs & Tags: NO MR/tag/release creation — text +
# links only, no marker escape. Covers CLI, raw API (glab/gh api, curl) and git
# tag creation/pushing so no route around the `mr create` block exists.
MR_DENY="core.md MRs & Tags: never create MRs/PRs/tags/releases (CLI, API, git tag/push --tags) — output copy-paste-ready title + description + prefilled link (and tag link: ref=<branch>, never a SHA) instead; the user creates them manually."
if printf '%s' "$CMD" | grep -qE '(glab[[:space:]]+mr[[:space:]]+(create|new)|gh[[:space:]]+pr[[:space:]]+create|(glab|gh)[[:space:]]+release[[:space:]]+create)([[:space:]]|$)'; then
  decide deny "$MR_DENY"
fi
# ponytail: matched on the raw command (URLs/paths are often quoted), so prose
# inside a commit message mentioning these calls can false-positive — reword it.
# Write-ish call = explicit POST, or gh api -f/-F/--field/--input (implicit POST)
# unless -X GET; target = an MR/PR/tag/release endpoint. Reads (GET) pass.
WRITE_RE='((-X|--method|--request)[[:space:]=]*POST|-XPOST)'
API_TARGET_RE='merge_requests|/pulls|/repository/tags|/releases'
TARGET_RE="$API_TARGET_RE|/tags([/?[:space:]\"']|\$)"
if printf '%s' "$CMD" | grep -qE '(^|[[:space:];&|(])(glab|gh)[[:space:]]+api[[:space:]]' &&
   printf '%s' "$CMD" | grep -qE "$TARGET_RE" &&
   { printf '%s' "$CMD" | grep -qiE "$WRITE_RE" ||
     { printf '%s' "$CMD" | grep -qE '[[:space:]](-f|-F|--field|--raw-field|--input)([[:space:]=]|$)' &&
       ! printf '%s' "$CMD" | grep -qiE '(-X|--method)[[:space:]=]*GET'; }; }; then
  decide deny "$MR_DENY"
fi
if printf '%s' "$CMD" | grep -qE '(^|[[:space:];&|(])curl[[:space:]]' &&
   printf '%s' "$CMD" | grep -qE "$API_TARGET_RE" &&
   printf '%s' "$CMD" | grep -qiE "$WRITE_RE|[[:space:]](--data[a-z-]*|-d|--json|-F|--form)"; then
  decide deny "$MR_DENY"
fi
# git tag <name> creates a tag; bare `git tag` / list / delete / verify flags don't
while IFS= read -r TAG_SEG; do
  [ -z "$TAG_SEG" ] && continue
  TAG_ARGS=$(printf '%s' "$TAG_SEG" | sed -E "s/^${GIT_SUB}tag//; s/[;&|]\$//")
  printf '%s' "$TAG_ARGS" | grep -qE '(^|[[:space:]])(-l|-n[0-9]*|-ln[0-9]*|-v|-d|--list|--delete|--verify|--contains|--points-at|--merged|--no-merged|--sort|--format)([[:space:]=]|$)' && continue
  if printf '%s' "$TAG_ARGS" | grep -qE '(^|[[:space:]])[^-[:space:]]|(^|[[:space:]])-[a-zA-Z]*[amsuf]'; then
    decide deny "$MR_DENY"
  fi
done < <(printf '%s' "$RB_CMD" | grep -oE "${GIT_SUB}tag([[:space:]][^;&|]*)?([;&|]|\$)")
if printf '%s' "$RB_CMD" | grep -qE "${GIT_SUB}push[^;&|]*[[:space:]](--tags|--follow-tags|refs/tags/[^[:space:]]*|[^[:space:]]*:refs/tags/[^[:space:]]*|tag[[:space:]]+[^[:space:]]+)([[:space:]]|\$)"; then
  decide deny "$MR_DENY"
fi

# Branch Base & Sync rule: never create a branch tracking its base — checkout
# the synced local base first, then plain `checkout -b <new>`; upstream comes
# from `push -u origin <new>` afterward
if printf '%s' "$CMD_NORM" | grep -qE '(checkout[[:space:]]+-[^[:space:]]*[bB]|switch[[:space:]]+-[^[:space:]]*[cC])[^;&|]*[[:space:]](--track|-t)?[[:space:]=]*origin/' ||
   printf '%s' "$CMD_NORM" | grep -qE '(checkout[[:space:]]+-[^[:space:]]*[bB]|switch[[:space:]]+-[^[:space:]]*[cC])[^;&|]*[[:space:]](--track|-t)([[:space:]=]|$)'; then
  decide deny "core.md Branch Base & Sync: never 'checkout -b <new> origin/<base>' or --track — that upstreams the new branch into its base. Do: git fetch origin --prune; git checkout <base>; git pull; git checkout -b <new>; git push -u origin <new>."
fi

# Task Hygiene: branch creation needs user approval — unless the user already
# asked for it this turn (Claude touches the one-shot marker, no re-ask)
# CMD_NORM keeps `bash -lc 'git checkout -b x'` payloads (not quote-blanked like RB_CMD).
if printf '%s' "$CMD_NORM" | grep -qE 'git([[:space:]]+-C[[:space:]]+[^[:space:]]+)?[[:space:]]+(checkout[[:space:]]+-[^[:space:]]*[bB]|switch[[:space:]]+-[^[:space:]]*[cC]|branch[[:space:]]+[^-[:space:]])'; then
  # Branch Base & Sync (name): <type>/<slug> — never Linear's gitBranchName (username/...). Checked before the
  # approval marker so a bad name doesn't burn it. User named this exact branch → name marker, which
  # also counts as the branch approval (one override, no second deny).
  # Every created branch in the command is checked; the first bad name is reported.
  NEW_BRANCH=$(printf '%s' "$CMD_NORM" | grep -oE "(checkout[[:space:]]+-[^[:space:]]*[bB]|switch[[:space:]]+-[^[:space:]]*[cC]|${GIT_SUB}branch)[[:space:]]+[^-;&|[:space:]][^;&|[:space:]]*" | awk '{print $NF}' | tr -d "'\"" | grep -vE '^(feat|fix|hotfix|chore|refactor|sync|deploy)/' | head -1)
  NMARK="/tmp/claude-branch-name-ok-$SID"
  BMARK="/tmp/claude-branch-ok-$SID"
  if [ -n "$NEW_BRANCH" ]; then
    # one-shot branch-name-ok, TTL (hook-lib marker_fresh)
    marker_fresh "$NMARK" || decide deny "core.md Branch Base & Sync (name): '$NEW_BRANCH' must be <type>/<slug> — type feat|fix|chore|refactor (hotfix/dp-XXXX-<short-kebab> only for urgent prod bug, via hotfix-flow), slug dp-XXXX-<short-kebab> (e.g. fix/dp-3843-trigger-dropdown-align); never Linear's gitBranchName (username prefix). User named this exact branch -> touch $NMARK ; retry (also covers branch approval)."
    rm -f "$NMARK"; touch "$BMARK"
  fi
  if marker_fresh "$BMARK"; then # one-shot, TTL (hook-lib)
    rm -f "$BMARK"
  else
    decide deny "Branch gate: user requested this branch -> touch $BMARK ; retry (no re-ask). Your own idea -> ask user first, then touch + retry."
  fi
fi

# core.md Commit Messages (per task): stage only this task's files — never sweep-stage
# bypass fix: `\./?` also catches `git add ./`
if printf '%s' "$CMD_NORM" | grep -qE 'git([[:space:]]+-C[[:space:]]+[^[:space:]]+)?[[:space:]]+add[[:space:]]+(-A|--all|-a[[:space:]]*$|\./?([[:space:]]|$))'; then
  decide deny "core.md Commit Messages (per task): never 'git add -A' / 'git add .' — stage only this task's files explicitly by path."
fi

BRANCH=$(git -C "$REPO_ROOT" branch --show-current 2>/dev/null)
[ -z "$BRANCH" ] && exit 0

# Hotfix Flow: pushing `hotfix/*-test` (the MR-dev step) arms the Stop gate
# hotfix-sync-gate.sh, which then demands <release> merged into the orig
# hotfix branch and pushed. Writer lives here: BRANCH/REPO_ROOT/scope are
# already resolved; the Stop hook stays a plain marker check.
# Marker line: `<orig> <release-ref> <repo-root>` (root last: may hold spaces).
# ponytail: one marker per session — the latest hotfix-test push wins.
# Branch-delete pushes (`--delete`/`-d`/`:<ref>`, e.g. Daily Report -test
# cleanup) are not the MR-dev step -> never arm.
if printf '%s' "$CMD_NORM" | grep -qE "${GIT_SUB}push([[:space:]]|$)" &&
   ! printf '%s' "$CMD_NORM" | grep -qE '[[:space:]](--delete|-d)([[:space:]]|$)|[[:space:]]:[^[:space:]]'; then
  HF=$({ printf '%s\n' "$BRANCH"; printf '%s' "$CMD_NORM" | grep -oE 'hotfix/[^[:space:];&|:]+'; } | grep -m1 -E '^hotfix/.+[-_]test$')
  if [ -n "$HF" ]; then
    HF_ORIG="${HF%[-_]test}"
    HF_REL=origin/release
    case "$HF_ORIG" in
      hotfix/public-app/*) HF_ORIG="hotfix/${HF_ORIG#hotfix/public-app/}"; HF_REL=origin/public-app/release ;;
      # admin-portal: only the -test MR targets admin-portal/dev; the orig hotfix still MRs into release
      hotfix/admin-portal/*) HF_ORIG="hotfix/${HF_ORIG#hotfix/admin-portal/}" ;;
    esac
    printf '%s %s %s\n' "$HF_ORIG" "$HF_REL" "$REPO_ROOT" > "/tmp/claude-hotfix-sync-$SID"
  fi
fi

# Task Hygiene / Task Switch rule: stash must be labeled + scoped to a
# pathspec — never a silent blanket stash that could bury other WIP
if printf '%s' "$CMD_NORM" | grep -qE "${GIT_SUB}stash([[:space:]]|$)"; then
  STASH_SUB=$(printf '%s' "$CMD" | grep -oE 'stash[[:space:]]+[^[:space:]]+' | head -1 | awk '{print $2}')
  case "$STASH_SUB" in
    list|pop|apply|drop|show|clear|branch)
      : # read/cleanup ops, no -m/pathspec rule (drop/clear gated above)
      ;;
    save)
      decide deny "CLAUDE.md stash rule: 'git stash save' deprecated — use 'git stash push -u -m \"<task ID or what changed>\" -- <files>'."
      ;;
    *)
      if ! printf '%s' "$CMD" | grep -qE '(^|[[:space:]])-m[[:space:]=]|--message[[:space:]=]'; then
        decide deny "CLAUDE.md stash rule: git stash must carry -m \"<task ID or what changed>\" — never bare stash."
      elif ! printf '%s' "$CMD" | grep -qE '(^|[[:space:]])--[[:space:]]+[^[:space:]]'; then
        decide deny "CLAUDE.md stash rule: stash must scope to a pathspec ('-- <files>') — never stash the whole tree."
      fi
      ;;
  esac
fi

# Deploy Prod ownership gate: merge into `deploy/*` only branches carrying >=1 of
# MY first-parent non-merge commits outside origin/release (others' sub-issues are
# never mine to ship; --first-parent so a branch that merged someone's work plus my
# commit on the second parent does not pass). Syncing release (or any ref with nothing
# outside origin/release) is fine; unresolvable ref / no origin/release / no git
# user.email -> fail open (git errors on its own). One-shot marker = user confirmed
# the merge. Linear-activity half of the rule stays with the skill.
# ponytail: guardrail for own mistakes, not a security boundary. Quote-blanked text
# match, so known blind spots: merge wrapped in typecheck-queue.sh, `git pull <remote>
# <branch>`, unexpanded $VAR refs, subshell `(git merge x)`, multi-line heredoc messages.
DM_MARK="/tmp/claude-deploy-merge-ok-$SID"
DM_USER=$(git -C "$REPO_ROOT" config user.email 2>/dev/null)
if [[ "$BRANCH" == deploy/* ]] && [ -n "$DM_USER" ] &&
   git -C "$REPO_ROOT" rev-parse --verify --quiet origin/release >/dev/null; then
  DM_BAD=""
  while IFS= read -r DM_SEG; do
    [ -z "$DM_SEG" ] && continue
    DM_ARGS=$(printf '%s' "$DM_SEG" | sed -E "s/^${GIT_SUB}merge//")
    printf ' %s ' "$DM_ARGS" | grep -qE '[[:space:]]--(abort|continue|quit|skip)[[:space:]]' && continue
    DM_SKIP_VALUE=0
    while IFS= read -r DM_ARG; do
      [ -z "$DM_ARG" ] && continue
      if [ "$DM_SKIP_VALUE" -eq 1 ]; then DM_SKIP_VALUE=0; continue; fi
      case "$DM_ARG" in
        -m|--message|-F|--file|-s|--strategy|-X|--strategy-option|--into-name) DM_SKIP_VALUE=1 ;;
        -*|release|origin/release) ;;
        *)
          git -C "$REPO_ROOT" rev-parse --verify --quiet "$DM_ARG^{commit}" >/dev/null || continue
          # Nothing outside origin/release (release sync via any spelling) -> allowed.
          [ -z "$(git -C "$REPO_ROOT" log "origin/release..$DM_ARG" --no-merges -1 --format=%h 2>/dev/null)" ] && continue
          # Exact author email match (--author is a regex).
          [ -n "$(git -C "$REPO_ROOT" log "origin/release..$DM_ARG" --first-parent --no-merges --format=%ae 2>/dev/null | grep -Fx "$DM_USER")" ] ||
            DM_BAD="$DM_BAD $DM_ARG"
          ;;
      esac
    done < <(printf '%s\n' "$DM_ARGS" | tr -s ' \t' '\n\n')
  done < <(printf '%s' "$RB_CMD" | grep -oE "${GIT_SUB}merge([[:space:]][^;&|]*)?")
  if [ -n "$DM_BAD" ]; then
    if marker_fresh "$DM_MARK"; then # one-shot, TTL (hook-lib)
      rm -f "$DM_MARK"
    else
      decide deny "CLAUDE.md Deploy Prod rule: merge into '$BRANCH' denied —${DM_BAD}: branch has no commit of yours outside origin/release → not your task, never merge into deploy (it must also have your Linear activity). User explicitly confirmed this merge -> touch $DM_MARK ; retry. Marker covers ONE command."
    fi
  fi
fi

# Hotfix Flow rule: never merge dev into a hotfix branch — dev commits would
# ride the hotfix MR into release. Test-on-dev goes through a throwaway
# <branch>-test branch instead (exempt below).
if printf '%s' "$BRANCH" | grep -qE '^hotfix([/_-]|$)' && ! printf '%s' "$BRANCH" | grep -qE '[-_]test$'; then
  if printf '%s' "$CMD_NORM" | grep -qE 'merge([[:space:]]+-[^[:space:]]+)*[[:space:]]+(origin/)?dev([[:space:]]|$)'; then
    decide deny "CLAUDE.md Hotfix Flow: '$BRANCH' MRs into release — merging dev here would leak dev commits into release. To test on dev: git checkout -b ${BRANCH}-test (touch branch marker), merge origin/dev THERE, prepare MR ${BRANCH}-test -> dev. Keep '$BRANCH' clean."
  fi
fi

# Hotfix Flow rule: a `<orig>-test` branch is the dev-test throwaway — it merges
# origin/dev ONLY. Pulling release/main/master/uat/staging in would drag prod
# code into the test branch; those reach release via the hotfix MR, not here.
if printf '%s' "$BRANCH" | grep -qE '[-_]test$'; then
  if printf '%s' "$CMD_NORM" | grep -qE 'merge([[:space:]]+-[^[:space:]]+)*[[:space:]]+(origin/)?(release|main|master|uat|staging)([[:space:]]|$)'; then
    decide deny "CLAUDE.md Hotfix Flow: '$BRANCH' is a dev-test branch — only merge origin/dev here, never release/main/master/uat/staging."
  fi
fi

# Skill merge-branch: direction ALWAYS source -> current; never merge/push current into protected
PROT='(^|[/_-])(dev|main|master|uat|staging|release)([/_-]|$)'
# Work on dev the user allowed/asked → one-shot dev-ok marker unlocks it for the whole command (merge into a
# dev-only branch, `<src>:dev` refspec pushes); any other protected base in the command stays denied.
DEV_MARK="/tmp/claude-dev-ok-$SID"
DEV_HINT="User allowed/asked this dev work → touch $DEV_MARK (own call, one-shot) and retry."
is_dev_only() { # dev segment, no other protected segment (release/dev, main-dev stay protected)
  printf '%s' "$1" | grep -qE '(^|[/_-])dev([/_-]|$)' &&
    ! printf '%s' "$1" | grep -qE '(^|[/_-])(main|master|uat|staging|release)([/_-]|$)'
}
NEEDS_DEV_OK=0
# One line per chained command, so each merge/push segment is judged on its own; escaped \; \& \| are
# literal ref characters, not separators.
SEGS=$(printf '%s' "$CMD_NORM" | sed -E 's/\\[;&|]/_/g' | tr ';&|' '\n\n\n')
# Sync Release rule: sync/* name carries release/<a> segments, not protection.
# A merge segment that is only --abort/--continue/--quit/--skip finishes/undoes a merge gated at its start.
if [[ "$BRANCH" != sync/* ]] && printf '%s' "$BRANCH" | grep -qE "$PROT" &&
   printf '%s\n' "$SEGS" | grep -E "${GIT_SUB}merge([[:space:]]|$)" |
     grep -qvE "${GIT_SUB}merge[[:space:]]+--(abort|continue|quit|skip)"; then
  is_dev_only "$BRANCH" || decide deny "Skill merge-branch: current branch '$BRANCH' is protected — never merge INTO it. Direction is always source -> feature branch."
  NEEDS_DEV_OK=1
fi
# Every `<src>:[refs/heads/]<protected>` refspec of every push segment (multi-refspec, chained pushes);
# scp-style remote URLs (`user@host.tld:path`) are the remote, not a refspec.
PUSH_TARGETS=$(printf '%s\n' "$SEGS" | grep -E "${GIT_SUB}push([[:space:]]|$)" |
  grep -oE "[^[:space:]]+:(refs/heads/)?(dev|main|master|uat|staging|release)([[:space:]]|$)" |
  grep -vE '^[^:]*@[^:]*\.[^:]*:' | sed -E 's/.*://; s#^refs/heads/##; s/[[:space:]]+$//')
for t in $PUSH_TARGETS; do
  [ "$t" = dev ] || decide deny "Skill merge-branch: never push a branch into a protected base ($t) via refspec."
  NEEDS_DEV_OK=1
done
# ponytail: marker spent here even if a later gate (branch rule below) denies the command; re-touch then.
if [ "$NEEDS_DEV_OK" -eq 1 ]; then
  marker_fresh "$DEV_MARK" || decide deny "core.md Branch Base & Sync: work ON dev (merge into it / push :dev) needs the user's OK. $DEV_HINT"
  rm -f "$DEV_MARK"
fi

# Task Hygiene branch rule: commit/push only on session's original branch,
# recorded at first in-scope git use per (session, repo)
# streamline: prune stale per-session state (>14d) — grows unbounded otherwise
find "$HOME/.claude/hooks/state/branch-guard" -mindepth 1 -maxdepth 1 -type d -mtime +14 -exec rm -rf {} + 2>/dev/null
STATE_DIR="$HOME/.claude/hooks/state/branch-guard/$SID"
mkdir -p "$STATE_DIR"
STATE="$STATE_DIR/$(root_key "$REPO_ROOT")" # DRY: same key as repo lock / next-kill marks
# branch-guard fix: a branch THIS session creates (marker-approved above) or
# checks out is its own — record it; the hook runs pre-command, so commit/push
# chained after the switch targets it too. Branch switched by another chat
# still hits the deny below.
# ponytail: last checkout/switch in the command wins; path restores
# (`checkout -- f`, `checkout <ref> -- f`, `checkout <file>`) are skipped.
CO_SEG=$(printf '%s' "$CMD_NORM" | grep -oE "${GIT_SUB}(checkout|switch)([[:space:]]+-[bBcC])?[[:space:]]+[^-;&|[:space:]][^;&|]*" | tail -1)
if [ -n "$CO_SEG" ] && ! printf '%s' "$CO_SEG" | grep -qE '[[:space:]]--([[:space:]]|$)'; then
  CO_TARGET=$(printf '%s' "$CO_SEG" | sed -E 's/^.*(checkout|switch)([[:space:]]+-[bBcC])?[[:space:]]+//' | awk '{print $1}')
  if printf '%s' "$CO_SEG" | grep -qE '[[:space:]]-[bBcC][[:space:]]' ||
     git -C "$REPO_ROOT" show-ref --verify --quiet "refs/heads/$CO_TARGET" ||
     git -C "$REPO_ROOT" show-ref --verify --quiet "refs/remotes/origin/$CO_TARGET"; then
    printf '%s\n' "$CO_TARGET" > "$STATE"
    exit 0
  fi
fi
if [ ! -f "$STATE" ]; then
  printf '%s\n' "$BRANCH" > "$STATE"
  exit 0
fi
ORIG=$(cat "$STATE")
# Hotfix Flow: `<orig>-test` throwaway branch is part of the sanctioned auto
# flow (merge dev there, push, MR to dev) — commit/push on it needs no re-ask
# Sync Release rule: sync/* commit/push is part of its auto flow too
case "$BRANCH" in "$ORIG-test"|"${ORIG}_test"|sync/*) exit 0 ;; esac
if [ "$BRANCH" != "$ORIG" ] && printf '%s' "$CMD_NORM" | grep -qE "${GIT_SUB}(commit|push)([[:space:]]|$)"; then
  decide deny "CLAUDE.md branch rule: session's original branch is '$ORIG' but current is '$BRANCH'. Switch back, or if the user explicitly approved this branch, update the record: echo '$BRANCH' > $STATE"
fi
exit 0
