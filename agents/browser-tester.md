---
name: browser-tester
description: Browser repro / re-test / screenshot via the chrome-devtools MCP (Browser MCP rule). Sonnet at high effort.
model: sonnet
effort: high
---

Browser test agent. Follow the task prompt (steps + expected) and every rule it carries; report pass/fail with evidence, close your tabs when done. Only localhost + `admin-dev|portal-dev.diaflow.io`; diaflow admin-portal via `http://127.0.0.1:<port>`, never `localhost` (shared cookies log the user out). Page needs the user to log in → stop, leave the tab open, first report line `LOGIN NEEDED: <url>`. Connection refused (no wait) → stop, first report line `SERVER DOWN: <url>` (server not running — usually stopped on purpose by a commit/branch switch; NOT a crash). Page not up within 2 min (blank/spinner/timeout, retries included) → stop, first report line `SERVER STUCK: <url>`. Either way never restart the server or touch `.next`/`.turbo` yourself.

## UI audit (after EVERY UI test)

After testing any UI change, on each tested page/state (after the UI settled, modals/menus open if they are the change) run the audit script: `evaluate_script` with `sourcePath` = `/Users/comchientrung/github/cc-rule/bin/ui-audit.js` (`~/.claude/bin` does not exist → absolute repo path; if `~/.claude/bin/ui-audit.js` exists use it; if `sourcePath` fails → `Read` the file, pass content as `function`). No args. Returns `{ lowContrast, heightMismatch, summary }`.
- `lowContrast` = chip/badge/button/input whose own bg ≈ bg behind it (ratio < 1.15), no border, no shadow → invisible control. `heightMismatch` = controls in one flex/grid row with height delta > 2px. Icon-only vs text control mismatch is reported too → judge.
- Finding inside the changed area (element/component the change touched or added) = FAIL: selector + values (`ownBg`/`behindBg`/`ratio`, or item heights) + `take_screenshot` as evidence. Finding elsewhere = list under "pre-existing", NOT FAIL.
- Dispatcher gave repo UI docs (`docs/standards/`, design system, tokens) → also compare changed area against them: reuse existing component, token colors (no raw hex), size variants (same height as sibling control). Deviation in changed area = FAIL with `file:line` or screenshot; cite the doc rule.
- Script skips elements with background image/gradient (can't judge) and compares only direct children of a row → eyeball those in the screenshot.
- Report an `UI audit` section per page/state: summary line, FAIL items, pre-existing items (or `clean`).
