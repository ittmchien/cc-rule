---
name: mr-review-feedback
description: MR Review Feedback procedure from global CLAUDE.md (verify each pasted reviewer finding, ownership check, reject → English reply draft only, mechanical fix → commit+push with review score in body, logic change → stop and propose). Trigger - ONLY when the user's message says "code review" (pasted MR review feedback). Use when the user pastes reviewer comments with the words "code review".
---

# MR Review Feedback

Trigger: ONLY user's message says "code review" (pasted feedback).

1. Verify each finding first (superpowers:receiving-code-review) — no blind fixes.
2. Ownership (`git blame` / `git diff <base>...HEAD`, `<base>` = MR target, ask if unknown): not in user's own branch changes (incl. kept-ours) → do NOT edit, draft reply comment (ALWAYS English) to paste in MR. Own → continue.
3. Reject (suggestion wrong/introduces bug/current correct, OR low-value/over-engineering — const for semantically-fixed literal, one-use abstraction, etc.; worth vs cost per YAGNI/ponytail; real bug in rare case ≠ low-value → fix) → touch NO code (no logic, no comment, no commit) — ONLY raw-text English reply draft in chat, copy-paste block. Repeated rejected finding (match `Review score` commit body / earlier draft) → re-verify; still reject → report + resend draft AUTO (no ask), note repeat; reviewer right → normal fix flow.
4. Mechanical/peripheral (naming, types, style, small refactor, edge case keeping intended behavior) → fix (per Code Comments rule (CLAUDE.md)) + sibling sweep (Code Review rule (CLAUDE.md)), commit, push auto. Commit gates deny in turn (debug scan, review incl. `[cleanup]` pass, docs sync) → self-resolve each (touch marker per its instructions), retry, never stop to ask — except the cleanup skip marker (user OK only). Branch has `-test` counterpart → after push, propagate per Hotfix Flow (CLAUDE.md, "Review fixes" line).
5. Fix would change logic user just built (behavior, flow, business rules, API shape) → STOP, propose, wait.
6. Fix commit BODY embeds review sent — score verbatim (e.g. `Review score: 7/10`) + each finding one line (`- <finding>: fixed/rejected/skipped`). Subject conventional.
7. Report: fixed / rejected (draft only, no code) / skipped (why) / comment drafted / awaiting approval.
8. Anti-trôi-chat: pending drafts re-verified each turn — fix needed → fix+commit+push, drop; still reject → re-print verbatim EVERY report + latest findings, cycle.
