#!/bin/bash
# Browser MCP rule: Playwright MCP on real Chrome with its own persistent
# profile — log in once, sessions persist. Extension mode is out: it loses the
# tab after navigation (microsoft/playwright-mcp#1465, open).
# ponytail: one profile dir = one Playwright session at a time (Chrome locks it).
PROFILE_DIR="${PLAYWRIGHT_MCP_PROFILE_DIR:-$HOME/.cache/playwright-mcp/devtify}"
mkdir -p "$PROFILE_DIR"
exec npx @playwright/mcp@latest --browser chrome --user-data-dir "$PROFILE_DIR" "$@"
