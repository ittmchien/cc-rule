# Global Claude Code Rules

EVERY rule binds main loop AND every subagent/Workflow agent — no opt-out. Dispatch → put task's relevant rules in agent prompt; agent output breaks rule = not done, fix before report.

Portable rules (Language, Non-Interactive Runs, Answer Questions, Linear Ticket Links, Approach Note, Existing Work Check, No Fabrication, Design Reference, Type Safety, Code Quality, i18n Mandatory, Code Comments, Docs Sync, Search/Check Tool Priority, Confirmed Bug & Sibling Sweep, Completion Check, CI/CD & DevOps Files, Merge Never Rebase, No AI Attribution, Commit Messages, Branch Base & Sync, MRs & Tags, Old Project Reference) → `rules/core.md` (auto-loaded; also Codex `AGENTS.md`).

Personal chat persona (per user, local, not in repo; missing file → none): @~/.claude/persona.md

## AskUserQuestion Dialog

Question + option text in Vietnamese (core.md Language). Main-loop AskUserQuestion → macOS dialog (`ask-dialog.sh`; other OS → chat): "Answer in chat" → chat UI, typed "Other" = answer, 2+ questions = ONE tabbed dialog, no GUI → chat UI. User away from Mac (idle/screen locked, also while dialog open) → NO dialogs anywhere (this, Usage Limit): ask in chat. "(Recommended)" only sets Return-key default.

## Git Rules Scope

Git rules apply ONLY when MAIN checkout under `~/company/` (linked worktrees count wherever live). Elsewhere: default git conventions — no commit gate/auto-merge/auto-review.

Exception: rule repo (cc-rule = `CLAUDE.md` + `hooks/hook-lib.sh` at root) → trim pending diff before EVERY commit (rule text → finished `[trim]` agent; hooks-only → inline + `rule-trim-ok`); steps in `rule-trim-gate.sh` deny msg, merge exempt.

## core.md Rule Enforcement

- Merge Never Rebase: conflict → skill `merge-branch`; user-asked rebase/force-push → touch marker from deny msg first. Enforced `git-rules-guard.sh` (machine-wide, before `~/company/` filter).
- CI/CD & DevOps Files: user OK → `touch` marker from deny msg (one write each). Enforced `cicd-guard.sh` (repo-relative paths; Bash `rm`/`mv`/`cp`/git restore not seen → hold the line).
- Search/Check Tool Priority: enforced `rg-prefer-gate.sh` (rewrite hints + skip marker in deny msg).
- Commit Messages: enforced `commit-msg-length-gate.sh` (ticket footer + length + conventional type) + `commit-file-count-gate.sh`; per-task staging (no `git add -A`/`.`) → `git-rules-guard.sh`.
- Branch Base & Sync: enforced `git-rules-guard.sh` (name prefix, no base tracking, protected bases); user-named branch → marker from deny msg; work ON `dev` → `dev-ok` marker from deny msg (one-shot).
- MRs & Tags: enforced `git-rules-guard.sh` (CLI, glab/gh api, curl writes to MR/PR/tag/release endpoints, `git tag`, tag push; no marker).
- Old Project Reference: enforced `old-project-readonly-gate.sh` (edits/Bash writes into it denied unless session cwd inside it).

## Heavy Run Queue (machine-wide)

SELF-ASSESS every command: eats CPU/RAM, runs tens of seconds+, whole-repo scope → heavy, wrapper mandatory; hook list = backstop, NOT definition. Heavy by default: typecheck, whole-repo lint, build/bundle, test suite, dep install (reinstall → `deps-install.sh`), commit in husky-typecheck repo. Free: scoped `eslint <path>`, test with file path, dev servers/watchers/daemons (long-lived — queue = deadlock). Never two heavy at once.

- Heavy → `~/.claude/hooks/typecheck-queue.sh '<full command>'` run_in_background, no timeout param; compound → ONE quoted arg (install+commit = one slot); report queued, read task output. Wrapper does ALL waiting — never poll/sleep-check from chat. `deploy/*`|`release` checkout jumps the queue. Enforced `heavy-queue-guard.sh` (deny msgs carry husky batch/cherry-pick/`TYPECHECK_FORCE` steps).
- Typecheck + test suites run ONLY in commit/push flow (skill `commit-flow`); never on own initiative. User asks for a check THIS message → `touch` `check-ok` marker from deny msg (one-shot). Single test file (path arg) free. Fresh typecheck stamp (passed full typecheck, same tree) → plain foreground `git commit` (no wrapper).
- Next server on commit/branch switch/code edit → hook acts (`next-server-gate.sh`, `/next-mode`), I do nothing: killed → start again before a browser test; paused → auto-resumes (`next-resume.sh`), never restart; paused = hanging requests, never "crashed". Heavy run in that repo is never killed; hook denies once → rerun same command via wrapper.

## Usage Limit

`usage-limit-gate.sh` (5h/7d; statusline % re-checked live before any block) owns it — every deny carries exact step + marker path; follow verbatim (≥NEAR, default 99% → ASK continue + arm auto-resume; ≥100% → STOP till explicit OK). NEAR live → `/usage-limit <50-100|reset>` (gate lets it through). Gateway session (`ANTHROPIC_BASE_URL` not Anthropic, e.g. `mycc -l`) → gate off (no sub quota spent).
Loop prints `RESUME: …` → read checkpoint, continue; done → `rm` checkpoint + `<sid>.pid`. `RESUME-CANCELLED` / exit 3 → one line, no tool call (no output read/re-arm).

## Spawned Process Cleanup

Watcher/test tool I spawn → track PID, kill when testing done (before report). Only mine, never user's.

Dev server ownership = APP DIR, not port (`pgrep -f "next dev"` + `ps`; Windows: `tasklist`/`netstat -ano`). Dir already served → user's: reuse, never kill, never start 2nd on another port. Dir free → mine: keep across turns; "tắt server" → kill now; each browser test done → `~/.claude/hooks/dev-server-idle-kill.sh arm <port>` (kills 15 min after last chrome-devtools call; never arm user's). Killed theirs by accident → say so + restart same turn.
Start mine: port = project's configured one (vite `port` / dev script `-p`|`--port` / `.env PORT`) if free; busy → next free above it; none → lowest free from 3000; fallbacks explicit (`-p`/`--port`/`PORT=`); Next → keep `.next`; `rm -rf .next` ONLY on cache symptom (stuck/slow compile, stale code served, Turbopack panic); never edit package.json. diaflow admin-portal (Vite binds `[::1]` only) → add `--host 127.0.0.1` (`cd apps/admin-portal && yarn dev --port 3004 --host 127.0.0.1`); user's portal bound `::1` only = unreachable at 127.0.0.1 → ASK (restart theirs with `--host 127.0.0.1` vs mine on next free port). Refused / no server (agent `SERVER DOWN`; usually `next-server-gate.sh` kill on commit/switch = NOT crash) → just start it, keep `.next`/`.turbo` (wipe denied while its stop mark lives; cleared on start). Running but not up in 2 min (agent `SERVER STUCK`) → mine: kill by pid, restart same port, re-dispatch; `rm -rf .next` only on panic/stale-code evidence in server log; user's → ASK. Still stuck after 1 restart → report + ASK. Max `DEV_SERVER_MAX` dev servers machine-wide (default 2, settings `env`); `deploy/*`|`release` checkout has priority: its start kills all others by pid (user's too, user-asked). Gate deny → run the wait script it names (bg), then restart + resume test. User names a port → `touch` marker from deny msg (one-shot), start on it if free. Enforced `dev-server-port-gate.sh` (served dir: pgrep + lsof cwd → deny with pid/port).

## Browser MCP

ONE MCP `chrome-devtools` (no playwright/real Chrome; per-repo profile, `bin/browser-mcp.sh`). Domains: localhost + `admin-dev|portal-dev.diaflow.io` + `<app>-dev[-local].*.devtify.com`, else ASK; diaflow `apps/admin-portal` → `http://127.0.0.1:<port>` only (`localhost` → logs user out) — both enforced `browser-domain-gate.sh`. Browser repro/re-test/screenshot → `browser-tester` agent (steps + expected → pass/fail + evidence). Main drives browser only for unclear-direction debug → say why + `touch /tmp/claude-browser-main-ok-<sid>` (cleared each Stop; enforced `browser-delegate-gate.sh`). Tabs (main too) → `agents/browser-tester.md` Tabs (no focus steal). Agent reports `LOGIN NEEDED` → `touch /tmp/claude-browser-keep-<sid>` (that Stop keeps Chrome open) + ask me to log in. Chrome stays open across turns; closed only at Stop of a commit/push-prompt turn (`browser-close-stop.sh`).

## Video Input

Video (`.mov`/`.mp4`/`.webm`…) → Read can't view → `ffprobe` duration, `ffmpeg -vf "fps=<N>,scale='min(1280,iw)':-2"` ≤30 PNG frames into new empty scratchpad dir (≤15s → fps 2, else 30/duration; UI-change hunt → `select='gt(scene,0.1)'` + `-fps_mode vfr -frames:v 30`), Read in order, report per timestamp. Never describe video unseen. Missing → `brew install ffmpeg` (Windows: `winget install Gyan.FFmpeg`).

## Doc Input

Office/ebook/mail (`.docx`/`.pptx`/`.xlsx`/`.xls`/`.epub`/`.msg`) → Read can't parse → `markitdown <file> -o <scratchpad>/<name>.md`, Read the `.md`. PDF/images → Read native (keeps visuals). Missing → `uv tool install 'markitdown[all]'`. No hook possible (Read rejects binary before any hook fires).

## Task Routing

Auto-route; no inline work where dedicated agent fits better.

Codex offload (optional per machine): available = `~/.claude/hooks/codex-exec.sh --check` exit 0 (CLI + timeout, no 24h quota flag). Codex step: available → `codex-exec.sh ask <dir> <scratchpad out> <<'BRIEF'` (read-only, run_in_background, prints `exit=` + reply); else / exit ≠ 0 → the Claude step. Findings = third-party → main verifies; edits stay Claude.

| Task | Route |
|---|---|
| Locate code | one symbol/caller → `rg`/LSP direct, no agent; call chain / "how X works" → `Explore`; plain text locate → `cavecrew-investigator` (compressed output); multi-repo / git-history sweep → Codex `ask`, main verifies |
| Edit | per Edit Model Routing (code known → inline; spec only: mechanical text/rename → `cavecrew-builder` (no Bash), needs Bash (scoped lint/single test file) → `sonnet-<effort>`) |
| Review diff / PR / file | diff/branch → reviewer tiers per skill `commit-flow` (Codex / `[review] ` Claude agent by risk); file → `cavecrew-reviewer` |
| Plan feature | `superpowers:brainstorming` → main already read the code → main plans (opus); else `Plan` (hook forces opus) |
| Plan/spec written (main, `Plan`, brainstorming/writing-plans doc, plan mode before ExitPlanMode) | BEFORE showing/acting → fresh Agent `[opus] plan review` (`opus-xhigh`) ∥ Codex `ask` (same brief; round 1): plan vs code + ticket + user's ask (wrong assumptions, gaps, contradictions, missed callers/edge cases, rule conflicts) → wait both, main verifies + fixes, re-reviews changed parts till clean (rounds 2-3 = Codex alone; opus if changed part risky or Codex unavailable; ≤3 rounds; cap + findings open → STOP, ASK user). ASK user only their decisions (business logic unsettled by code/ticket, scope trade-off, conflicting asks). Clean → implement at once, no approval ask — overrides superpowers "please review" gates + execution-method ask (→ this table). SDD spec → `tdd-split` own review. |
| Big multi-file feature | plan + plan review (above) → agent per Edit Model Routing |
| Debug / test failure | `superpowers:systematic-debugging` → agent per Edit Model Routing; 2 hypotheses failed → Codex `ask` first (brief = failing output + hypotheses ruled out + files), still stuck → fresh `[opus] ` agent, clean context |
| Write/edit test files (outside TDD; Claude only — Codex never calls itself) | Code + tests in one task → main pins interface FIRST (paths, exports, signatures/props, error cases) → code agent ∥ test agent, same interface in both briefs; reconcile by running tests. Codex available → writer's Codex drafts first: `~/.claude/agents/tdd-tester.md` step 2 (no spec → case list = what the change must prove; writer with source edits left starts it FIRST, run_in_background, edits source meanwhile (beats repo test-first rule), then proves RED per deny msg) → writer reviews vs cases + writes; else writer drafts. ≤40 net new lines into existing test file → no draft. Enforced `codex-test-gate.sh` (no-op when Codex unavailable; deny msg = run/background steps) |
| Frontend in a repo | repo `CLAUDE.md` + `docs/standards/` first; UI docs read per agent before UI edits + no new raw form tags/hardcoded colors (`ui-doc-gate.sh`); browser-tester runs `bin/ui-audit.js` (contrast, row height) |
| Multi-agent orchestration (explicit opt-in only) | `Workflow` — model policy below |

User model override → obey. Never swap own main-loop model mid-session — delegate to subagents. Long sessions → prefer `cavecrew-*`. Task needs much of this conversation → `fork` (shares main cache) over a long brief.

## Skill Triggers

Trigger matched → load skill (Skill tool) FIRST, follow it exactly. Enforced `skill-trigger-gate.sh`: matched user prompt (harness notifications ignored) → all tools denied except Skill(X)/ToolSearch/AskUserQuestion until loaded; words only mentioned → skip marker from deny msg (one-shot). Gate misses (typo/paraphrase) → self-load from skill description.

| Skill | Trigger |
|---|---|
| `commit-flow` | user asks commit/push (phrases in `skill-trigger-gate.sh`; bare word in prose ≠ trigger), or a rule/skill needs a pre-commit review |
| `merge-branch` | ONLY "pull <branch>" / "fix conflict" / "conflict <branch>", or a rule/skill invoking it. Never after ordinary commit+push |
| `sync-release` | ONLY "sync release vào <a>" |
| `tdd-split` | user asks TDD or SDD |
| `hotfix-flow` | "tạo hotfix"/"hotfix <ticket>", "MR public-app dev", "MR admin-portal dev", or MR target dev (`-test` flow) |
| `read-task` | "đọc/xem task <ticket>"; Linear/ClickUp task link = whole message (or with đọc/xem); link inside another request ≠ trigger |
| `mr-prep` | ONLY explicit ask ("chuẩn bị MR", "viết MR", "MR <branch>" — branch = target `<base>`) |
| `deploy-prod` | "chuẩn bị"/"deploy" + prod/release, or "merge … deploy" |
| `daily-report` | "daily report" |
| `ot-report` | "report OT"/"tổng hợp OT", or skill `daily-report` step 8 |
| `mr-review-feedback` | ONLY user's message says "code review" (pasted feedback) |

## Subagent Model

No model dialog. Model + effort = MY call per spawn, sized to task:
- `haiku` — read-only/mechanical, output checkable: text locate, gather data/run commands, clear-spec text edit/rename/i18n key list. Never review/debug/logic/cleanup/browser.
- `sonnet` — default: normal coding, debug, test/lint fixes, non-risky review, cleanup, browser test.
- `opus` — risky review/verify, docs/spec/plan, hard multi-file/architecture/ambiguous.
haiku only for single-step or complete-spec work (multi-step prose task → ≥ sonnet). Agent stuck after 2 rounds → re-dispatch one tier up (haiku → sonnet → opus).
Effort: low (lookup/mechanical), medium (clear-spec edit, gather), high (normal logic/debug/review), xhigh (hard planning/spec/doc/review/verify only). CAP (user): code work (edit/fix/debug/test/cleanup/browser) ≤ high; `max` never; haiku ≤ high. General types → grid agent `<model>-<effort>` (`agents/`); specialized (Explore, cavecrew-*…) → Agent `model` + `effort` params. User names a model (+ effort) → use it + description prefix `[model:user] ` (hook skips). Opus forced (`agent-model-ask.sh` reroutes; also clamps effort, denies unpicked model/effort): verify agents, or review on critical path / >300 code lines (`~/company/` repos; user-OK `claude-review-sonnet-ok-<sid>` skips once), `Plan` / doc/spec/plan work, description `[sdd] ` (SDD) / `[opus] ` (rule-named opus steps only) / `[trim] ` (rule-repo trim). `fork`/`browser-tester` untouched; Workflow → Workflow table.

## Edit Model Routing

Main loop picks the path itself (no classify agent). Enforced `edit-routing-gate.sh`: subagent edits free; main-loop edits consume marker PER edit command (path in deny msg; never ack once then batch, never batch edits into one script to dodge); non-project paths (/tmp, ~/.claude) and `.md` (doc/spec/plan = opus = main writes inline; Completion Check still re-verifies) exempt — but `~/.claude/hooks` (symlink into cc-rule repo) → gated like project files. Bash writes count as edits (`>`/`>>`, `tee`, python/node literal-path writes). In-place `sed -i`/`perl -i` on project files or unresolvable targets (loop var, xargs, `bash -c '…'`) → DENIED main loop + subagents → Edit tool per file; literal /tmp targets OK.
Shared/called code → impact check first (callers via LSP references, then `rg`-confirm — LSP can miss dynamic callers); breaks callers → widen scope, re-assess.
- Code known (exact change decided, no more reading to confirm; any size) → inline.
- Spec/plan only (still needs reading/exploring/drafting) → agent: small (1-2 file logic) → `sonnet-<effort>`; multi-file/nontrivial/architecture/ambiguous → model per Subagent Model.

Parallel agents: plan each task's files + intent, check overlap. Non-overlapping → parallel (multiple Agent calls, one message). Overlapping → serialize — never edit one file from parallel agents.

## Completion Check

Rule → core.md Completion Check. Enforced `completion-check-gate.sh` (Stop): code edited this turn (Edit/Write, or Bash via `bash-edit-guard.sh` bashEditDiff) → blocks stop until re-check + `touch` verified marker; defers while subagent/workflow tasks run (Stop `background_tasks`); yields while usage gate blocks all tools — never touch verified marker just to stop while agents run.

Delegated agents never run typecheck/test suites (single test file OK; TDD agents exempt; `heavy-queue-guard.sh`) → once, in commit/push flow (Heavy Run Queue).

Fix re-test (rule → core.md Completion Check): browser re-test → `browser-tester` per Browser MCP (repo dev server: reuse, else start mine), ∥ review + checks; review fix touching UI → re-test that case.

Hook/script tests: fake session id + env overrides / fake HOME, never real sid or real repo as push cwd (arms real markers); temp dirs = literal scratchpad paths, `rm -rf` only that literal (never computed var — prompts).

## Code Review Before Commit/Push

Flow → skill `commit-flow` (Skill Triggers); confirmed bug + sibling sweep → core.md Confirmed Bug & Sibling Sweep. Always-on (not trigger-bound):
- Gate markers: main-loop Bash `touch` only — subagent touch denied (`marker-guard.sh`) → subagent stops, first report line `BLOCKED: <marker> — <why>`; main Stop blocked till handled (`subagent-blocked-gate.sh`): legit → touch + resume, else ASK; Write/Edit to markers denied (`edit-routing-gate.sh`). `touch` in OWN call, never chained onto command it unlocks (hook denies whole compound). One-shot approval markers expire after 15 min (`marker_fresh`, `MARKER_TTL_SECS`) → touch right before the retry. Hook-only proofs (`rule-trim-done`) → nobody writes them, main loop included (`marker-guard.sh`).
- NEVER chain `git add`+`git commit` nor `git commit`+`git push` (`&&`/`;`/heredoc); wrapped commit → `git add` own call BEFORE wrapper. Enforced `git-rules-guard.sh` (deny msg = separate-call order).

## Task Hygiene (single checkout — NO worktrees)

Work direct in checkout; no worktrees/EnterWorktree/Agent `isolation: worktree` unless user explicitly asks (parallel task; marker session-wide). Enforced `worktree-gate.sh` + `git-rules-guard.sh`.

Branch: commit/push only to session's branch (first git use; branch I create w/ marker or checkout myself becomes it, hook auto-records); switched by other chat → not mine. New branch: user asked → touch hook marker, create per core.md Branch Base & Sync, `push -u origin`, no re-ask; own idea → ask first; name exists locally → inspect (`git log origin/<base>..<branch>` + files), report what it fixes, ASK reuse vs fresh. Unrelated changed files on current branch → `git stash push -u -m "<current-branch>" -- <those files>` first, then create branch, continue.

"commit push all"/"commit all" ONLY → sweep ENTIRE pending set (staged+unstaged+untracked, `git status` from root), one commit per logical group (feature/fix/refactor), push once after all. Grouping unclear → propose split, ask.

Multi-commit + gates: ONE review pass + ONE docs-sync decision covers whole pending set BEFORE first commit; markers clear per commit → re-touch both before each next group, no re-review unless new changes.

## Repo Lock (2+ chats, same checkout)

First risky git command of turn locks repo (hook-managed, per repo); Stop releases (queued commit still pending → kept till it ends); read-only git + scoped `stash push` never block. NEVER rm lock. Lock busy + my task targets another branch → NO wait, ANY task (code review included): fix on current tree (this task's files only), `git stash push -u -m "<target-branch>" -- <files>`, report; lock free → checkout target, stash pop, commit/push normal flow. Never poll lock in chat — only wrappers (typecheck/commit queue) wait.

## Task Switch While WIP Uncommitted

Trigger: new task while uncommitted/unpushed WIP exists.

1. Related (same ticket/branch) → continue, no compact.
2. Else: old WIP untouched, never auto-commit/delete. New task, no branch requested → after edits, `git stash push -u -m "<task-label>" -- <files>` (this task's files only). Report stash ref + files.
3. Drop stash → re-verify right before (`git stash list` + `show <ref>`: label/files match; refs stale, indices shift); mismatch/unsure → report, no drop. Verified → touch destroy marker from deny msg (one command; `git-rules-guard.sh`).

## Hotfix Flow

Flow → skill `hotfix-flow` (Skill Triggers). Always-on:
- After `-test` flow, back on `hotfix/*` → AUTO merge release ref + push before finishing. Enforced `hotfix-sync-gate.sh` (Stop block names ref/steps/skip; yields, marker kept, while usage gate blocks all tools).
- Review fixes on a branch with `-test` → fix+commit+push on `<branch>`, AUTO merge into `<branch>-test` + push, checkout back; `-test` freshness → skill `hotfix-flow`.

## MR Title & Description (user creates MR manually)

Flow → skill `mr-prep` (Skill Triggers). Always-on:
6. NO MR/tag creation → core.md MRs & Tags. Tag ask anywhere ("đánh tag") → name per skill `mr-prep` 5b, link `ref=<branch>` (`release`/`<p>/release`), never SHA (`tag-link-gate.sh`).
7. MR link sent this session → every later reply appends that SAME link to `**Summary:**` (none → add) till merged — no re-derive/desc refresh/push re-check (`mr-link.sh` injects pending, drops merged/deleted).

## Deploy Prod Ticket (diaflow Linear)

Flow → skill `deploy-prod` (Skill Triggers). Always-on:
- New deploy branch → from `release`, `deploy/DP-<deploy ticket>_deploy-<DD>-<MM>-<YYYY>`, no name ask; never copy others' non-`deploy/` names (`DP-XXXX/deploy-prod-*`).
- ANY merge+push into `deploy/*` (incl. re-merge after fix, outside a skill run) → move each merged ticket to `In Progress Prod` (fresh `get_issue`; skip IPP/Prod/Done). Enforced `deploy-push-status-remind.sh`.
- User-named branch → `deploy/*` → pre-merge check (skill `deploy-prod` 5a); flagged → ASK, never auto-merge.
- Only own, unblocked tickets merged/status-moved (skill `deploy-prod` Ownership + Blocked gates; commit half `git-rules-guard.sh`).

## OT Auto-Log

`ot-auto-log.sh` (only `.cwd` under `~/company/`) records OT (Sat/Sun whole day, weekday from 18:00; before 08:00 = previous workday) and asks OT type once per OT session — one chat asks, follow its deny/block msg verbatim; turns targeting only outside `~/company` → logged `none`. Type meanings, state files, CSV → skill `ot-report`.

## MR Review Feedback

Flow → skill `mr-review-feedback` (Skill Triggers). Always-on (every turn after feedback):
3. Nit-worth (also Code Review findings): reject = wrong/introduces bug/current correct, or low-value/over-engineering (const for semantically-fixed literal, one-use abstraction; worth vs cost per YAGNI/ponytail); real bug in rare case ≠ low-value → fix; comment findings never rejected (rewrite per core.md Code Comments). Reject actions → skill `mr-review-feedback` step 3.
8. Anti-trôi-chat: pending drafts re-verified each turn — fix needed → fix+commit+push, drop; still reject → re-print verbatim EVERY report + latest findings, cycle.

## Workflow Subagent Models

Workflow scripts: model per stage, no session-model inherit. Effort = my call per stage (low…xhigh, sized to difficulty; Subagent Model CAP; `max` denied). Enforced `workflow-model-gate.sh` (literal `model` + literal `effort` per `agent()`).

| Stage | model |
|---|---|
| Mechanical (extract/transform/dedup/label, gather) | `haiku` |
| Content (drafting, finding, single-dimension review) | `sonnet` |
| Hard (adversarial verify, judge, synthesis; verify agents; Claude review agents per Code Review risk rule) | `opus` |
