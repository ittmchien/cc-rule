---
description: Index (or re-index) the current repo into codebase-memory-mcp knowledge graph
argument-hint: '[path] (default: cwd)'
---
Index the repository into the codebase-memory knowledge graph:

1. Target path = `$ARGUMENTS` if given, else current working directory. If cwd is not a repo root (no .git / package.json / pyproject.toml), ask which repo to index.
2. Call `mcp__codebase-memory-mcp__index_status` for that path first:
   - Already indexed and fresh → call `mcp__codebase-memory-mcp__detect_changes` to incrementally update instead of full re-index.
   - Not indexed or stale → call `mcp__codebase-memory-mcp__index_repository` on the path.
3. Report one terse line: project name, files/symbols indexed (numbers from tool output only — never invent), and whether it was full index or incremental update.
