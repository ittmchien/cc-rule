#!/bin/bash
# Browser MCP rule launcher: the one chrome-devtools MCP. Own Chrome profile per
# repo (session cwd; linked worktree → main checkout's name), display name = repo name,
# seeded once from the logged-in legacy guest profile. Opens on the external
# display. Master held by another chat on the same repo → throwaway APFS clone.
# Dead sessions' clones + oversized idle caches pruned at SessionStart (hooks/browser-profile-prune.sh).
set -euo pipefail
SEED_DIR="$HOME/.cache/chrome-devtools-mcp/chrome-devtools"
# PROFILE_ROOT, CLONE_ROOT, dir_busy, clone_master, cookie_sync (shared with browser-close-stop.sh)
. "$(dirname "$0")/../hooks/browser-cookie-sync.sh"

# Repo name of $PWD: main checkout for linked worktrees, toplevel otherwise
# (submodule layout), plain dir name outside git
repo_name() {
  local common
  common=$(git -C "$PWD" rev-parse --path-format=absolute --git-common-dir 2>/dev/null) || { basename "$PWD"; return; }
  if [ "$(basename "$common")" = .git ]; then basename "$(dirname "$common")"
  else basename "$(git -C "$PWD" rev-parse --show-toplevel)"; fi
}

# jq-edit a JSON file atomically; missing file → skip, jq error → log, never block startup
jq_inplace() {
  local f="$1"; shift
  [ -f "$f" ] || return 0
  local tmp="$f.tmp.$$"
  jq "$@" "$f" > "$tmp" && mv "$tmp" "$f" || { rm -f "$tmp"; echo "browser-mcp: rename failed: $f" >&2; }
}
# Profile display name = repo name ($2). Only on a dir no running Chrome holds (it rewrites both on exit)
name_profile() {
  jq_inplace "$1/Local State" --arg n "$2" '.profile.info_cache.Default.name = $n | .profile.info_cache.Default.is_using_default_name = false'
  jq_inplace "$1/Default/Preferences" --arg n "$2" '.profile.name = $n'
}

# Clone profile $1 → $2 (clonefile: near-instant, keeps the logged-in session;
# works on a live dir), drop Chrome's single-instance + LevelDB locks, name = repo name
clone_profile() {
  rm -rf "$2"
  # a file Chrome deletes mid-copy makes cp exit 1 — rest is fine; clonefile (-c) is macOS-only, else a plain copy
  local clone=-cR
  [[ $OSTYPE == darwin* ]] || clone=-R
  cp "$clone" "$1" "$2" || echo "browser-mcp: clone of $1 partial" >&2
  find "$2" \( -name 'Singleton*' -o -name LOCK \) -delete
  name_profile "$2" "$NAME"
}

mkdir -p "$PROFILE_ROOT"
prune_clones

# Pick PROFILE: repo master when free (logins persist), else clone at
# $CLONE_ROOT/<repo>-<owning claude pid>.
# ponytail: clone logins reach master only via cookie_sync (cookies, no deletions/localStorage).
# Busy check runs at MCP startup, not first use → two chats on one repo starting
# while master is free both pick it (second Chrome fails at first use).
NAME=$(repo_name)
MASTER="$PROFILE_ROOT/$NAME"
if [ ! -d "$MASTER" ]; then
  if [ -d "$SEED_DIR" ]; then clone_profile "$SEED_DIR" "$MASTER"; else mkdir -p "$MASTER"; fi
fi
if dir_busy "$MASTER"; then
  PROFILE="$CLONE_ROOT/$NAME-$PPID"; clone_profile "$MASTER" "$PROFILE"
else
  # Master free: first pull in logins from this repo's idle clones (live chats' too)
  for d in "$CLONE_ROOT/$NAME"-*; do
    [ -d "$d" ] && [ "$(clone_master "$d")" = "$MASTER" ] && { cookie_sync "$d" "$MASTER" || true; }
  done
  PROFILE="$MASTER"; name_profile "$MASTER" "$NAME"
fi

# Top-left of first non-built-in screen, in Chrome's y-down global coords
POS=$(osascript -l JavaScript -e 'ObjC.import("AppKit"); function run(){
  const s = $.NSScreen.screens, H = s.objectAtIndex(0).frame.size.height;
  for (let i = 0; i < s.count; i++) {
    const sc = s.objectAtIndex(i);
    if (/Built-in/i.test(ObjC.unwrap(sc.localizedName))) continue;
    const f = sc.frame;
    return `${f.origin.x + 40},${H - (f.origin.y + f.size.height) + 40}`;
  }
  return "";
}' 2>/dev/null || true)

# MCP file tools reach only client roots + $TMPDIR (not /tmp) → add /private/tmp
# (scratchpads) + this bin dir (ui-audit.js)
BIN_DIR=$(cd "$(dirname "$0")" && pwd -P)
# Chrome Beta = own app bundle, so Dock/shortcut reopen of the user's Chrome never lands here;
# missing → fail fast with the install command
BETA_APP="/Applications/Google Chrome Beta.app"
WORK_TMP=/private/tmp
if [[ $OSTYPE == msys* || $OSTYPE == cygwin* ]]; then
  # Windows: no app-bundle check (`--channel beta` finds the install); native Chrome/npx need C:\ paths, and
  # scratchpads live under the Windows temp root.
  WORK_TMP=$(cygpath -w "${TMPDIR:-/tmp}") BIN_DIR=$(cygpath -w "$BIN_DIR") PROFILE=$(cygpath -w "$PROFILE")
else
  [ -d "$BETA_APP" ] || { echo "browser-mcp: $BETA_APP missing — brew install --cask google-chrome@beta" >&2; exit 1; }
fi
# Drop the flags that block Chrome account sign-in / extensions
exec npx chrome-devtools-mcp@latest --channel beta --userDataDir "$PROFILE" ${POS:+"--chromeArg=--window-position=$POS"} \
  --workspace "$WORK_TMP" --workspace "$BIN_DIR" \
  --ignoreDefaultChromeArg=--enable-automation --ignoreDefaultChromeArg=--disable-extensions "$@"
