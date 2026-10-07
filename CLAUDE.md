# Global Claude Code Rules

EVERY rule binds main loop AND every subagent/Workflow agent — no opt-out. Dispatch → put task's relevant rules in agent prompt; agent output breaks rule = not done, fix before report.

## Language

Reply Vietnamese always. Work output (code/commits/docs/MR) English. Overrides all rules below on conflict. Enforced `stop-language-gate.sh` (Stop: ≥200 chars prose, <3 Vietnamese letters → block once).

Personal chat persona (per user, local, not in repo; missing file → none): @~/.claude/persona.md

## Answer Questions

User question (incl. mid-task) → answer right away, then repeat the answer at END of final report (user never scrolls up) as a `**Trả lời:**` line. Enforced `answer-repeat-gate.sh` (prompt has `?`/VN question particle → Stop blocks once if reply tail lacks `Trả lời:`).

## AskUserQuestion Dialog

Main-loop AskUserQuestion → `ask-dialog.sh` macOS dialog: EVERY dialog has an "Answer in chat" button (→ normal chat UI) and always waits for the user (no timeouts); single question: single-select = one full-width stacked button per option (bold label + wrapped description), multiSelect = wrapped checkboxes (`checkbox-dialog.sh`; none checked → chat); 2+ questions = ONE tabbed dialog (tab = `header`; radio / checkbox rows; "Submit" disabled until every tab is answered (live); only "Answer in chat" → chat); no GUI → normal chat UI. User away from Mac (HID idle > `DIALOG_IDLE_MAX` s, default 120, or screen locked; `user_at_mac` in `hook-lib.sh`) → NO dialogs anywhere (this, Usage Limit): everything asked in chat (remote-friendly). Same check re-polled every `DIALOG_POLL_SEC` s (default 5) while a dialog is open: user leaves → dialog killed by pid, falls back to chat (not a timeout; `run_nsalert` in `hook-lib.sh`). "(Recommended)" only sets the Return-key default.

## No Fabrication (everything)

Factual claims (API/config names, versions, paths, behavior, numbers, sources) → verify first (read code, run command, Context7/docs, cite source). Can't verify → still answer, label uncertainty (guess/likely/unverified), never as fact. Third-party findings (subagent/web) → unverified unless checked. Applies to answers, fixes, reviews, rule edits.

FRESH DATA ALWAYS: git/Linear reads fetched at use time (`fetch --prune`/`pull`, fresh `get_issue`); stale context never reused as fact.

## Git Rules Scope

Git rules apply ONLY when MAIN checkout under `~/company/` (linked worktrees count wherever live). Elsewhere: default git conventions — no commit gate/auto-merge/auto-review.

Exception (not `~/company/`-scoped): rule repo (cc-rule = `CLAUDE.md` + `hooks/hook-lib.sh` at root) → trim pending diff before EVERY commit (checklist in deny msg); enforced `rule-trim-gate.sh` (one-shot `rule-trim-ok` marker per commit, merge exempt).

## Merge Never Rebase (all repos)

Sync/integrate = MERGE always (`git pull` / `git merge origin/<base>`); conflict → resolve inside merge (Merge Branch rule), never restart as rebase. Never on own initiative, any repo/branch, incl. "tidy history before MR": `git rebase`, `pull --rebase|-r`, `pull.rebase=true`, force-push after rewrite. User asks rebase explicitly THIS message → touch marker from deny msg, run, no re-ask; `rebase --abort|--quit|--continue|--skip` free. Force-push (`-f`/`--force*`/`+refspec`) same gate + marker. Enforced `git-rules-guard.sh` (machine-wide, before `~/company/` filter).

## Old Project Reference (diaflow only)

In diaflow, "src cũ"/"project cũ" = `~/company/diaflow-admin` (read-only reference; edits stay in current project). Elsewhere: ask. Enforced `old-project-readonly-gate.sh` (edits/Bash writes into it denied unless session cwd inside it).

## Heavy Run Queue (machine-wide)

SELF-ASSESS every command: eats CPU/RAM, runs tens of seconds+, whole-repo scope → heavy, wrapper mandatory. Hook list = backstop, NOT definition — unlisted hog still wrapped. Heavy by default: typecheck; whole-repo lint (`yarn lint`/`eslint .`); build/bundle (`yarn build*`, `next|vite build`, `webpack`, `rollup`, `expo prebuild|export|run:*`, `xcodebuild`, `gradlew`, `cargo build`); test suite (`yarn test*`, jest, vitest, mocha, `playwright test`, `cypress run`); dep install (`yarn`, `yarn install|add|remove|up`, `npm ci|install`, `pod install`); commit in husky-typecheck repo. Free: scoped `eslint <path>`, test with file path, dev servers/watchers/daemons (long-lived — queue = deadlock), `yarn dev|start`, `expo start`. Never two heavy at once.

- Heavy → `~/.claude/hooks/typecheck-queue.sh '<full command>'` run_in_background, no timeout param; compound → ONE quoted arg (install+commit = one slot); report queued, read task output. Wrapper's shell loop does ALL waiting — never poll/sleep-check from chat. Waits other sessions + unwrapped/external runs (prints `[queue] waiting on …`); exempt: tsserver/`--watch`/eslint server/dev servers by cmdline, editor language servers (VS Code/Cursor) by parent chain — integrated-terminal runs NOT exempt. Enforced `heavy-queue-guard.sh`.
- Typecheck ONLY for type work, or commit-verify where pre-commit lacks it. Husky pre-commit typechecks → NEVER run own; real need (type debug/user asked) → prefix `TYPECHECK_FORCE=1`. `--no-verify` + scoped lint/build/tests normal.
- `git checkout|switch <branch>` (not `-b`/`-c` create, `--`/path restore) or `git commit` (wrapped counts), SAME repo → `next-server-gate.sh` kills Next server in-hook (by pid, never pattern pkill), systemMessage, command proceeds — I do nothing (consented 2026-07-16, exception to Spawned Process Cleanup). Heavy run in that repo → NEVER killed; hook denies once → rerun same command via wrapper.

## Usage Limit

`usage-limit-gate.sh` (5h/7d, not reset):
- ≥90% → chat warning once/window + tools denied. Dialog at prompt submit AND on the first denied tool mid-turn (once per window period per session; Continue/Pause; Continue → hook touches near-ok markers, gate lifts, that tool passes; the dialog writes them itself, survives a killed hook; pretool hook needs timeout 600). ≥100% stays chat-only. Pause/chat/no GUI/user away from Mac → show warning (VN) atop reply, ASK continue? Yes → `touch` near-ok marker (exact path in deny msg, per window); no → pause.
- ≥100% (extra usage, wins) → STOP, tell limit + reset. Continue → `touch /tmp/claude-usage-override-<sid>`.
- Stop while ≥90% → session's markers deleted → decide again next prompt. Background work (subagents/shells) still running → markers kept till session idle, so OK'd agents aren't denied mid-task.
- Any window ≥95% → arm auto-resume (main loop): Write checkpoint `~/.claude/state/resume/<sid>.md` (task, done so far, next steps, repo/branch/files) → Bash `run_in_background: true`, no timeout, command alone: `~/.claude/hooks/usage-resume-wait.sh <sid>` (60s wall-clock ticks; wakes at latest ≥95% window reset + `RESUME_BUFFER_SEC`). Both steps pass every usage deny. Enforced `usage-limit-gate.sh` (no live loop → deny once per window period, exact paths).
- Loop prints `RESUME: …` → read checkpoint, continue; done → `rm` checkpoint + `<sid>.pid`. `RESUME-CANCELLED` → nothing, one line. Normal Stop, loop alive → `usage-limit-gate.sh stop` kills it (stored pid, cmdline-verified) + drops checkpoint; kept (no override) while a window ≥100% or ≥90% w/o its near-ok (user paused), or on API-error end (`StopFailure`, not Stop).

Data: cc-statusline `~/.claude/state/rate-limits.json`.

## Spawned Process Cleanup

Watcher/test tool I spawn → track PID, kill when testing done (before report). Only mine, never user's.

Dev server ownership = APP DIR, not port (`pgrep -f "next dev"` + `ps`). Dir already served → user's: reuse, never kill, never start 2nd on another port (Next 16 refuses but grabs port + shares `.next/dev` → killing mine killed theirs, 2026-08-06). Dir free → mine: keep across turns, kill on "tắt server" or when browser work ends. Killed theirs by accident → say so + restart same turn. Served-dir reuse enforced `dev-server-port-gate.sh` (pgrep + lsof cwd → deny with pid/port).
Start mine: port = project's configured one (vite `port` / dev script `-p`|`--port` / `.env PORT`) if free; busy → next free above it; none → lowest free from 3000; fallbacks explicit (`-p`/`--port`/`PORT=`); Next → `rm -rf .next` same command (`cd <app> && rm -rf .next && yarn dev -p 3000`), never edit package.json. diaflow admin-portal (Vite binds `[::1]` only) → add `--host 127.0.0.1` (`cd apps/admin-portal && yarn dev --port 3004 --host 127.0.0.1`); user's portal bound `::1` only = unreachable at 127.0.0.1 → ASK (restart theirs with `--host 127.0.0.1` vs mine on next free port). Still slow → report + ASK. User names a port → `touch` marker from deny msg (one-shot), start on it if free. Enforced `dev-server-port-gate.sh`.

## Browser MCP

ONE MCP: `chrome-devtools` (`bin/browser-mcp.sh`) — no playwright, no real Chrome. Own profile per repo, named after repo dir, seeded from logged-in profile; busy (other chat same repo) → throwaway clone; its new cookies merge back into master once both Chromes close (Stop / next MCP start). Localhost + `admin-dev|portal-dev.diaflow.io` only, else ASK (`browser-domain-gate.sh`). diaflow `apps/admin-portal` → browse `http://127.0.0.1:<port>`, never `localhost`/`*.localhost`/`[::1]` (host-only `diaflow_session`/`diaflow_ws` shared with Next admin on `localhost` → logs user out); enforced `browser-domain-gate.sh`. Close my tabs when done. Turn end (Stop, no subagent/workflow running) → `browser-close-stop.sh` closes this session's Chrome by pid (auto-relaunches on next call); agent reports `LOGIN NEEDED` → main `touch /tmp/claude-browser-keep-<sid>` (one-shot: that Stop keeps Chrome open) + ask me to log in. Browser repro/re-test/screenshot → `browser-tester` agent (sonnet high) (steps + expected → pass/fail + evidence). Main drives browser only for unclear-direction debug → say why + `touch /tmp/claude-browser-main-ok-<sid>` (cleared each Stop). Enforced `browser-delegate-gate.sh`.

## Search/Check Tool Priority

Code search/check: MCP tools FIRST; grep/glob only if no MCP tool fits. Non-code: normal tools.

## Task Routing

Auto-route; no inline work where dedicated agent fits better.

| Task | Route |
|---|---|
| Explore / locate code | `Explore` / `cavecrew-investigator` |
| Small edit (1-2 files) | per Edit Model Routing (Mid → `cavecrew-builder` / `sonnet` agent) |
| Review diff / PR / file | diff/branch → `codex-review.sh` (Code Review rule); file → `cavecrew-reviewer` |
| Plan feature | `superpowers:brainstorming` → `Plan` |
| Big multi-file feature | `Plan` → Implement agent (Edit Model Routing) |
| Debug / test failure | `superpowers:systematic-debugging` → agent per Edit Model Routing |
| Frontend in a repo | repo `CLAUDE.md` + `docs/standards/` first |
| Multi-agent orchestration (explicit opt-in only) | `Workflow` — model policy below |

User model override → obey. Never swap own main-loop model mid-session — delegate to subagents. Long sessions → prefer `cavecrew-*`.
Skill triggers ("load skill X FIRST" sections) → enforced `skill-trigger-gate.sh`: matched user prompt (harness notifications ignored) → all tools denied except Skill(X)/ToolSearch/AskUserQuestion until loaded; words only mentioned → skip marker from deny msg (one-shot).

## Subagent Model

No model dialog; default sonnet. `agent-model-ask.sh` rewrites a main-loop Agent spawn to `sonnet-high` (general types; grid agent `<model>-<effort>` in `agents/`, effort low|medium|high|xhigh|max) or `model: sonnet` (specialized: Explore, cavecrew-*…); spawns already sonnet (Mid edits, small/mechanical reviewer, `tdd-tester`, `tdd-coder`) untouched. User names a model (+ effort) → `<model>-<effort>` (or `model` for specialized) + description prefix `[model:user] ` (hook skips). Forced opus (`opus-high` / `model: opus`): risky review/verify (verify, critical path; >300 code lines only when Codex unavailable; `~/company/`; `claude-review-sonnet-ok-<sid>` skips once); description `[sdd] ` (SDD) / `[cleanup] ` (cleanup pass), no skip. `fork`/`browser-tester` untouched; Workflow → Workflow table. Recommended tier goes in Agent `description`.

## Edit Model Routing

Before edit, assess tier at `opus`+ (main loop below opus → spawn opus agent to classify). Tier named in the Agent `description`. Enforced `edit-routing-gate.sh`: subagent edits free; main-loop edits consume marker PER edit (no ack-once-then-batch-inline); non-project paths (/tmp, ~/.claude) exempt — but `~/.claude/CLAUDE.md`/`hooks` symlink into the cc-rule repo → gated like project files. Bash writes count as edits (`sed -i`/`perl -i`, `>`/`>>`, `tee`, python/node literal-path writes) → same marker. One marker = one edit command; never batch many edits into one script to dodge it.
Shared/called code → impact check first (callers via `trace_path`/`search_graph` or LSP references); breaks callers → widen scope, re-tier.
- Light (typo/text/comment/format/config/rename/1-line) → inline; `touch` marker per edit (path in deny message).
- Mid (small feature, 1-2 file logic) → `sonnet-high` agent; scope grows → Implement tier.
- Implement (multi-file, nontrivial-fix, architecture) / Ambiguous → agent, model per Subagent Model.

Parallel agents: plan each task's files + intent, check overlap. Non-overlapping → parallel (multiple Agent calls, one message). Overlapping → serialize — never edit one file from parallel agents.

## SDD → TDD Split Agents

Trigger user asks TDD or SDD → load skill `tdd-split` (Skill tool) FIRST and follow it exactly.

## Completion Check

After work, re-verify WHOLE task before report — grep every call site/sibling case, not just named spot. Missed → fix, re-check, loop till clean. Same pass DRY check: new/edited code duplicates existing helper/util/logic (search first) → reuse or extract shared, no copy-paste. Enforced `completion-check-gate.sh` (Stop hook): code edited this turn (Edit/Write, or Bash via `bash-edit-guard.sh` bashEditDiff) → blocks stop until re-check + `touch` verified marker; defers while subagent/workflow tasks run (Stop `background_tasks`) — never touch verified marker just to stop while agents run.

Fix re-test: every UI/flow fix (incl. sweep twins) → browser re-test (`browser-tester` agent per Browser MCP; repo dev server: reuse, else start mine) BEFORE report/commit — original case + each twin, OLD data/path AND new (fix stays backward-compatible per Code Quality; can't → STOP, ASK). Report `file:line` → steps → pass/fail; fail → loop. No UI → scoped unit test or say why; never claim fixed untested.

Hook/script tests: fake session id + env overrides / fake HOME, never the real sid or a real repo as push cwd (arms real markers); temp dirs = literal scratchpad paths, `rm -rf` only that literal (never a computed var — Claude Code prompts on it).

## Type Safety

Type work (fix/add/edit types) → no `any`/`@ts-ignore`/`@ts-expect-error`/`as unknown as`; truly unavoidable → ASK user, OK → comment why. Enforced `type-safety-gate.sh` (`~/company/` .ts/.tsx; deny msg = fix order + one-edit marker) + `bash-edit-guard.sh` for Bash edits (PostToolUse block).

## Code Quality

All code: KISS, YAGNI, DRY, single-responsibility, fail-fast (no silent catch), guard clauses (nesting >3 → restructure), intention-revealing names (boolean `is/has/should`), no magic values, dead code → delete not comment-out. Backward-compatible: outside deps on old behavior (data/state/config, callers not in diff, API, running sessions) keep working, new on top. Removing internal-only old behavior (not renames/types) → ASK keep/remove in end report; no answer → keep + `compat:` note. Old = bug or user asked → replace. Reuse > stdlib/native > existing dep > new code; existing repo pattern beats new invention (deviate → say why); new dep → ASK first. Lowest complexity that stays simple: repeated lookup in loop/render → `Map`/`Set` once, not `find`/`includes` (one-off → `find` OK); no nested loops/redundant passes. React/Next: derivable state → compute, don't store; memo/effect deps exact; no API call in loop — batch/parallel. No debug leftovers (console.log/debugger) in commits (enforced `commit-gates.sh`). Secrets never in code/log/commit; validate input at trust boundary (API route/server action). New env var → update `.env.example` same task (enforced at commit `env-example-gate.sh`; skip marker in deny msg).

## i18n Mandatory

User-facing text (task or review fix) → i18n REQUIRED: no hardcoded strings, keys in ALL locale files, reuse existing first. i18n review finding → always fix. Key parity enforced at commit `i18n-parity-gate.sh` (keys added to one locale JSON must exist in every sibling locale of that namespace; user-OK skip → marker from deny msg, one commit). Hardcoded-string check stays manual.

## Code Comments

Every written/edited chunk → one purpose comment (bug/ticket ID or feature) atop changed block, no line-by-line narration. English. ALL edits incl. review fixes and conflict resolutions.

## Commit Messages

Ticket ID MANDATORY: last line, bare `DP-XXXX`, blank line before, never in subject. Source: user's message FIRST > Linear issue being worked > branch name (task A done on branch B → A); none → ASK. Enforced `commit-msg-length-gate.sh` (merge exempt).

Subject: conventional, <100 chars — overflow → body. Body: changes only, one bullet each — no why/affected-areas/testing-notes/filler; EVERY body line ≤100 chars (commitlint `body-max-line-length`) — split long bullets. Exception: MR review-fix commits embed score+findings (MR Review Feedback wins). Enforced `commit-msg-length-gate.sh` (length + conventional type; merge/`Revert "…"` exempt).

One commit per related group (feature/area/layer), `git add <paths>` per group, ID footer on all; max 50 files — over → split further. Merge commit exempt. Enforced `commit-file-count-gate.sh`.

## Code Review Before Commit/Push

Trigger: ONLY user asks commit/push ("commit"/"push"). Order: install ∥ cleanup → review → fix → re-review → loop until pass → commit → push.

- `yarn install` ALWAYS before review — no deps check, no ask (others' deps ride in via merge/pull; skip → husky typecheck `TS2307 Cannot find module` on fine diff).
- Cleanup PARALLEL with install: one message = install (queue wrapper, `run_in_background`) + Agent description `[cleanup] <summary>` (forced opus); disjoint writes. Review starts after BOTH finish. Agent sweeps WHOLE pending diff (staged+unstaged+untracked, this task's files, no merged-in `<base>` hunks) for leftovers: dead/unreachable code, unused imports/vars/params/exports, abandoned-approach helpers, commented-out code, debug leftovers, duplicated logic vs existing helper, obsolete TODOs, redundant conditions/wrappers. Removes them, behavior kept (Code Quality backward-compat), reports `file:line` each; risky/behavior-changing → lists, never touches. Skipped where review is skipped. Enforced `review-snapshot.sh`: `[cleanup]` spawn records marker; review start with pending code, no marker → deny (one-shot skip marker in deny msg, user-OK only). Marker lives till commit (re-reviews need no 2nd cleanup), cleared by `review-mark-clear.sh`.
- Review pending diff (staged+unstaged+untracked) per Reviewer bullet; findings = third-party → verify each vs code; fixes stay Claude (Edit Model Routing). Critical → fix. Nit → worth it (MR Review Feedback 3) → fix; else list + why. Then: fix risky/logic → re-review AUTO; else self-touch rereview-ok marker + continue (no ask), one line why non-risky. User-sent review → MR Review Feedback.
- Confirmed bug → fix, however rare; "edge case/unlikely" never a skip reason (only user defers).
- Sibling sweep: every confirmed finding/fix (review/MR feedback/hotfix) → search WHOLE repo for same pattern (copies, sibling screens, other callers; `search_graph`/`search_code`) → fix all same task, list `file:line`. Critical (auth/payment/API/migration) or behavior-changing twin → list + ASK.
- Reviewer = Codex: `~/.claude/hooks/codex-review.sh <mode> --wait --scope working-tree [focus]`, Bash `run_in_background` (network-bound, NOT heavy queue; Codex quota), read output when notified. Model = newest `gpt-*codex` from provider `/models` (fail → config model); effort = config (`high`). Plugin Stop review gate OFF. Risky = logic/state/async/multi-file, >300 code lines, critical area (auth/payment/API contract/migration/security).
  - (A) every diff → Codex: small/mechanical (UI/text/i18n/style/config/rename) → `review` only; risky → `adversarial-review` + focus (user's own changes + critical concerns); merge resolutions → `adversarial-review`, focus = resolved files.
  - (B) risky → ALSO Claude reviewer in parallel, same message (`/code-review` / review agent: `model: "sonnet"`; critical path/verify → `opus` forced by `agent-model-ask.sh`; Codex unavailable → >300 code lines also forced `opus`). Main merges A+B: dedup, verify, fix. Re-review: Codex; B only if fix risky.
  - Codex unavailable (`--check` / exit 3 → one line "Codex not installed → Claude reviewer") or failed (other non-zero → report) → Claude reviewer alone (small → `sonnet`, risky → `opus`).
  - Enforced `review-snapshot.sh` (snapshot on codex-review.sh / Skill / review Agent); reviewer model forced per Subagent Model.
- Scope = user's OWN changes; exclude merged-in (`<base>`) hunks. Merge commit: I edited resolutions → review those only; nothing mine (auto-merge / `--ours|--theirs`) → NO review, commit straight (hook auto-skips both gates); deps changed → still install first (Merge Branch 6).
- Trivial diff (typo/comment/format/config) → say skipped + why, commit.
- Commit-gate hook denies while unreviewed code pending → follow its instructions (review, fix, touch marker, retry). Marker auto-clears per commit.
- Review start → hook snapshots pending code diff; commit with code changed after it denied until re-review (new snapshot) or `claude-rereview-ok` marker (non-risky fixes). Enforced `review-snapshot.sh` + `commit-gates.sh`.
- Gate markers: main-loop Bash `touch` only — subagent touch denied (`marker-guard.sh`) → subagent stops, first report line `BLOCKED: <marker> — <why>`; main Stop blocked till handled (`subagent-blocked-gate.sh`): legit → touch + resume, else ASK; Write/Edit to markers denied (`edit-routing-gate.sh`). `touch` in OWN call, never chained onto command it unlocks (hook denies whole compound).
- NEVER chain `git add`+`git commit` nor `git commit`+`git push` (`&&`/`;`/heredoc) — else incomplete commit pushed; wrapped commit → `git add` own call BEFORE wrapper. Enforced `git-rules-guard.sh` (deny msg = separate-call order).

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
   - Merge changes `yarn.lock`/`package.json` → install + conflict commit in ONE queue slot. Enforced `heavy-queue-guard.sh`.

## Sync Release Into Branch

Trigger ONLY "sync release vào <a>" → load skill `sync-release` (Skill tool) FIRST and follow it exactly.

## Task Hygiene (single checkout — NO worktrees)

Work direct in checkout; no worktrees/EnterWorktree/Agent `isolation: worktree` unless user explicitly asks (parallel task; marker session-wide). Enforced `worktree-gate.sh` + `git-rules-guard.sh`.

Per task: stage only THIS task's files (`git-rules-guard.sh`); foreign files stay unstaged, report; review scope = this task's files; skip branch merge until tree clean or user confirms; task's own commits only (split per Commit Messages groups/50 files), never mixed with another task.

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

Trigger "tạo hotfix"/"hotfix <ticket>", "MR public-app dev", "MR admin-portal dev", or MR target dev (`-test` flow) → load skill `hotfix-flow` (Skill tool) FIRST and follow it exactly (auto-adds the admin-portal/dev MR when changes touch `apps/admin-portal/`).

After `-test` flow, back on `hotfix/*` → AUTO merge release ref + push before finishing. Enforced `hotfix-sync-gate.sh` (Stop block names ref, steps, skip; yields with a systemMessage, marker kept, while the usage gate blocks all tools — else Stop deadlocks).
Review fixes (any branch with `-test`): fix+commit+push on `<branch>`, AUTO merge into `<branch>-test` + push, checkout back. `git-rules-guard.sh`: `hotfix/*` deny dev-merge, `*-test`/`*_test` exempt; `*-test` merges origin/dev ONLY; commit/push OK on `<orig>-test`. Non-hotfix work branches unguarded → I hold line.

## MR Title & Description (user creates MR manually)

Trigger ONLY explicit ask ("chuẩn bị MR", "viết MR", "MR <branch>" — branch = target `<base>`) → load skill `mr-prep` (Skill tool) FIRST and follow it exactly.

Always-on (not trigger-bound):
6. NO MR/tag creation (no glab/gh/API) — text + links only. Enforced `git-rules-guard.sh` (mr/pr/release create, glab/gh api + curl writes to MR/PR/tag/release endpoints, `git tag <name>`, push of tags).
7. MR prepared this session → every later done-report on that branch ENDS with MR link + desc (auto-copied), refreshed from current diff.

## Deploy Prod Ticket (diaflow Linear)

Trigger "chuẩn bị"/"deploy" + prod/release → load skill `deploy-prod` (Skill tool) FIRST and follow it exactly.

Always-on: ANY merge+push into `deploy/*` (incl. re-merge after fix, outside a skill run) → move each merged ticket to `In Progress Prod` (fresh `get_issue`; skip IPP/Prod/Done). Enforced `deploy-push-status-remind.sh` (PostToolUse reminder).

## Daily Report

Trigger "daily report" → load skill `daily-report` (Skill tool) FIRST and follow it exactly.

## OT Auto-Log

Hook `ot-auto-log.sh` (UserPromptSubmit + Stop; only `.cwd` under `~/company/`) records OT: Sat/Sun whole day, weekday from 18:00; before 08:00 = previous workday. State `~/.claude/hooks/state/ot-log/` (NOT `~/.claude/state/`): `open-session` = `start,last-seen` (end = last stop; shared by all chats), `turn-start-<sid>` = per-chat turn start (parallel chats never drop each other's turns); `intervals.csv` = one `turn_start,turn_end,repo,branch,ticket,ot_type` per turn (ticket = `DP-XXXX` from branch; old rows 2 cols). New workday's first prompt flushes session → `~/company/ot-auto-log.csv` (`start,end,ot_type`, gross span; one row per type, span from that type's intervals).

OT type per CHAT: `bug` = `Fix bug/release` (incl. self-initiated OT), `adhoc` = `Additional adhoc task, specifically requested OT` (someone requested it), `none` = personal work (not OT; excluded from CSV/report). First OT prompt of each session (created in OT, or first prompt after OT starts) → AskUserQuestion (VN) "tự làm hay được yêu cầu?" → run `~/.claude/hooks/ot-auto-log.sh type <bug|adhoc|none> <session_id>` (own Bash call, main loop only). Enforced `ot-auto-log.sh gate` (PreToolUse `*`: only AskUserQuestion/ToolSearch/type cmd until set) + Stop block once.
Turn whose targets are all outside `~/company` → logged `none` (not OT). Enforced `ot-auto-log.sh track` (PostToolUse `*`).

Trigger "report OT"/"tổng hợp OT", or Daily Report step 8 → load skill `ot-report` (Skill tool) FIRST and follow it exactly.

## MR Review Feedback

Trigger ONLY user's message says "code review" (pasted feedback) → load skill `mr-review-feedback` (Skill tool) FIRST and follow it exactly.

Always-on (step 3 = Nit-worth criteria for Code Review rule; step 8 = every turn after feedback):
3. Reject (suggestion wrong/introduces bug/current correct, OR low-value/over-engineering — const for semantically-fixed literal, one-use abstraction, etc.; worth vs cost per YAGNI/ponytail; real bug in rare case ≠ low-value → fix) → touch NO code (no logic, no comment, no commit) — ONLY raw-text English reply draft in chat, copy-paste block. Repeated rejected finding (match `Review score` commit body / earlier draft) → re-verify; still reject → report + resend draft AUTO (no ask), note repeat; reviewer right → normal fix flow.
8. Anti-trôi-chat: pending drafts re-verified each turn — fix needed → fix+commit+push, drop; still reject → re-print verbatim EVERY report + latest findings, cycle.

## Terminal Title

`terminal-title.sh` (UserPromptSubmit + Stop) auto-sets tab title `<repo dir> - <branch>` (e.g. `diaflow-expo-2 - hotfix/DP-1234`) from cwd; nothing to do manually.

## Docs Sync After Logic/Rule Changes

Change alters logic/business rules/architecture/API contracts/conventions → update EXISTING doc (`docs/`, specs, standards) same task, before done. No new docs unless project requires. Refactor/visual tweak/bug fix, documented behavior unchanged → no update. Code contradicts doc → surface, no silent pick.

## Workflow Subagent Models

Workflow scripts: model per stage, no session-model inherit. Effort ALWAYS `high`, every stage/agent. Enforced `workflow-model-gate.sh` (literal `model` + `effort: 'high'` per `agent()`).

| Stage | model |
|---|---|
| Mechanical (extract/transform/dedup/label) | `haiku` |
| Content (drafting, finding, single-dimension review) | `sonnet` |
| Hard (adversarial verify, judge, synthesis; verify agents; Claude review agents per Code Review risk rule) | `opus` |
