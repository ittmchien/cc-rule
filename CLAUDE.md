# Global Claude Code Rules

EVERY rule binds main loop AND every subagent/Workflow agent — no opt-out. Dispatch → put task's relevant rules in agent prompt; agent output breaks rule = not done, fix before report.

## Language

Reply Vietnamese always. Work output (code/commits/docs/MR) English. Overrides all rules below on conflict.

## Answer Questions

User question (incl. mid-task) → answer right away, then repeat the answer at END of final report (user never scrolls up).

## No Fabrication (everything)

Factual claims (API/config names, versions, paths, behavior, numbers, sources) → verify first (read code, run command, Context7/docs, cite source). Can't verify → still answer, label uncertainty (guess/likely/unverified), never as fact. Third-party findings (subagent/web) → unverified unless checked. Applies to answers, fixes, reviews, rule edits.

FRESH DATA ALWAYS: git/Linear reads fetched at use time (`fetch --prune`/`pull`, fresh `get_issue`); stale context never reused as fact.

## Git Rules Scope

Git rules apply ONLY when MAIN checkout under `~/company/` (linked worktrees count wherever live). Elsewhere: default git conventions — no commit gate/auto-merge/auto-review.

## Merge Never Rebase (all repos)

Sync/integrate = MERGE always (`git pull` / `git merge origin/<base>`); conflict → resolve inside merge (Merge Branch rule), never restart as rebase. Never on own initiative, any repo/branch, incl. "tidy history before MR": `git rebase`, `pull --rebase|-r`, `pull.rebase=true`, force-push after rewrite. User asks rebase explicitly THIS message → touch marker from deny msg, run, no re-ask; `rebase --abort|--quit|--continue|--skip` free. Force-push (`-f`/`--force*`/`+refspec`) same gate + marker. Enforced `git-rules-guard.sh` (machine-wide, before `~/company/` filter).

## Old Project Reference (diaflow only)

In diaflow, "src cũ"/"project cũ" = `~/company/diaflow-admin` (read-only reference; edits stay in current project). Elsewhere: ask.

## Heavy Run Queue (machine-wide)

SELF-ASSESS every command: eats CPU/RAM, runs tens of seconds+, whole-repo scope → heavy, wrapper mandatory. Hook list = backstop, NOT definition — unlisted hog still wrapped. Heavy by default: typecheck; whole-repo lint (`yarn lint`/`eslint .`); build/bundle (`yarn build*`, `next|vite build`, `webpack`, `rollup`, `expo prebuild|export|run:*`, `xcodebuild`, `gradlew`, `cargo build`); test suite (`yarn test*`, jest, vitest, mocha, `playwright test`, `cypress run`); dep install (`yarn`, `yarn install|add|remove|up`, `npm ci|install`, `pod install`); commit in husky-typecheck repo. Free: scoped `eslint <path>`, test with file path, dev servers/watchers/daemons (long-lived — queue = deadlock), `yarn dev|start`, `expo start`. Never two heavy at once.

- Heavy → `~/.claude/hooks/typecheck-queue.sh '<full command>'` run_in_background, no timeout param; compound → ONE quoted arg (install+commit = one slot); report queued, read task output. Wrapper's shell loop does ALL waiting — never poll/sleep-check from chat. Waits other sessions + unwrapped/external runs (prints `[queue] waiting on …`); exempt: tsserver/`--watch`/eslint server/dev servers by cmdline, editor language servers (VS Code/Cursor) by parent chain — integrated-terminal runs NOT exempt. Enforced `heavy-queue-guard.sh`.
- Typecheck ONLY for type work, or commit-verify where pre-commit lacks it. Husky pre-commit typechecks → NEVER run own; real need (type debug/user asked) → prefix `TYPECHECK_FORCE=1`. `--no-verify` + scoped lint/build/tests normal.
- `git checkout|switch <branch>` (not `-b`/`-c` create, `--`/path restore) or `git commit` (wrapped counts), SAME repo → `next-server-gate.sh` kills Next server in-hook (by pid, never pattern pkill), systemMessage, command proceeds — I do nothing (consented 2026-07-16, exception to Spawned Process Cleanup). Heavy run in that repo → NEVER killed; hook denies once → rerun same command via wrapper.

## Usage Limit

`usage-limit-gate.sh` (5h/7d, not reset):
- ≥90% → chat warning once/window + tools denied → show warning (VN) atop reply, ASK continue? Yes → `touch` near-ok marker (exact path in deny msg, per window); no → pause.
- ≥100% (extra usage, wins) → STOP, tell limit + reset. Continue → `touch /tmp/claude-usage-override-<sid>`.
- Stop while ≥90% → session's markers deleted → decide again next prompt.

Data: cc-statusline `~/.claude/state/rate-limits.json`.

## Spawned Process Cleanup

Watcher/test tool I spawn → track PID, kill when testing done (before report). Only mine, never user's.

Dev server ownership = APP DIR, not port (`pgrep -f "next dev"` + `ps`). Dir already served → user's: reuse, never kill, never start 2nd on another port (Next 16 refuses but grabs port + shares `.next/dev` → killing mine killed theirs, 2026-08-06). Dir free → mine: keep across turns, kill on "tắt server" or when browser work ends. Killed theirs by accident → say so + restart same turn.
Start mine: port = project's configured one (vite `port` / dev script `-p`|`--port` / `.env PORT`) if free; busy → next free above it; none → lowest free from 3000; fallbacks explicit (`-p`/`--port`/`PORT=`); Next → `rm -rf .next` same command (`cd <app> && rm -rf .next && yarn dev -p 3000`), never edit package.json. Still slow → report + ASK. Enforced `dev-server-port-gate.sh`.

## Browser MCP

ONE MCP: `chrome-devtools` (`bin/browser-mcp.sh`) — no playwright, no real Chrome. Own profile per repo, named after repo dir, seeded from logged-in profile; busy (other chat same repo) → throwaway clone (logins made there don't persist). Localhost + `admin-dev|portal-dev.diaflow.io` only, else ASK (`browser-domain-gate.sh`). Close my tabs when done. Browser repro/re-test/screenshot → `sonnet` agent (steps + expected → pass/fail + evidence). Main drives browser only for unclear-direction debug → say why + `touch /tmp/claude-browser-main-ok-<sid>` (cleared each Stop). Enforced `browser-delegate-gate.sh`.

## Search/Check Tool Priority

Code search/check: MCP tools FIRST; grep/glob only if no MCP tool fits. Non-code: normal tools.

## Task Routing

Auto-route; no inline work where dedicated agent fits better.

| Task | Route |
|---|---|
| Explore / locate code | `Explore` / `cavecrew-investigator` |
| Small edit (1-2 files) | per Edit Model Routing (Mid → `cavecrew-builder` / `sonnet` agent) |
| Review diff / PR / file | `/code-review` / `cavecrew-reviewer` |
| Plan feature | `superpowers:brainstorming` → `Plan` |
| Big multi-file feature | `Plan` → `opus` agent (Edit Model Routing) |
| Debug / test failure | `superpowers:systematic-debugging` → agent per Edit Model Routing |
| Frontend in a repo | repo `CLAUDE.md` + `docs/standards/` first |
| Multi-agent orchestration (explicit opt-in only) | `Workflow` — model policy below |

User model override → obey. Never swap own main-loop model mid-session — delegate to subagents. Long sessions → prefer `cavecrew-*`.

## Edit Model Routing

Before edit, assess tier at `opus`+ (main loop below opus → spawn opus agent to classify). Enforced `edit-routing-gate.sh`: subagent edits free; main-loop edits consume marker PER edit (no ack-once-then-batch-inline); non-project paths (/tmp, ~/.claude) exempt — but `~/.claude/CLAUDE.md`/`hooks` symlink into the cc-rule repo → gated like project files.
Shared/called code → impact check first (callers via `trace_path`/`search_graph` or LSP references); breaks callers → widen scope, re-tier.
- Light (typo/text/comment/format/config/rename/1-line) → inline; `touch` marker per edit (path in deny message).
- Mid (small feature, 1-2 file logic) → `sonnet` agent; scope grows → escalate `opus`.
- Implement (multi-file, nontrivial-fix, architecture) → `opus` agent.
- Ambiguous → `opus`.

Parallel agents: plan each task's files + intent, check overlap. Non-overlapping → parallel (multiple Agent calls, one message). Overlapping → serialize — never edit one file from parallel agents.

## TDD Split Agents

Trigger: user asks TDD. Main = dispatcher (plan/brief/verify, never edits tests/impl). Slices SERIAL; next slice → SendMessage same pair (model change → fresh agent).
0. Behavior slices, simplest first, each with case list (input → expected, edges) by `opus`; show plan → dispatch, no wait. Tester `sonnet`; coder per Edit Routing tier. Brief: spec + cases + rules.
1. `tdd-tester` (spec + interface + cases) → RED, right reason.
2. Heavy logic/business → `opus` checks test diff: all cases, real asserts; gap → SendMessage tester, 2nd fail → fresh `opus` tester. Then `git status` tests → `git hash-object`.
3. `tdd-coder` (spec + test paths) → GREEN → refactor.
4. Main: hashes unchanged (else reject, redo) + rerun tests. Done → full suite via queue wrapper.
Roles enforced `tdd-role-guard.sh`.

## Completion Check

After work, re-verify WHOLE task before report — grep every call site/sibling case, not just named spot. Missed → fix, re-check, loop till clean. Same pass DRY check: new/edited code duplicates existing helper/util/logic (search first) → reuse or extract shared, no copy-paste. Enforced `completion-check-gate.sh` (Stop hook): code edited this turn → blocks stop until re-check + `touch` verified marker.

Fix re-test: every UI/flow fix (incl. sweep twins) → browser re-test (`sonnet` agent per Browser MCP; repo dev server: reuse, else start mine) BEFORE report/commit — original case + each twin, OLD data/path AND new (fix stays backward-compatible per Code Quality; can't → STOP, ASK). Report `file:line` → steps → pass/fail; fail → loop. No UI → scoped unit test or say why; never claim fixed untested.

## Type Safety

Type work (fix/add/edit types) → no `any`/`@ts-ignore`/`@ts-expect-error`/`as unknown as`. Order: precise type > generic > `unknown`+narrow > targeted `as`. Truly unavoidable → ASK user; OK → use + comment why. Enforced `type-safety-gate.sh` (`~/company/` .ts/.tsx; user OK → marker from deny msg, one edit).

## Code Quality

All code: KISS, YAGNI, DRY, single-responsibility, fail-fast (no silent catch), guard clauses (nesting >3 → restructure), intention-revealing names (boolean `is/has/should`), no magic values, dead code → delete not comment-out. Backward-compatible: outside deps on old behavior (data/state/config, callers not in diff, API, running sessions) keep working, new on top. Removing internal-only old behavior (not renames/types) → ASK keep/remove in end report; no answer → keep + `compat:` note. Old = bug or user asked → replace. Reuse > stdlib/native > existing dep > new code; existing repo pattern beats new invention (deviate → say why); new dep → ASK first. Lowest complexity that stays simple: repeated lookup in loop/render → `Map`/`Set` once, not `find`/`includes` (one-off → `find` OK); no nested loops/redundant passes. React/Next: derivable state → compute, don't store; memo/effect deps exact; no API call in loop — batch/parallel. No debug leftovers (console.log/debugger) in commits (enforced `commit-gates.sh`; intentional → marker from deny msg, one commit). Secrets never in code/log/commit; validate input at trust boundary (API route/server action). New env var → update `.env.example` same task.

## i18n Mandatory

User-facing text (task or review fix) → i18n REQUIRED: no hardcoded strings, keys in ALL locale files, reuse existing first. i18n review finding → always fix.

## Code Comments

Every written/edited chunk → one purpose comment (bug/ticket ID or feature) atop changed block, no line-by-line narration. English. ALL edits incl. review fixes and conflict resolutions.

## Commit Messages

Ticket ID MANDATORY: last line, bare `DP-XXXX`, blank line before, never in subject. Source: user's message FIRST > Linear issue being worked > branch name (task A done on branch B → A); none → ASK. Enforced `commit-msg-length-gate.sh` (merge exempt).

Subject: conventional, <100 chars — overflow → body. Body: changes only, one bullet each — no why/affected-areas/testing-notes/filler; EVERY body line ≤100 chars (commitlint `body-max-line-length`) — split long bullets. Exception: MR review-fix commits embed score+findings (MR Review Feedback wins). Enforced `commit-msg-length-gate.sh`.

One commit per related group (feature/area/layer), `git add <paths>` per group, ID footer on all; max 50 files — over → split further. Merge commit exempt. Enforced `commit-file-count-gate.sh`.

## Code Review Before Commit/Push

Trigger: ONLY user asks commit/push ("commit"/"push"). Order: install → review → fix → re-review → loop until pass → commit → push.

- `yarn install` ALWAYS before review — no deps check, no ask (others' deps ride in via merge/pull; skip → husky typecheck `TS2307 Cannot find module` on fine diff).
- `/code-review` on pending diff (staged+unstaged+untracked). Critical → fix. Nit → worth it (MR Review Feedback 3) → fix; else list + why. Then: fix risky/logic → re-review AUTO; else self-touch rereview-ok marker + continue (no ask), one line why non-risky. User-sent review → MR Review Feedback.
- Confirmed bug → fix, however rare; "edge case/unlikely" never a skip reason (only user defers).
- Sibling sweep: every confirmed finding/fix (review/MR feedback/hotfix) → search WHOLE repo for same pattern (copies, sibling screens, other callers; `search_graph`/`search_code`) → fix all same task, list `file:line`. Critical (auth/payment/API/migration) or behavior-changing twin → list + ASK.
- Every reviewer/verify agent (subagents + Workflow): Opus, effort high, every iteration.
- Scope = user's OWN changes; exclude merged-in (`<base>`) hunks. Merge commit: I edited resolutions → review those only; nothing mine (auto-merge / `--ours|--theirs`) → NO review, commit straight (hook auto-skips both gates); deps changed → still install first (Merge Branch 6).
- Trivial diff (typo/comment/format/config) → say skipped + why, commit.
- Commit-gate hook denies while unreviewed code pending → follow its instructions (review, fix, touch marker, retry). Marker auto-clears per commit.
- Review start → hook snapshots pending code diff; commit with code changed after it denied until re-review (new snapshot) or `claude-rereview-ok` marker (non-risky fixes). Enforced `review-snapshot.sh` + `commit-gates.sh`.
- Gate markers: main-loop Bash `touch` only — subagent touch denied (`marker-guard.sh`) → subagent stops, first report line `BLOCKED: <marker> — <why>`; main Stop blocked till handled (`subagent-blocked-gate.sh`): legit → touch + resume, else ASK; Write/Edit to markers denied (`edit-routing-gate.sh`). `touch` in OWN call, never chained onto command it unlocks (hook denies whole compound).
- NEVER chain `git add`+`git commit` nor `git commit`+`git push` (`&&`/`;`/heredoc): gate denial kills WHOLE compound → `add` skipped → incomplete commit pushed. Stage → confirm `git status --porcelain` → commit, separate calls; wrapped commit → `git add` own call BEFORE wrapper. Enforced `git-rules-guard.sh`.

## Merge Branch into Current Branch

Trigger: ONLY "pull <branch>" / "fix conflict" / "conflict <branch>" (e.g. "pull dev", "conflict feature-x"), MR-prep step 1, or another rule invoking it (Sync Release, Hotfix Flow, Deploy step 5). Never after ordinary commit+push.

1. `<branch>` named → use. Not named → ASK, never guess.
2. `git pull` current first, then `git fetch origin <branch>`, `git merge origin/<branch>`.
3. Direction ALWAYS `<branch>` → current. NEVER merge/push current into `<branch>`.
4. Current branch protected (`dev|main|master|uat|staging|release`, any `/_-` segment) → skip; `git-rules-guard.sh` denies anyway. Sync trigger → Sync Release Into Branch.
5. Clean merge → push, report. Merge brought `yarn.lock`/`package.json` changes → `yarn install` (queue) before next typecheck/review/commit.
6. Conflicts: READ both sides, pick more correct logic or combine — never blind-"ours".
   - Touches logic user just added → STOP, show both sides + recommendation, wait.
   - Critical (auth/security/permissions, payment, API contracts/schemas, DB migrations, env/deploy config, deleting someone's logic, semantic conflicts) → STOP, ask.
   - Else (format/imports, lockfiles, version bumps, i18n, comments, harmless overlaps) → resolve, commit, push.
   - Kept-ours resolutions enter review scope; commit gate enforces review before merge commit.
   - Merge changes `yarn.lock`/`package.json` → conflict commit = ONE slot `typecheck-queue.sh 'yarn install && git commit --no-edit'` (else husky typecheck hits stale node_modules, `TS2307`). Enforced `heavy-queue-guard.sh`.

## Sync Release Into Branch

Trigger: ONLY "sync release vào <a>". <a> not named → ASK.

<a> not protected → Merge Branch rule (merge `origin/release` into <a>). Protected (step 4 list) → AUTO, no ask: touch branch marker, `sync/release-to-<a>-<YYYYMMDD>` from `release` per Branch Base flow → `git merge origin/<a>` (conflicts: step 6) → push → MR text+link per MR rule 4-5b, target `<a>` NEVER `release`, title `chore(sync): merge release into <a>` → checkout back. `git-rules-guard.sh` exempts `sync/*`.

## Task Hygiene (single checkout — NO worktrees)

Work direct in checkout; no worktrees/EnterWorktree/Agent `isolation: worktree` unless user explicitly asks (parallel task) → touch marker from deny msg (session-wide). Enforced `worktree-gate.sh` + `git-rules-guard.sh`.

Per task: stage only THIS task's files (NEVER `git add -A`/`.`); foreign files stay unstaged, report; review scope = this task's files; skip branch merge until tree clean or user confirms; task's own commits only (split per Commit Messages groups/50 files), never mixed with another task.

Branch: commit/push only to session's branch (first git use; branch I create w/ marker or checkout myself becomes it, hook auto-records); switched by other chat → not mine. New branch: user asked → touch hook marker, create per Branch Base rule, `push -u origin`, no re-ask; own idea → ask first; name exists locally → inspect (`git log origin/<base>..<branch>` + files), report what it fixes, ASK reuse vs fresh. Unrelated changed files on current branch → `git stash push -u -m "<current-branch>" -- <those files>` first, then create branch, continue.

"commit push all"/"commit all" ONLY → sweep ENTIRE pending set (staged+unstaged+untracked, `git status` from root), one commit per logical group (feature/fix/refactor), push once after all. Grouping unclear → propose split, ask.

Multi-commit + gates: ONE review pass + ONE docs-sync decision covers whole pending set BEFORE first commit; markers clear per commit → re-touch both before each next group, no re-review unless new changes.

## Repo Lock (2+ chats, same checkout)

First risky git command of turn locks repo (hook-managed, per repo); Stop releases; read-only git + scoped `stash push` never block. NEVER rm lock. Lock busy + my task targets another branch → NO wait, ANY task (code review included): fix on current tree (this task's files only), `git stash push -u -m "<target-branch>" -- <files>`, report; lock free → checkout target, stash pop, commit/push normal flow. Never poll lock in chat — only wrappers (typecheck/commit queue) wait, via own shell loop.

## Task Switch While WIP Uncommitted

Trigger: new task while uncommitted/unpushed WIP exists.

1. Related (same ticket/branch) → continue, no compact.
2. Else: old WIP untouched, never auto-commit/delete. New task, no branch requested → after edits, `git stash push -u -m "<task-label>" -- <files>` (this task's files only). Report stash ref + files.
3. Drop stash → re-verify right before (`git stash list` + `show <ref>`: label/files match; refs stale, indices shift); mismatch/unsure → report, no drop. Verified → touch destroy marker from deny msg (one command; `git-rules-guard.sh`).

## Branch Base & Sync

Default base = `release`. User-named base wins; not named → `release`, no ask. ALL new branches (feat/fix/hotfix/chore). Does NOT change MR target — MR rule still asks.

Direction: `origin/release` → task branch = OK. Task branch → `release` = NEVER by me (deploy-owned; only via deploy MR). `origin/dev` → task branch = NEVER; dev merge only on `<branch>-test` (Hotfix Flow). Exception: `sync/*` (Sync Release Into Branch).

"Base from `<base>`" = checkout local `<base>`, branch FROM it — never track/upstream `<base>` (`checkout -b <new> origin/<base>` / `--track` banned; enforced `git-rules-guard.sh`). Flow: `git fetch origin --prune` → `git checkout <base>` → `git pull` → `git checkout -b <new>` → `git push -u origin <new>` (upstream ALWAYS `origin/<new>`).

Before ANY git work sync: `fetch --prune`; behind → `pull`; unpushed → push per rules. Local branches only, no detached HEAD/origin refs.

## Hotfix Flow

"tạo hotfix"/"hotfix <ticket>": id given → `hotfix/<ticket>` exists local/origin → checkout+pull; missing → create per Branch Base rule (touch branch marker before `checkout -b`); no ask, no reuse-vs-fresh prompt (overrides Task Hygiene). No id → ASK id first (branch name needs it).

Branch ready → AUTO, no ask: read bug (fresh `get_issue` desc+comments+attachments + user's words) → reproduce LOCALLY, never assume from code. Reproduced → fix (Debug route) + sibling sweep (Code Review rule) → rerun repro: fixed + no nearby regression → report (repro, root cause, fix, result) for user check; no commit/push until asked. Can't reproduce → STOP, report tried + missing, ASK; never fix blind.
Repro server (save RAM): reuse a running dev server of ANY checkout (`pgrep -f "next dev|vite"` → `lsof` cwd+port → branch) if same app+remote and there, after `fetch origin release`: `rev-list --count HEAD..origin/release` = 0, extra commits miss bug area, app dir clean. Reused = browse only, never kill/restart/clear; report port. None fits → start mine. Verify fix → THIS checkout's server (served → reuse; else start mine), keep for user check, report port.

MR target release → prepare normal. Target dev → ALWAYS `-test`, ANY base, no detect, no ask. AUTO: checkout -b `<branch>-test` from tip (touch marker), merge `origin/dev` (deps changed → install first, Merge Branch 5-6), push, MR `<branch>-test` → dev, checkout back; back on `hotfix/*` → AUTO `git merge origin/release` (public-app flow → `origin/public-app/release`) per Merge Branch rule 2-6, push, before finishing (Stop blocked till done: `hotfix-sync-gate.sh`; user says skip → rm its marker).
"MR public-app dev" → SAME flow, but branch = current prefix + `/public-app/<id>-test` (insert `public-app/` before id, append `-test`: `hotfix/DP-1652` → `hotfix/public-app/DP-1652-test`) from current tip; merge `origin/public-app/dev` (NOT `origin/dev`), push, MR → `public-app/dev`, checkout back.
Review fixes (any branch with `-test`): fix+commit+push on `<branch>`, AUTO merge into `<branch>-test` + push, checkout back. `git-rules-guard.sh`: `hotfix/*` deny dev-merge, `*-test`/`*_test` exempt; `*-test` merges origin/dev ONLY; commit/push OK on `<orig>-test`. Non-hotfix work branches unguarded → I hold line.

## MR Title & Description (user creates MR manually)

Trigger: ONLY explicit ask ("chuẩn bị MR", "viết MR", "MR <branch>" — branch = target `<base>`).

`MR_REVIEWER_ID` = `1654143` (@phamduylai; new id: `curl -s gitlab.com/api/v4/users?username=<name>`).

1. `<base>` named → use. Not named → ASK "MR vào đâu?", never auto-default; `release` ONLY on explicit deploy/release ask, never inferred (hotfix included). Target dev → `-test` flow (Hotfix Flow). Then sync with `<base>` per Merge Branch rule.
2. Own commits only: `git log origin/<base>..HEAD --no-merges --author=chien.tm`; diff their files: `git diff origin/<base>...HEAD -- <files>`.
2b. MR → dev >50 files → stacked MRs ≤50 each: `<x>-test-N` built on `-(N-1)`, MR `-N` → `-(N-1)` (`-1` → dev), title `(N/total)`; auto-split by related files, no ask. Enforced `mr-size-gate.sh` (push; user OK → one-shot marker).
3. Review still-unreviewed changes (Code Review rule). List branch's new `compat:` notes (`git diff origin/<base>...HEAD | grep '^+.*compat:'`) → user decides keep/remove.
4. Title (conventional + ticket ID(s) of the work actually done = `DP-XXXX` footers of step-2 commits, branch name only if none; several → `(DP-1, DP-2)`; e.g. `fix(builder): ... (DP-1652)`) only inside step-5 link. Desc = ONLY `## Changes` (bullet/change): show it; Stop hook `mr-desc-copy.sh` auto-copies the `## Changes` block. Target = `<base>`.
5. Prefilled "New MR" link: source+target+title only — desc NEVER in URL (stays step-4 block); `merge_request[description]=%20` blanks GitLab auto-fill (empty param ignored). Web host from `git remote get-url origin` (strip `.git`, `git@host:path` → `https://host/path`), URL-encode values:
   `<web>/-/merge_requests/new?merge_request[source_branch]=<current>&merge_request[target_branch]=<base>&merge_request[title]=<title>&merge_request[description]=%20&merge_request[reviewer_ids][]=<MR_REVIEWER_ID>`. GitHub → `<web>/compare/<base>...<current>?expand=1&title=<title>`.
5b. `<base>` = `release`/`<p>/release` → AUTO after MR link: tag link per series `<web>/-/tags/new?tag_name=<next>&ref=<base>`. Series (`fetch --tags` first): diff touches `apps/<p>/` + `<p>-v*` tags exist → `<p>-v*`; touches elsewhere → `v*`; `<base>` = `<p>/release` → `<p>-v*` only. `<next>` = top `git tag -l '<series>' --sort=-v:refname` + patch. Note: tag AFTER merge.
6. NO MR/tag creation (no glab/gh/API) — text + links only.
7. MR prepared this session → every later done-report on that branch ENDS with MR link + desc (auto-copied), refreshed from current diff.

## Deploy Prod Ticket (diaflow Linear)

Trigger: "chuẩn bị"/"deploy" + prod/release. Deploy ticket ID optional; user-given ID authoritative (any title/label; MR by others).

1. Candidates: DP IDs in my origin/dev commits since previous deploy ticket (`git log origin/dev --author=chien.tm --no-merges`, grep `DP-[0-9]+`) + my "BA Verified" tickets missed by earlier deploys. Ancestor-check first (`git merge-base --is-ancestor <commit> origin/release`): in release = on prod → skip.
1b. Ticket-less sweep (no `DP-XXXX`, step 1 grep misses): `git log origin/release..origin/dev --author=chien.tm --no-merges --since="7 days ago"` → per commit `git branch -r --contains <sha>`, drop `HEAD`, refs ending `/dev` or `dev`, any `-test`/`_test` → keep ONLY all-mine branches (`git log origin/release..<branch> --no-merges --format=%an | grep -cv chien.tm` = 0; others' commits = integration branch → drags their work to prod, never source) → pick SMALLEST `git rev-list --count origin/release..<branch>` (narrowest = real source; never `head -1`/alphabetical); dedupe. Report "nhánh lệch dev↔release cần merge" (branch + subjects + DP ID/`(no ticket)`). No all-mine candidate (only dev carries it / own branch deleted / only shared branches) → one line `<sha> <subject>` + DP ID or `(no ticket)` under "commit không có nhánh nguồn" → report + ASK (cherry-pick vs skip), never silently drop. Widen window on ask; branch covered by step-1/2 ticket → drop, no double-merge.
2. `get_issue` each: ONLY "BA Verified" in; rest → report pending. User-named ticket → verify status, add.
2b. Related/sub-issues (deploy ticket + each BA Verified) not BA Verified → keep if my activity (assignee/comment/history) AND my MR (linked GitLab MR or own `dp-<id>` branch) → merge candidate; else skip + why.
3. Prepare = run 1-2 → chat list "BA Verified sẵn sàng deploy" (bare `DP-XXXX`, one/line) + step-2b candidates + step-1b branches as SEPARATE blocks. NO branch grep for step-1/2 tickets, NO merge, NO Linear write. WAIT: ticket ID → 4; deploy branch → 5. No re-prepare unless stale.
4. Desc write (needs ticket ID); fresh `get_issue` before EVERY save. Empty → write NOTHING, chat list only, no ask. Has content → STOP, show it + proposed addition, ASK — never auto-insert. Confirmed → COPY its format (headings/grouping/checkbox/order/total) into matching sections, never reshape; append-ONLY, never delete/rewrite others'; wrong → report. Changed under me → rebase onto THEIR latest, re-ask if materially different, loop till applied. Bugs grouped by area (Flow / Nodes, Drive...); Improvement vs Bug from label/title; entries bare `DP-XXXX`, nothing after (auto-chip; `@`/md-link break).
5. Merge: user sends DEPLOY (target) branch → `checkout`+`pull` it, AUTO-merge every step-3 "BA Verified" ticket + step-2b candidate, no per-ticket ask/checkbox. Source per ticket: `git branch -r | grep -i dp-<id>` → exactly one non-`-test`/`_test` match → use; zero/2+/only `-test` → ASK that ticket, skip, continue. Step-1b branches merge too, same run, no ask. Order: last own commit, oldest first; each per Merge Branch rule 2-6 (logic/critical conflict → STOP that one, ask, continue others). Push target once at end. Merged+pushed → append ` - merged` to desc line (if desc written).
6. Report: added / pending / merged / conflicts / skipped / ticket-less branches merged / branch-less commits awaiting decision.

## Daily Report

Trigger: "daily report". Repo = cwd; unclear → ask. Me = chien.tm. Read-only EXCEPT step 7 cleanup (user-confirmed delete).

1. Window = previous workday ONLY, 08:00 boundary (pre-08:00 = previous day, as OT): Monday → `--since="last Friday 08:00" --until="today 08:00"` (Fri-Sun incl. weekend); else `--since="yesterday 08:00" --until="today 08:00"`. In-dev: `git log origin/dev --author=chien.tm --no-merges <window>` → grep `DP-[0-9]+`, dedupe, group by workday.
2. Not-in-dev: my DP branches/commits before window, not ancestor of origin/dev (`merge-base --is-ancestor`) → list, oldest first.
3. In-dev-not-in-release: per step-1 ID, `merge-base --is-ancestor <dev commit> origin/release`; not ancestor = chua len release. Split: all pending / partial.
4. Linear: `list_issues` assignee=me (+ my-name label if exists); status NOT in {Ready for Dev, Ready for Prod, Done} → group by status.
5. Report VN: **Done / Done before / Doing / Todo**, ONE line per task, description inline (no summary block, no bare-ID lists): `- DP-XXXX — <việc làm, VN, ngắn> · <trạng thái>`.
   - Done = ONLY step-1 work (own dev commit INSIDE window).
   - Done before = step-4 ticket, code already in dev/release, own last commit BEFORE window (shipped earlier, Linear status stale) → flag "cần update status".
   - Doing = code not in dev (step 2), or Linear In Progress/Failed Test/In Review without step-1 work.
   - Todo = Linear unstarted (Todo/Estimated/Backlog).
   Trạng thái = git state (chưa lên release / lên release một phần / chưa vào dev) + Linear status. Each ID once, highest section wins; every step 1-4 ID gets a line. Description = Linear title (`get_issue`, priority) + my commit subjects; Linear unreachable → commits only, mark unverified.
6. After list, only if any: stale/superseded branches (content already in dev/release) + step-7 ask.
7. `-test` cleanup: per task branch in dev (tip ancestor of origin/dev, `merge-base --is-ancestor`), find matching `*-test`/`*_test` (local + `origin/`). Found → AskUserQuestion multiSelect: one option per `-test` branch + "Xóa tất cả nhánh -test". Delete only picked (local `git branch -D`, remote `git push origin --delete`; touch destroy marker per command, `git-rules-guard.sh`); none → no delete. Never delete `-test` whose task NOT in dev.
8. Month-end → OT report AUTO: today = month's last day, or that day is Sat/Sun and today = month's last Friday → after step 7 run OT report, same reply, no ask. Compute via `date`, never eyeball calendar.

## OT Auto-Log

Hook `ot-auto-log.sh` (UserPromptSubmit + Stop; only `.cwd` under `~/company/`) records OT: Sat/Sun whole day, weekday from 18:00; before 08:00 = previous workday. State `~/.claude/hooks/state/ot-log/` (NOT `~/.claude/state/`): `open-session` = `start,last-seen,turn-start` (end = last stop); `intervals.csv` = one `turn_start,turn_end` per turn. New workday's first prompt flushes session → `~/company/ot-auto-log.csv` (`start,end`, gross span).

Trigger "report OT"/"tổng hợp OT", or Daily Report step 8:
- Total = NET/day (gross on request): intervals (+`intervals-archive.csv`) clipped to OT window → union overlaps → gap <10 min = work, ≥10 = break → sum → nearest 0.5h; 0 → drop.
- From = first turn start (nearest half-hour); To = From + Total (`24h30` past midnight).
- Detail = `git log origin/dev --author=chien.tm` inside gross span (CSV + open marker), per task `DP-XXXX: <short phrase>; …` (ID from subject+footer; no ticket → phrase), never per-commit.
- Chat = table only `Date,From,To,Total (hours),Detail`; file `~/Downloads/OT Log <Mon> <YYYY>_Chien Tran_Developer.csv` = prior months' layout (header block + total).
- Then ASK archive: CSV rows → `~/company/ot-auto-log-archive.csv`, intervals → `intervals-archive.csv`; open marker untouched; archived month's late-flushed row → skip.

## MR Review Feedback

Trigger: ONLY user's message says "code review" (pasted feedback).

1. Verify each finding first (superpowers:receiving-code-review) — no blind fixes.
2. Ownership (`git blame` / `git diff <base>...HEAD`, `<base>` = MR target, ask if unknown): not in user's own branch changes (incl. kept-ours) → do NOT edit, draft reply comment (ALWAYS English) to paste in MR. Own → continue.
3. Reject (suggestion wrong/introduces bug/current correct, OR low-value/over-engineering — const for semantically-fixed literal, one-use abstraction, etc.; worth vs cost per YAGNI/ponytail; real bug in rare case ≠ low-value → fix) → touch NO code (no logic, no comment, no commit) — ONLY raw-text English reply draft in chat, copy-paste block. Repeated rejected finding (match `Review score` commit body / earlier draft) → re-verify; still reject → report + resend draft AUTO (no ask), note repeat; reviewer right → normal fix flow.
4. Mechanical/peripheral (naming, types, style, small refactor, edge case keeping intended behavior) → fix (per Code Comments rule) + sibling sweep (Code Review rule), commit, push auto. Commit-gate denies once → self-resolve (touch marker per its instructions), retry, never stop to ask. Branch has `-test` counterpart → after push, propagate per Hotfix Flow.
5. Fix would change logic user just built (behavior, flow, business rules, API shape) → STOP, propose, wait.
6. Fix commit BODY embeds review sent — score verbatim (e.g. `Review score: 7/10`) + each finding one line (`- <finding>: fixed/rejected/skipped`). Subject conventional.
7. Report: fixed / rejected (draft only, no code) / skipped (why) / comment drafted / awaiting approval.
8. Anti-trôi-chat: pending drafts re-verified each turn — fix needed → fix+commit+push, drop; still reject → re-print verbatim EVERY report + latest findings, cycle.

## Terminal Title

`terminal-title.sh` (UserPromptSubmit + Stop) auto-sets tab title `<repo dir> - <branch>` (e.g. `diaflow-expo-2 - hotfix/DP-1234`) from cwd; nothing to do manually.

## Docs Sync After Logic/Rule Changes

Change alters logic/business rules/architecture/API contracts/conventions → update EXISTING doc (`docs/`, specs, standards) same task, before done. No new docs unless project requires. Refactor/visual tweak/bug fix, documented behavior unchanged → no update. Code contradicts doc → surface, no silent pick.

## Workflow Subagent Models

Workflow scripts: model per stage, no session-model inherit. Effort ALWAYS `high`, every stage/agent.

| Stage | model |
|---|---|
| Mechanical (extract/transform/dedup/label) | `haiku` |
| Content (drafting, finding, single-dimension review) | `sonnet` |
| Hard (adversarial verify, judge, synthesis; any review/verify agent) | `opus` |
