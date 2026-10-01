#!/usr/bin/env bash
# SubagentStart hook: inject backward-compat coding rule into every subagent.
# Separate from cbm-subagent-reminder (owned/overwritten by codebase-memory-mcp).
cat << 'REMINDER'
{"hookSpecificOutput":{"hookEventName":"SubagentStart","additionalContext":"Backward-compatible code: anything outside this change on old behavior (data/config/callers/API) keeps working, new on top. Internal code with all callers updated in same diff -> replace freely, no shims. Unsure old still needed -> keep it + `compat:` comment, list in report (main loop asks user). Drop old only if it is the bug or user asked."}}
REMINDER
