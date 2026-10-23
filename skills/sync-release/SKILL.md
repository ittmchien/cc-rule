---
name: sync-release
description: Sync Release Into Branch (merge origin/release into a branch; protected target → auto sync/release-to-<a>-<date> branch + MR text/link). Trigger - ONLY "sync release vào <a>".
---

# Sync Release Into Branch

<a> not named → ASK.

<a> not protected → skill `merge-branch` (merge `origin/release` into <a>). Protected (skill `merge-branch` 4 list) → AUTO, no ask: touch branch marker, `sync/release-to-<a>-<YYYYMMDD>` from `release` per CLAUDE.md Branch Base & Sync flow (already pushed by it) → `git merge origin/<a>` (conflicts: `merge-branch` 6); while resolving/typecheck → MR text+link per skill `mr-prep` 4-5b → push merge; target `<a>` NEVER `release`, title `chore(sync): merge release into <a>` → checkout back. `git-rules-guard.sh` exempts `sync/*`.
