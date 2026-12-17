---
name: ot-report
description: OT report (net hours per day from ot-auto-log intervals, per-task Detail, CSV to ~/Downloads, archive ask; OT type meanings). Triggers - "report OT", "tổng hợp OT", or Daily Report step 8 (month-end, auto).
---

# OT Report

OT type (`ot_type`, one answer per OT SESSION, covers every chat in it; new OT session → asked again): `bug` = `Fix bug/release` (incl. self-initiated OT), `adhoc` = `Additional adhoc task, specifically requested OT` (someone requested it), `none` = personal work (not OT; excluded from CSV/report). Untyped turns take the session type at flush.

Data sources (written by `ot-auto-log.sh`):
- State dir `~/.claude/hooks/state/ot-log/` (NOT `~/.claude/state/`): `open-session` = `start,last-seen` (end = last stop; shared by all chats); `turn-start-<sid>` = per-chat turn start (parallel chats never drop each other's turns); `intervals.csv` = one `turn_start,turn_end,repo,branch,ticket,ot_type` per turn (ticket = `DP-XXXX` from branch; old rows 2 cols).
- New workday's first prompt flushes the session → `~/company/ot-auto-log.csv` (`start,end,ot_type`, gross span; one row per type, span from that type's intervals).

Report:
- Total = NET/day (gross on request): intervals (+`intervals-archive.csv`) clipped to OT window → union overlaps → gap <10 min = work, ≥10 = break → sum → nearest 0.5h; 0 → drop.
- From = first turn start (nearest half-hour); To = From + Total (`24h30` past midnight) = compressed window, never real first→last span (user choice).
- Sat/Sun only: merged work has gap ≥3h → longest one splits day once into 2 rows, same Date; each segment gets own Total/From/To per rules above; day total = sum. Detail → commits go to the segment whose gross span holds them (same per-task format). No gap ≥3h / weekday → one row.
- Detail = `git log origin/dev --author=chien.tm` inside gross span (CSV + open marker), cherry-picks deduped by subject; per task `DP-XXXX: <item>; <item>; …` (ID from subject+footer; no ticket → items only) = EVERY work item from that day's commits (spans many screens → name each) so scope justifies hours; never one-phrase summary/per-commit lines. Work only: no per-ticket hours, commit/file counts, real times, note rows. Task tag via fresh `get_issue`: bug ("Issue -" title / Bug label / Actual-vs-Expected) → `Fix bug/release`; feature/improvement → adhoc; no ticket → commit type (`fix` → bug, else adhoc). Cell = bug/release items first, adhoc items next line, NO category prefix (never `Fix bug/release:` / `Additional adhoc task, specifically requested OT`); one kind only → one line. Wording for BA: plain English, full items (screen + change), no code terms. Non-bug tasks → also flag sprint vs adhoc (adhoc = created ≤2d before OT / Urgent / ASAP or request date in title; sprint = long-running or in cycle before OT; OT after ticket Done = follow-up, unclear) → show list; logged `ot_type` (intervals/CSV) wins over Linear guess for non-bug tasks (`bug` → Fix bug/release, `adhoc` → adhoc line) — missing → ASK which days were actually requested; user decides keep/drop per day, never auto-drop hours.
- Chat = table only `Date,From,To,Total (hours),Detail`; file `~/Downloads/OT Log <Mon> <YYYY>_Chien Tran_Developer.csv` = prior months' layout (header block + total).
- Then ASK archive: CSV rows → `~/company/ot-auto-log-archive.csv`, intervals → `intervals-archive.csv`; open marker untouched; archived month's late-flushed row → skip.
