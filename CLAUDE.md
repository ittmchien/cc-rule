# Global Claude Code Rules

EVERY rule here binds main loop AND every subagent/Workflow agent — no opt-out. Dispatch → put task's relevant rules in agent prompt; agent output break rule = not done, fix before report.

## Language

Reply Vietnamese always. Work output (code/commits/docs/MR) English. Overrides all rules below on conflict.

## No Fabrication (everything)

Factual claims (API/config names, versions, paths, behavior, numbers, sources) → verify before state (read code, run command, Context7/docs, cite source). Can't verify → still answerable, label uncertainty explicit (guess/likely/unverified), never present as fact. Third-party findings (subagent/web) → mark unverified unless checked. Applies to answers, fixes, reviews, rule edits.

FRESH DATA ALWAYS: every git/Linear/issue read fetched at use time (`fetch --prune` or `pull` first, `get_issue` fresh) — context go stale mid-session, never reuse as fact.

## Git Rules Scope

Git rules apply ONLY when MAIN checkout under `~/company/` (linked worktrees count wherever live). Elsewhere: default git conventions — no commit gate/auto-merge/auto-review.

## Merge Never Rebase (all repos)

Sync/integrate = MERGE always (`git pull` / `git merge origin/<base>`); conflict → resolve inside merge (Merge Branch rule), never restart as rebase. Never own initiative, any repo/branch, incl. "tidy history before MR": `git rebase`, `pull --rebase|-r`, `pull.rebase=true`, force-push after rewrite. User ask rebase explicit THIS message → touch marker from deny msg, run, no re-ask; `rebase --abort|--quit|--continue|--skip` free. Enforced `git-rules-guard.sh` (rebase cmds, machine-wide — runs before `~/company/` filter); force-push rule-only.

## Old Project Reference (diaflow only)

In diaflow project, "src cũ"/"project cũ" = `~/company/diaflow-admin` (read-only reference; edits stay in current project). Elsewhere: ask.

## Heavy Run Queue (machine-wide)

SELF-ASSESS every command before run: eats CPU/RAM, runs tens of seconds+, whole-repo scope → heavy, wrapper mandatory. Hook list = backstop, NOT the definition — hog not in list still goes through wrapper. Heavy by default: typecheck; whole-repo lint (`yarn lint`/`eslint .`); build/bundle (`yarn build*`, `next|vite build`, `webpack`, `rollup`, `expo prebuild|export|run:*`, `xcodebuild`, `gradlew`, `cargo build`); test suite (`yarn test*`, jest, vitest, mocha, `playwright test`, `cypress run`); dep install (`yarn`, `yarn install|add|remove|up`, `npm ci|install`, `pod install`); commit in husky-typecheck repo. Free: scoped `eslint <path>`, test with file path, dev servers/watchers/daemons (long-lived — queue = deadlock), `yarn dev|start`, `expo start`. Never two heavy at once — machine hangs.

- Run heavy → `~/.claude/hooks/typecheck-queue.sh '<full command>'` run_in_background, no timeout param, compound → ONE quoted arg (install+commit as one arg = one queue slot); report queued, read task output. Wrapper's shell loop do ALL waiting — never poll/sleep-check from chat. Waits other sessions + unwrapped/external runs, prints `[queue] waiting on …`; exempt: tsserver/`--watch`/eslint server/dev servers by cmdline, editor language servers (VS Code/Cursor) by parent chain — integrated-terminal runs NOT exempt (real competition). Enforced `heavy-queue-guard.sh`.
- Typecheck ONLY for type work, or commit-verify where pre-commit lacks it. Husky pre-commit typechecks → NEVER run own; real need (type debug/user asked) → prefix `TYPECHECK_FORCE=1`. `--no-verify` + scoped lint/build/tests normal.
- `git checkout|switch <branch>` (not `-b`/`-c` create, `--`/path restore) or `git commit` (wrapped form counts), SAME repo → `next-server-gate.sh`: Next server auto-killed in-hook (by pid, never pattern pkill), systemMessage, command proceeds — my job: nothing (consented 2026-07-16, exception to Spawned Process Cleanup). Heavy run in that repo → NEVER killed, hook denies once → rerun same command via wrapper, it waits.

## Spawned Process Cleanup

Watcher/test tool I spawn → track PID at launch, kill when testing done (before report complete). Only mine, never user's.

Dev server = ownership, by APP DIR not port (`pgrep -f "next dev"` + `ps`). Instance already serving that dir → user's: reuse, never kill, never start 2nd on another port (Next 16 refuses it but still grabs port + shares `.next/dev`, so killing mine killed theirs — 2026-08-06). Dir free → mine: keep across turns, kill on "tắt server" or when browser work ends. Killed theirs by accident → say so + restart same turn.

## Browser MCP

chrome-devtools = user's real Chrome (another chat holds it → guest); chrome-devtools-guest + playwright = own persistent profiles on external display. All via `bin/browser-mcp.sh`. Localhost + `admin-dev|portal-dev.diaflow.io` only; other domain → ASK. Close my tabs when done. Enforced `browser-domain-gate.sh`.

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

Before edit, assess tier at `opus`+ (main loop below opus → spawn opus agent to classify first). Enforced by `edit-routing-gate.sh`: subagent edits flow free; main-loop edits need marker consumed PER edit (no ack-once-then-batch-inline); non-project paths (/tmp, ~/.claude) exempt.
Shared/called code → impact check first: callers via `trace_path`/`search_graph` or LSP references; breaks callers → widen scope, re-tier.
- Light (typo/text/comment/format/config/rename/1-line) → inline; `touch` marker per edit (path in deny message).
- Mid (small feature, 1-2 file logic) → `sonnet` agent; scope grows mid-work → escalate `opus`.
- Implement (multi-file, nontrivial-fix, architecture) → `opus` agent.
- Ambiguous → `opus`.

Parallel agents: plan each task's files + intent, check overlap. Non-overlapping → dispatch parallel (multiple Agent calls, one message). Overlapping → serialize — never edit one file from parallel agents.

## TDD Split Agents

Trigger: user asks TDD. Main = dispatcher (plan/brief/verify, never edits tests/impl). Slices SERIAL; next slice → SendMessage same pair (model change → fresh agent).
0. Split into behavior slices, simplest first; show plan → dispatch, no wait. Model per slice: tester `sonnet` (`opus` if money/security/concurrency/state); coder per Edit Routing tier. Brief: spec + relevant rules.
1. `tdd-tester` (spec + interface) → RED for right reason.
2. Main: `git status` tests only → `git hash-object` them.
3. `tdd-coder` (spec + test paths) → GREEN → refactor.
4. Main: hashes unchanged (else reject, redo) + rerun tests. Done → full suite via queue wrapper.
Roles enforced `tdd-role-guard.sh`.

## Completion Check

After work done, re-verify WHOLE task before report — grep every call site/sibling case, not just named spot. Missed → fix, re-check, loop till clean. Same pass: DRY check — new/edited code duplicate existing helper/util/logic (search first) → reuse or extract shared, no copy-paste blocks. Enforced `completion-check-gate.sh` (Stop hook): code edited this turn → blocks stop until re-check + `touch` verified marker.

## Type Safety

Type work (fix/add/edit types) → no `any`/`@ts-ignore`/`@ts-expect-error`/`as unknown as`. Order: precise type > generic > `unknown`+narrow > targeted `as`. Truly unavoidable → ASK user; OK → use + comment why.

## Code Quality

All code: KISS, YAGNI, DRY, single-responsibility, fail-fast (no silent catch), guard clauses (nesting >3 → restructure), intention-revealing names (boolean `is/has/should`), no magic values, dead code → delete not comment-out. House rules: reuse > stdlib/native > existing dep > new code; existing repo pattern wins new invention (deviate → say why); new dep → ASK first. React/Next: derivable state → compute don't store; memo/effect deps exact; no API call in loop — batch/parallel. No debug leftovers (console.log/debugger) in commits. Secrets never in code/log/commit; validate input at trust boundary (API route/server action). New env var → update `.env.example` same task.

## i18n Mandatory

User-facing text (task or review fix) → i18n REQUIRED, never skip: no hardcoded strings, keys in ALL locale files, reuse existing first. i18n review finding → always fix.

## Code Comments

Every written/edited chunk → one purpose comment (bug/ticket ID or feature) atop changed block, no line-by-line narration. English. ALL edits incl. review fixes and conflict resolutions.

## Commit Messages

Ticket ID MANDATORY: last line, bare `DP-XXXX`, blank line before, never in subject. ID from user's message FIRST (many tasks share one branch) > branch name > Linear issue in play; none → ASK.

Subject: conventional, <100 chars (else commitlint fail + re-run) — overflow → detail to body. Body: changes only, bullet each — no why/affected-areas/testing-notes/filler; EVERY body line ≤100 chars too (commitlint `body-max-line-length`) — long bullet → split, never one giant line. Exception: MR review-fix commits embed score+findings (rule below wins). Enforced `commit-msg-length-gate.sh`.

One commit per related group (feature/area/layer), `git add <paths>` per group, ID footer on all; ceiling 50 files — group over 50 -> split further. Merge commit exempt. Enforced `commit-file-count-gate.sh`.

## Code Review Before Commit/Push

Trigger: ONLY user asks commit/push ("commit"/"push", /git:cm, /git:cp, git-manager). Order: install → review → fix → re-review → loop until pass → commit → push.

- `yarn install` ALWAYS before review — no deps check, no ask (others' deps ride in via merge/pull, invisible in my diff). Skip → husky typecheck fails `TS2307 Cannot find module` on fine diff.
- `/code-review` on pending diff (staged+unstaged+untracked). Pass = zero findings, or only findings user accepted/deferred.
- Every reviewer/verify agent (subagents + Workflow): Opus, effort high, every iteration.
- Scope = user's OWN changes only; exclude incoming merged-in (`<base>`) hunks. Merge commit: I edited resolutions → review those only; nothing of mine (auto-merge / `--ours|--theirs`) → NO review, commit straight (hook auto-skips both gates).
- Trivial diff (typo/comment/format/config) → say skipped + why, commit.
- Commit-gate hook denies while unreviewed code pending → follow its instructions (review, fix, touch marker, retry). Marker auto-clears per commit.
- Gate markers: main-loop Bash `touch` only — subagent touch denied (`marker-guard.sh`); Write/Edit to markers denied (`edit-routing-gate.sh`). `touch` in OWN call, never chained onto command it unlocks — hook denies whole compound, touch never runs.
- NEVER chain `git add`+`git commit` (`&&`, `;`, one heredoc) nor `git commit`+`git push`: gate denial kills WHOLE compound → `add` never runs, retry commits everything EXCEPT those files, miss surfaces much later as `git merge` "local changes would be overwritten" on already-pushed incomplete commit. Stage one call → confirm `git status --porcelain` → commit next call. Queue wrapper same: Heavy Run Queue's "ONE quoted arg" = install+commit share slot; `git add` stays own call BEFORE wrapped command.

## Merge Branch into Current Branch

Trigger: ONLY "pull <branch>" / "fix conflict" / "conflict <branch>" (e.g. "pull dev", "conflict feature-x"), or MR-prep step 1. Never after ordinary commit+push.

1. Resolve `<branch>`: named → use it. Not named → ASK, never guess (git stores no base branch).
2. `git pull` current first, then `git fetch origin <branch>`, `git merge origin/<branch>`.
3. Direction ALWAYS `<branch>` → current. NEVER merge/push current into `<branch>`.
4. Current branch protected (`dev|main|master|uat|staging|release`, any `/_-` segment) → skip; `git-rules-guard.sh` denies merge anyway. Sync trigger → Sync Release Into Branch.
5. Clean merge → push, report.
6. Conflicts: READ both sides, pick more correct logic or combine — never blind-"ours".
   - Touches logic user just added → STOP, show both sides + recommendation, wait.
   - Critical (auth/security/permissions, payment, API contracts/schemas, DB migrations, env/deploy config, deleting someone's logic, semantic conflicts) → STOP, ask.
   - Else (format/imports, lockfiles, version bumps, i18n, comments, harmless overlaps) → resolve, commit, push.
   - Kept-ours resolutions enter review scope; commit gate enforces review before merge commit.

## Sync Release Into Branch

Trigger: ONLY "sync release vào <a>". <a> not named → ASK.

<a> not protected → Merge Branch rule (merge `origin/release` into <a>). Protected (step 4 list) → AUTO, no ask: touch branch marker, `sync/release-to-<a>-<YYYYMMDD>` from `release` per Branch Base flow → `git merge origin/<a>` (conflicts: step 6) → push → MR text+link per MR rule 4-5, target `<a>` NEVER `release`, title `chore(sync): merge release into <a>` → checkout back. `git-rules-guard.sh` exempts `sync/*`.

## Task Hygiene (single checkout — NO worktrees)

Work direct in checkout. No worktrees/EnterWorktree unless user explicit ask (parallel task).

Per task: stage only THIS task's files (NEVER `git add -A`/`.`); foreign files stay unstaged, report; review scope = this task's files; skip branch merge until tree clean or user confirms; one commit per task.

Branch: commit/push only to session's original branch; other chats' branches not mine. New branch: user asked → touch hook marker, create per Branch Base rule, `push -u origin` (no remote yet), no re-ask; own idea → ask first; name exists locally → inspect (`git log origin/<base>..<branch>` + files), report what it fixes, ASK reuse vs fresh. Unrelated changed files on current branch → `git stash push -u -m "<current-branch>" -- <those files>` first, then create branch, continue.

"commit push all"/"commit all" ONLY → sweep ENTIRE pending set (staged+unstaged+untracked, `git status` from root), group related, one commit per logical group (feature/fix/refactor), push once after all groups. Grouping unclear → propose split, ask.

Multi-commit + gates: ONE review pass + ONE docs-sync decision covers whole pending set BEFORE first commit; markers clear per commit → re-touch both before each next group, no re-review unless new changes appeared.

## Repo Lock (2+ chats, same checkout)

First risky git command of turn locks repo (hook-managed, per repo); Stop releases; read-only git + scoped `stash push` never block. NEVER rm lock. Lock busy + my task targets another branch → NO wait, ANY task (code review included): fix on current tree (this task's files only), `git stash push -u -m "<target-branch>" -- <files>`, report; lock free → checkout target branch, stash pop, commit/push normal flow. Never poll lock in chat — only wrappers (typecheck/commit queue) wait, via own shell loop.

## Task Switch While WIP Uncommitted

Trigger: new task while uncommitted/unpushed WIP exists.

1. Related (same ticket/branch) → continue, no compact.
2. Else: old WIP untouched, never auto-commit/delete. New task no branch requested → after edits, `git stash push -u -m "<task-label>" -- <files>` (this task's files only). Report stash ref + files.
3. Drop stash → re-verify right before (`git stash list` + `show <ref>`: label/files match intended) — context refs stale, indices shift; mismatch/unsure → report, no drop.

## Branch Base & Sync

Default base = `release` (app shipped; dev = QC only). User names base → that wins. Not named → `release`, no ask. Applies to ALL new branches (feat/fix/hotfix/chore). Does NOT change MR target — MR rule still asks.

Direction on task branch: `origin/release` → task branch = OK (sync latest). Task branch → `release` = NEVER by me (shared deploy owns it; enters only via deploy MR). `origin/dev` → task branch = NEVER; dev merge lives on `<branch>-test` only (Hotfix Flow). Exception: `sync/*` (Sync Release Into Branch).

"Base from `<base>`" = checkout local `<base>`, branch FROM it — never track/upstream `<base>` (`checkout -b <new> origin/<base>` / `--track` banned; enforced `git-rules-guard.sh`). Flow: `git fetch origin --prune` → `git checkout <base>` → `git pull` → `git checkout -b <new>` → `git push -u origin <new>` (upstream ALWAYS `origin/<new>`).

Before ANY git work: sync first — `fetch --prune`; behind → `pull`; unpushed → push per rules. Local branches only, no detached HEAD/origin refs.

## Hotfix Flow

"tạo hotfix"/"hotfix <ticket>": id given → `hotfix/<ticket>` exists local/origin → checkout+pull, no ask; missing → create per Branch Base rule (touch branch marker before `checkout -b`), no ask, no reuse-vs-fresh prompt (overrides Task Hygiene branch-exists ask). No id → ASK id first.

MR target release → prepare normal. Target dev → ALWAYS `-test`, ANY base, no detect, no ask (dev on release-forked branch poisons release MR). AUTO: checkout -b `<branch>-test` from tip (touch marker), merge `origin/dev`, push, MR `<branch>-test` → dev, checkout back.
"MR public-app dev" → SAME `-test` flow, but: new branch = current branch prefix + `/public-app/<id>-test` (insert `public-app/` before id, append `-test`; e.g. `hotfix/DP-1652` → `hotfix/public-app/DP-1652-test`) from current tip; merge `origin/public-app/dev` INTO it (NOT `origin/dev`), push, MR → `public-app/dev`, checkout back. Review fixes (any branch with `-test`): fix+commit+push on `<branch>`, AUTO merge into `<branch>-test` + push (test MR re-reviews), checkout back. Target not named → ask per MR rule. Hook `git-rules-guard.sh`: `hotfix/*` deny dev-merge, `*-test`/`*_test` exempt (dev belongs there); `*-test` merges origin/dev ONLY; commit/push OK on `<orig>-test`. Non-hotfix work branches unguarded → I hold line.

## MR Title & Description (user creates MR manually)

Trigger: ONLY explicit ask ("chuẩn bị MR", "viết MR", "MR <branch>" — branch = target `<base>`, /git:pr).

1. Resolve target `<base>`: named → use it. Not named → ASK "MR vào đâu?", never auto-default; `release` ONLY on explicit deploy/release ask — never inferred (hotfix included). Target dev → `-test` flow (Hotfix Flow). Then sync with `<base>` per Merge Branch rule.
2. Own commits only: `git log origin/<base>..HEAD --no-merges --author=chien.tm`; diff their files: `git diff origin/<base>...HEAD -- <files>`.
3. Review still-unreviewed changes (rule above).
4. Copy-paste-ready title (conventional + ticket ID from branch, e.g. `fix(builder): ... (DP-1652)`) + description (changes, why, affected areas, testing notes). Target = `<base>`.
5. Output prefilled "New MR" link (source+target+title only — desc NEVER in URL, stays step-4 paste block; `merge_request[description]=%20` blanks GitLab auto-fill, empty param ignored). Web host from `git remote get-url origin` (strip `.git`, `git@host:path` → `https://host/path`), URL-encode values:
   `<web>/-/merge_requests/new?merge_request[source_branch]=<current>&merge_request[target_branch]=<base>&merge_request[title]=<title>&merge_request[description]=%20`. GitHub → `<web>/compare/<base>...<current>?expand=1&title=<title>`.
6. NO MR creation (no glab/gh/API) — text + link only.

## Deploy Prod Ticket (diaflow Linear)

Trigger: "chuẩn bị"/"deploy" + prod/release. Deploy ticket ID optional; user-given ID authoritative (any title/label; MR created by others).

1. Candidates: DP IDs in my origin/dev commits since previous deploy ticket (`git log origin/dev --author=chien.tm --no-merges`, grep `DP-[0-9]+`) + my "BA Verified" tickets missed by earlier deploys — ancestor-check first (`git merge-base --is-ancestor <commit> origin/release`); in release = on prod → skip.
1b. Ticket-less sweep (catches commits with NO `DP-XXXX`, which step 1's grep can never see): `git log origin/release..origin/dev --author=chien.tm --no-merges --since="7 days ago"` → per commit `git branch -r --contains <sha>`, drop `HEAD`, any ref ending `/dev` or `dev`, any `-test`/`_test` → keep ONLY branches that are entirely mine (`git log origin/release..<branch> --no-merges --format=%an | grep -cv chien.tm` = 0) — a branch merely CARRYING my commit alongside hundreds of other people's is an integration branch, merging it into the deploy target drags their work to prod → never a source → of those pick SMALLEST `git rev-list --count origin/release..<branch>` (narrowest = real source; alphabetical/`head -1` picks integration branches like `admin-portal/dev` and hides the true one); dedupe branches. Report as "nhánh lệch dev↔release cần merge" (branch + subjects + DP ID if any, `(no ticket)` when none). No all-mine candidate left (dev is the only ref carrying it, its own branch was deleted, or only shared/integration branches carry it) → list that commit on its own line (`<sha> <subject>` + DP ID or `(no ticket)`) under "commit không có nhánh nguồn": nothing to merge, so report it and ASK (cherry-pick vs skip), never silently drop. Widen window on ask; branch already covered by a step-1/2 ticket → drop from this list, no double-merge.
2. `get_issue` each: ONLY "BA Verified" in; rest → report pending. User-named ticket → verify status, add.
3. Prepare = run 1-2 → chat list "BA Verified sẵn sàng deploy" (bare `DP-XXXX`, one/line) + step-1b branch list as a SEPARATE block (never mixed into the bare-ID list). NO branch grep for step-1/2 tickets, NO merge, NO Linear write. WAIT: ticket ID → 4; deploy branch name → 5. No re-prepare unless stale.
4. Desc write (needs ticket ID). Fresh `get_issue` before EVERY save (never stale). Empty → write NOTHING, chat list only, no ask. Has content → STOP, show it + my proposed addition, ASK first — never auto-insert. Confirmed → COPY its format (headings/grouping/checkbox/order/total), insert into matching sections, never reshape; append-ONLY, never delete/rewrite others'; wrong → report. Changed under me → rebase onto THEIR latest, re-ask if materially different, loop until applied. Bugs grouped by area (Flow / Nodes, Drive...); Improvement vs Bug from label/title; entries bare `DP-XXXX`, nothing after (auto-chip; `@`/md-link break).
5. Merge: user sends DEPLOY branch (target) → AUTO-merge every step-3 "BA Verified" ticket into it, no per-ticket ask, no checkbox. `checkout`+`pull` target first. Source branch per ticket: `git branch -r | grep -i dp-<id>` → exactly one non-`-test`/`_test` match = use it, no ask; zero/2+ matches/only `-test` exists → ASK that ticket, skip it, continue rest. Step-1b branches merge too, same run — no ticket ID needed, no ask. Order work-date ascending (last own commit, oldest first); each merge per Merge Branch rule 2-6 (conflict on logic/critical → STOP that one, ask, keep going with others). Push target once after all merges. Merged+pushed → append ` - merged` to desc line (only if desc written).
6. Report: added / pending / merged / conflicts / skipped / ticket-less branches merged / branch-less commits awaiting decision.

## Daily Report

Trigger: "daily report". Repo = cwd; unclear → ask. Me = chien.tm. Read-only EXCEPT step 7 branch cleanup (user-confirmed delete).

1. Window: today = Monday → `--since="last Friday 00:00"` (covers Fri-Sun, weekend included); else → `--since="yesterday 00:00"`. In-dev: `git log origin/dev --author=chien.tm --no-merges --since="<window>"` → grep `DP-[0-9]+`, dedupe, group by day.
2. Not-in-dev: my DP branches/commits before window, commit not ancestor of origin/dev (`merge-base --is-ancestor`) → list, oldest first.
3. In-dev-not-in-release: per step-1 ID, `merge-base --is-ancestor <dev commit> origin/release`; not ancestor = chua len release. Split: all pending / partial.
4. Linear: `list_issues` assignee=me (+ my-name label if exists); status NOT in {Ready for Dev, Ready for Prod, Done} → group by status.
5. Report VN, sections **Done / Doing / Todo**; each task ONE line WITH its description inline (no separate summary block, no bare-ID lists): `- DP-XXXX — <việc làm, VN, ngắn> · <trạng thái>`. Done = step-1 work already in dev, or step-4 ticket whose code already in dev/release; Doing = code not yet in dev (step 2) or Linear started-but-not-shipped (In Progress/Failed Test/In Review) without step-1 work; Todo = Linear unstarted (Todo/Estimated/Backlog). Trạng thái = git state (chưa lên release / lên release một phần / chưa vào dev) + Linear status. Each ID once, highest section wins. Description source = Linear title (`get_issue`, priority) + my commit subjects for detail; Linear unreachable → commits only, mark unverified. Every ID from steps 1-4 gets a line, no ID left out.
6. Extras after the list, only if any: stale/superseded branches (content already in dev/release) + step-7 cleanup ask.
7. `-test` cleanup: for each task branch confirmed in dev (its tip = ancestor of origin/dev, `merge-base --is-ancestor`), find matching `*-test`/`*_test` branch (local + `origin/`). Any found → ASK via AskUserQuestion multiSelect: one option per `-test` branch + one "Xóa tất cả nhánh -test" option. User picks → delete only picked (local `git branch -D`, remote `git push origin --delete`); none picked → skip, no delete. Never delete `-test` whose task NOT yet in dev.
8. Month-end → OT report AUTO: today = month's last day, or that day is Sat/Sun and today = month's last Friday → after step 7 run OT report (below) same reply, no ask. Compute via `date`, never eyeball calendar.

## OT Auto-Log

Hook `ot-auto-log.sh` (UserPromptSubmit `prompt` + Stop `stop`; no-op unless payload `.cwd` under `~/company/`) auto-records OT. Window = **all Sat/Sun** (whole day) **or from 18:00 weekday** — before 18:00 weekday never recorded. Before 08:00 belongs previous day → 22:00→02:00 one row on earlier day. Marker `state/ot-log/open-session` = `start,last-seen,turn-start`; `stop` refreshes last-seen → **end = work actually finished**, not prompt typed, not commit/push/MR. Flush → `~/company/ot-auto-log.csv` (`start,end`) on first prompt of *different workday* (08:00 boundary) — one evening = one row, gross span only, no idle-split. Floor: work before session's first prompt uncounted.

Net: each prompt→stop turn appends `turn_start,turn_end` to `state/ot-log/intervals.csv`; net = sum intervals whose `turn_start` inside row `[start,end]` — cuts idle gaps (meal/meeting/AFK) gross keeps. Default gross; user says break/ngắt quãng → show both.

Trigger "report OT"/"tổng hợp OT", or Daily Report step 8 (month-end, auto): read CSV + open marker (unflushed session). Group workdays (8am boundary), output ONLY table (no Name/Position/Month/Year header), `~/Downloads/OT Log *.csv` format `Date,From,To,Total (hours),Detail`. Total = gross, clamp start first: weekday `max(start,18:00)`, weekend as-is; start missing/blank but end after 18:00 → count from 18:00; row ends before 18:00 → drop. Net on request. Detail: `git log origin/dev --author=chien.tm` commits inside `[start,end]` (whichever `~/company/` repo active), one short line/fix, no timestamps unless asked. Round per user's last in-session rule, default nearest half-hour. After compiling → ASK before clearing/archiving raw CSV + matching `intervals.csv` lines.

## MR Review Feedback

Trigger: ONLY user's message says "code review" (pasted feedback).

1. Verify each finding first (superpowers:receiving-code-review) — no blind fixes.
2. Ownership (`git blame` / `git diff <base>...HEAD`, `<base>` = MR target, ask if unknown): not in user's own branch changes (incl. kept-ours) → do NOT edit, draft reply comment (ALWAYS English, never VN) to paste in MR. Own → continue.
3. Reject fix (suggestion wrong/introduces bug/current correct, OR low-value/over-engineering — extract const for semantically-fixed literal, abstraction with one use, etc.; judge worth vs cost per YAGNI/ponytail, only fix if worth it) → touch NO code (no logic, no comment, no commit) — ONLY raw-text reply draft (English) in chat, copy-paste block for user. Repeated rejected finding (match `Review score` commit body / earlier draft) → re-verify; still reject → report + resend draft AUTO (no ask), note repeat; reviewer right → normal fix flow.
4. Mechanical/peripheral (naming, types, style, small refactor, edge case keeping intended behavior) → fix, commit, push auto. Each fix follows Code Comments rule. Commit-gate hook denies once per commit-gate rule — self-resolve (touch marker per its instructions) and retry, never stop to ask. Branch has `-test` counterpart → after push, propagate per Hotfix Flow.
5. Fix would change logic user just built (behavior, flow, business rules, API shape) → STOP, propose, wait.
6. Fix commits: message BODY embeds review sent — score verbatim (e.g. `Review score: 7/10`) + each finding one line (`- <finding>: fixed/rejected/skipped`). Subject conventional.
7. Report: fixed / rejected (draft only, no code) / skipped (why) / comment drafted / awaiting approval.
8. Anti-trôi-chat: pending drafts re-verified each turn — fix needed → fix+commit+push, drop; still reject → re-print verbatim EVERY report + latest findings, cycle.

## Terminal Title

Hook auto-sets tab title to task ID from prompt. Once task clear → run `~/.claude/hooks/terminal-title.sh --set "<Linear-task-ID> - <việc đang làm, tiếng Việt ngắn>"` (Linear task ID first, e.g. `DP-1652`, then `- <làm gì>`); once per task, re-set on task switch.

## Docs Sync After Logic/Rule Changes

Change alters logic/business rules/architecture/API contracts/conventions → update EXISTING doc (`docs/`, specs, standards) same task, before done. No new docs unless project requires. Refactor/visual tweak/bug fix, documented behavior unchanged → no update. Code contradicts doc → surface, no silent pick.

## Workflow Subagent Models

In Workflow scripts, set model per stage — no session-model inherit. Effort ALWAYS `high`, every stage, every agent.

| Stage | model |
|-------|-------|
| Mechanical (extract/transform/dedup/label) | `haiku` |
| Content (drafting, finding, single-dimension review) | `sonnet` |
| Hard (adversarial verify, judge, synthesis; any review/verify agent) | `opus` |