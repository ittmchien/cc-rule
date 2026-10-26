---
name: daily-report
description: Daily Report (previous-workday git window with 08:00 boundary, in-dev / not-in-dev / not-in-release split, Linear status, Vietnamese Done / Done before / Doing / Todo report sub-grouped by SWAT, -test branch cleanup, ack file to skip settled items, month-end OT report). Trigger - "daily report".
---

# Daily Report

Repo = cwd; unclear → ask. Me = chien.tm. Read-only EXCEPT step 7 `-test` cleanup + step 9 ack append.

Ack file `~/.claude/state/daily-report-ack.tsv` (missing = empty; read once at start) = settled items, TSV `<DP-ID|SHA|branch> <YYYY-MM-DD> <Linear status at ack|-> <reason>`. Acked → skip in Done before / Doing / step 6 / step 7 (never Done). Ack void (resurfaces) when own commit for it dated after ack date, or Linear status ≠ recorded.

Parallel: steps 1-3 (git, one Bash after `fetch --prune`) and step 4 (Linear `list_issues`) are independent → ONE message. Every `get_issue` (step 5 descriptions) → ONE message, never one-by-one. Step 7 ref checks → one Bash loop.

1. Window = previous workday ONLY, 08:00 boundary (pre-08:00 = previous day, as OT (CLAUDE.md OT Auto-Log)): Monday → `--since="last Friday 08:00" --until="today 08:00"` (Fri-Sun incl. weekend); else `--since="yesterday 08:00" --until="today 08:00"`. In-dev: `git log origin/dev --author=chien.tm --no-merges <window>` → grep `DP-[0-9]+`, dedupe, group by workday.
2. Not-in-dev: my DP branches/commits before window, not ancestor of origin/dev (`merge-base --is-ancestor`) → list, oldest first.
3. In-dev-not-in-release: per step-1 ID, `merge-base --is-ancestor <dev commit> origin/release`; not ancestor = chua len release. Split: all pending / partial.
4. Linear: `list_issues` assignee=me (+ my-name label if exists); status NOT in {Ready for Dev, Ready for Prod, Done} → group by status. Fields incl. `createdBy`, `labels`, `parentId` (SWAT, step 4b).
4b. SWAT per ticket (Linear user → SWAT, match on user name/email):
   - SWAT 1,2: Ngoc Ngo (ngoc.ngo), Nguyen Nguyen (nguyen.nm), Anh Nguyen (anh.nt)
   - SWAT 3: Hoangkun (hoang.lt), Nhu Tran (nhu.tth)
   - SWAT 4: phuc.tran, ly.ttc
   Order, first hit wins: ticket person labels (label name = user name, skip mine) → ticket `createdBy` → parent issue's labels → parent's `createdBy` (batched `get_issue`) → none = `Khác`. Labels span 2+ SWATs → first in SWAT order, line ends `(+SWAT N)`. Linear unreachable → all `Khác`, mark unverified.
5. Report VN: **Done / Done before / Doing / Todo**, ONE line per task, description inline (no summary block, no bare-ID lists): `- DP-XXXX — <việc làm, VN, ngắn> · <trạng thái>`. Inside EVERY section, sub-group by SWAT (step 4b) in order SWAT 1,2 → SWAT 3 → SWAT 4 → Khác: sub-header line `- SWAT 1,2`, its tasks indented below; empty sub-groups omitted.
   - Done = ONLY step-1 work (own dev commit INSIDE window).
   - Done before = step-4 ticket, code already in dev/release, own last commit BEFORE window. Flag "cần update status" ONLY on Linear ≠ git: status ∉ {Ready for Test, In Progress Prod, Failed Test} (QC/deploy waits), or Done/Prod while code not in dev.
   - Doing = code not in dev (step 2), or Linear In Progress/Failed Test/In Review without step-1 work.
   - Todo = Linear unstarted (Todo/Estimated/Backlog).
   Trạng thái = git state (chưa lên release / lên release một phần / chưa vào dev) + Linear status. Each ID once, highest section wins; every step 1-4 ID gets a line. Description = Linear title (`get_issue`, priority; same call gives step-4b fields) + my commit subjects; Linear unreachable → commits only, mark unverified.
6. After list, only if any: stale/superseded branches (content already in dev/release) + step-7 cleanup.
7. `-test` cleanup (after `fetch --prune`): per task branch in dev (tip ancestor of origin/dev, `merge-base --is-ancestor`), matching `*-test`/`*_test` (local + `origin/`). Any ref has commits not in dev (`git rev-list --no-merges origin/dev..<ref>`) → KEEP, list. Else local-only → `git branch -D` AUTO, no ask, list; on remote → AskUserQuestion multiSelect (one option per branch + "Xóa tất cả nhánh -test"), delete picked only (`branch -D` + `push origin --delete`). Destroy marker per delete command (`git-rules-guard.sh`). Task NOT in dev → never delete.
8. Month-end → OT report AUTO: today = month's last day, or that day is Sat/Sun and today = month's last Friday → after step 7 run OT report (skill `ot-report`), same reply, no ask. Compute via `date`, never eyeball calendar.
9. Report ends: "Chốt mục nào? (nói `chốt <ID/SHA/branch> [lý do]`)". `chốt X` (any time in session) → append ack line (today, fresh `get_issue` status or `-` if no ID, reason or `-`), confirm one line.
