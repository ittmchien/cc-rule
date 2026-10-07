#!/bin/bash
# Browser MCP profile lib (sourced by bin/browser-mcp.sh + hooks/browser-close-stop.sh):
# profile roots, busy check, and merging a throwaway clone's cookies back into its master.
PROFILE_ROOT="$HOME/.cache/browser-mcp"
CLONE_ROOT="$HOME/.cache/browser-mcp-clones"

# A Chrome is already running on this user-data-dir
dir_busy() { pgrep -f -- "--user-data-dir=$1( |$)" >/dev/null; }

# Master profile of clone dir $1 (<CLONE_ROOT>/<repo>-<claude pid> → <PROFILE_ROOT>/<repo>)
clone_master() { local b; b=$(basename "$1"); echo "$PROFILE_ROOT/${b%-*}"; }

# Merge clone $1's cookies into master $2: each clone row newer than the master row with the
# same unique key (or without one) wins. Returns 1 (pending) while a Chrome holds either dir;
# missing Cookies DB → no-op; sqlite error → logged, 0 (a retry would fail the same way).
# ponytail: upsert only — clone logouts/deletions and localStorage/IndexedDB logins don't
# propagate; add a deletion pass / LevelDB copy if those logins matter.
cookie_sync() {
  local clone_db="$1/Default/Cookies" master_db="$2/Default/Cookies" q="'"
  if dir_busy "$1" || dir_busy "$2"; then return 1; fi
  [ -f "$clone_db" ] && [ -f "$master_db" ] || return 0
  local cols="creation_utc,host_key,top_frame_site_key,name,value,encrypted_value,path,expires_utc,is_secure,is_httponly,last_access_utc,has_expires,is_persistent,priority,samesite,source_scheme,source_port,last_update_utc,source_type,has_cross_site_ancestor"
  sqlite3 "$master_db" "ATTACH '${clone_db//$q/$q$q}' AS c;
    INSERT OR REPLACE INTO main.cookies($cols) SELECT $cols FROM c.cookies s WHERE NOT EXISTS (
      SELECT 1 FROM main.cookies m WHERE m.host_key = s.host_key AND m.top_frame_site_key = s.top_frame_site_key
        AND m.has_cross_site_ancestor = s.has_cross_site_ancestor AND m.name = s.name AND m.path = s.path
        AND m.source_scheme = s.source_scheme AND m.source_port = s.source_port
        AND m.last_update_utc >= s.last_update_utc);" \
    || echo "browser-cookie-sync: merge $1 → $2 failed" >&2
  return 0
}
