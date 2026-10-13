---
name: daily-report
description: Daily Report procedure from global CLAUDE.md (previous-workday git window with 08:00 boundary, in-dev / not-in-dev / not-in-release split, Linear status, Vietnamese Done / Done before / Doing / Todo report, -test branch cleanup, month-end OT report). Trigger - "daily report". Use when the user says "daily report".
---

# Daily Report

Trigger: "daily report". Repo = cwd; unclear → ask. Me = chien.tm. Read-only EXCEPT step 7 `-test` cleanup.

Parallel: steps 1-3 (git, one Bash after `fetch --prune`) and step 4 (Linear `list_issues`) are independent → ONE message. Every `get_issue` (step 5 descriptions) → ONE message, never one-by-one. Step 7 ref checks → one Bash loop.

1. Window = previous workday ONLY, 08:00 boundary (pre-08:00 = previous day, as OT (CLAUDE.md OT Auto-Log)): Monday → `--since="last Friday 08:00" --until="today 08:00"` (Fri-Sun incl. weekend); else `--since="yesterday 08:00" --until="today 08:00"`. In-dev: `git log origin/dev --author=chien.tm --no-merges <window>` → grep `DP-[0-9]+`, dedupe, group by workday.
2. Not-in-dev: my DP branches/commits before window, not ancestor of origin/dev (`merge-base --is-ancestor`) → list, oldest first.
3. In-dev-not-in-release: per step-1 ID, `merge-base --is-ancestor <dev commit> origin/release`; not ancestor = chua len release. Split: all pending / partial.
4. Linear: `list_issues` assignee=me (+ my-name label if exists); status NOT in {Ready for Dev, Ready for Prod, Done} → group by status.
5. Report VN: **Done / Done before / Doing / Todo**, ONE line per task, description inline (no summary block, no bare-ID lists): `- DP-XXXX — <việc làm, VN, ngắn> · <trạng thái>`.
   - Done = ONLY step-1 work (own dev commit INSIDE window).
   - Done before = step-4 ticket, code already in dev/release, own last commit BEFORE window (shipped earlier, Linear status stale) → flag "cần update status".
   - Doing = code not in dev (step 2), or Linear In Progress/Failed Test/In Review without step-1 work.
   - Todo = Linear unstarted (Todo/Estimated/Backlog).
   Trạng thái = git state (chưa lên release / lên release một phần / chưa vào dev) + Linear status. Each ID once, highest section wins; every step 1-4 ID gets a line. Description = Linear title (`get_issue`, priority) + my commit subjects; Linear unreachable → commits only, mark unverified.
6. After list, only if any: stale/superseded branches (content already in dev/release) + step-7 cleanup.
7. `-test` cleanup (after `fetch --prune`): per task branch in dev (tip ancestor of origin/dev, `merge-base --is-ancestor`), matching `*-test`/`*_test` (local + `origin/`). Any ref has commits not in dev (`git rev-list --no-merges origin/dev..<ref>`) → KEEP, list. Else local-only → `git branch -D` AUTO, no ask, list; on remote → AskUserQuestion multiSelect (one option per branch + "Xóa tất cả nhánh -test"), delete picked only (`branch -D` + `push origin --delete`). Destroy marker per delete command (`git-rules-guard.sh`). Task NOT in dev → never delete.
8. Month-end → OT report AUTO: today = month's last day, or that day is Sat/Sun and today = month's last Friday → after step 7 run OT report (skill `ot-report`), same reply, no ask. Compute via `date`, never eyeball calendar.
