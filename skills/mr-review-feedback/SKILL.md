---
name: mr-review-feedback
description: MR Review Feedback (verify each pasted finding, ownership check, reject → reply draft only, fix → commit+push with review score, deploy MR → fix on `deploy/*`, logic change → propose). Trigger - ONLY when the user's message says "code review" (pasted MR review feedback); a request to review ("code review this/the/my/branch/diff/pr/mr/nhánh", "code review cho/giúp/lại/đi") ≠ trigger.
---

# MR Review Feedback

1. Verify each finding first (superpowers:receiving-code-review) — no blind fixes.
2. Ownership (`git blame` / `git diff <base>...HEAD`, `<base>` = MR target, ask if unknown): not in user's own branch changes (incl. kept-ours) → do NOT edit, draft reply comment (thread language per core.md Language; no thanks) to paste in MR. Own → continue.
3. Reject (criteria: CLAUDE.md MR Review Feedback 3) → touch NO code (no logic, no comment, no commit) — ONLY raw-text reply draft (thread language per core.md Language) in chat, copy-paste block, no thanks/pleasantries. Repeated rejected finding (match `Review score` commit body / earlier draft) → re-verify; still reject → report + resend draft AUTO (no ask), note repeat; reviewer right → normal fix flow.
4. Mechanical/peripheral (naming, types, style, comments, small refactor, edge case keeping intended behavior), within the finding's lines/files → fix (comments per core.md Code Comments) + sibling sweep (core.md Confirmed Bug & Sibling Sweep), commit, push auto. Commit gates deny in turn (debug scan, review incl. cleanup (`simplify`) pass, docs sync) → self-resolve each (touch marker per its instructions), retry, never stop to ask — except the cleanup skip marker (user OK only). Branch has `-test` counterpart → after push, propagate per CLAUDE.md Hotfix Flow (review fixes); MR source `deploy/*` → 4b instead.
4b. Deploy MR (source `deploy/*`) → checkout + pull it, fix, commit (footer = DP ID of ticket owning fixed code, via `git blame`), push at once. No source-branch fix, re-merge, `-test` or dev MR — dev gets it via later release → dev sync (not mine).
5. Fix changes logic user just built (behavior, flow, business rules, API shape), visible UI (layout, copy, style), or goes beyond the finding's lines/files → STOP, propose (`file:line` + change), wait (core.md Scope Discipline).
6. Fix commit BODY embeds review sent — score verbatim (e.g. `Review score: 7/10`) + each finding one line (`- <finding>: fixed/rejected/skipped`). Subject conventional.
7. Report: fixed / rejected (draft only, no code) / skipped (why) / comment drafted / awaiting approval.
8. Anti-trôi-chat → CLAUDE.md MR Review Feedback 8.
