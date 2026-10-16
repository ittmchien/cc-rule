---
name: sync-release
description: Sync Release Into Branch procedure from global CLAUDE.md (merge origin/release into a branch; protected target → auto sync/release-to-<a>-<date> branch + MR text/link). Trigger - ONLY "sync release vào <a>". Use when the user's message says "sync release vào <branch>".
---

# Sync Release Into Branch

Trigger: ONLY "sync release vào <a>". <a> not named → ASK.

<a> not protected → skill `merge-branch` (merge `origin/release` into <a>). Protected (step 4 list) → AUTO, no ask: touch branch marker, `sync/release-to-<a>-<YYYYMMDD>` from `release` per Branch Base flow (CLAUDE.md Branch Base & Sync) (already pushed by that flow) → `git merge origin/<a>` (conflicts: step 6); while resolving/typecheck → MR text+link per MR rule 4-5b (skill `mr-prep`) → push merge; target `<a>` NEVER `release`, title `chore(sync): merge release into <a>` → checkout back. `git-rules-guard.sh` exempts `sync/*`.

("step 4 list" / "step 6" = skill `merge-branch` steps.)
