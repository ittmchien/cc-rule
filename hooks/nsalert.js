// Shared JXA NSAlert for hook dialogs: osascript -l JavaScript nsalert.js <mode> <args...>
//   buttons  <text> <title> <timeout_s> <default> <label>...  → prints label | chat (last label) | timeout
//            env DIALOG_POPUP=<default>:<item,item,…> adds a popup (e.g. effort) → prints "<label>\t<popup choice>"
//   checkbox <title> <prompt> <timeout_s> <item>...           → prints checked items, one per line; exit 3 chat, 4 timeout
ObjC.import('AppKit');
ObjC.import('stdlib');

// Show a floating alert; returns the NSModalResponse (1000 + button index, other = timed out).
// Timeout = abortModal scheduled in common run-loop modes (default mode never fires during a modal).
// `def` (buttons mode only): label that gets Return (NSAlert gives it to the first button otherwise).
function runAlert(title, text, timeout, labels, accessory, def) {
  $.NSApplication.sharedApplication;
  $.NSApp.setActivationPolicy($.NSApplicationActivationPolicyAccessory);
  $.NSApp.activateIgnoringOtherApps(true);
  var alert = $.NSAlert.alloc.init;
  alert.setMessageText($(title));
  alert.setInformativeText($(text));
  labels.forEach(function (l) { alert.addButtonWithTitle($(l)); });
  if (def !== undefined) {
    labels.forEach(function (l, i) {
      alert.buttons.objectAtIndex(i).setKeyEquivalent($(l === def && i < labels.length - 1 ? '\r' : ''));
    });
  }
  if (accessory) alert.setAccessoryView(accessory);
  alert.window.setLevel($.NSFloatingWindowLevel);
  // timeout 0 = wait for the user (no abort scheduled)
  if (parseInt(timeout, 10) > 0) $.NSApp.performSelectorWithObjectAfterDelayInModes('abortModal', $(),
    parseInt(timeout, 10), $([$.NSRunLoopCommonModes]));
  return alert.runModal;
}

// Popup accessory ("Effort: [high v]") from DIALOG_POPUP=<default>:<item,item,…>; null when unset/malformed.
function popupFromEnv() {
  var spec = ObjC.unwrap($.NSProcessInfo.processInfo.environment.objectForKey('DIALOG_POPUP'));
  var m = spec && spec.match(/^([^:]*):(.+)$/);
  if (!m) return null;
  var items = m[2].split(',');
  var popup = $.NSPopUpButton.alloc.initWithFramePullsDown($.NSMakeRect(70, 0, 130, 26), false);
  items.forEach(function (it) { popup.addItemWithTitle($(it)); });
  if (items.indexOf(m[1]) >= 0) popup.selectItemWithTitle($(m[1]));
  var label = $.NSTextField.labelWithString($('Effort'));
  label.setFrame($.NSMakeRect(0, 3, 65, 20));
  var view = $.NSView.alloc.initWithFrame($.NSMakeRect(0, 0, 200, 28));
  view.addSubview(label);
  view.addSubview(popup);
  return { view: view, popup: popup };
}

function buttons(text, title, timeout, def, labels) {
  var extra = popupFromEnv();
  var i = runAlert(title, text, timeout, labels, extra && extra.view, def) - 1000;
  if (i < 0 || i >= labels.length) return 'timeout';
  if (i === labels.length - 1) return 'chat';
  return extra ? labels[i] + '\t' + ObjC.unwrap(extra.popup.titleOfSelectedItem) : labels[i];
}

function checkbox(title, prompt, timeout, items) {
  var rowH = 24, width = 560, maxH = 400;
  var fullH = items.length * rowH, viewH = Math.min(fullH, maxH);
  var doc = $.NSView.alloc.initWithFrame($.NSMakeRect(0, 0, width, fullH));
  var boxes = items.map(function (item, i) {
    var b = $.NSButton.checkboxWithTitleTargetAction($(item), $(), $());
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
  var rc = runAlert(title, prompt, timeout, ['OK', 'Answer in chat'], accessory);
  if (rc !== 1000) $.exit(rc === 1001 ? 3 : 4);
  return boxes.filter(function (b) { return b.state == 1; })
    .map(function (b) { return ObjC.unwrap(b.title); }).join('\n');
}

function run(argv) {
  if (argv[0] === 'buttons') return buttons(argv[1], argv[2], argv[3], argv[4], argv.slice(5));
  if (argv[0] === 'checkbox') return checkbox(argv[1], argv[2], argv[3], argv.slice(4));
  $.exit(1);
}
