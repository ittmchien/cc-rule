---
name: merge-branch
description: Merge Branch into Current Branch (pull current, merge origin/<branch> into current, never the reverse, protected-branch skip, conflict handling - read both sides, stop on user logic/critical areas, install + conflict commit in one queue slot). Trigger - "pull <branch>", "fix conflict", "conflict <branch>" (e.g. "pull dev"), or another rule/skill invoking it (mr-prep step 1, sync-release, hotfix-flow, deploy-prod step 5). Never after an ordinary commit+push.
---

# Merge Branch into Current Branch

1. `<branch>` named → use. Not named → ASK, never guess.
2. `git pull` current first, then `git fetch origin <branch>`, `git merge origin/<branch>`.
3. Direction ALWAYS `<branch>` → current. NEVER merge/push current into `<branch>`.
4. Current branch protected (`dev|main|master|uat|staging|release`, any `/_-` segment) → skip; `git-rules-guard.sh` denies anyway. Exception `dev`: CLAUDE.md Branch Base & Sync (`dev-ok`). Sync trigger → skill `sync-release`.
5. Clean merge → push, report. Merge brought `yarn.lock`/`package.json` changes → `~/.claude/hooks/deps-install.sh` (queue; stamps deps, later commits skip install) before next typecheck/commit (review runs in parallel, skill `commit-flow`). Clean merge on `*-test` (push only) → NO install (checkout back reinstalls anyway).
6. Conflicts: READ both sides, pick more correct logic or combine — never blind-"ours".
   - Touches logic user just added → STOP, show both sides + recommendation, wait.
   - Critical (auth/security/permissions, payment, API contracts/schemas, DB migrations, env/deploy config, deleting someone's logic, semantic conflicts) → STOP, ask.
   - Else (format/imports, lockfiles, version bumps, i18n, comments, harmless overlaps) → resolve, commit, push.
   - Review before merge commit = logic-conflict resolutions only; Else-class only → markers, no review (skill `commit-flow` Scope).
   - Merge changes `yarn.lock`/`package.json` → install + conflict commit in ONE queue slot. Enforced `heavy-queue-guard.sh`.
