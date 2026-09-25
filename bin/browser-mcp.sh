#!/bin/bash
# Browser MCP rule launcher. devtools: real Chrome profile, another chat holds it
# → guest. devtools-guest / playwright: own persistent profiles (log in once).
# Own profiles open on the external display; locked by another chat → isolated.
set -euo pipefail
MODE="${1:?usage: browser-mcp.sh devtools|devtools-guest|playwright}"; shift
GUEST_DIR="$HOME/.cache/chrome-devtools-mcp/chrome-devtools"
PW_DIR="${PLAYWRIGHT_MCP_PROFILE_DIR:-$HOME/.cache/playwright-mcp/playwright}"

# Another live chat holds a real-profile attach: skip orphans (ppid 1) and this
# chat's own stale ones (same parent — /mcp reconnect leaves the old alive)
real_profile_busy() {
  ps -eo ppid=,command= | awk -v me="$PPID" '$1 != 1 && $1 != me && /npm exec chrome-devtools-mcp@latest --autoConnect/' | grep -q .
}
# A Chrome is already running on this user-data-dir
dir_busy() { pgrep -f -- "--user-data-dir=$1( |$)" >/dev/null; }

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

devtools_own() {
  local profile=(--userDataDir "$GUEST_DIR")
  dir_busy "$GUEST_DIR" && profile=(--isolated)
  # Drop the flags that block Chrome account sign-in / extensions (Playwright
  # launches without them and signs in fine)
  exec npx chrome-devtools-mcp@latest "${profile[@]}" ${POS:+"--chromeArg=--window-position=$POS"} \
    --ignoreDefaultChromeArg=--enable-automation --ignoreDefaultChromeArg=--disable-extensions "$@"
}

case "$MODE" in
  devtools)
    real_profile_busy && devtools_own "$@"
    exec npx chrome-devtools-mcp@latest --autoConnect "$@" ;;
  devtools-guest) devtools_own "$@" ;;
  playwright)
    profile=(--user-data-dir "$PW_DIR")
    dir_busy "$PW_DIR" && profile=(--isolated)
    # Own profile, not --extension (loses tab on navigation: playwright-mcp#1465).
    # Chrome args only via config file.
    CFG="${TMPDIR:-/tmp}/playwright-mcp-window.json"
    printf '{"browser":{"launchOptions":{"args":["--window-position=%s"]}}}' "$POS" > "$CFG"
    exec npx @playwright/mcp@latest --browser chrome "${profile[@]}" ${POS:+--config "$CFG"} "$@" ;;
  *) echo "unknown mode: $MODE" >&2; exit 2 ;;
esac
