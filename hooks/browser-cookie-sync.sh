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

# Clones whose owning claude process is gone: merge cookies into master, then delete.
# Master/clone Chrome still running → keep for a later run. Called at MCP start + SessionStart.
prune_clones() {
  local d
  mkdir -p "$CLONE_ROOT"
  for d in "$CLONE_ROOT"/*-*; do
    [ -d "$d" ] || continue
    kill -0 "${d##*-}" 2>/dev/null && continue
    cookie_sync "$d" "$(clone_master "$d")" && rm -rf "$d"
  done
  return 0
}

# Idle masters whose HTTP + code cache exceed CACHE_TRIM_MB (default 500) → delete both;
# logins (cookies/storage) untouched, Chrome rebuilds caches on demand.
# ponytail: a Chrome launching mid-delete sees a half cache → Chrome resets it itself.
trim_master_caches() {
  local m kb
  for m in "$PROFILE_ROOT"/*; do
    [ -d "$m/Default" ] || continue
    dir_busy "$m" && continue
    kb=$(du -sk "$m/Default/Cache" "$m/Default/Code Cache" 2>/dev/null | awk '{ s += $1 } END { print s + 0 }')
    [ "$kb" -gt $(( ${CACHE_TRIM_MB:-500} * 1024 )) ] && rm -rf "$m/Default/Cache" "$m/Default/Code Cache"
  done
  return 0
}
