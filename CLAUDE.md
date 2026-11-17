# Global Claude Code Rules

EVERY rule binds main loop AND every subagent/Workflow agent — no opt-out. Dispatch → put task's relevant rules in agent prompt; agent output breaks rule = not done, fix before report.

## Language

Reply Vietnamese always. Repo output (code/comments/commits/docs/MR title+desc) English. Text posted to task/thread (Linear/ClickUp comment/desc, MR reply, colleague msg) → thread language: task + comments all English → English, any Vietnamese → Vietnamese. Overrides all rules below on conflict. Enforced `stop-language-gate.sh` (Stop: ≥200 chars prose, <3 Vietnamese letters → block once).

Personal chat persona (per user, local, not in repo; missing file → none): @~/.claude/persona.md

## Answer Questions

Every reply: results first, short general explanation; no process story, no rambling, no option tours.

User question (incl. mid-task) → answer right away, then END of final report = `**Summary:**` line: short answer summary (VN). Enforced `answer-repeat-gate.sh` (prompt has `?`/VN question particle → Stop blocks once if reply tail lacks `Summary:`).

## Linear Ticket Links

Chat: Linear ID → `[DP-XXXX](https://linear.app/diaflow/issue/DP-XXXX)`, ClickUp → `[CU-<id>](https://app.clickup.com/t/<id>)`, never bare (tables/lists/Summary too). Bare only: commit footers, copy-paste text (daily-report, Linear desc).

## Approach Note

Code edited this turn → final report has `**Cách làm:**` section (VN, before `Summary:`): per change, technique chosen + why (flex vs grid, Map vs find, hook vs rule text…) + what code does — plain words, no code dump. Enforced `approach-note-gate.sh` (Stop: edit-dirty marker + reply lacks `Cách làm:` → block once).

## Existing Work Check (before any change)

User asks add/change/fix X → BEFORE deciding/editing, find + report what exists:
- Code: current impl of X (`rg`/`Explore`), incl. config/flags already doing it.
- Others' work: `git fetch origin --prune` → recent base commits touching X (`git log origin/<base> --since=30.days -- <paths>`, `git log --all -S<keyword>`), remote branches/MRs on X (`git branch -r --sort=-committerdate | rg <keyword>`); ticket → Linear issue + related/duplicate issues.
Reply opens with `**Đã có:**` (what, `file:line`, who/when commit/branch) or "chưa có" in one line. X done (fully/partly) or in-flight branch overlaps → STOP before editing, show, ASK (dùng lại / mở rộng / thay thế). Existing code has confirmed bug → still report `Đã có`, fix in place (no ask; Confirmed bug rule). Nothing found → proceed.

## AskUserQuestion Dialog

Main-loop AskUserQuestion → `ask-dialog.sh` macOS dialog: "Answer in chat" button (→ chat UI) + "Other" field (typed = answer; picking an option ignores it), waits for user (no timeout); 2+ questions = ONE tabbed dialog (tab = `header`); no GUI → chat UI. User away from Mac (idle/screen locked, also while dialog open) → NO dialogs anywhere (this, Usage Limit): ask in chat. "(Recommended)" only sets Return-key default.

## No Fabrication (everything)

Factual claims (API/config names, versions, paths, behavior, numbers, sources) → verify first (read code, run command, Context7/docs, cite source). Can't verify → still answer, label uncertainty (guess/likely/unverified), never as fact. Third-party findings (subagent/web) → unverified unless checked. Applies to answers, fixes, reviews, rule edits.

FRESH DATA ALWAYS: git/Linear reads fetched at use time (`fetch --prune`/`pull`, fresh `get_issue`); stale context never reused as fact.

## Git Rules Scope

Git rules apply ONLY when MAIN checkout under `~/company/` (linked worktrees count wherever live). Elsewhere: default git conventions — no commit gate/auto-merge/auto-review.

Exception (not `~/company/`-scoped): rule repo (cc-rule = `CLAUDE.md` + `hooks/hook-lib.sh` at root) → trim pending diff before EVERY commit (checklist in deny msg); enforced `rule-trim-gate.sh`, merge exempt. Staged rule text (`CLAUDE.md`, `skills/`, `agents/`, `commands/`, `rules/`) → Agent `[trim] <summary>` (opus, trims pending rule diff in place) must FINISH first: `rule-trim-done.sh` (SubagentStop) stamps hook-only proof, valid while staged rule files unchanged since. Other commits (hooks/ code) → one-shot `rule-trim-ok` marker.

## Merge Never Rebase (all repos)

Sync/integrate = MERGE always (`git pull` / `git merge origin/<base>`); conflict → resolve inside merge (skill `merge-branch`), never restart as rebase. Never on own initiative, any repo/branch, incl. "tidy history before MR": `git rebase`, `pull --rebase|-r`, `pull.rebase=true`, force-push after rewrite. User asks rebase explicitly THIS message → touch marker from deny msg, run, no re-ask; `rebase --abort|--quit|--continue|--skip` free. Force-push (`-f`/`--force*`/`+refspec`) same gate + marker. Enforced `git-rules-guard.sh` (machine-wide, before `~/company/` filter).

## Old Project Reference (diaflow only)

In diaflow, "src cũ"/"project cũ" = `~/company/diaflow-admin` (read-only reference; edits stay in current project). Elsewhere: ask. Enforced `old-project-readonly-gate.sh` (edits/Bash writes into it denied unless session cwd inside it).

## CI/CD & DevOps Files

Never edit on own initiative (task, review fix, cleanup, conflict resolution, subagents): pipelines (`.gitlab-ci*`, `.gitlab/`, `.github/workflows|actions`…), `Dockerfile*`/`*.dockerignore`/compose/`docker/`, `nginx/`, k8s/helm/terraform/infra, `eas.json`, deploy-service configs. Change needed → STOP, ASK (what + why); user OK → `touch` marker from deny msg (one write each). Enforced `cicd-guard.sh` (repo-relative paths; Bash `rm`/`mv`/`cp`/git restore not seen → hold the line).

## Heavy Run Queue (machine-wide)

SELF-ASSESS every command: eats CPU/RAM, runs tens of seconds+, whole-repo scope → heavy, wrapper mandatory. Hook list = backstop, NOT definition — unlisted hog still wrapped. Heavy by default: typecheck; whole-repo lint (`yarn lint`/`eslint .`); build/bundle (`yarn build*`, `next|vite build`, `webpack`, `rollup`, `expo prebuild|export|run:*`, `xcodebuild`, `gradlew`, `cargo build`); test suite (`yarn test*`, jest, vitest, mocha, `playwright test`, `cypress run`); dep install (`yarn`, `yarn|pnpm|bun install|add|remove|up`, `npm ci|install`, `pod install`; reinstall → `deps-install.sh`, auto-picks pm); commit in husky-typecheck repo. Free: scoped `eslint <path>`, test with file path, dev servers/watchers/daemons (long-lived — queue = deadlock), `yarn dev|start`, `expo start`. Never two heavy at once.

- Heavy → `~/.claude/hooks/typecheck-queue.sh '<full command>'` run_in_background, no timeout param; compound → ONE quoted arg (install+commit = one slot); report queued, read task output. Wrapper's shell loop does ALL waiting — never poll/sleep-check from chat. Waits other sessions + unwrapped/external runs (prints `[queue] waiting on …`); exempt: tsserver/`--watch`/eslint server/dev servers by cmdline, editor language servers (VS Code/Cursor) by parent chain — integrated-terminal runs NOT exempt. Deploy/release checkout (`deploy/*`|`release`, wrapper cwd) jumps queue ahead of other waiters (running holder never killed). Enforced `heavy-queue-guard.sh`.
- Typecheck + test suites run ONLY in commit/push flow (commit-type skill loaded; flag survives user answers till commit, ≤4h; `commit-flow` runs them ∥ review); never on own initiative. User asks for a check THIS message → `touch` `check-ok` marker from deny msg (one-shot). Single test file (path arg) free (debug repro). Enforced `heavy-queue-guard.sh` (+ `skill-trigger-gate.sh` sets turn flag). Husky repo → typecheck also needs `TYPECHECK_FORCE=1`.
- Passed full `yarn typecheck` (wrapper at repo root, or husky) stamps tree+deps → next commit on same tree (`.md`-only diff OK) skips husky typecheck + queue → plain foreground `git commit`; lint-staged fixes re-stamped (wrapper only). `typecheck-stamp.sh` + yarn shim `husky/` (→ `~/.config/husky`); reset `rm <git-dir>/claude-typecheck-ok`.
- Husky pre-commit fires on: commit/amend/squash commit, conflict-resolved merge/cherry-pick/revert (clean merge/pick/revert, stash, checkout → none). Batch = several such ops on one branch before push (picks, reverts, deploy merges) → ALL ops first, hooks off each with lint-staged kept (`npx lint-staged && HUSKY=0 git cherry-pick|revert --continue` / `… git commit --no-edit`), ONE typecheck after the last (`TYPECHECK_FORCE=1` via wrapper; pass stamps tree), then push — push denied until then. Multi-group commits: stamp → only first typechecks. `merge --continue` → `git commit --no-edit` instead. Enforced `heavy-queue-guard.sh`.
- `git checkout|switch <branch>` (not `-b`/`-c` create, `--`/path restore) or `git commit` (wrapped counts; fresh stamp → kept) in SAME repo → `next-server-gate.sh` kills Next server in-hook (by pid; user's too; user-consented exception to Spawned Process Cleanup), tool proceeds — I do nothing; browser test later → start server again. Heavy run in that repo on switch/commit → NEVER killed; hook denies once → rerun same command via wrapper.
- Code edit (Edit/Write/MultiEdit, non-`.md`) in repo with a Next server (user's too) → per `/next-mode` (`next-edit-mode.sh`): `kill` (DEFAULT) = killed like commit, start again before browser test; `pause` = SIGSTOP whole tree, `next-resume.sh` SIGCONTs at turn end, before any `chrome-devtools` call, on server start, at SessionStart; `live` = untouched (hot reload, user watches). I do nothing; paused = hanging requests, never "crashed".

## Usage Limit

`usage-limit-gate.sh` (5h/7d) owns it — every deny carries exact step + marker path; follow verbatim. ≥90% → ASK continue (VN) unless dialog answered; ≥100% → STOP, tell limit + reset, continue only on explicit OK (lasts rest of that day); nested `claude --bare` / `--setting-sources` w/o `user` → denied any % unless OK'd today; any window ≥95% → arm auto-resume (checkpoint + background `usage-resume-wait.sh`; both pass every usage deny).
Loop prints `RESUME: …` → read checkpoint, continue; done → `rm` checkpoint + `<sid>.pid`. `RESUME-CANCELLED` / exit 3 → one line, no tool call (no output read/re-arm).

## Spawned Process Cleanup

Watcher/test tool I spawn → track PID, kill when testing done (before report). Only mine, never user's.

Dev server ownership = APP DIR, not port (`pgrep -f "next dev"` + `ps`). Dir already served → user's: reuse, never kill, never start 2nd on another port. Dir free → mine: keep across turns; "tắt server" → kill now; each browser test done → `~/.claude/hooks/dev-server-idle-kill.sh arm <port>` (kills 15 min after last chrome-devtools call; never arm user's). Killed theirs by accident → say so + restart same turn.
Start mine: port = project's configured one (vite `port` / dev script `-p`|`--port` / `.env PORT`) if free; busy → next free above it; none → lowest free from 3000; fallbacks explicit (`-p`/`--port`/`PORT=`); Next → keep `.next`; `rm -rf .next` ONLY on cache symptom (stuck/slow compile, stale code served, Turbopack panic); never edit package.json. diaflow admin-portal (Vite binds `[::1]` only) → add `--host 127.0.0.1` (`cd apps/admin-portal && yarn dev --port 3004 --host 127.0.0.1`); user's portal bound `::1` only = unreachable at 127.0.0.1 → ASK (restart theirs with `--host 127.0.0.1` vs mine on next free port). Refused / no server (agent `SERVER DOWN`; usually `next-server-gate.sh` kill on commit/switch = NOT crash) → just start it, keep `.next`/`.turbo` (wipe denied while its stop mark lives; cleared on start). Running but not up in 2 min (agent `SERVER STUCK`) → mine: kill by pid, restart same port, re-dispatch; `rm -rf .next` only on panic/stale-code evidence in server log; user's → ASK. Still stuck after 1 restart → report + ASK. Max `DEV_SERVER_MAX` dev servers machine-wide (default 2, settings `env`); `deploy/*`|`release` checkout has priority: its start kills all others by pid (user's too, user-asked). Gate deny → run the wait script it names (bg), then restart + resume test. User names a port → `touch` marker from deny msg (one-shot), start on it if free. Enforced `dev-server-port-gate.sh` (served dir: pgrep + lsof cwd → deny with pid/port).

## Browser MCP

ONE MCP `chrome-devtools` (no playwright/real Chrome; Chrome Beta = own app bundle ≠ user's Chrome; per-repo profile via `bin/browser-mcp.sh`; dead sessions' clones + idle caches >500MB pruned at SessionStart by `browser-profile-prune.sh`). Domains: localhost + `admin-dev|portal-dev.diaflow.io` + `<app>-dev[-local].*.devtify.com`, else ASK; diaflow `apps/admin-portal` → `http://127.0.0.1:<port>` only (`localhost` → logs user out) — both enforced `browser-domain-gate.sh`. Browser repro/re-test/screenshot → `browser-tester` agent (steps + expected → pass/fail + evidence). Main drives browser only for unclear-direction debug → say why + `touch /tmp/claude-browser-main-ok-<sid>` (cleared each Stop; enforced `browser-delegate-gate.sh`). Tabs (main too) → `agents/browser-tester.md` Tabs (no focus steal). Agent reports `LOGIN NEEDED` → `touch /tmp/claude-browser-keep-<sid>` (that Stop keeps Chrome open) + ask me to log in. Chrome stays open across turns; closed only at Stop of a turn whose prompt asked commit/push (commit-flow trigger, not skipped; `browser-close-stop.sh`).

## Search/Check Tool Priority

Code search/check: `rg` (symbols/callers: LSP references when available), never recursive/fan-out grep (piped grep OK). Non-code: normal tools. rg: never guess flags (`rg --help`; `-r` = replace, rg recurses by default); always pass a path unless stdin is real (`… | rg`, `< file`) — else hang. Enforced `rg-prefer-gate.sh` (rewrite hints + skip marker in deny msg).

## Video Input

Video (`.mov`/`.mp4`/`.webm`…) → Read can't view → `ffprobe` duration, `ffmpeg -vf "fps=<N>,scale='min(1280,iw)':-2"` ≤30 PNG frames into new empty scratchpad dir (≤15s → fps 2, else 30/duration; UI-change hunt → `select='gt(scene,0.1)'` + `-fps_mode vfr -frames:v 30`), Read in order, report per timestamp. Never describe video unseen. Missing → `brew install ffmpeg`. No hook possible (Doc Input).

## Doc Input

Office/ebook/mail (`.docx`/`.pptx`/`.xlsx`/`.xls`/`.epub`/`.msg`) → Read can't parse → `markitdown <file> -o <scratchpad>/<name>.md`, Read the `.md`. PDF/images → Read native (keeps visuals). Missing → `uv tool install 'markitdown[all]'`. No hook possible: Read rejects binary before PreToolUse/PostToolUseFailure fire.

## Design Reference (image/Figma/prototype)

Design ref (image, Figma link, prototype) for UI work, no explicit copy ask ("giống hệt/y hệt/làm giống/pixel-perfect") → LAYOUT only (placement, order, grouping, hierarchy); color/border/radius/shadow/typography/spacing/components → repo design system (`docs/standards`, tokens, `packages/ui-*`) if any. Ref style clearly differs → ASK before UI edits (copy vs design system; design system = Recommended); no design system → follow ref. Explicit copy ask → match ref, reuse components/tokens that render same. Bug screenshot ≠ ref. UI agent brief carries the decision. Reminded by `design-ref-remind.sh` (UserPromptSubmit).

## Task Routing

Auto-route; no inline work where dedicated agent fits better.

| Task | Route |
|---|---|
| Locate code | one symbol/caller → `rg`/LSP direct, no agent; call chain / "how X works" → `Explore`; plain text locate → `cavecrew-investigator` (compressed output) |
| Edit | per Edit Model Routing (code known → inline; spec only: mechanical text/rename → `cavecrew-builder` (no Bash), needs Bash (scoped lint/single test file) → `sonnet-<effort>`) |
| Review diff / PR / file | diff/branch → `[review] ` Claude agent, model + effort per risk (skill `commit-flow`); file → `cavecrew-reviewer` |
| Plan feature | `superpowers:brainstorming` → main already read the code → main plans (opus); else `Plan` (hook forces opus) |
| Plan/spec written (main, `Plan`, brainstorming/writing-plans doc, plan mode before ExitPlanMode) | BEFORE showing/acting → fresh Agent `[opus] plan review` (`opus-xhigh`): plan vs code + ticket + user's ask (wrong assumptions, gaps, contradictions, missed callers/edge cases, rule conflicts) → main verifies + fixes, re-reviews changed parts till clean (≤3 rounds; cap + findings open → STOP, ASK user). ASK user only their decisions (business logic unsettled by code/ticket, scope trade-off, conflicting asks). Clean → implement at once, no approval ask — overrides superpowers "please review" gates + execution-method ask (→ this table). SDD spec → `tdd-split` own review. |
| Big multi-file feature | plan + plan review (above) → agent per Edit Model Routing |
| Debug / test failure | `superpowers:systematic-debugging` → agent per Edit Model Routing; 2 hypotheses failed → fresh `[opus] ` agent, clean context |
| Write/edit test files (outside TDD; Claude only — Codex never calls itself) | Codex drafts first: `agents/tdd-tester.md` step 2 (`codex exec`, brief + fallback; no spec → case list = what the change must prove) → writer (per Edit row) reviews vs cases + writes |
| Frontend in a repo | repo `CLAUDE.md` + `docs/standards/` first; UI docs read per agent before UI edits + no new raw form tags/hardcoded colors (`ui-doc-gate.sh`); browser-tester runs `bin/ui-audit.js` (contrast, row height) |
| Multi-agent orchestration (explicit opt-in only) | `Workflow` — model policy below |

User model override → obey. Never swap own main-loop model mid-session — delegate to subagents. Long sessions → prefer `cavecrew-*`. Task needs much of this conversation → `fork` (shares main cache) over a long brief.
Skill triggers ("load skill X FIRST" sections) → enforced `skill-trigger-gate.sh`: matched user prompt (harness notifications ignored) → all tools denied except Skill(X)/ToolSearch/AskUserQuestion until loaded; words only mentioned → skip marker from deny msg (one-shot).

## Subagent Model

No model dialog. Model + effort = MY call per spawn, sized to task:
- `haiku` — read-only/mechanical, output checkable: text locate, gather data/run commands, clear-spec text edit/rename/i18n key list. Never review/debug/logic/cleanup/browser.
- `sonnet` — default: normal coding, debug, test/lint fixes, non-risky review, cleanup, browser test.
- `opus` — risky review/verify, docs/spec/plan, hard multi-file/architecture/ambiguous.
haiku only for single-step or complete-spec work (multi-step prose task → ≥ sonnet). Agent stuck after 2 rounds → re-dispatch one tier up (haiku → sonnet → opus).
Effort: low (lookup/mechanical), medium (clear-spec edit, gather), high (normal logic/debug/review), xhigh (hard planning/spec/doc/review/verify only). CAP (user): code work (edit/fix/debug/test/cleanup/browser) ≤ high; `max` never; haiku ≤ high. General types → grid agent `<model>-<effort>` (`agents/`); specialized (Explore, cavecrew-*…) → Agent `model` + `effort` params. `agent-model-ask.sh` keeps my pick, clamps effort to CAP (xhigh kept only for `Plan` / `[sdd]`/`[trim]` / doc·spec·plan·review·verify·audit in description), only raises model floors below; no model/effort picked or haiku on review/debug/fix/test… → denied, pick again. User names a model (+ effort) → `<model>-<effort>` (or `model` for specialized) + description prefix `[model:user] ` (hook skips). Forced opus (`opus-<my effort>` / `model: opus`): risky review/verify (verify, critical path, >300 code lines; `~/company/`; `claude-review-sonnet-ok-<sid>` skips once); description `[sdd] ` (SDD) / `[opus] ` (rule-named opus steps only) / `[trim] ` (rule-repo trim), `Plan` agent or doc/spec/plan in description (doc/spec/plan work = opus), no skip; `[cleanup] ` → opus only when pending diff >300 code lines or critical path, else ≥ sonnet. `fork`/`browser-tester` untouched; Workflow → Workflow table.

## Edit Model Routing

Main loop picks the path itself (no classify agent). Enforced `edit-routing-gate.sh`: subagent edits free; main-loop edits consume marker PER edit command (path in deny msg; never ack once then batch, never batch edits into one script to dodge); non-project paths (/tmp, ~/.claude) and `.md` (doc/spec/plan = opus = main writes inline; Completion Check still re-verifies) exempt — but `~/.claude/CLAUDE.md`/`hooks` symlink into cc-rule repo → gated like project files. Bash writes count as edits (`>`/`>>`, `tee`, python/node literal-path writes). In-place `sed -i`/`perl -i` on project files or unresolvable targets (loop var, xargs, `bash -c '…'`) → DENIED main loop + subagents → Edit tool per file; literal /tmp targets OK.
Shared/called code → impact check first (callers via LSP references, then `rg`-confirm — LSP can miss dynamic callers); breaks callers → widen scope, re-assess.
- Code known (exact change decided, no more reading to confirm; any size) → inline.
- Spec/plan only (still needs reading/exploring/drafting) → agent: small (1-2 file logic) → `sonnet-<effort>`; multi-file/nontrivial/architecture/ambiguous → model per Subagent Model.

Parallel agents: plan each task's files + intent, check overlap. Non-overlapping → parallel (multiple Agent calls, one message). Overlapping → serialize — never edit one file from parallel agents.

## SDD → TDD Split Agents

Trigger user asks TDD or SDD → load skill `tdd-split` (Skill tool) FIRST and follow it exactly.

## Completion Check

After work, re-verify WHOLE task before report — `rg` every call site/sibling case, not just named spot. Missed → fix, re-check, loop till clean. Same pass DRY check: new/edited code duplicates existing helper/util/logic (search first) → reuse or extract shared, no copy-paste. Enforced `completion-check-gate.sh` (Stop): code edited this turn (Edit/Write, or Bash via `bash-edit-guard.sh` bashEditDiff) → blocks stop until re-check + `touch` verified marker; defers while subagent/workflow tasks run (Stop `background_tasks`) — never touch verified marker just to stop while agents run.

Delegated agents never run typecheck/test suites (single test file OK; TDD agents exempt; `heavy-queue-guard.sh`) → once, in commit/push flow (Heavy Run Queue).

Fix re-test: every UI/flow fix (incl. sweep twins) → browser re-test (`browser-tester` per Browser MCP; repo dev server: reuse, else start mine) BEFORE report/commit, ∥ review + checks (review fix touching UI → re-test that case) — original case + each twin, OLD data/path AND new (fix stays backward-compatible per Code Quality; can't → STOP, ASK). Report `file:line` → steps → pass/fail; fail → loop. No UI → scoped unit test or say why; never claim fixed untested.

Hook/script tests: fake session id + env overrides / fake HOME, never real sid or real repo as push cwd (arms real markers); temp dirs = literal scratchpad paths, `rm -rf` only that literal (never computed var — prompts).

## Type Safety

Type work (fix/add/edit types) → no `any`/`@ts-ignore`/`@ts-expect-error`/`as unknown as`; truly unavoidable → ASK user, OK → comment why. Enforced `type-safety-gate.sh` (`~/company/` .ts/.tsx; deny msg = fix order + one-edit marker) + `bash-edit-guard.sh` for Bash edits (PostToolUse block).

## Code Quality

All code: KISS, YAGNI, DRY, single-responsibility, fail-fast (no silent catch), guard clauses (nesting >3 → restructure), intention-revealing names (boolean `is/has/should`), no magic values, dead code → delete not comment-out. Backward-compatible: outside deps on old behavior (data/state/config, callers not in diff, API, running sessions) keep working, new on top. Removing internal-only old behavior (not renames/types) → ASK keep/remove in end report; no answer → keep + `compat:` note. Old = bug or user asked → replace. Reuse > stdlib/native > existing dep > new code; existing repo pattern beats new invention (deviate → say why); new dep → ASK first. Collection structure = EVALUATE per use (array vs `Map`/`Set`/object): looked up by key/id (API entity lists, joining two responses, selected-by-id state) → `Map`/object keyed by id, built once when data arrives (`useMemo` in React); membership → `Set`; static lookup table → object map (not array of pairs/long `switch`); ordered display/iteration/sort/paginate only → array; both → array + derived `Map` index. Lookup inside loop/render/array callback (`.filter/.map/…(x => other.includes|find|indexOf(…))` = O(n·m)) → almost always keyed. No nested loops/redundant passes. Checked by cleanup (`simplify`) + `[review]` agent, reminded by `lookup-in-loop-remind.sh`. Nullable: follow the type — nullable (optional field, API data, `find()`, loading query) → `?.`/`??`/guard; non-null type → no `?.`; `?? []`/`?? ''` only when missing truly = empty; missing ≠ zero → never `?? 0` on a value a decision trusts, keep `null`/unavailable state; external data validated at boundary (zod/schema). React/Next: derivable state → compute, don't store; memo/effect deps exact; no API call in loop — batch/parallel. No debug leftovers (console.log/debugger) in commits (enforced `commit-gates.sh`). Secrets never in code/log/commit; validate input at trust boundary (API route/server action). New env var → update `.env.example` same task (enforced at commit `env-example-gate.sh`; skip marker in deny msg).

## i18n Mandatory

User-facing text (task or review fix) → i18n REQUIRED: no hardcoded strings, keys in ALL locale files, reuse existing first. i18n review finding → always fix. Key parity enforced at commit `i18n-parity-gate.sh` (key added to one locale JSON → every sibling locale of that namespace; user-OK skip → marker from deny msg, one commit). Hardcoded-string check stays manual.

## Code Comments

Every written/edited chunk → one purpose comment atop changed block: what/why, ≤2 lines, present tense (current behavior/invariant); NO ticket ID (→ commit footer). Bug fix → root cause / why guard exists (`stale tab PUTs whole doc → re-add missing marks before save`). No chronology ("before…"), step story, line narration — history → commit/MR. English. ALL edits incl. review fixes + conflict resolutions. Enforced `commit-gates.sh` (added comments: ticket ID/Vietnamese/chronology/>2-line block) + cleanup (`simplify`) sweep + `[review]` agent (skill `commit-flow`).

## Commit Messages

Ticket ID MANDATORY: last line, bare, blank line before, never in subject — origin URL has `diaflow` → `DP-XXXX` (Linear), else `CU-<id>` (ClickUp, `[0-9a-z]+`); repo root listed in `~/.claude/no-ticket-repos` → none. Source: user's message FIRST > Linear/ClickUp task being worked > branch name (task A done on branch B → A); none → ASK.

Subject: conventional, <100 chars — overflow → body. Body: changes only, one bullet each — no why/affected-areas/testing-notes/filler; EVERY body line ≤100 chars (commitlint `body-max-line-length`) — split long bullets. Exception: MR review-fix commits embed score+findings (MR Review Feedback wins). Enforced `commit-msg-length-gate.sh` (ticket footer + length + conventional type; merge exempt; `Revert "…"` exempt from length/type).

One commit per related group (feature/area/layer), `git add <paths>` per group, ID footer on all; max 50 files — over → split further. Merge commit exempt. Enforced `commit-file-count-gate.sh`.

## Code Review Before Commit/Push

Trigger ONLY user asks commit/push (phrases in `skill-trigger-gate.sh`; typo/paraphrase → self-load; bare word in prose ≠ trigger), or a rule/skill needs a pre-commit review → load skill `commit-flow` (Skill tool) FIRST and follow it exactly.

Always-on (not trigger-bound):
- Confirmed bug → fix, however rare; "edge case/unlikely" never a skip reason (only user defers).
- Sibling sweep: every confirmed finding/fix (review/MR feedback/hotfix) → search WHOLE repo for same pattern (copies, sibling screens, other callers; `rg`/LSP references) → fix all same task, list `file:line`. Critical (auth/payment/API/migration) or behavior-changing twin → list + ASK.
- Gate markers: main-loop Bash `touch` only — subagent touch denied (`marker-guard.sh`) → subagent stops, first report line `BLOCKED: <marker> — <why>`; main Stop blocked till handled (`subagent-blocked-gate.sh`): legit → touch + resume, else ASK; Write/Edit to markers denied (`edit-routing-gate.sh`). `touch` in OWN call, never chained onto command it unlocks (hook denies whole compound). One-shot approval markers expire after 15 min (`marker_fresh`, `MARKER_TTL_SECS`) → touch right before the retry. Hook-only proofs (`rule-trim-done`) → nobody writes them, main loop included (`marker-guard.sh`).
- NEVER chain `git add`+`git commit` nor `git commit`+`git push` (`&&`/`;`/heredoc); wrapped commit → `git add` own call BEFORE wrapper. Enforced `git-rules-guard.sh` (deny msg = separate-call order).

## Merge Branch into Current Branch

Trigger ONLY "pull <branch>" / "fix conflict" / "conflict <branch>", or a rule/skill invoking it → load skill `merge-branch` (Skill tool) FIRST and follow it exactly. Never after ordinary commit+push.

## Sync Release Into Branch

Trigger ONLY "sync release vào <a>" → load skill `sync-release` (Skill tool) FIRST and follow it exactly.

## Task Hygiene (single checkout — NO worktrees)

Work direct in checkout; no worktrees/EnterWorktree/Agent `isolation: worktree` unless user explicitly asks (parallel task; marker session-wide). Enforced `worktree-gate.sh` + `git-rules-guard.sh`.

Per task: stage only THIS task's files (`git-rules-guard.sh`); foreign files stay unstaged, report; review scope = this task's files; skip branch merge until tree clean or user confirms; task's own commits only (split per Commit Messages), never mixed with another task.

Branch: commit/push only to session's branch (first git use; branch I create w/ marker or checkout myself becomes it, hook auto-records); switched by other chat → not mine. New branch: user asked → touch hook marker, create per Branch Base, `push -u origin`, no re-ask; own idea → ask first; name exists locally → inspect (`git log origin/<base>..<branch>` + files), report what it fixes, ASK reuse vs fresh. Unrelated changed files on current branch → `git stash push -u -m "<current-branch>" -- <those files>` first, then create branch, continue.

"commit push all"/"commit all" ONLY → sweep ENTIRE pending set (staged+unstaged+untracked, `git status` from root), one commit per logical group (feature/fix/refactor), push once after all. Grouping unclear → propose split, ask.

Multi-commit + gates: ONE review pass + ONE docs-sync decision covers whole pending set BEFORE first commit; markers clear per commit → re-touch both before each next group, no re-review unless new changes.

## Repo Lock (2+ chats, same checkout)

First risky git command of turn locks repo (hook-managed, per repo); Stop releases (queued commit still pending → kept till it ends); read-only git + scoped `stash push` never block. NEVER rm lock. Lock busy + my task targets another branch → NO wait, ANY task (code review included): fix on current tree (this task's files only), `git stash push -u -m "<target-branch>" -- <files>`, report; lock free → checkout target, stash pop, commit/push normal flow. Never poll lock in chat — only wrappers (typecheck/commit queue) wait.

## Task Switch While WIP Uncommitted

Trigger: new task while uncommitted/unpushed WIP exists.

1. Related (same ticket/branch) → continue, no compact.
2. Else: old WIP untouched, never auto-commit/delete. New task, no branch requested → after edits, `git stash push -u -m "<task-label>" -- <files>` (this task's files only). Report stash ref + files.
3. Drop stash → re-verify right before (`git stash list` + `show <ref>`: label/files match; refs stale, indices shift); mismatch/unsure → report, no drop. Verified → touch destroy marker from deny msg (one command; `git-rules-guard.sh`).

## Branch Base & Sync

Default base = `release` for ALL new branches (feat/fix/hotfix/chore); user-named base wins; no ask. Does NOT change MR target — MR rule still asks.

Name = `<type>/dp-XXXX-<short-kebab>` (type `feat`|`fix`|`chore`|`refactor`; `hotfix/dp-XXXX-<short-kebab>` = urgent prod bug only (Read Task rule), skill `hotfix-flow`; no ticket → `<type>/<short-kebab>`); NEVER Linear `gitBranchName` (username prefix). User names the branch → use it. Enforced `git-rules-guard.sh` (prefix check; user-named → marker from deny msg).

Direction: `origin/release` → task branch = OK. Task branch → `release` = NEVER by me (deploy-owned; only via deploy MR). `origin/dev` → task branch = NEVER; dev merge only on `<branch>-test` (Hotfix Flow), except branch based FROM dev (skill `hotfix-flow`). Exception: `sync/*` (Sync Release Into Branch). Work ON `dev` (merge into it, `…:dev` push) → only if user allows/asks THIS message: touch `dev-ok` marker from deny msg (one-shot); other protected bases never (`git-rules-guard.sh`).

"Base from `<base>`" = branch FROM local `<base>`, never track/upstream it (`checkout -b <new> origin/<base>` / `--track` banned; enforced `git-rules-guard.sh`). Flow: `git fetch origin --prune` → `git checkout <base>` → `git pull` → `git checkout -b <new>` → `git push -u origin <new>` (upstream ALWAYS `origin/<new>`).

Before ANY git work sync: `fetch --prune`; behind → `pull` (dirty tree → stash, pull, pop: skill `commit-flow` Sync); unpushed → push per rules. Local branches only, no detached HEAD/origin refs.

## Hotfix Flow

Trigger "tạo hotfix"/"hotfix <ticket>", "MR public-app dev", "MR admin-portal dev", or MR target dev (`-test` flow) → load skill `hotfix-flow` (Skill tool) FIRST and follow it exactly.

After `-test` flow, back on `hotfix/*` → AUTO merge release ref + push before finishing. Enforced `hotfix-sync-gate.sh` (Stop block names ref/steps/skip; yields, marker kept, while usage gate blocks all tools).
Review fixes (any branch with `-test`): fix+commit+push on `<branch>`, AUTO merge into `<branch>-test` + push, checkout back. `git-rules-guard.sh`: `hotfix/*` deny dev-merge, `*-test`/`*_test` exempt; `*-test` merges origin/dev ONLY; commit/push OK on `<orig>-test`. Non-hotfix work branches unguarded → I hold line.
Every `-test` touch → `fetch --prune` first; origin copy gone → recreate per skill `hotfix-flow` "`-test` freshness".

## Read Task → Bug Auto-Fix

"đọc/xem task <ticket>" (or link) → fresh fetch (desc + comments + attachments) → summarize: `DP-XXXX`/Linear link → `get_issue`; `CU-<id>`/bare ClickUp id/`app.clickup.com/t/<id>` → `clickup_get_task` + `clickup_get_task_comments`, then wait (no auto-fix); unsure which → ASK. DP bug (Bug type/label, or desc = broken behavior) → AUTO, no ask (counts as user-asked branch: touch branch marker), Existing Work Check first (fix already on a branch/MR → show + ASK):
- Urgent prod (user says "hotfix", or issue explicitly says prod/live/customer broken, or priority Urgent) → skill `hotfix-flow` (`hotfix/dp-xxxx-<short-kebab>`). Code in `origin/release` alone ≠ hotfix.
- Else → `fix/dp-xxxx-<short-kebab>` per Branch Base, same repro → fix → re-verify loop as `hotfix-flow`; no commit until asked.
Not a bug (feature/task/question) → summarize only, wait.

## MR Title & Description (user creates MR manually)

Trigger ONLY explicit ask ("chuẩn bị MR", "viết MR", "MR <branch>" — branch = target `<base>`) → load skill `mr-prep` (Skill tool) FIRST and follow it exactly.

Always-on (not trigger-bound):
6. NO MR/tag creation (no glab/gh/API) — text + links only. Enforced `git-rules-guard.sh` (mr/pr/release create, glab/gh api + curl writes to MR/PR/tag/release endpoints, `git tag <name>`, push of tags). Tag ask anywhere ("đánh tag") → name per mr-prep 5b, link `ref=<branch>` (`release`/`<p>/release`), never SHA (head SHA = info only); `tag-link-gate.sh` (Stop).
7. MR link sent this session → every later reply appends that SAME link to `**Summary:**` (none → add) till merged — no re-derive/desc refresh/push re-check. `mr-link.sh` (save: mr-prep 5; UserPromptSubmit `check` injects pending, drops merged (source tip in `origin/<target>`) or deleted source).

## Deploy Prod Ticket (diaflow Linear)

Trigger "chuẩn bị"/"deploy" + prod/release, or "merge … deploy" → load skill `deploy-prod` (Skill tool) FIRST and follow it exactly.

Always-on:
- New deploy branch → from `release`, `deploy/DP-<deploy ticket>_deploy-<DD>-<MM>-<YYYY>`, no name ask; never copy others' non-`deploy/` names (`DP-XXXX/deploy-prod-*`).
- ANY merge+push into `deploy/*` (incl. re-merge after fix, outside a skill run) → move each merged ticket to `In Progress Prod` (fresh `get_issue`; skip IPP/Prod/Done). Enforced `deploy-push-status-remind.sh` (PostToolUse reminder).
- User-named branch → `deploy/*` → pre-merge check (skill `deploy-prod` 5a); flagged → ASK, never auto-merge.
- Merge into `deploy/*` only own tickets (my Linear activity AND ≥1 own first-parent non-merge commit outside origin/release), not blocked (`deploy-prod` Blocked gate; override = user's per-ticket OK only); others' sub-issues never merged/status-moved. Commit half enforced `git-rules-guard.sh`; Linear half = skill.

## Daily Report

Trigger "daily report" → load skill `daily-report` (Skill tool) FIRST and follow it exactly.

## OT Auto-Log

Hook `ot-auto-log.sh` (UserPromptSubmit + Stop; only `.cwd` under `~/company/`) records OT: Sat/Sun whole day, weekday from 18:00; before 08:00 = previous workday. State files + CSV layout → skill `ot-report`.

OT type per OT SESSION (one answer covers every chat in it; new OT session → ask again): `bug` = `Fix bug/release` (incl. self-initiated OT), `adhoc` = `Additional adhoc task, specifically requested OT` (someone requested it), `none` = personal work (not OT; excluded from CSV/report). ONE chat asks (first to claim, hook tells it; claim expires 30 min) → others never ask, work on (untyped turns take session type at flush). Asker → AskUserQuestion (VN) "tự làm hay được yêu cầu?" → run `~/.claude/hooks/ot-auto-log.sh type <bug|adhoc|none> <session_id>` (own Bash call, main loop only). Enforced `ot-auto-log.sh gate` (PreToolUse `*`: only AskUserQuestion/ToolSearch/type cmd until set) + Stop block once.
Turn whose targets are all outside `~/company` → logged `none` (not OT). Enforced `ot-auto-log.sh track` (PostToolUse `*`).

Trigger "report OT"/"tổng hợp OT", or Daily Report step 8 → load skill `ot-report` (Skill tool) FIRST and follow it exactly.

## MR Review Feedback

Trigger ONLY user's message says "code review" (pasted feedback) → load skill `mr-review-feedback` (Skill tool) FIRST and follow it exactly.

Always-on (step 3 = Nit-worth criteria for Code Review rule; step 8 = every turn after feedback):
3. Reject (suggestion wrong/introduces bug/current correct, OR low-value/over-engineering — const for semantically-fixed literal, one-use abstraction, etc.; worth vs cost per YAGNI/ponytail; real bug in rare case ≠ low-value → fix; comment findings → never reject, rewrite per Code Comments) → touch NO code (no logic, no comment, no commit) — ONLY raw-text reply draft (thread language per Language) in chat, copy-paste block, no thanks/pleasantries. Repeated rejected finding (match `Review score` commit body / earlier draft) → re-verify; still reject → report + resend draft AUTO (no ask), note repeat; reviewer right → normal fix flow.
8. Anti-trôi-chat: pending drafts re-verified each turn — fix needed → fix+commit+push, drop; still reject → re-print verbatim EVERY report + latest findings, cycle.

## Docs Sync After Logic/Rule Changes

Change alters logic/business rules/architecture/API contracts/conventions → update EXISTING doc (`docs/`, specs, standards) same task, before done. No new docs unless project requires. Refactor/visual tweak/bug fix, documented behavior unchanged → no update. Code contradicts doc → surface, no silent pick.

## Workflow Subagent Models

Workflow scripts: model per stage, no session-model inherit. Effort = my call per stage (low…xhigh, sized to difficulty; Subagent Model CAP; `max` denied). Enforced `workflow-model-gate.sh` (literal `model` + literal `effort` per `agent()`).

| Stage | model |
|---|---|
| Mechanical (extract/transform/dedup/label, gather) | `haiku` |
| Content (drafting, finding, single-dimension review) | `sonnet` |
| Hard (adversarial verify, judge, synthesis; verify agents; Claude review agents per Code Review risk rule) | `opus` |
