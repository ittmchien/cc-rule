// Shared JXA NSAlert for hook dialogs: osascript -l JavaScript nsalert.js <mode> <args...>
// Dialogs always wait for the user (no timeout). Content is CONTENT_W wide; long text wraps (never truncated).
//   buttons  <text> <title> <default> <label> <desc> [<label> <desc>]...
//            one full-width button per option, stacked vertically: bold label + wrapped description;
//            <default> = label that gets Return ("" = none). The alert's own button is "Answer in chat".
//            → prints label | chat
//   checkbox <title> <prompt> <item>...           → prints checked items, one per line; exit 3 = chat
//   tabs     <title> <json>  json = [{header, question, multi, default, options:[{label, description}]}]
//            ONE dialog, a tab per question (tab label = header): single → radio rows (default label pre-selected),
//            multi → checkboxes. Buttons "Submit" (Return) + "Answer in chat". → one answer line per question
//            (multi joined ", "); Submit disabled until every tab is answered (live); exit 3 = "Answer in chat".
// Free-text "Other" (AskUserQuestion): buttons/checkbox opt-in via env DIALOG_FREE_TEXT=1, tabs always.
// buttons → field + Send (prints typed text); checkbox/tabs → otherChoice().
ObjC.import('AppKit');
ObjC.import('stdlib');

var CONTENT_W = 520, MAX_H = 420, GAP = 6, FIRST_BUTTON = 1000, PICK_BASE = 2000, TYPED = 3000;
var FREE_TEXT_H = 24, SEND_W = 80, FREE_TEXT_HINT = 'Other: type your own answer…';

// Set by tabs()/buttons(): re-evaluates Submit / Send whenever a radio/checkbox or the free-text field changes.
var onChoiceChange = function () {};
// Set by focusOnOpen / buttons(): Return pressed inside the free-text field (its field editor swallows Return,
// so the alert's Return-key button never sees it).
var onFieldReturn = function () {};
// Set by runAlert: centers the alert on the built-in screen.
var placeWindow = function () {};

// Action target: `pick:` (option buttons) ends the modal with PICK_BASE + button tag; `typed:` (Send) with TYPED;
// `choiceChanged:` (tab radios/checkboxes) and `controlTextDidChange:` (free-text field delegate) run onChoiceChange;
// `fieldReturn:` (free-text field action) runs onFieldReturn on Return/Enter only (not Tab/focus loss);
// `place:` (timer) runs placeWindow.
ObjC.registerSubclass({
  name: 'NsAlertPick',
  methods: {
    'place:': { types: ['void', ['id']], implementation: function () { placeWindow(); } },
    'pick:': { types: ['void', ['id']], implementation: function (sender) { $.NSApp.stopModalWithCode(PICK_BASE + Number(sender.tag)); } },
    'typed:': { types: ['void', ['id']], implementation: function () { $.NSApp.stopModalWithCode(TYPED); } },
    'choiceChanged:': { types: ['void', ['id']], implementation: function () { onChoiceChange(); } },
    'controlTextDidChange:': { types: ['void', ['id']], implementation: function () { onChoiceChange(); } },
    'fieldReturn:': { types: ['void', ['id']], implementation: function () { if (isReturnKey()) onFieldReturn(); } },
  },
});

var KEY_DOWN = 10, RETURN_KEYS = [36, 76]; // NSEventTypeKeyDown; Return, keypad Enter

function isReturnKey() {
  var ev = $.NSApp.currentEvent;
  return !!ev && !ev.isNil() && Number(ev.type) === KEY_DOWN && RETURN_KEYS.indexOf(Number(ev.keyCode)) >= 0;
}

function isFreeTextOn() {
  return ObjC.unwrap($.NSProcessInfo.processInfo.environment.objectForKey('DIALOG_FREE_TEXT')) === '1';
}

// Single-line free-text field; `target` (delegate + action) hears every keystroke and Return.
function freeTextField(target, w) {
  var f = $.NSTextField.alloc.initWithFrame($.NSMakeRect(0, 0, w, FREE_TEXT_H));
  f.setPlaceholderString($(FREE_TEXT_HINT));
  f.setDelegate(target);
  f.setTarget(target);
  f.setAction('fieldReturn:');
  return f;
}

// Field text on one line (answers are line-based), trimmed; '' when no field.
function typedText(field) {
  return field ? ObjC.unwrap(field.stringValue).replace(/\s+/g, ' ').trim() : '';
}

// "Other" radio/checkbox + field (two stack rows). Typing checks it (radio: unchecks `peers`); clicking a peer
// radio unchecks it (one group) → change of mind needs no clearing. value() = text while checked; sync() on change.
function otherChoice(isRadio, target, peers) {
  var row = choiceRow(isRadio, 'Other', '', target);
  var field = freeTextField(target, CONTENT_W);
  field.setPlaceholderString($('Type your own answer…'));
  var lastText = '';
  return {
    rows: [row, { view: field, h: FREE_TEXT_H }],
    field: field,
    sync: function () {
      var text = typedText(field);
      if (text === lastText) return; // a radio/checkbox click, not typing
      lastText = text;
      if (!text) return;
      if (isRadio) peers.forEach(function (p) { p.view.setState(0); });
      row.view.setState(1);
    },
    value: function () { return row.view.state == 1 ? typedText(field) : ''; },
  };
}

// `top` content above, free-text row (`bottom`, CONTENT_W × FREE_TEXT_H) pinned below it, so it never scrolls away.
function pinBelow(top, bottom) {
  var w = top.frame.size.width, topH = top.frame.size.height, belowH = FREE_TEXT_H + 2 * GAP;
  var v = $.NSView.alloc.initWithFrame($.NSMakeRect(0, 0, w, topH + belowH));
  top.setFrameOrigin($.NSMakePoint(0, belowH));
  bottom.setFrame($.NSMakeRect(0, 0, CONTENT_W, FREE_TEXT_H));
  v.addSubview(top);
  v.addSubview(bottom);
  return v;
}

// onAlert for a free-text dialog: focus `field` on open (typing goes straight into it); Return in it clicks the
// alert's first button (OK / Submit; a disabled one ignores it). No-op without a field.
function focusOnOpen(field) {
  return function (alert) {
    if (!field) return;
    alert.window.setInitialFirstResponder(field);
    alert.window.makeFirstResponder(field);
    onFieldReturn = function () { alert.buttons.objectAtIndex(0).performClick(null); };
  };
}

// Show a floating alert with one "Answer in chat" button (1000) + optional accessory; returns the modal code
// (FIRST_BUTTON = chat, or whatever an accessory control passed to stopModalWithCode). `noReturnDefault` drops Return from
// the chat button so an accessory button can own it. `onAlert` (optional): gets the NSAlert before it shows.
function runAlert(title, text, accessory, noReturnDefault, labels, onAlert) {
  $.NSApplication.sharedApplication;
  $.NSApp.setActivationPolicy($.NSApplicationActivationPolicyAccessory);
  $.NSApp.activateIgnoringOtherApps(true);
  var alert = $.NSAlert.alloc.init;
  // Icon: image DIALOG_ICON (any NSImage format) or ~/.claude/dialog-icon.png → else Claude.app icon → else default.
  var env = $.NSProcessInfo.processInfo.environment, fm = $.NSFileManager.defaultManager;
  var iconImg = ObjC.unwrap(env.objectForKey('DIALOG_ICON')) || ObjC.unwrap(env.objectForKey('HOME')) + '/.claude/dialog-icon.png';
  var img = fm.fileExistsAtPath($(iconImg)) ? $.NSImage.alloc.initWithContentsOfFile($(iconImg)) : null;
  if (img && !img.isNil()) alert.setIcon(img);
  else if (fm.fileExistsAtPath($('/Applications/Claude.app'))) alert.setIcon($.NSWorkspace.sharedWorkspace.iconForFile($('/Applications/Claude.app')));
  alert.setMessageText($(title));
  // DIALOG_CONTEXT (ask-dialog.sh: folder + branch) sits right under the title, above the question text.
  var ctx = ObjC.unwrap(env.objectForKey('DIALOG_CONTEXT')) || '';
  alert.setInformativeText($(ctx && text ? ctx + '\n\n' + text : ctx || text));
  (labels || ['Answer in chat']).forEach(function (l) { alert.addButtonWithTitle($(l)); });
  if (noReturnDefault) alert.buttons.objectAtIndex(0).setKeyEquivalent($(''));
  if (accessory) alert.setAccessoryView(accessory);
  alert.window.setLevel($.NSFloatingWindowLevel);
  alert.layout; // size to the accessory first, then center (a tall NSTabView accessory otherwise lands off-screen)
  if (onAlert) onAlert(alert); // after layout: a first responder set here survives it
  // Visible on every Space (incl. over full-screen apps), centered on the built-in Retina screen.
  var win = alert.window;
  win.setCollectionBehavior($.NSWindowCollectionBehaviorCanJoinAllSpaces | $.NSWindowCollectionBehaviorFullScreenAuxiliary);
  var scr = null, all = $.NSScreen.screens;
  for (var s = 0; s < all.count; s++) {
    if (/Built-in/i.test(ObjC.unwrap(all.objectAtIndex(s).localizedName))) scr = all.objectAtIndex(s);
  }
  placeWindow = function () {
    if (!scr) return win.center;
    var vf = scr.visibleFrame, wf = win.frame;
    win.setFrameOrigin($.NSMakePoint(vf.origin.x + (vf.size.width - wf.size.width) / 2,
      vf.origin.y + (vf.size.height - wf.size.height) / 2));
  };
  placeWindow();
  // runModal re-centers on the mouse/key screen (e.g. a secondary monitor) → re-place once the modal loop runs.
  $.NSRunLoop.currentRunLoop.addTimerForMode($.NSTimer.timerWithTimeIntervalTargetSelectorUserInfoRepeats(
    0.05, $.NsAlertPick.alloc.init, 'place:', null, false), $.NSRunLoopCommonModes);
  return Number(alert.runModal); // JXA hands back a bridged NSInteger: coerce so === comparisons work
}

// Stack views top-down in one CONTENT_W-wide container; rows = [{view, h}] (frames set here).
// Scrolls (NSScrollView) when taller than maxH (default MAX_H).
function stack(rows, maxH) {
  maxH = maxH || MAX_H;
  var fullH = rows.reduce(function (sum, r) { return sum + r.h + GAP; }, -GAP);
  var doc = $.NSView.alloc.initWithFrame($.NSMakeRect(0, 0, CONTENT_W, fullH));
  var y = fullH; // document view is unflipped: y runs bottom-up
  rows.forEach(function (r) {
    y -= r.h;
    r.view.setFrame($.NSMakeRect(0, y, CONTENT_W, r.h));
    doc.addSubview(r.view);
    y -= GAP;
  });
  if (fullH <= maxH) return doc;
  var scroll = $.NSScrollView.alloc.initWithFrame($.NSMakeRect(0, 0, CONTENT_W + 20, maxH));
  scroll.setHasVerticalScroller(true);
  scroll.setDocumentView(doc);
  doc.scrollPoint($.NSMakePoint(0, fullH)); // start at the top
  return scroll;
}

// Bold label + (optional) small wrapped description as one attributed string, left aligned, and the height it
// needs at width w. Returns {attr, h}.
function richTitle(label, desc, w) {
  var para = $.NSMutableParagraphStyle.alloc.init;
  para.setAlignment($.NSTextAlignmentLeft);
  para.setLineBreakMode($.NSLineBreakByWordWrapping);
  // Class-cluster quirk: alloc.initWithString is undefined in JXA, so build via mutableString + attribute ranges.
  var attr = $.NSMutableAttributedString.alloc.init;
  var text = desc ? label + '\n' + desc : label;
  attr.mutableString.appendString($(text));
  var whole = $.NSMakeRange(0, text.length);
  attr.addAttributeValueRange($.NSParagraphStyleAttributeName, para, whole);
  attr.addAttributeValueRange($.NSFontAttributeName, $.NSFont.systemFontOfSize(11), whole);
  attr.addAttributeValueRange($.NSFontAttributeName, $.NSFont.boldSystemFontOfSize(13), $.NSMakeRange(0, label.length));
  var h = attr.boundingRectWithSizeOptions($.NSMakeSize(w, 100000), 1).size.height;
  return { attr: attr, h: Math.ceil(h) };
}

// Full-width option button (click ends the modal via target `pick:`). Returns {view, h}.
function optionButton(label, desc, tag, target) {
  var padX = 14, padY = 12;
  var t = richTitle(label, desc, CONTENT_W - 2 * padX);
  var b = $.NSButton.alloc.initWithFrame($.NSMakeRect(0, 0, CONTENT_W, t.h + 2 * padY));
  b.setBezelStyle($.NSBezelStyleRegularSquare);
  b.setAlignment($.NSTextAlignmentLeft);
  b.cell.setWraps(true);
  b.setAttributedTitle(t.attr);
  b.setTag(tag);
  b.setTarget(target);
  b.setAction('pick:');
  return { view: b, h: t.h + 2 * padY };
}

// Radio/checkbox row with the same rich title (tab mode, where a click must not end the modal; it only notifies
// `target`'s `choiceChanged:`). Radios sharing a superview form one group. Returns {view, h}.
function choiceRow(isRadio, label, desc, target) {
  var b = isRadio ? $.NSButton.radioButtonWithTitleTargetAction($(label), target, 'choiceChanged:')
    : $.NSButton.checkboxWithTitleTargetAction($(label), target, 'choiceChanged:');
  var t = richTitle(label, desc, CONTENT_W - 28); // 28 = indicator + padding
  b.setAttributedTitle(t.attr);
  b.cell.setWraps(true);
  return { view: b, h: t.h + 8 };
}

// env DIALOG_TOUCH_ON=<label> + DIALOG_TOUCH_FILES=<paths>: picking that label creates the files here, so the click
// counts even if the calling hook was killed while this orphaned dialog stayed open (usage-gate markers).
function touchFilesOnPick(label) {
  var env = $.NSProcessInfo.processInfo.environment;
  var files = ObjC.unwrap(env.objectForKey('DIALOG_TOUCH_FILES'));
  if (!files || ObjC.unwrap(env.objectForKey('DIALOG_TOUCH_ON')) !== label) return;
  files.split(' ').filter(Boolean).forEach(function (p) {
    $.NSFileManager.defaultManager.createFileAtPathContentsAttributes($(p), $(), $());
  });
}

// pairs = [label, desc, label, desc, …]
function buttons(text, title, def, pairs) {
  var target = $.NsAlertPick.alloc.init;
  var labels = [], rows = [], defButton = null;
  for (var n = 0; n < pairs.length; n += 2) {
    var row = optionButton(pairs[n], pairs[n + 1], labels.length, target);
    if (pairs[n] === def) {
      row.view.setKeyEquivalent($('\r'));
      defButton = row.view;
    }
    labels.push(pairs[n]);
    rows.push(row);
  }
  var accessory = stack(rows), field = null;
  if (isFreeTextOn()) {
    // Free-text row: [field][Send] (Send enabled while text). Return in the field: text → send it, empty → the
    // default option (if any).
    field = freeTextField(target, CONTENT_W - SEND_W - GAP);
    var send = $.NSButton.buttonWithTitleTargetAction($('Send'), target, 'typed:');
    send.setFrame($.NSMakeRect(CONTENT_W - SEND_W, 0, SEND_W, FREE_TEXT_H));
    send.setEnabled(false);
    var freeRow = $.NSView.alloc.initWithFrame($.NSMakeRect(0, 0, CONTENT_W, FREE_TEXT_H));
    freeRow.addSubview(field);
    freeRow.addSubview(send);
    onChoiceChange = function () { send.setEnabled(typedText(field) !== ''); };
    accessory = pinBelow(accessory, freeRow);
  }
  var onAlert = function (alert) {
    focusOnOpen(field)(alert);
    onFieldReturn = function () {
      if (typedText(field)) $.NSApp.stopModalWithCode(TYPED);
      else if (defButton) defButton.performClick(null);
    };
  };
  var rc = runAlert(title, text, accessory, true, null, onAlert);
  // ponytail: typed text equal to "chat" reads as the chat button upstream — harmless, chat UI asks again.
  if (rc === TYPED && typedText(field)) return typedText(field);
  var i = rc - PICK_BASE;
  if (rc === FIRST_BUTTON || i < 0 || i >= labels.length) return 'chat';
  touchFilesOnPick(labels[i]);
  return labels[i];
}

function checkbox(title, prompt, items) {
  var boxes = items.map(function (item) {
    var b = $.NSButton.checkboxWithTitleTargetAction($(item), $(), $());
    b.cell.setLineBreakMode($.NSLineBreakByWordWrapping); // wrap long items, no truncation
    return b;
  });
  var rows = boxes.map(function (b) {
    return { view: b, h: Math.ceil(b.cell.cellSizeForBounds($.NSMakeRect(0, 0, CONTENT_W, 100000)).height) + 4 };
  });
  // "Other" checkbox + field (opt-in) below the boxes; its text (while checked) = one extra output line.
  var target = $.NsAlertPick.alloc.init; // delegate is weak: keep this reference alive for the dialog
  var other = isFreeTextOn() ? otherChoice(false, target, []) : null;
  if (other) {
    rows = rows.concat(other.rows);
    onChoiceChange = other.sync;
  }
  var rc = runAlert(title, prompt, stack(rows), false, ['OK', 'Answer in chat'], focusOnOpen(other && other.field));
  if (rc !== 1000) $.exit(3);
  var picked = boxes.filter(function (b) { return b.state == 1; })
    .map(function (b) { return ObjC.unwrap(b.title); });
  var typed = other ? other.value() : '';
  return picked.concat(typed ? [typed] : []).join('\n');
}

// One tab per question → {item (NSTabViewItem), read() → answer string | ''}. `h` = common content height.
function questionTab(q, index, h, target) {
  var isRadio = !q.multi;
  var rows = q.options.map(function (o) { return choiceRow(isRadio, o.label, o.description, target); });
  var label = $.NSTextField.wrappingLabelWithString($(q.question));
  var qH = Math.ceil(label.cell.cellSizeForBounds($.NSMakeRect(0, 0, CONTENT_W, 100000)).height);
  // "Other" radio/checkbox + field as the last option rows (same stack → one radio group with the options).
  var other = otherChoice(isRadio, target, rows);
  var opts = stack(rows.concat(other.rows), MAX_H - qH - GAP);
  var optsH = opts.frame.size.height;
  var view = $.NSView.alloc.initWithFrame($.NSMakeRect(0, 0, CONTENT_W, h));
  label.setFrame($.NSMakeRect(0, h - qH, CONTENT_W, qH));
  opts.setFrame($.NSMakeRect(0, h - qH - GAP - optsH, opts.frame.size.width, optsH));
  view.addSubview(label);
  view.addSubview(opts);
  if (isRadio) {
    var pre = q.options.findIndex(function (o) { return o.label === q.default; });
    if (pre >= 0) rows[pre].view.setState(1);
  }
  var item = $.NSTabViewItem.alloc.initWithIdentifier($(String(index)));
  item.setLabel($(q.header || 'Q' + (index + 1)));
  item.setView(view);
  return {
    item: item,
    field: other.field,
    sync: other.sync,
    height: function () { return qH + GAP + optsH; },
    // Checked option labels + "Other" text while checked (radio: exclusive, so one or the other).
    read: function () {
      var typed = other.value();
      return q.options.filter(function (o, n) { return rows[n].view.state == 1; })
        .map(function (o) { return o.label; }).concat(typed ? [typed] : []).join(', ');
    },
  };
}

function tabs(title, json) {
  var questions = JSON.parse(json);
  // First pass measures; second pass builds with the tallest content height so every tab fits.
  var target = $.NsAlertPick.alloc.init; // NSButton targets are weak: keep this reference alive for the dialog
  var h = Math.max.apply(null, questions.map(function (q, i) { return questionTab(q, i, 1000, target).height(); }));
  var built = questions.map(function (q, i) { return questionTab(q, i, h, target); });
  var tv = $.NSTabView.alloc.initWithFrame($.NSMakeRect(0, 0, CONTENT_W + 40, h + 50));
  built.forEach(function (b) { tv.addTabViewItem(b.item); });
  // Submit stays disabled until every tab is answered; re-evaluated on each radio/checkbox click.
  var submit = null;
  var refreshSubmit = function () { submit.setEnabled(built.every(function (b) { return b.read() !== ''; })); };
  onChoiceChange = function () {
    built.forEach(function (b) { b.sync(); }); // typing checks that tab's "Other"
    refreshSubmit();
  };
  var onAlert = function (alert) {
    submit = alert.buttons.objectAtIndex(0);
    refreshSubmit();
    focusOnOpen(built[0].field)(alert);
  };
  if (runAlert(title, '', tv, false, ['Submit', 'Answer in chat'], onAlert) !== FIRST_BUTTON) $.exit(3);
  return built.map(function (b) { return b.read(); }).join('\n');
}

function run(argv) {
  if (argv[0] === 'buttons') return buttons(argv[1], argv[2], argv[3], argv.slice(4));
  if (argv[0] === 'tabs') return tabs(argv[1], argv[2]);
  if (argv[0] === 'checkbox') return checkbox(argv[1], argv[2], argv.slice(3));
  $.exit(1);
}
