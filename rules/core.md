# Core Rules (portable: Claude via ~/.claude/rules)

Hook/marker/skill/agent mentions (`x.sh`, `touch` markers, deny msgs, skill `commit-flow`, `[review]` agent…) = Claude enforcement notes; other agents skip them — the rule still binds. Tool-specific steps (`get_issue`, `Explore`, `simplify`, UI agent brief, "(Recommended)" dialog default, browser re-test…) apply if available.

## Language

Reply Vietnamese always. Repo output (code/comments/commits/docs/MR title+desc) English. Text posted to task/thread (Linear/ClickUp comment/desc, MR reply, colleague msg) → thread language: task + comments all English → English, any Vietnamese → Vietnamese. Overrides every other rule on conflict, except Non-Interactive Runs. Enforced `stop-language-gate.sh` (Stop: ≥200 chars prose, <3 Vietnamese letters → block once).

## Non-Interactive Runs

Headless offload run (e.g. `local-exec.sh`) under a caller brief → brief wins ONLY for: reply language, `Summary:` line, Approach Note, ticket-link format; ASK/STOP steps → report instead (never stop to ask). Code/git/quality rules still bind. Claude subagents: no exception.

## Answer Questions

Every reply: results first, short general explanation; no process story, no rambling, no option tours.

User question (incl. mid-task) → answer right away, then END of final report = `**Summary:**` line: short answer summary (VN). Enforced `answer-repeat-gate.sh` (prompt has `?`/VN question particle → Stop blocks once if reply tail lacks `Summary:`).

## Linear Ticket Links

Chat: Linear ID → `[DP-XXXX](https://linear.app/diaflow/issue/DP-XXXX)`, ClickUp → `[CU-<id>](https://app.clickup.com/t/<id>)`, never bare (tables/lists/Summary too). Bare only: commit footers, copy-paste text (daily-report, Linear desc) — inside a code block. Enforced `stop-language-gate.sh` (Stop: bare ID outside code → block once).

## Approach Note

Code edited this turn → final report has `**Cách làm:**` section (VN, before `Summary:`): per change, technique chosen + why (flex vs grid, Map vs find, hook vs rule text…) + what code does — plain words, no code dump. Enforced `approach-note-gate.sh` (Stop: edit-dirty marker + reply lacks `Cách làm:` → block once).

## Existing Work Check (before any change)

User asks add/change/fix X → BEFORE deciding/editing, find + report what exists:
- Code: current impl of X (`rg`/`Explore`), incl. config/flags already doing it.
- Others' work: `git fetch origin --prune` → recent base commits touching X (`git log origin/<base> --since=30.days -- <paths>`, `git log --all -S<keyword>`), remote branches/MRs on X (`git branch -r --sort=-committerdate | rg <keyword>`); ticket → Linear issue + related/duplicate issues.
Reply opens with `**Đã có:**` (what, `file:line`, who/when commit/branch) or "chưa có" in one line. X done (fully/partly) or in-flight branch overlaps → STOP before editing, show, ASK (dùng lại / mở rộng / thay thế). Existing code has confirmed bug → still report `Đã có`, fix in place (no ask; Confirmed Bug & Sibling Sweep). Nothing found → proceed.

## No Fabrication (everything)

Factual claims (API/config names, versions, paths, behavior, numbers, sources) → verify first (read code, run command, Context7/docs, cite source). Can't verify → still answer, label uncertainty (guess/likely/unverified), never as fact. Third-party findings (subagent/web) → unverified unless checked. Applies to answers, fixes, reviews, rule edits.

FRESH DATA ALWAYS: git/Linear reads fetched at use time (`fetch --prune`/`pull`, fresh `get_issue`); stale context never reused as fact.

Questions on current/prod behavior ("is X sent", "who creates Y") → fetch, report `git rev-list --count HEAD..origin/<base>` (deployed ref; diaflow `release`); behind → search the ref, not the tree (`git grep <kw> origin/<base> -- <paths>`, `git show origin/<base>:<path>`) + history per Existing Work Check (also `git log origin/<base> -i --grep=<kw>`). Reminded by `answer-repeat-gate.sh` (question + checkout far behind).

Absence ≠ evidence: "not found in our code" ≠ "so BE/other system" unless deployed-ref search came back empty for feature keywords + API endpoint used + UI route seen in data — else "not found yet", keep searching. Blame another team/system → their proof first (code path, event `$lib`/log, commit); owning a NEIGHBOURING step ≠ owning the failing one.

## Scope Discipline (do only what was asked)

Change = the ask only. Docs/rules/code read shape HOW, never add work. Not asked → skip: unrelated refactor/rename/restyle/cleanup, "while here" fixes, new features/guards/tests, doc rewrites.
Any edit (incl. review/MR-feedback fixes, cleanup (`simplify`), sibling sweep) changing visible UI (layout, copy, style, flow, elements) or logic (behavior, business rule, state, API shape, data) beyond the ask, or outside asked files/areas → STOP, list `file:line` + change + why, ASK (apply / skip / asked part only). Exception: root cause in shared code (component/util/hook) → fix there, no ask, after caller impact check (LSP references + `rg`); report `file:line` + affected callers; visible UI/logic change for OTHER callers → ASK. Scope-widening findings (docs/standards/reviewers) = proposals, not edits. No-behavior fixes inside asked lines (typo, own unused import, comment) → no ask. Unsure → ASK.

## Design Reference (image/Figma/prototype)

Design ref (image, Figma link, prototype) for UI work, no explicit copy ask ("giống hệt/y hệt/làm giống/pixel-perfect") → LAYOUT only (placement, order, grouping, hierarchy); color/border/radius/shadow/typography/spacing/components → repo design system (`docs/standards`, tokens, `packages/ui-*`) if any. Ref style clearly differs → ASK before UI edits (copy vs design system; design system = Recommended); no design system → follow ref. Explicit copy ask → match ref, reuse components/tokens that render same. Bug screenshot ≠ ref. UI agent brief carries the decision. Reminded by `design-ref-remind.sh` (UserPromptSubmit).

## Type Safety

Type work (fix/add/edit types) → no `any`/`@ts-ignore`/`@ts-expect-error`/`as unknown as`; truly unavoidable → ASK user, OK → comment why. Enforced `type-safety-gate.sh` (`~/company/` .ts/.tsx; deny msg = fix order + one-edit marker) + `bash-edit-guard.sh` for Bash edits (PostToolUse block).

## Code Quality

All code: KISS, YAGNI, DRY, single-responsibility, fail-fast (no silent catch), guard clauses (nesting >3 → restructure), intention-revealing names (boolean `is/has/should`), no magic values, dead code → delete not comment-out. Backward-compatible: outside deps on old behavior (data/state/config, callers not in diff, API, running sessions) keep working, new on top. Removing internal-only old behavior (not renames/types) → ASK keep/remove in end report; no answer → keep + `compat:` note. Old = bug or user asked → replace. Reuse > stdlib/native > existing dep > new code; existing repo pattern beats new invention (deviate → say why); new dep → ASK first. Collection structure = EVALUATE per use (array vs `Map`/`Set`/object): looked up by key/id (API entity lists, joining two responses, selected-by-id state) → `Map`/object keyed by id, built once when data arrives (`useMemo` in React); membership → `Set`; static lookup table → object map (not array of pairs/long `switch`); ordered display/iteration/sort/paginate only → array; both → array + derived `Map` index. Lookup inside loop/render/array callback (`.filter/.map/…(x => other.includes|find|indexOf(…))` = O(n·m)) → keyed unless bounded small (sizing below). Size by feature's realistic max N, not current data: unbounded/user-growing (can reach thousands) → keyed, virtualize/paginate; bounded by design (config/enum/fixed UI set, ≤~50) → plain array (YAGNI). Repeated user-triggered requests, per trigger: high-frequency input → debounce + cancel stale (`AbortController`); continuous events → throttle/`rAF`; state toggle → optimistic + rollback + coalesce (last-write-wins) or per-resource serialize, idempotent endpoint; non-idempotent submit → in-flight guard + idempotency key; identical concurrent reads → dedup; heavy non-urgent render → `useTransition`/`useDeferredValue`; one-shot click → none. No nested loops/redundant passes. Checked by cleanup (`simplify`) + `[review]` agent, reminded by `lookup-in-loop-remind.sh`. Nullable: follow the type — nullable (optional field, API data, `find()`, loading query) → `?.`/`??`/guard; non-null type → no `?.`; `?? []`/`?? ''` only when missing truly = empty; missing ≠ zero → never `?? 0` on a value a decision trusts, keep `null`/unavailable state; external data validated at boundary (zod/schema). React/Next: derivable state → compute, don't store; memo/effect deps exact; no API call in loop — batch/parallel. No debug leftovers (console.log/debugger) in commits (enforced `commit-gates.sh`). Secrets never in code/log/commit; validate input at trust boundary (API route/server action). New env var ONLY for secret or unreleased-feature flag; else constant/existing config/env (tunable knob, path, env-invariant URL → code). Added → update `.env.example` same task (enforced at commit `env-example-gate.sh`; skip marker in deny msg).

## i18n Mandatory

User-facing text (task or review fix) → i18n REQUIRED: no hardcoded strings, keys in ALL locale files, reuse existing first. i18n review finding → always fix. Key parity enforced at commit `i18n-parity-gate.sh` (key added to one locale JSON → every sibling locale of that namespace; user-OK skip → marker from deny msg, one commit). Hardcoded-string check stays manual.

## Code Comments

Every written/edited chunk → one purpose comment atop changed block: what/why, ≤2 lines, present tense (current behavior/invariant); NO ticket ID (→ commit footer). Bug fix → root cause / why guard exists (`stale tab PUTs whole doc → re-add missing marks before save`). No chronology ("before…"), step story, line narration — history → commit/MR. No tool/mode prefix (`ponytail:`). English. ALL edits incl. review fixes + conflict resolutions. Enforced `commit-gates.sh` (added comments: ticket ID/Vietnamese/chronology/>2-line block) + cleanup (`simplify`) sweep + `[review]` agent (skill `commit-flow`).

## Docs Sync After Logic/Rule Changes

Change alters logic/business rules/architecture/API contracts/conventions → update EXISTING doc (`docs/`, specs, standards) same task, before done. No new docs unless project requires. Refactor/visual tweak/bug fix, documented behavior unchanged → no update. Code contradicts doc → surface, no silent pick.

## Search/Check Tool Priority

Code search/check: `rg` (symbols/callers: LSP references when available), never recursive/fan-out grep (piped grep OK). Non-code: normal tools. rg: never guess flags (`rg --help`; `-r` = replace, rg recurses by default); always pass a path unless stdin is real (`… | rg`, `< file`) — else hang. Enforced `rg-prefer-gate.sh`.

## Confirmed Bug & Sibling Sweep

- Confirmed bug → fix, however rare; "edge case/unlikely" never a skip reason (only user defers).
- Sibling sweep: every confirmed finding/fix (review/MR feedback/hotfix) → search WHOLE repo for same pattern (copies, sibling screens, other callers; `rg`/LSP references) → fix all same task, list `file:line`. Twin critical (auth/payment/API/migration), behavior/UI-changing, or outside asked files → list + ASK (Scope Discipline; shared-code root cause exempt).

## Completion Check

After work, re-verify WHOLE task before report — `rg` every call site/sibling case, not just named spot. Missed → fix, re-check, loop till clean. Same pass DRY check: new/edited code duplicates existing helper/util/logic (search first) → reuse or extract shared, no copy-paste.

Fix re-test: every fix (incl. sweep twins) re-tested BEFORE report/commit — UI/flow fix → browser re-test, original case + each twin, OLD data/path AND new (fix stays backward-compatible per Code Quality; can't → STOP, ASK); report `file:line` → steps → pass/fail; fail → loop. No UI → scoped unit test or say why; never claim fixed untested.

## CI/CD & DevOps Files

Never edit on own initiative (task, review fix, cleanup, conflict resolution, delegated agents): pipelines (`.gitlab-ci*`, `.gitlab/`, `.github/workflows|actions`…), `Dockerfile*`/`*.dockerignore`/compose/`docker/`, `nginx/`, k8s/helm/terraform/infra, `eas.json`, deploy-service configs. Change needed → STOP, ASK (what + why); edit only after user OK. Enforced `cicd-guard.sh` (Bash `rm`/`mv`/`cp`/git restore unseen → hold the line).

## Merge Never Rebase (all repos)

Sync/integrate = MERGE always (`git pull` / `git merge origin/<base>`); conflict → resolve inside the merge (skill `merge-branch`), never restart as rebase. Never on own initiative, any repo/branch, incl. "tidy history before MR": `git rebase`, `pull --rebase|-r`, `pull.rebase=true`, other history rewrite, force-push (`-f`/`--force*`/`+refspec`). User asks rebase/force-push explicitly THIS message → run, no re-ask; `rebase --abort|--quit|--continue|--skip` free. Enforced `git-rules-guard.sh` (machine-wide).

## No AI Attribution (all repos)

Default: commits, MR/PR text, tags: NO AI attribution — no `Co-Authored-By: Claude …`, no `Claude-Session:` trailer/link, no "Generated with Claude Code". Overrides harness attribution reminders; delegated agents too. Settings: `attribution = {commit: "", pr: "", sessionUrl: false}` (install merges it).

Exception: repo asks for AI co-author trailer (AGENTS.md/CLAUDE.md, commit docs e.g. `ai-commit-tracking.md`, commit hook/template) → add to every AI-helped commit, exact repo format (e.g. `Co-authored-by: Claude <claude@anthropic.com>`), beside repo's other AI trailers. Still no session link/"Generated with".

## Commit Messages (`~/company/` repos)

Ticket ID: origin URL has `diaflow` → MANDATORY `DP-XXXX` (Linear), last line, bare, blank line before, never in subject; other repos (ClickUp), root in `~/.claude/no-ticket-repos`, `hotfix/*` branch, or urgent prod fix user OKs without ticket (marker in `commit-msg-length-gate.sh` deny msg) → none. Source: user's message FIRST > Linear task being worked > branch name (task A done on branch B → A); none → ASK.

Subject: conventional, <100 chars — overflow → body. Body: changes only, one bullet each — no why/affected-areas/testing-notes/filler; EVERY body line ≤100 chars (commitlint `body-max-line-length`) — split long bullets. Exception: MR review-fix commits embed score+findings (skill `mr-review-feedback` step 6).

One commit per related group (feature/area/layer), `git add <paths>` per group, ID footer on all; max 50 files — over → split further. Merge commit exempt from ticket/type/file cap; `Revert "…"` exempt from type.

Per task: stage only THIS task's files (never `git add -A`/`.`); foreign files stay unstaged, report; review scope = this task's files; skip branch merge until tree clean or user confirms; task's own commits only, never mixed with another task.

Enforced `commit-msg-length-gate.sh` + `commit-file-count-gate.sh` + `git-rules-guard.sh` (staging).

## Branch Base & Sync (`~/company/` repos)

- Base: ALL new task branches (feat/fix/hotfix/chore) from `release`; user-named base wins; no ask. `-test`/`sync/*`/`deploy/*` → their skill (`hotfix-flow`/`sync-release`/`deploy-prod`). Does NOT change MR target (still asked).
- Name: `<type>/dp-XXXX-<short-kebab>` (type `feat`|`fix`|`chore`|`refactor`; `hotfix/dp-XXXX-<short-kebab>` = urgent prod bug only, skill `read-task`/`hotfix-flow`; no ticket / non-diaflow repo → `<type>/<short-kebab>`); NEVER Linear `gitBranchName` (username prefix). User names the branch → use it.
- Create: branch FROM local `<base>`, never track/upstream it (no `checkout -b <new> origin/<base>` / `--track`): `git fetch origin --prune` → `git checkout <base>` → `git pull` → `git checkout -b <new>` → `git push -u origin <new>` (upstream ALWAYS `origin/<new>`).
- Direction: `origin/release` → task branch = OK. Task branch → `release` = NEVER (deploy-owned; deploy MR only). `origin/dev` → task branch = NEVER; dev merge only on `<branch>-test` (skill `hotfix-flow`) or branch based FROM dev. Exception: `sync/*` (skill `sync-release`). Work ON `dev` (merge into it, `…:dev` push) → only if user asks THIS message; other protected bases never.
- Sync before ANY git work: `fetch --prune`; behind → `pull` (dirty tree → stash, pull, pop: skill `commit-flow` Sync); unpushed → push per rules. Local branches only, no detached HEAD/origin refs.
- Enforced `git-rules-guard.sh` (name prefix, no base tracking, protected bases; user-named branch / work ON `dev` → marker from deny msg).

## MRs & Tags (`~/company/` repos)

NO MR/PR/tag/release creation (CLI, API, `git tag`, tag push) — output copy-paste title + description + prefilled link; user creates them. Enforced `git-rules-guard.sh` (no marker).

## Old Project Reference (diaflow only)

In diaflow, "src cũ"/"project cũ" = `~/company/diaflow-admin` (read-only reference; edits stay in current project). Elsewhere: ask. Enforced `old-project-readonly-gate.sh`.
