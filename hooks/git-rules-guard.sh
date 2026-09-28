#!/bin/bash
# PreToolUse hook (Bash git/glab/gh): enforce the deterministic git rules from
# global CLAUDE.md (Task Hygiene branch rule, no `git add -A`, Merge-Branch
# direction, MR-is-text-only). Company-repo scope via gate-lib.sh.
set -u
IN=$(cat)
CMD=$(printf '%s' "$IN" | jq -r '.tool_input.command // empty')
[ -z "$CMD" ] && exit 0
# streamline: the settings `if` filter is gone (glob missed compound commands
# like `cd x && git ...`) — self-filter here so non-git Bash skips gate-lib
printf '%s' "$CMD" | grep -qE '(^|[[:space:]&;|(])(git|glab|gh)([[:space:]]|$)' || exit 0
SID=$(printf '%s' "$IN" | jq -r '.session_id // "nosession"')
CWD=$(printf '%s' "$IN" | jq -r '.cwd // empty')
[ -z "$CWD" ] && exit 0

decide() {
  jq -cn --arg d "$1" --arg r "$2" \
    '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:$d,permissionDecisionReason:$r}}'
  exit 0
}

# `git` + only global flags (each optionally taking a value) before the
# subcommand, so `git stash push` no longer reads as a push and `git log |
# grep merge` no longer reads as a merge. Append the subcommand to use it.
GIT_SUB='git([[:space:]]+-[^;&|[:space:]]*([[:space:]]+[^-;&|[:space:]][^;&|[:space:]]*)?)*[[:space:]]+'

# Merge Never Rebase rule: integrate with merge, never rebase — machine-wide,
# so this runs BEFORE the ~/company/ scope filter below. One-shot marker lets
# the user's explicit "rebase" request through.
RB_MARK="/tmp/claude-rebase-ok-$SID"
rebase_gate() { # $1 = what was matched
  if [ -f "$RB_MARK" ]; then rm -f "$RB_MARK"; return 0; fi
  decide deny "CLAUDE.md Merge Never Rebase: $1 — use merge instead (git pull / git merge origin/<base>), resolve conflicts inside the merge. User explicitly asked for rebase -> touch $RB_MARK ; retry (no re-ask)."
}
# Match against a copy with quoted segments blanked: `git commit -m "... git
# rebase ..."` is prose, not an invocation, and the raw regex denied it.
RB_CMD=$(printf '%s' "$CMD" | sed "s/'[^']*'/''/g; s/\"[^\"]*\"/\"\"/g")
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

. "$HOME/.claude/hooks/gate-lib.sh"
[ "$IN_SCOPE" -eq 0 ] && exit 0

# MR Title & Description rule: NO MR creation — text only
if printf '%s' "$CMD" | grep -qE '(glab[[:space:]]+mr|gh[[:space:]]+pr)[[:space:]]+create'; then
  decide deny "CLAUDE.md MR rule: never create MRs/PRs via CLI — output copy-paste-ready title + description instead; the user creates the MR manually."
fi

# Branch Base & Sync rule: never create a branch tracking its base — checkout
# the synced local base first, then plain `checkout -b <new>`; upstream comes
# from `push -u origin <new>` afterward
if printf '%s' "$CMD" | grep -qE '(checkout[[:space:]]+-[^[:space:]]*[bB]|switch[[:space:]]+-[^[:space:]]*[cC])[^;&|]*[[:space:]](--track|-t)?[[:space:]=]*origin/' ||
   printf '%s' "$CMD" | grep -qE '(checkout[[:space:]]+-[^[:space:]]*[bB]|switch[[:space:]]+-[^[:space:]]*[cC])[^;&|]*[[:space:]](--track|-t)([[:space:]=]|$)'; then
  decide deny "CLAUDE.md Branch Base & Sync: never 'checkout -b <new> origin/<base>' or --track — that upstreams the new branch into its base. Do: git fetch origin --prune; git checkout <base>; git pull; git checkout -b <new>; git push -u origin <new>."
fi

# Task Hygiene: branch creation needs user approval — unless the user already
# asked for it this turn (Claude touches the one-shot marker, no re-ask)
if printf '%s' "$CMD" | grep -qE 'git([[:space:]]+-C[[:space:]]+[^[:space:]]+)?[[:space:]]+(checkout[[:space:]]+-[^[:space:]]*[bB]|switch[[:space:]]+-[^[:space:]]*[cC]|branch[[:space:]]+[^-[:space:]])'; then
  BMARK="/tmp/claude-branch-ok-$SID"
  if [ -f "$BMARK" ]; then
    rm -f "$BMARK"
  else
    decide deny "Branch gate: user requested this branch -> touch $BMARK ; retry (no re-ask). Your own idea -> ask user first, then touch + retry."
  fi
fi

# Task Hygiene: stage only this task's files — never sweep-stage
# bypass fix: `\./?` also catches `git add ./`
if printf '%s' "$CMD" | grep -qE 'git([[:space:]]+-C[[:space:]]+[^[:space:]]+)?[[:space:]]+add[[:space:]]+(-A|--all|-a[[:space:]]*$|\./?([[:space:]]|$))'; then
  decide deny "CLAUDE.md Task Hygiene: never 'git add -A' / 'git add .' — stage only this task's files explicitly by path."
fi

BRANCH=$(git -C "$REPO_ROOT" branch --show-current 2>/dev/null)
[ -z "$BRANCH" ] && exit 0

# Task Hygiene / Task Switch rule: stash must be labeled + scoped to a
# pathspec — never a silent blanket stash that could bury other WIP
if printf '%s' "$CMD" | grep -qE "${GIT_SUB}stash([[:space:]]|$)"; then
  STASH_SUB=$(printf '%s' "$CMD" | grep -oE 'stash[[:space:]]+[^[:space:]]+' | head -1 | awk '{print $2}')
  case "$STASH_SUB" in
    list|pop|apply|drop|show|clear|branch)
      : # read/cleanup ops, no restriction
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

# Hotfix Flow rule: never merge dev into a hotfix branch — dev commits would
# ride the hotfix MR into release. Test-on-dev goes through a throwaway
# <branch>-test branch instead (exempt below).
if printf '%s' "$BRANCH" | grep -qE '^hotfix([/_-]|$)' && ! printf '%s' "$BRANCH" | grep -qE '[-_]test$'; then
  if printf '%s' "$CMD" | grep -qE 'merge([[:space:]]+-[^[:space:]]+)*[[:space:]]+(origin/)?dev([[:space:]]|$)'; then
    decide deny "CLAUDE.md Hotfix Flow: '$BRANCH' MRs into release — merging dev here would leak dev commits into release. To test on dev: git checkout -b ${BRANCH}-test (touch branch marker), merge origin/dev THERE, prepare MR ${BRANCH}-test -> dev. Keep '$BRANCH' clean."
  fi
fi

# Hotfix Flow rule: a `<orig>-test` branch is the dev-test throwaway — it merges
# origin/dev ONLY. Pulling release/main/master/uat/staging in would drag prod
# code into the test branch; those reach release via the hotfix MR, not here.
if printf '%s' "$BRANCH" | grep -qE '[-_]test$'; then
  if printf '%s' "$CMD" | grep -qE 'merge([[:space:]]+-[^[:space:]]+)*[[:space:]]+(origin/)?(release|main|master|uat|staging)([[:space:]]|$)'; then
    decide deny "CLAUDE.md Hotfix Flow: '$BRANCH' is a dev-test branch — only merge origin/dev here, never release/main/master/uat/staging."
  fi
fi

# Merge Branch rule: direction ALWAYS source -> current; never merge/push current into protected
PROT='(^|[/_-])(dev|main|master|uat|staging|release)([/_-]|$)'
# Sync Release rule: sync/* name carries release/<a> segments, not protection
if [[ "$BRANCH" != sync/* ]] && printf '%s' "$BRANCH" | grep -qE "$PROT"; then
  if printf '%s' "$CMD" | grep -qE "${GIT_SUB}merge([[:space:]]|$)"; then
    decide deny "CLAUDE.md Merge Branch rule: current branch '$BRANCH' is protected — never merge INTO it. Direction is always source -> feature branch."
  fi
fi
if printf '%s' "$CMD" | grep -qE "${GIT_SUB}push[[:space:]]+[^[:space:]]+[[:space:]]+[^[:space:]]+:(dev|main|master|uat|staging|release)([[:space:]]|$)"; then
  decide deny "CLAUDE.md Merge Branch rule: never push a branch into a protected base (dev/main/master/uat/staging/release) via refspec."
fi

# Task Hygiene branch rule: commit/push only on session's original branch,
# recorded at first in-scope git use per (session, repo)
# streamline: prune stale per-session state (>14d) — grows unbounded otherwise
find "$HOME/.claude/hooks/state/branch-guard" -mindepth 1 -maxdepth 1 -type d -mtime +14 -exec rm -rf {} + 2>/dev/null
STATE_DIR="$HOME/.claude/hooks/state/branch-guard/$SID"
mkdir -p "$STATE_DIR"
STATE="$STATE_DIR/$(printf '%s' "$REPO_ROOT" | shasum | cut -c1-16)"
# branch-guard fix: a branch THIS session creates (marker-approved above) or
# checks out is its own — record it; the hook runs pre-command, so commit/push
# chained after the switch targets it too. Branch switched by another chat
# still hits the deny below.
# ponytail: last checkout/switch in the command wins; path restores
# (`checkout -- f`, `checkout <ref> -- f`, `checkout <file>`) are skipped.
CO_SEG=$(printf '%s' "$CMD" | grep -oE "${GIT_SUB}(checkout|switch)([[:space:]]+-[bBcC])?[[:space:]]+[^-;&|[:space:]][^;&|]*" | tail -1)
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
if [ "$BRANCH" != "$ORIG" ] && printf '%s' "$CMD" | grep -qE "${GIT_SUB}(commit|push)([[:space:]]|$)"; then
  decide deny "CLAUDE.md branch rule: session's original branch is '$ORIG' but current is '$BRANCH'. Switch back, or if the user explicitly approved this branch, update the record: echo '$BRANCH' > $STATE"
fi
exit 0
