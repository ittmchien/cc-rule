#!/bin/bash
# SessionStart (async), CLAUDE.md "Browser MCP": profile upkeep without waiting for the next
# MCP start — prune dead sessions' clones (cookies merged first), trim oversized caches of
# idle master profiles. Never blocks, prints nothing.
. "$(dirname "$0")/browser-cookie-sync.sh" || exit 0
prune_clones
trim_master_caches
exit 0
