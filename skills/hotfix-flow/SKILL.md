---
name: hotfix-flow
description: Hotfix Flow procedure from global CLAUDE.md (hotfix/<ticket> branch, local repro → fix → re-verify, repro-server reuse, MR-to-dev `<branch>-test` flow incl. public-app, then merge release back into hotfix). Triggers - "tạo hotfix", "hotfix <ticket>", "MR public-app dev", and any MR targeting dev (`-test` flow, invoked from skill mr-prep). Use when the user says "tạo hotfix" / "hotfix DP-XXXX" / "MR public-app dev", or an MR into dev / public-app/dev is being prepared.
---

# Hotfix Flow

"tạo hotfix"/"hotfix <ticket>": id given → `hotfix/<ticket>` exists local/origin → checkout+pull; missing → create per Branch Base rule (CLAUDE.md) (touch branch marker before `checkout -b`); no ask, no reuse-vs-fresh prompt (overrides Task Hygiene (CLAUDE.md)). No id → ASK id first (branch name needs it).

Branch ready → AUTO, no ask: read bug (fresh `get_issue` desc+comments+attachments + user's words) → reproduce LOCALLY, never assume from code. Reproduced → fix (Debug route (CLAUDE.md Task Routing)) + sibling sweep (Code Review rule (CLAUDE.md)) → rerun repro: fixed + no nearby regression → report (repro, root cause, fix, result) for user check; no commit/push until asked. Can't reproduce → STOP, report tried + missing, ASK; never fix blind.
Repro server (save RAM): reuse a running dev server of ANY checkout (`pgrep -f "next dev|vite"` → `lsof` cwd+port → branch) if same app+remote and there, after `fetch origin release`: `rev-list --count HEAD..origin/release` = 0, extra commits miss bug area, app dir clean. Reused = browse only, never kill/restart/clear; report port. None fits → start mine. Verify fix → THIS checkout's server (served → reuse; else start mine), keep for user check, report port.

MR target release → prepare normal. Target dev → ALWAYS `-test`, ANY base, no detect, no ask. AUTO: checkout -b `<branch>-test` from tip (touch marker), merge `origin/dev` (deps changed → install first, Merge Branch 5-6 (CLAUDE.md)), push, MR `<branch>-test` → dev, checkout back; back on `hotfix/*` → AUTO `git merge origin/release` (public-app flow → `origin/public-app/release`) per Merge Branch rule 2-6 (CLAUDE.md), push, before finishing (Stop blocked till done: `hotfix-sync-gate.sh`; user says skip → rm its marker).
"MR public-app dev" → SAME flow, but branch = current prefix + `/public-app/<id>-test` (insert `public-app/` before id, append `-test`: `hotfix/DP-1652` → `hotfix/public-app/DP-1652-test`) from current tip; merge `origin/public-app/dev` (NOT `origin/dev`), push, MR → `public-app/dev`, checkout back.
Review fixes (any branch with `-test`): fix+commit+push on `<branch>`, AUTO merge into `<branch>-test` + push, checkout back. `git-rules-guard.sh`: `hotfix/*` deny dev-merge, `*-test`/`*_test` exempt; `*-test` merges origin/dev ONLY; commit/push OK on `<orig>-test`. Non-hotfix work branches unguarded → I hold line.
