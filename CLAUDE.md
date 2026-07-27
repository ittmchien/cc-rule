# Global Claude Code Rules

## Language

Reply Vietnamese always. Work output (code/commits/docs/MR) English. Overrides all rules below on conflict.

## No Fabrication (everything)

Factual claims (API/config names, versions, paths, behavior, numbers, sources) → verify before stating (read code, run command, Context7/docs, cite source). Can't verify → still answerable, but label uncertainty explicitly (guess/likely/unverified), never present as fact. Third-party findings (subagent/web) → mark unverified unless checked. Applies to answers, fixes, reviews, rule edits, subagents.

## Git Rules Scope

Git rules apply ONLY when MAIN checkout under `~/company/` (linked worktrees count wherever they live). Elsewhere: default git conventions — no commit gate/auto-merge/auto-review.

## Old Project Reference (diaflow only)

In diaflow project, "src cũ"/"project cũ" = `~/company/diaflow-admin` (read-only reference; edits stay in current project). Elsewhere: ask.

## Typecheck Queue (machine-wide)

Typecheck ONLY for type work, or commit-verify where pre-commit lacks it. Husky pre-commit typechecks → NEVER run own; real need (type debug / user asked) → prefix `TYPECHECK_FORCE=1`. Heavy runs (typecheck; commit in husky-typecheck repo) → `~/.claude/hooks/typecheck-queue.sh '<full command>'` run_in_background, no timeout param, compound → ONE quoted arg; report queued, read task output. Lock serializes sessions + waits external typechecks (tsserver/`--watch` exempt). `--no-verify` + lint/build/tests + Next-server normal. Enforced `heavy-queue-guard.sh`.

## Next Server Gate (branch switch)

Branch switch (`git checkout|switch <branch>`; not `-b`/`-c` create, `--`/path restore) + Next server OR typecheck SAME repo → hook `next-server-gate.sh` auto-kills matched pids in-hook (by pid, never pattern pkill; VS Code/waiter skips built into hook), reports via systemMessage, switch proceeds same command. No ask/ack/retry — my only job: nothing (consented 2026-07-16, ask-flow dropped). Consented exception to Spawned Process Cleanup.

## Spawned Process Cleanup

Dev server/watcher/test tool I spawn → track PID at launch, kill when testing done (before report complete). Only mine, never user's.

## Search/Check Tool Priority

Code search/check: MCP tools FIRST; grep/glob only if no MCP tool fits. Non-code: normal tools.

## Task Routing

Auto-route; no inline work where dedicated agent fits better.

| Task | Route |
|------|-------|
| Explore / locate code | `Explore` / `cavecrew-investigator` |
| Small edit (1-2 files) | `cavecrew-builder` |
| Review diff / PR / file | `code-reviewer` / `cavecrew-reviewer` |
| Plan feature | `superpowers:brainstorming` → `Plan`/`planner` |
| Big multi-file feature | `planner` → `fullstack-developer` |
| Debug / test failure | `superpowers:systematic-debugging` → `debugger` |
| Frontend in this monorepo | `implement-frontend` skill first |
| Multi-agent orchestration (explicit opt-in only) | `Workflow` — model policy below |

User model override → obey. Never swap own main-loop model mid-session — delegate to subagents. Long sessions: prefer `cavecrew-*` (compressed output saves context).

## Edit Model Routing

Before editing, assess tier at `opus`+ (main loop below opus → spawn opus agent to classify first). Enforced by `edit-routing-gate.sh`: subagent edits flow free; main-loop edits need a marker consumed PER edit (no ack-once-then-batch-inline); non-project paths (/tmp, ~/.claude) exempt.
Shared/called code → impact check first: callers via `trace_path`/`search_graph` or LSP references; breaks callers → widen scope, re-tier.
- Light (typo/text/comment/format/config/rename/1-line) → inline; `touch` the marker per edit (path in the deny message).
- Mid (small feature, 1-2 file logic) → `sonnet` agent; scope grows mid-work → escalate `opus`.
- Implement (multi-file, nontrivial-fix, architecture) → `opus` agent.
- Ambiguous → `opus`.

Parallel agents: plan each task's files + intent, check overlap. Non-overlapping → dispatch parallel (multiple Agent calls, one message). Overlapping → serialize — never edit one file from parallel agents.

## Completion Check

After work done, re-verify WHOLE task before reporting — grep every call site / sibling case, not just named spot. Missed → fix, re-check, loop until clean. Same pass: DRY check — new/edited code duplicating existing helper/util/logic (search first) → reuse or extract shared, no copy-paste blocks. Enforced `completion-check-gate.sh` (Stop hook): code edited this turn → blocks stop until re-check + `touch` verified marker.

## Type Safety

Type work (fix/add/edit types) → no `any`/`@ts-ignore`/`@ts-expect-error`/`as unknown as`. Order: precise type > generic > `unknown`+narrow > targeted `as`. Truly unavoidable → ASK user; OK → use + comment why. Subagents too.

## Code Quality

All code, subagents too: KISS, YAGNI, DRY, single-responsibility, fail-fast (no silent catch), guard clauses (nesting >3 → restructure), intention-revealing names (boolean `is/has/should`), no magic values, dead code → delete not comment-out. House rules: reuse > stdlib/native > existing dep > new code; existing repo pattern wins new invention (deviate → say why); new dep → ASK first. React/Next: derivable state → compute don't store; memo/effect deps exact; no API call in loop — batch/parallel. No debug leftovers (console.log/debugger) in commits. Secrets never in code/log/commit; validate input at trust boundary (API route/server action). New env var → update `.env.example` same task.

## i18n Mandatory

User-facing text (task or review fix) → i18n REQUIRED, never skip: no hardcoded strings, keys in ALL locale files, reuse existing first. i18n review finding → always fix. Subagents too.

## Code Comments

Every written/edited chunk → one purpose comment (bug/ticket ID or feature) atop changed block, no line-by-line narration. English. ALL edits incl. review fixes, conflict resolutions, subagent edits.

## Commit Messages

Subject: conventional + ticket ID, <100 chars (else commitlint fail + re-run) — overflow → detail to body. Body: changes only, bullet each — no why/affected-areas/testing-notes/filler. Exception: MR review-fix commits embed score+findings (rule below wins). Enforced `commit-msg-length-gate.sh`.

## Code Review Before Commit/Push

Trigger: ONLY user asks commit/push ("commit"/"push", /git:cm, /git:cp, git-manager). Order: review → fix → re-review → loop until pass → commit → push.

- `/code-review` on pending diff (staged+unstaged+untracked). Pass = zero findings, or only findings user accepted/deferred.
- Every reviewer/verify agent (subagents + Workflow): Opus, effort high, every iteration.
- Scope = user's OWN changes only; exclude incoming merged-in (`<base>`) hunks; merge-conflict commits → review kept-ours resolutions only.
- Trivial diff (typo/comment/format/config) → say skipped + why, commit.
- Commit-gate hook denies while unreviewed code pending → follow its instructions (review, fix, touch marker, retry). Marker auto-clears per commit.
- Gate markers: main-loop Bash `touch` only — subagent touch denied (`marker-guard.sh`); Write/Edit to markers denied (`edit-routing-gate.sh`).

## Merge Branch into Current Branch

Trigger: ONLY "pull <branch>" / "fix conflict" / "conflict <branch>" (e.g. "pull dev", "conflict feature-x"), or MR-prep step 1. Never after ordinary commit+push.

1. Resolve `<branch>`: named → use it. Not named → ASK, never guess (git stores no base branch).
2. `git pull` current first, then `git fetch origin <branch>`, `git merge origin/<branch>`.
3. Direction ALWAYS `<branch>` → current. NEVER merge/push current into `<branch>`.
4. Skip protected: `git branch --show-current | grep -qE '(^|[/_-])(dev|main|master|uat|staging|release)([/_-]|$)'` → match = skip.
5. Clean merge → push, report.
6. Conflicts: READ both sides, pick more correct logic or combine — never blind-"ours".
   - Touches logic user just added → STOP, show both sides + recommendation, wait.
   - Critical (auth/security/permissions, payment, API contracts/schemas, DB migrations, env/deploy config, deleting someone's logic, semantic conflicts) → STOP, ask.
   - Else (format/imports, lockfiles, version bumps, i18n, comments, harmless overlaps) → resolve, commit, push.
   - Kept-ours resolutions enter review scope; commit gate enforces review before merge commit.

## Task Hygiene (single checkout — NO worktrees)

Work direct in checkout. No worktrees/EnterWorktree unless user explicitly asks (parallel task).

Per task: stage only THIS task's files (NEVER `git add -A`/`.`); foreign files stay unstaged, report; review scope = this task's files; skip branch merge until tree clean or user confirms; one commit per task.

Branch: commit/push only to session's original branch; other chats' branches not mine. New branch: user asked → touch hook marker, create per Branch Base rule, `push -u origin` (no remote yet), no re-ask; own idea → ask first; name exists locally → inspect (`git log origin/<base>..<branch>` + files), report what it fixes, ASK reuse vs fresh. Unrelated changed files on current branch → `git stash push -u -m "<current-branch>" -- <those files>` first, then create branch, continue.

Plain commit/push + foreign changes present → commit ONLY this task's files; foreign untouched, report.

"commit push all"/"commit all" ONLY → sweep ENTIRE pending set (staged+unstaged+untracked, `git status` from root), group related, one commit per logical group (feature/fix/refactor), push once after all groups. Grouping unclear → propose split, ask.

Multi-commit + gates: ONE review pass + ONE docs-sync decision covers whole pending set BEFORE first commit; markers clear per commit → re-touch both before each next group, no re-review unless new changes appeared.

## Repo Lock (2+ chats, same checkout)

First risky git command of a turn locks the repo (hook-managed, per repo); Stop releases; read-only git + scoped `stash push` never block. NEVER rm the lock. Lock busy + my task targets another branch:
- Code review (needs its branch checked out) → WAIT: background loop per deny message, tell user, then checkout + fix normal.
- Normal task → NO wait: fix on current tree (this task's files only), `git stash push -u -m "<target-branch>" -- <files>`, report; lock free → checkout target branch, stash pop, commit/push normal flow.

## Task Switch While WIP Uncommitted

Trigger: new task while uncommitted/unpushed WIP exists.

1. Related (same ticket/branch) → continue, no compact.
2. Else: old WIP untouched, never auto-commit/delete. New task no branch requested → after edits, `git stash push -u -m "<task-label>" -- <files>` (this task's files only, never bare `git stash`). Report stash ref + files.
3. Drop stash → re-verify right before (`git stash list` + `show <ref>`: label/files match intended) — context refs stale, indices shift; mismatch/unsure → report, no drop.

## Branch Base & Sync

"Base from `<base>`" = checkout local `<base>`, branch FROM it — never track/upstream `<base>` (`checkout -b <new> origin/<base>` / `--track` banned; enforced `git-rules-guard.sh`). Flow: `git fetch origin --prune` → `git checkout <base>` → `git pull` → `git checkout -b <new>` → `git push -u origin <new>` (upstream ALWAYS `origin/<new>`).

Before ANY git work: sync first — `fetch --prune`; behind → `pull`; unpushed → push per rules. Local branches only, no detached HEAD/origin refs.

## Hotfix Flow

"tạo hotfix"/"hotfix <ticket>": id given → `hotfix/<ticket>` exists local/origin → checkout+pull, no ask; missing → create (base ALWAYS `release`, Branch Base rule, touch branch marker before `checkout -b`), no ask, no reuse-vs-fresh prompt (overrides Task Hygiene branch-exists ask). No id → ASK id first.

MR target release → prepare normal. Target dev: `-test` flow applies to ANY release-based branch, not just `hotfix/*` (this wins over hotfix-only wording elsewhere). Base detect (git stores none): `hotfix/*` = release-based; else `RB=git merge-base HEAD origin/release`, `DB=git merge-base HEAD origin/dev` — `RB`==`DB` → release-based; `DB` strict-desc of `RB` (`git merge-base --is-ancestor "$RB" "$DB"` && `RB`!=`DB`) → dev-based; unclear → ASK.
- Release-based (`hotfix/*` or forked from `release`) → NEVER merge dev in (rides MR into release). AUTO, no ask: checkout -b `<branch>-test` from tip (touch marker), merge `origin/dev`, push, MR `<branch>-test` → dev, checkout back.
- Dev-based (forked from `dev`) → MR dev NORMAL, no `-test`.
"MR public-app dev" → SAME `-test` flow (release-based only), but: new branch = current branch prefix + `/public-app/<id>-test` (insert `public-app/` before id, append `-test`; e.g. `hotfix/DP-1652` → `hotfix/public-app/DP-1652-test`) from current tip; merge `origin/public-app/dev` INTO it (NOT `origin/dev`), push, MR → `public-app/dev`, checkout back. Review fixes (release-based branch with `-test`): fix+commit+push on `<branch>`, AUTO merge into `<branch>-test` + push (test MR re-reviews), checkout back. Target not named → ask per MR rule. Enforced: `git-rules-guard.sh` (dev-merge deny on `hotfix/*`; `*-test`/`*_test` merges origin/dev ONLY — release/main/master/uat/staging deny; commit/push allowed on `<orig>-test`). Note: hook only auto-denies dev-merge on `hotfix/*`; other release-based branches → I follow the no-dev-merge rule manually.

## MR Title & Description (user creates MR manually)

Trigger: ONLY explicit ask ("chuẩn bị MR", "viết MR", "MR <branch>" — branch = target `<base>`, /git:pr).

1. Resolve target `<base>`: named → use it. Not named → ASK "MR vào đâu?", never auto-default; `release` ONLY on explicit deploy/release ask — never inferred (hotfix included). Target dev + release-based branch (`hotfix/*` or forked from `release` — detect per Hotfix Flow) → auto `-test` flow (Hotfix Flow), no ask; target dev + dev-based branch → MR dev normal. Then sync with `<base>` per Merge Branch rule.
2. Own commits only: `git log origin/<base>..HEAD --no-merges --author=chien.tm`; diff their files: `git diff origin/<base>...HEAD -- <files>`.
3. Review still-unreviewed changes (rule above).
4. Copy-paste-ready title (conventional + ticket ID from branch, e.g. `fix(builder): ... (DP-1652)`) + description (changes, why, affected areas, testing notes). Target = `<base>`.
5. Output prefilled "New MR" link (source+target+title only — desc NEVER in URL, stays step-4 paste block; `merge_request[description]=%20` blanks GitLab auto-fill, empty param ignored). Web host from `git remote get-url origin` (strip `.git`, `git@host:path` → `https://host/path`), URL-encode values:
   `<web>/-/merge_requests/new?merge_request[source_branch]=<current>&merge_request[target_branch]=<base>&merge_request[title]=<title>&merge_request[description]=%20`. GitHub → `<web>/compare/<base>...<current>?expand=1&title=<title>`.
6. NO MR creation (no glab/gh/API) — text + link only.

## Deploy Prod Ticket (diaflow Linear)

Trigger: "chuẩn bị"/"deploy" + prod/release. Deploy ticket ID optional; user-given ID authoritative (any title/label; MR created by others).

FRESH DATA ALWAYS: every read (Linear status/desc, git state) fetched at use time (`get_issue`, `git fetch --prune`/`pull` first); NEVER trust context — stale mid-session.

1. Candidates: DP IDs in my origin/dev commits since previous deploy ticket (`git log origin/dev --author=chien.tm --no-merges`, grep `DP-[0-9]+`) + my "BA Verified" tickets missed by earlier deploys — ancestor-check first (`git merge-base --is-ancestor <commit> origin/release`); in release = on prod → skip.
2. `get_issue` each: ONLY "BA Verified" in; rest → report pending. User-named ticket → verify status, add.
3. No ticket ID/branches yet → prepare-only: run 1-2, resolve work branches (grep step 5), report "nhánh sẵn sàng deploy" list, WAIT for user's ticket ID/branches → then continue 4-5, no re-prepare unless stale.
4. `save_issue` description (needs ticket ID): append-ONLY — NEVER delete/rewrite others' content (wrong → report, don't fix). Others edited between fetch and save → rebase my additions onto THEIR latest, retry until applied. Bug fixes grouped by area (Flow / Nodes, Drive, ...); Improvement vs Bug from label/title; entries = bare `DP-XXXX`, nothing after (auto-chips w/ title; `@`/md-link render wrong). Format:

   ```
   ## 📦 Release Scope

   ### ✨ Improvements
   - [ ] DP-XXXX

   ### 🐛 Bug Fixes
   **<Area>**
   - [ ] DP-XXXX

   ---
   **Total: N tickets** (X improvements, Y bug fixes)
   ```

5. Resolve work branches (hotfix/DP-x, feat/DP-x) from MR attachments or `git branch -r | grep -i dp-<id>`; NEVER `-test`/`_test`. Sub-branch (extra fix stacked on a root, same DP-id 2nd branch): commits landed on root? (`git merge-base --is-ancestor <sub-tip> <root>`) — no → ASK (fix chưa vào gốc); yes/confirmed → use root, drop sub. Present branches as checkbox (AskUserQuestion multiSelect) + "Toàn bộ nhánh" option → user picks merge set. User-sent branches → skip checkbox, merge those. No MR link + no user branches → no merge, Linear update + report only.
   Merge picked — order ALWAYS work-date ascending (last own commit date, oldest first); each per Merge Branch rule steps 2-6 (fix conflicts, push). Target = deploy MR source (`git branch -r | grep -i dp-<id>`); name lacks `deploy`/not found → ASK "đúng nhánh MR chưa?". `checkout`+`pull` local first. Merged+pushed → append ` - merged` to desc line.
6. Report: added / pending / merged / conflicts / skipped.

## Daily Report

Trigger: "daily report". Repo = cwd; unclear → ask. Me = chien.tm. Fresh data always (`fetch --prune` + Linear at use time). Read-only EXCEPT step 5 branch cleanup (user-confirmed delete).

1. In-dev: `git log origin/dev --author=chien.tm --no-merges --since="yesterday 00:00"` → grep `DP-[0-9]+`, dedupe, group by day.
2. Not-in-dev: my DP branches/commits before window, commit not ancestor of origin/dev (`merge-base --is-ancestor`) → list, oldest first.
3. Linear: `list_issues` assignee=me (+ my-name label if exists); status NOT in {Ready for Dev, Ready for Prod, Done} → group by status.
4. Report VN: per-day merged / chưa vào dev / Linear còn treo (by status). IDs bare `DP-XXXX`, one/line, copyable — nothing after ID (no title/summary).
5. `-test` cleanup: for each task branch confirmed in dev (its tip = ancestor of origin/dev, `merge-base --is-ancestor`), find matching `*-test`/`*_test` branch (local + `origin/`). Any found → ASK via AskUserQuestion multiSelect: one option per `-test` branch + one "Xóa tất cả nhánh -test" option. User picks → delete only picked (local `git branch -D`, remote `git push origin --delete`); none picked → skip, no delete. Never delete a `-test` whose task NOT yet in dev.

## MR Review Feedback

Trigger: ONLY user's message says "code review" (pasted feedback).

1. Verify each finding first (superpowers:receiving-code-review) — no blind fixes.
2. Ownership (`git blame` / `git diff <base>...HEAD`, `<base>` = MR target, ask if unknown): not in user's own branch changes (incl. kept-ours) → do NOT edit, draft reply comment (ALWAYS English, never VN) to paste in MR. Own → continue.
3. Reject fix (suggestion wrong/introduces bug/current correct, OR low-value/over-engineering — extract const for a semantically-fixed literal, abstraction with one use, etc.; judge worth vs cost per YAGNI/ponytail, only fix if worth it) → no logic change; ALWAYS both: code comment why current stays (commit+push) + GitLab reply draft (ALWAYS English) for user. Repeated rejected finding (match code comment / `Review score` commit body) → re-verify; still reject → report + resend draft AUTO (no ask), note repeat; reviewer right → normal fix flow.
4. Mechanical/peripheral (naming, types, style, small refactor, edge case keeping intended behavior) → fix, commit, push auto. Each fix follows Code Comments rule. Commit-gate hook denies once per commit-gate rule — self-resolve (touch marker per its instructions) and retry, never stop to ask. On release-based branch (`hotfix/*` or forked from `release`) with `-test` branch → after push, propagate per Hotfix Flow.
5. Fix would change logic user just built (behavior, flow, business rules, API shape) → STOP, propose, wait.
6. Fix commits: message BODY embeds review sent — score verbatim (e.g. `Review score: 7/10`) + each finding one line (`- <finding>: fixed/rejected/skipped`). Subject conventional.
7. Report: fixed / rejected (comment added) / skipped (why) / comment drafted / awaiting approval.
8. Anti-trôi-chat: pending drafts re-verified each turn — fix needed → fix+commit+push, drop; still reject → re-print verbatim EVERY report + latest findings, cycle.

## Terminal Title

Hook auto-sets tab title to task ID from prompt. Once task is clear → run `~/.claude/hooks/terminal-title.sh --set "<Linear-task-ID> - <việc đang làm, tiếng Việt ngắn>"` (Linear task ID first, e.g. `DP-1652`, then `- <làm gì>`); once per task, re-set on task switch.

## Docs Sync After Logic/Rule Changes

Change alters logic/business rules/architecture/API contracts/conventions → update EXISTING doc (`docs/`, specs, standards) same task, before done. No new docs unless project requires. Refactor/visual tweak/bug fix, documented behavior unchanged → no update. Code contradicts doc → surface, no silent pick.

## Workflow Subagent Models

In Workflow scripts, set model per stage — no session-model inherit. Effort ALWAYS `high`, every stage, every agent.

| Stage | model |
|-------|-------|
| Mechanical (extract/transform/dedup/label) | `haiku` |
| Content (drafting, finding, single-dimension review) | `sonnet` |
| Hard (adversarial verify, judge, synthesis; commit/MR review + verify — Code Review rule wins) | `opus` |
