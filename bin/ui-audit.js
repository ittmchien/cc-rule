() => {
  // UI-consistency audit, run in-page. Purpose: catch UI that ignores design docs -
  //   (1) lowContrast: chip/badge/button whose own background is (almost) the same as the
  //       background behind it, with no border and no shadow => invisible control.
  //   (2) heightMismatch: controls in the same flex/grid row whose heights differ by > 2px.
  // Usage: paste this whole file as the `function` arg of chrome-devtools `evaluate_script`
  //   (format "function", no args). Returns { lowContrast, heightMismatch, summary }.
  // Limits: direct children of the row only (a control wrapped in a div is not compared);
  //   elements/ancestors with background-image (gradients, images) are skipped as unknowable.
  const MAX_ITEMS = 30;
  const MIN_RATIO = 1.15; // below this a fill cannot be told apart from what is behind it
  const MAX_HEIGHT_DELTA = 2; // px
  const MAX_CHIP_HEIGHT = 48; // px
  const MAX_PATH_DEPTH = 4;
  const PILL_RADIUS = 9999; // px
  const CONTROL_SELECTOR =
    'button, [role=button], a, input, select, textarea, [role=tab], [role=combobox]';
  const NON_BOX_INPUT_TYPES = new Set(['hidden', 'checkbox', 'radio']);
  const CHIP_CLASS = /chip|badge|tag|pill/i;

  // Purpose: colour parsing + WCAG maths (rgb()/rgba() fast path, canvas fallback for oklch etc).
  const canvasCtx = document.createElement('canvas').getContext('2d', { willReadFrequently: true });
  const colorCache = new Map();
  const parseColor = (css) => {
    if (colorCache.has(css)) return colorCache.get(css);
    let color;
    const match = /^rgba?\((.+)\)$/.exec(css);
    if (match) {
      const [r, g, b, a = 1] = match[1].split(/[\s,/]+/).filter(Boolean).map(parseFloat);
      color = { r, g, b, a };
    } else {
      canvasCtx.clearRect(0, 0, 1, 1);
      canvasCtx.fillStyle = '#000';
      canvasCtx.fillStyle = css;
      canvasCtx.fillRect(0, 0, 1, 1);
      const [r, g, b, a] = canvasCtx.getImageData(0, 0, 1, 1).data;
      color = { r, g, b, a: a / 255 };
    }
    colorCache.set(css, color);
    return color;
  };
  const over = (fg, bg) => ({
    r: fg.r * fg.a + bg.r * (1 - fg.a),
    g: fg.g * fg.a + bg.g * (1 - fg.a),
    b: fg.b * fg.a + bg.b * (1 - fg.a),
    a: 1,
  });
  const channel = (v) => {
    const c = v / 255;
    return c <= 0.03928 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4;
  };
  const luminance = (c) => 0.2126 * channel(c.r) + 0.7152 * channel(c.g) + 0.0722 * channel(c.b);
  const contrast = (a, b) => {
    const [hi, lo] = [luminance(a), luminance(b)].sort((x, y) => y - x);
    return (hi + 0.05) / (lo + 0.05);
  };
  const fmt = (c) => `rgb(${Math.round(c.r)}, ${Math.round(c.g)}, ${Math.round(c.b)})`;

  // Purpose: effective background behind an element; null = unknowable (image/gradient on the way).
  const WHITE = { r: 255, g: 255, b: 255, a: 1 };
  const behindBackground = (el) => {
    const layers = [];
    for (let node = el.parentElement; node; node = node.parentElement) {
      const style = getComputedStyle(node);
      if (style.backgroundImage !== 'none') return null;
      const bg = parseColor(style.backgroundColor);
      if (bg.a === 0) continue;
      layers.push(bg);
      if (bg.a >= 1) break;
    }
    return layers.reduceRight((below, layer) => over(layer, below), WHITE);
  };

  // Purpose: visibility + chip-likeness predicates shared by both checks.
  const isVisible = (el, rect) => {
    const style = getComputedStyle(el);
    if (style.display === 'none' || style.visibility === 'hidden' || style.opacity === '0') return false;
    if (rect.width === 0 || rect.height === 0) return false;
    // offscreen-hidden (e.g. left: -9999px) = fully above/left of the document origin
    return rect.right + scrollX > 0 && rect.bottom + scrollY > 0;
  };
  const textOf = (el) =>
    (el.innerText || el.value || el.placeholder || el.getAttribute('aria-label') || '')
      .trim().replace(/\s+/g, ' ').slice(0, 40);
  const radiusPx = (style, rect) => {
    const raw = style.borderTopLeftRadius;
    return raw.endsWith('%') ? (parseFloat(raw) / 100) * rect.height : parseFloat(raw);
  };
  const isChipLike = (el, style, rect) => {
    if (rect.height > MAX_CHIP_HEIGHT) return false;
    if (CHIP_CLASS.test(el.getAttribute('class') || '')) return true;
    const radius = radiusPx(style, rect);
    const isPill = radius >= PILL_RADIUS || radius >= rect.height / 2;
    return isPill && textOf(el) !== ''; // text required: skips avatars / dots / icon discs
  };
  const isBoxControl = (el) =>
    el.matches(CONTROL_SELECTOR) && !(el.tagName === 'INPUT' && NON_BOX_INPUT_TYPES.has(el.type));

  // Purpose: short CSS path (max 4 levels; id / data-testid / first 2 classes) for evidence.
  const selectorOf = (el) => {
    const parts = [];
    for (let node = el; node && node !== document.body && parts.length < MAX_PATH_DEPTH; node = node.parentElement) {
      const testId = node.getAttribute('data-testid');
      let part = node.tagName.toLowerCase();
      if (node.id) part += `#${node.id}`;
      else if (testId) part += `[data-testid=${testId}]`;
      else part += (node.getAttribute('class') || '').split(/\s+/).filter(Boolean).slice(0, 2).map((c) => `.${c}`).join('');
      parts.unshift(part);
      if (node.id) break;
    }
    return parts.join(' > ');
  };

  // Purpose: gather visible candidates once (single DOM pass).
  const lowContrast = [];
  const rowGroups = new Map(); // parent element -> controls inside it
  let lowContrastTotal = 0;

  for (const el of document.querySelectorAll('body *')) {
    const rect = el.getBoundingClientRect();
    if (!isVisible(el, rect)) continue;
    const style = getComputedStyle(el);
    const isChip = isChipLike(el, style, rect);
    if (!isBoxControl(el) && !isChip) continue;

    // Group for the height check (parent filtered to flex-row / grid below).
    if (!rowGroups.has(el.parentElement)) rowGroups.set(el.parentElement, []);
    rowGroups.get(el.parentElement).push({ el, rect });

    // Low-contrast check: own fill vs the effective background behind it.
    if (style.backgroundImage !== 'none') continue;
    const ownRaw = parseColor(style.backgroundColor);
    if (ownRaw.a === 0) continue;
    const behind = behindBackground(el);
    if (!behind) continue;
    const own = over(ownRaw, behind);
    const ratio = contrast(own, behind);
    if (ratio >= MIN_RATIO) continue;
    if (style.boxShadow !== 'none') continue;
    const hasVisibleBorder = ['Top', 'Right', 'Bottom', 'Left'].some((side) => {
      if (parseFloat(style[`border${side}Width`]) === 0 || style[`border${side}Style`] === 'none') return false;
      const border = parseColor(style[`border${side}Color`]);
      return border.a > 0 && contrast(over(border, own), behind) >= MIN_RATIO;
    });
    if (hasVisibleBorder) continue;
    lowContrastTotal++;
    if (lowContrast.length < MAX_ITEMS) {
      lowContrast.push({
        selector: selectorOf(el),
        text: textOf(el),
        ownBg: fmt(own),
        behindBg: fmt(behind),
        ratio: Math.round(ratio * 1000) / 1000,
      });
    }
  }

  // Purpose: height check - per flex-row/grid parent, cluster controls sharing a visual row.
  const heightMismatch = [];
  let heightMismatchTotal = 0;
  const round1 = (n) => Math.round(n * 10) / 10;
  for (const [parent, items] of rowGroups) {
    const style = getComputedStyle(parent);
    const isFlexRow = /flex/.test(style.display) && style.flexDirection.startsWith('row');
    const isGrid = /grid/.test(style.display);
    if (!isFlexRow && !isGrid) continue;
    items.sort((a, b) => a.rect.top - b.rect.top);
    const rows = [];
    for (const item of items) {
      const row = rows[rows.length - 1];
      if (row && item.rect.top < row.bottom) {
        row.items.push(item);
        row.bottom = Math.max(row.bottom, item.rect.bottom);
      } else {
        rows.push({ items: [item], bottom: item.rect.bottom });
      }
    }
    for (const { items: rowItems } of rows) {
      if (rowItems.length < 2) continue;
      const heights = rowItems.map((i) => i.rect.height);
      if (Math.max(...heights) - Math.min(...heights) <= MAX_HEIGHT_DELTA) continue;
      heightMismatchTotal++;
      if (heightMismatch.length < MAX_ITEMS) {
        heightMismatch.push({
          parent: selectorOf(parent),
          items: rowItems.map(({ el, rect }) => ({ selector: selectorOf(el), text: textOf(el), height: round1(rect.height) })),
        });
      }
    }
  }

  return {
    lowContrast,
    heightMismatch,
    summary: `lowContrast: ${lowContrastTotal}, heightMismatch: ${heightMismatchTotal} (lists capped at ${MAX_ITEMS})`,
  };
}
