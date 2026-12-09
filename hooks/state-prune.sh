#!/bin/bash
# SessionStart (async): prune leftover hook markers/state so they don't pile up.
#   /tmp/claude-<marker>[-<sid>] files older than MARKER_TTL_MIN (default 1 day) — one-shot ones expire in 15 min anyway.
#   Per-session/per-repo state under state/ older than STATE_TTL_DAYS (default 7) — dead sessions' leftovers.
# Kept: ot-log (OT data), next-edit-mode (config), repo-lock (lock owner manages it), dirs, claude-501* (harness).
# ponytail: mtime-based; a session resumed after the TTL re-asks its session-wide markers.
set -u
MARKER_DIR=${STATE_PRUNE_TMP:-/tmp}/ # trailing slash: find follows macOS /tmp → /private/tmp symlink
STATE_DIR=${STATE_PRUNE_STATE:-$HOME/.claude/hooks/state}
MARKER_TTL_MIN=1440
STATE_TTL_DAYS=7

# hotfix-sync kept: a pending release-merge reminder may legitimately span days.
find "$MARKER_DIR" -maxdepth 1 -type f -name 'claude-*' ! -name 'claude-501*' ! -name 'claude-hotfix-sync-*' -mmin +"$MARKER_TTL_MIN" -delete 2>/dev/null

# Session/repo-keyed state; listed explicitly so data/config dirs are never swept.
for d in mr-link browser-allow branch-guard skill-trigger subagent-blocked answer-repeat next-killed next-paused; do
  [ -d "$STATE_DIR/$d" ] && find "$STATE_DIR/$d" -type f -mtime +"$STATE_TTL_DAYS" -delete 2>/dev/null
done
find "$STATE_DIR" -maxdepth 1 -type f -name 'mr-desc-*' -mtime +"$STATE_TTL_DAYS" -delete 2>/dev/null
exit 0
