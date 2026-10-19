---
name: mr-prep
description: MR Title & Description procedure from global CLAUDE.md (user creates the MR manually - ask target, own commits only, review, conventional title with DP IDs, "## Changes" desc, prefilled GitLab/GitHub new-MR link, tag link for release). Triggers - ONLY explicit ask "chuẩn bị MR", "viết MR", "MR <branch>" (branch = target base, e.g. dev, release).
---

# MR Title & Description (user creates MR manually)

Trigger: ONLY explicit ask ("chuẩn bị MR", "viết MR", "MR <branch>" — branch = target `<base>`).

`MR_REVIEWER_ID` = `1654143` (@phamduylai; new id: `curl -s gitlab.com/api/v4/users?username=<name>`).

1. `<base>` named → use. Not named → ASK "MR vào đâu?", never auto-default; `release` ONLY on explicit deploy/release ask, never inferred (hotfix included). Target dev → `-test` flow (Hotfix Flow (skill `hotfix-flow`)); in `~/company/` + own changes affect admin-portal (check per skill `hotfix-flow`) → ALSO the admin-portal/dev MR (same skill, auto, second title/desc/link). Then PUSH current FIRST (`git fetch origin --prune`; unpushed/no upstream → `push -u origin <current>`), THEN merge `<base>` per skill `merge-branch`. While conflict resolution + queued typecheck (merge commit) run → steps 2-5 in parallel: draft title/desc, send link right away (branch already on origin; review per step 3 still applies). Merge commit passes → push → step 7 refresh.
2. Own commits only: `git log origin/<base>..HEAD --no-merges --author=chien.tm`; diff their files: `git diff origin/<base>...HEAD -- <files>`.
2b. MR → dev >50 files → stacked MRs ≤50 each: `<x>-test-N` built on `-(N-1)`, MR `-N` → `-(N-1)` (`-1` → dev), title `(N/total)`; auto-split by related files, no ask; each part → `-test` freshness (skill `hotfix-flow`). Enforced `mr-size-gate.sh` (push; user OK → one-shot marker).
3. Review still-unreviewed changes (skill `commit-flow`). Codex runs in background → meanwhile draft step 4 title/desc (+ admin-portal closure check when target dev); fixes landed → refresh desc from current diff before step 5. List branch's new `compat:` notes (`git diff origin/<base>...HEAD | grep '^+.*compat:'`) → user decides keep/remove.
4. Title (conventional + ticket ID(s) of the work actually done = `DP-XXXX` footers of step-2 commits, branch name only if none; several → `(DP-1, DP-2)`; e.g. `fix(builder): ... (DP-1652)`) only inside step-5 link. Desc = ONLY `## Changes` (bullet/change): show it; Stop hook `mr-desc-copy.sh` auto-copies the `## Changes` block. Target = `<base>`.
5. Prefilled "New MR" link: source+target+title only — desc NEVER in URL (stays step-4 block); `merge_request[description]=%20` blanks GitLab auto-fill (empty param ignored). Web host from `git remote get-url origin` (strip `.git`, `git@host:path` → `https://host/path`), URL-encode values:
   `<web>/-/merge_requests/new?merge_request[source_branch]=<current>&merge_request[target_branch]=<base>&merge_request[title]=<title>&merge_request[description]=%20&merge_request[reviewer_ids][]=<MR_REVIEWER_ID>`. GitHub → `<web>/compare/<base>...<current>?expand=1&title=<title>`.
   Before EVERY link send (incl. step 7): `git fetch origin --prune` → source branch on origin (`git ls-remote --exit-code --heads origin <current>`) and nothing unpushed (`git rev-list origin/<current>..HEAD` empty); else push per rules first (`push -u origin <current>`), re-check, then send. Exception: step-1 merge still in flight (unresolved / commit queued) → pre-merge own commits on origin suffice; merge commit pushed after typecheck.
   Show in chat as a markdown hyperlink on the target branch name, never a bare URL: `[<base>](<url>)` (e.g. `[dev](…)`, `[admin-portal/dev](…)`); several MRs → one link per line.
5b. `<base>` = `release`/`<p>/release` → AUTO after MR link: tag link per series `<web>/-/tags/new?tag_name=<next>&ref=<base>`. Series (`fetch --tags` first): diff touches `apps/<p>/` + `<p>-v*` tags exist → `<p>-v*`; touches elsewhere → `v*`; `<base>` = `<p>/release` → `<p>-v*` only. `<next>` = top `git tag -l '<series>' --sort=-v:refname` + patch. Note: tag AFTER merge.
6. NO MR/tag creation (no glab/gh/API) — text + links only. Enforced `git-rules-guard.sh` (mr/pr/release create, glab/gh api + curl writes to MR/PR/tag/release endpoints, `git tag <name>`, push of tags).
7. MR prepared this session → every later done-report on that branch ENDS with MR link (step 5: push check + hyperlink) + desc (auto-copied), refreshed from current diff.
