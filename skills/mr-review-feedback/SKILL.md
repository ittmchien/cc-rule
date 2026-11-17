---
name: mr-review-feedback
description: MR Review Feedback (verify each pasted reviewer finding, ownership check, reject → reply draft only (thread language), mechanical fix → commit+push with review score in body, deploy MR → fix straight on `deploy/*`, logic change → stop and propose). Trigger - ONLY when the user's message says "code review" (pasted MR review feedback).
---

# MR Review Feedback

1. Verify each finding first (superpowers:receiving-code-review) — no blind fixes.
2. Ownership (`git blame` / `git diff <base>...HEAD`, `<base>` = MR target, ask if unknown): not in user's own branch changes (incl. kept-ours) → do NOT edit, draft reply comment (thread language per CLAUDE.md Language; no thanks) to paste in MR. Own → continue.
3. Reject → CLAUDE.md MR Review Feedback 3 (criteria, no code touched, thread-language draft only, repeats).
4. Mechanical/peripheral (naming, types, style, comments, small refactor, edge case keeping intended behavior) → fix (per Code Comments rule (CLAUDE.md); comment findings never rejected) + sibling sweep (Code Review rule (CLAUDE.md)), commit, push auto. Commit gates deny in turn (debug scan, review incl. cleanup (`simplify`) pass, docs sync) → self-resolve each (touch marker per its instructions), retry, never stop to ask — except the cleanup skip marker (user OK only). Branch has `-test` counterpart → after push, propagate per Hotfix Flow (CLAUDE.md, "Review fixes" line); MR source `deploy/*` → 4b instead.
4b. Deploy MR (source `deploy/*`) → checkout + pull it, fix, commit (footer = DP ID of ticket owning fixed code, via `git blame`), push at once. No source-branch fix, re-merge, `-test` or dev MR — dev gets it via later release → dev sync (not mine).
5. Fix would change logic user just built (behavior, flow, business rules, API shape) → STOP, propose, wait.
6. Fix commit BODY embeds review sent — score verbatim (e.g. `Review score: 7/10`) + each finding one line (`- <finding>: fixed/rejected/skipped`). Subject conventional.
7. Report: fixed / rejected (draft only, no code) / skipped (why) / comment drafted / awaiting approval.
8. Anti-trôi-chat → CLAUDE.md MR Review Feedback 8.
