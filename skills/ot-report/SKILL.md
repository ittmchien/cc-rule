---
name: ot-report
description: OT report procedure from global CLAUDE.md OT Auto-Log (net hours per day from ot-auto-log intervals, From/To, per-task Detail tagged Fix bug/release vs Additional adhoc task, CSV to ~/Downloads, archive ask). Triggers - "report OT", "tổng hợp OT", or Daily Report step 8 (month-end, auto). Use when the user says "report OT" / "tổng hợp OT", or the daily-report skill reaches month-end step 8.
---

# OT Report

Data sources (state dir, intervals/CSV columns, ot_type) = CLAUDE.md OT Auto-Log section.

Trigger "report OT"/"tổng hợp OT", or Daily Report step 8 (skill `daily-report`):
- Total = NET/day (gross on request): intervals (+`intervals-archive.csv`) clipped to OT window → union overlaps → gap <10 min = work, ≥10 = break → sum → nearest 0.5h; 0 → drop.
- From = first turn start (nearest half-hour); To = From + Total (`24h30` past midnight).
- Detail = `git log origin/dev --author=chien.tm` inside gross span (CSV + open marker), per task `DP-XXXX: <short phrase>; …` (ID from subject+footer; no ticket → phrase), never per-commit. Each task tagged by fresh `get_issue`: bug ("Issue -" title / Bug label / Actual-vs-Expected) → `Fix bug/release`; feature/improvement → `Additional adhoc task, specifically requested OT`; no ticket → commit type (`fix` → bug, else adhoc). Cell = one line per category, `<category>: <tasks>`, bug line first; day with only one → one line. Non-bug tasks → also flag sprint vs adhoc (adhoc = created ≤2d before OT / Urgent / ASAP or request date in title; sprint = long-running or in cycle before OT; OT after ticket Done = follow-up, unclear) → show list; logged `ot_type` (intervals/CSV) wins over Linear guess for non-bug tasks (`bug` → Fix bug/release, `adhoc` → Additional adhoc…) — missing → ASK which days were actually requested; user decides keep/drop per day, never auto-drop hours. Hours split per ticket from interval `ticket` when present.
- Chat = table only `Date,From,To,Total (hours),Detail`; file `~/Downloads/OT Log <Mon> <YYYY>_Chien Tran_Developer.csv` = prior months' layout (header block + total).
- Then ASK archive: CSV rows → `~/company/ot-auto-log-archive.csv`, intervals → `intervals-archive.csv`; open marker untouched; archived month's late-flushed row → skip.
