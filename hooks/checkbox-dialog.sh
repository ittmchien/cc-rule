#!/bin/bash
# macOS checkbox dialog (JXA NSAlert; no built-in checkbox dialog exists).
# Usage: checkbox-dialog.sh <title> <prompt> <timeout_s> <item>...   (no item pre-checked; scrolls when many)
# stdout = checked items, one per line. Exit: 0 OK (maybe none checked) | 3 "Answer in chat" | 4 timeout | 1 error/no GUI.
# CHECKBOX_DIALOG_DRY="item1|item2" | chat | timeout skips the GUI (tests).
set -u
[ "$#" -ge 4 ] || exit 1
TITLE=$1 PROMPT=$2 TIMEOUT=$3
shift 3
case "$TIMEOUT" in '' | *[!0-9]*) exit 1 ;; esac

if [ -n "${CHECKBOX_DIALOG_DRY:-}" ]; then
  case "$CHECKBOX_DIALOG_DRY" in
    chat) exit 3 ;;
    timeout) exit 4 ;;
  esac
  printf '%s\n' "$CHECKBOX_DIALOG_DRY" | tr '|' '\n'
  exit 0
fi

# argv = [title, prompt, timeout, items...]. Timeout = abortModal scheduled in common run-loop modes
# (a plain performSelector:afterDelay: only fires in default mode, never during the modal session).
read -r -d '' JS <<'EOF'
ObjC.import('AppKit');
ObjC.import('stdlib');
function run(argv) {
  var items = argv.slice(3), rowH = 24, width = 560, maxH = 400;
  var fullH = items.length * rowH, viewH = Math.min(fullH, maxH);
  var doc = $.NSView.alloc.initWithFrame($.NSMakeRect(0, 0, width, fullH));
  var boxes = items.map(function (title, i) {
    var b = $.NSButton.checkboxWithTitleTargetAction($(title), $(), $());
    b.setFrame($.NSMakeRect(0, fullH - (i + 1) * rowH, width, rowH));
    b.cell.setLineBreakMode($.NSLineBreakByTruncatingTail);
    doc.addSubview(b);
    return b;
  });
  var accessory = doc;
  if (fullH > maxH) {
    accessory = $.NSScrollView.alloc.initWithFrame($.NSMakeRect(0, 0, width + 20, viewH));
    accessory.setHasVerticalScroller(true);
    accessory.setDocumentView(doc);
    doc.scrollPoint($.NSMakePoint(0, fullH)); // document view is unflipped: start at the top
  }
  $.NSApplication.sharedApplication;
  $.NSApp.setActivationPolicy($.NSApplicationActivationPolicyAccessory);
  $.NSApp.activateIgnoringOtherApps(true);
  var alert = $.NSAlert.alloc.init;
  alert.setMessageText($(argv[0]));
  alert.setInformativeText($(argv[1]));
  alert.addButtonWithTitle($('OK'));
  alert.addButtonWithTitle($('Answer in chat'));
  alert.setAccessoryView(accessory);
  alert.window.setLevel($.NSFloatingWindowLevel);
  $.NSApp.performSelectorWithObjectAfterDelayInModes('abortModal', $(), parseInt(argv[2], 10),
    $([$.NSRunLoopCommonModes]));
  var rc = alert.runModal;
  if (rc === 1000) {
    var checked = boxes.filter(function (b) { return b.state == 1; })
      .map(function (b) { return ObjC.unwrap(b.title); });
    return checked.join('\n');
  }
  $.exit(rc === 1001 ? 3 : 4);
}
EOF
# Alert the user (sound + banner) before the live dialog; the DRY paths above never reach here.
. "$(dirname "$0")/hook-lib.sh" 2>/dev/null && dialog_notify "$TITLE" "$PROMPT"
# JXA run() output goes to stdout; failure or no GUI → exit 1.
OUT=$(osascript -l JavaScript -e "$JS" -- "$TITLE" "$PROMPT" "$TIMEOUT" "$@" 2>/dev/null)
RC=$?
[ "$RC" -eq 0 ] || exit "$RC"
[ -z "$OUT" ] || printf '%s\n' "$OUT"
