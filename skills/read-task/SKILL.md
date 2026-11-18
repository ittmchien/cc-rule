---
name: read-task
description: Read Task → Bug Auto-Fix (fresh Linear/ClickUp fetch + summary; DP bug → auto branch, repro → fix → re-verify; else summarize and wait). Trigger - "đọc task", "xem task" + ticket (`DP-XXXX`, `CU-<id>`), or a Linear/ClickUp task link (`linear.app/…/issue/…`, `app.clickup.com/t/<id>`) that is the whole message or comes with đọc/xem. Link inside another request ("commit push, ticket <link>") ≠ trigger.
---

# Read Task → Bug Auto-Fix

Fresh fetch (desc + comments + attachments) → summarize: `DP-XXXX`/Linear link → `get_issue`; `CU-<id>`/bare ClickUp id/`app.clickup.com/t/<id>` → `clickup_get_task` + `clickup_get_task_comments`, then wait (no auto-fix); unsure which → ASK.

DP bug (Bug type/label, or desc = broken behavior) → AUTO, no ask (counts as user-asked branch: touch branch marker), core.md Existing Work Check first:
- Urgent prod (user says "hotfix", or issue explicitly says prod/live/customer broken, or priority Urgent) → skill `hotfix-flow` (`hotfix/dp-xxxx-<short-kebab>`). Code in `origin/release` alone ≠ hotfix.
- Else → `fix/dp-xxxx-<short-kebab>` per core.md Branch Base & Sync, same repro → fix → re-verify loop as `hotfix-flow`; no commit until asked.

Not a bug (feature/task/question) → summarize only, wait.
