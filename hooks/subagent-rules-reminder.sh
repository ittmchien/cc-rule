#!/usr/bin/env bash
# SubagentStart hook: inject backward-compat coding rule + core global rules into
# every subagent (Explore/Plan agents don't load CLAUDE.md, so restate them here).
# Separate from cbm-subagent-reminder (owned/overwritten by codebase-memory-mcp).
# Built with jq so the JSON stays valid however the text changes.
jq -cn --arg c 'Backward-compatible code: anything outside this change on old behavior (data/config/callers/API) keeps working, new on top. Internal-only old path -> keep it + `compat:` comment, list in report (main loop asks user keep vs remove). Drop old only if it is the bug or user asked. Core rules: No Fabrication - verify every factual claim (cite file:line), label anything unverified as guess; search code with MCP tools (codebase-memory / codegraph) first, then text search with rg (ripgrep) - never grep -r / xargs grep; all work output (code, comments, commits, docs) in English; user-facing text needs i18n keys (no hardcoded strings); one purpose comment atop each edited block.' \
  '{hookSpecificOutput:{hookEventName:"SubagentStart",additionalContext:$c}}'
