// The in-page half of Poetry's Figma compiler. Runs in a page Chrome has
// rendered and laid out, and collects facts only: each element's box,
// computed style, attributes and text runs, under every [data-pf-cell].
// It decides nothing. The Ruby compiler (Poetry::Figma::Compiler) turns
// the facts into Figma nodes, with the declared values Chrome's DevTools
// protocol reports for each element (matched by the data-pf-id this
// walker writes).
//
// Returns { cells: [{ key, root }], tokens: { name: { light, dark } }, sizes }.
// options.hidden: read closed panels too (see closedPanel).
(function (tokenNames, options) {
  const readHidden = !!(options && options.hidden);
  const STYLE = [
    "display", "position", "boxSizing", "flexDirection", "flexWrap", "justifyContent", "alignItems",
    "alignSelf", "alignContent", "flexGrow", "flexShrink", "flexBasis", "rowGap", "columnGap",
    "gridTemplateColumns", "gridTemplateRows", "gridColumnStart", "gridColumnEnd", "gridRowStart",
    "gridRowEnd", "gridAutoFlow", "paddingTop", "paddingRight", "paddingBottom", "paddingLeft",
    "marginTop", "marginRight", "marginBottom", "marginLeft", "borderTopWidth", "borderRightWidth",
    "borderBottomWidth", "borderLeftWidth", "borderTopStyle", "borderRightStyle", "borderBottomStyle",
    "borderLeftStyle", "borderTopLeftRadius", "borderTopRightRadius", "borderBottomRightRadius",
    "borderBottomLeftRadius", "backgroundImage", "backgroundClip", "opacity", "boxShadow", "fontFamily", "fontSize",
    "fontWeight", "fontStyle", "lineHeight", "letterSpacing", "textAlign", "textTransform", "verticalAlign", "transform", "translate",
    "textDecorationLine", "textDecorationColor", "textUnderlineOffset", "textDecorationThickness", "fontVariantNumeric", "whiteSpace", "overflowX", "overflowY", "width", "height", "minWidth",
    "minHeight", "visibility", "textOverflow", "aspectRatio", "direction", "float"
  ];
  const COLORS = ["backgroundColor", "color", "borderTopColor", "borderRightColor", "borderBottomColor",
    "borderLeftColor"];
  const KEPT = /^(data-|aria-|role$|type$|placeholder$|disabled$|name$|href$|class$)/;

  let counter = 0;

  function box(el, origin) {
    const r = el.getBoundingClientRect();
    return { x: r.left - origin.left, y: r.top - origin.top, w: r.width, h: r.height };
  }

  function svgMarkup(el, cs) {
    const clone = el.cloneNode(true);
    const r = el.getBoundingClientRect();
    clone.setAttribute("width", String(r.width));
    clone.setAttribute("height", String(r.height));
    clone.removeAttribute("class");
    clone.removeAttribute("style");
    // The capture's own marks are not the icon's: a mark in its markup changed the
    // icon's hash, and Figma redrew it.
    for (const a of [...clone.attributes]) {
      if (a.name.startsWith("data-pf-") || a.name.startsWith("data-figma-")) clone.removeAttribute(a.name);
    }
    const color = cs.color;
    const paint = (node) => {
      for (const attr of ["stroke", "fill"]) {
        const value = node.getAttribute && node.getAttribute(attr);
        if (value && value.toLowerCase() === "currentcolor") node.setAttribute(attr, color);
      }
      for (const child of node.children || []) paint(child);
    };
    paint(clone);
    return new XMLSerializer().serializeToString(clone);
  }

  function element(el, origin) {
    const cs = getComputedStyle(el);
    const id = ++counter;
    el.setAttribute("data-pf-id", String(id));
    const node = { kind: "element", id, tag: el.tagName.toLowerCase(), rect: box(el, origin), style: {}, colors: {},
      attrs: {} };
    for (const p of STYLE) node.style[p] = cs[p];
    for (const p of COLORS) node.colors[p] = cs[p];
    // The capture's own marks (data-pf-*, the cell's portal container) are not the component's.
    for (const a of el.attributes) {
      if (KEPT.test(a.name) && !a.name.startsWith("data-pf-") && a.name !== "data-poetry-portal-container") {
        node.attrs[a.name] = a.value;
      }
    }
    if (node.tag === "svg") {
      node.svg = svgMarkup(el, cs);
      return node;
    }
    // An image (an avatar, a logo) is read as pixels, at up to twice its drawn size:
    // Figma fills its frame with them. One from another origin cannot be read and
    // stays an empty frame.
    if (node.tag === "img" && el.complete && el.naturalWidth > 0) {
      try {
        const f = Math.min(1, (node.rect.w * 2) / el.naturalWidth);
        const canvas = document.createElement("canvas");
        canvas.width = Math.max(1, Math.round(el.naturalWidth * f));
        canvas.height = Math.max(1, Math.round(el.naturalHeight * f));
        canvas.getContext("2d").drawImage(el, 0, 0, canvas.width, canvas.height);
        const data = canvas.toDataURL("image/png");
        if (data.length < 400000) node.image = { data, fit: cs.objectFit };
      } catch (error) {
        // a tainted canvas: left as a frame
      }
    }
    if (node.tag === "input" || node.tag === "textarea") {
      const placeholder = getComputedStyle(el, "::placeholder");
      node.input = { value: el.value, placeholder: el.placeholder, placeholderColor: placeholder.color,
        placeholderFont: placeholder.fontWeight };
    }
    // A select draws only its chosen option; its option list is not on the page.
    if (node.tag === "select") {
      const chosen = el.options[el.selectedIndex];
      node.input = { value: chosen ? chosen.text : "", placeholder: "", placeholderColor: cs.color,
        placeholderFont: cs.fontWeight };
      node.children = [];
      return node;
    }
    node.children = [];
    // A component's content block, between the capture's pf-content comments: its elements are marked.
    let content = 0;
    for (const child of el.childNodes) {
      if (child.nodeType === Node.COMMENT_NODE) {
        if (child.data === "pf-content") content += 1;
        else if (child.data === "/pf-content") content = Math.max(0, content - 1);
        continue;
      }
      if (child.nodeType === Node.TEXT_NODE) {
        // Under white-space: pre every space is drawn, so a run keeps its spaces as written, and a run of
        // spaces alone (a code line's indent, the space between two tokens) is kept where Chrome drew it.
        const pre = ["preserve", "break-spaces"].includes(cs.whiteSpaceCollapse);
        const text = pre ? child.textContent : child.textContent.replace(/\s+/g, " ").trim();
        if (!text) continue;
        const range = document.createRange();
        range.selectNodeContents(child);
        if (pre && range.getClientRects().length === 0) continue;
        const r = range.getBoundingClientRect();
        // Whether CSS kept a space before or after the run, for joining runs into one text (a kept
        // run holds its spaces itself).
        const rects = range.getClientRects();
        const run = { kind: "text", text, lines: rects.length,
          spaceBefore: !pre && /^\s/.test(child.textContent), spaceAfter: !pre && /\s$/.test(child.textContent),
          rect: { x: r.left - origin.left, y: r.top - origin.top, w: r.width, h: r.height } };
        // Over more than one line, each line's box; beside a badge or an icon in its block's lines, the text
        // each line holds too, so the compiler can set each line as Chrome did.
        if (rects.length > 1 && !pre) {
          const lines = lineBoxes(rects);
          run.lineRects = lines.map((line) => ({ x: line.left - origin.left, y: line.top - origin.top,
            w: line.right - line.left, h: line.bottom - line.top }));
          if (holdsBox(blockOf(el))) run.pieces = pieces(child, lines);
        }
        const drawn = figures(cs, text);
        if (drawn) run.figures = drawn;
        node.children.push(run);
      } else if (child.nodeType === Node.ELEMENT_NODE) {
        const childStyle = getComputedStyle(child);
        if (childStyle.display === "none") {
          const panel = readHidden && closedPanel(child, origin);
          if (panel) node.children.push(panel);
          continue;
        }
        // Visually hidden (a screen-reader-only label): drawn nowhere, so left out.
        const childBox = child.getBoundingClientRect();
        if (childStyle.position === "absolute" && childBox.width <= 1 && childBox.height <= 1) continue;
        const read = element(child, origin);
        // Kept in its place but not drawn (visibility: hidden, an unchecked box's
        // check): a hidden layer. Only where it starts; what it holds inherits it.
        if (childStyle.visibility !== "visible" && cs.visibility === "visible") read.invisible = true;
        if (content > 0) read.attrs["data-figma-content"] = "";
        node.children.push(read);
      }
    }
    const drawnMarker = marker(el, cs, origin);
    if (drawnMarker) node.marker = drawnMarker;
    // A scrolled container (a transcript at its latest message) shows a window
    // onto its content: what lies wholly outside the window is left out, and
    // where the window sits is noted.
    if (el.scrollTop > 0 || el.scrollLeft > 0) {
      const w = node.rect;
      node.scroll = { top: el.scrollTop, left: el.scrollLeft,
        end: el.scrollTop > 0 && el.scrollTop + el.clientHeight >= el.scrollHeight - 1 };
      // Its content usually sits in a wrapper as tall as all of it: the window prunes all the way down.
      const inside = (child) => {
        const r = child.rect;
        return !r || (r.y + r.h > w.y && r.y < w.y + w.h && r.x + r.w > w.x && r.x < w.x + w.w);
      };
      const prune = (parent) => {
        if (!parent.children) return;
        parent.children = parent.children.filter(inside);
        parent.children.forEach(prune);
      };
      prune(node);
    }
    return node;
  }

  // A text's rects gathered into its lines: rects that overlap down the page are one line (a line split by a
  // change of direction is still one), in reading order.
  function lineBoxes(rects) {
    const lines = [];
    for (const rect of rects) {
      const line = lines.find((each) => Math.min(each.bottom, rect.bottom) - Math.max(each.top, rect.top) >
        Math.min(each.bottom - each.top, rect.height) / 2);
      if (line) {
        line.left = Math.min(line.left, rect.left);
        line.right = Math.max(line.right, rect.right);
        line.top = Math.min(line.top, rect.top);
        line.bottom = Math.max(line.bottom, rect.bottom);
      } else {
        lines.push({ left: rect.left, right: rect.right, top: rect.top, bottom: rect.bottom });
      }
    }
    return lines.sort((a, b) => a.top - b.top);
  }

  // The block whose lines a text is set in: the nearest element around it that is not inline.
  function blockOf(el) {
    let at = el;
    while (at.parentElement && ["inline", "contents"].includes(getComputedStyle(at).display)) at = at.parentElement;
    return at;
  }

  // Whether a block's own lines hold a box (a badge, a citation, an icon, an image, a field): its children and
  // those of the inline elements in it, not those of a block it holds, nor one out of the flow.
  const ATOMIC = ["inline-block", "inline-flex", "inline-grid", "inline-table"];
  const REPLACED = ["svg", "img", "input", "select", "textarea", "button", "video", "canvas"];
  const BOXED = new Map();
  function holdsBox(block) {
    if (BOXED.has(block)) return BOXED.get(block);
    let found = false;
    for (const child of block.children) {
      const cs = getComputedStyle(child);
      if (cs.display === "none" || ["absolute", "fixed"].includes(cs.position) || cs.float !== "none") continue;
      const tag = child.tagName.toLowerCase();
      if (ATOMIC.includes(cs.display) || (cs.display === "inline" && REPLACED.includes(tag)) ||
          (["inline", "contents"].includes(cs.display) && holdsBox(child))) {
        found = true;
        break;
      }
    }
    BOXED.set(block, found);
    return found;
  }

  // The line a character of a text node is drawn on, by its middle; -1 for one not drawn (a space collapsed
  // away).
  function lineOf(node, at, lines) {
    const range = document.createRange();
    range.setStart(node, at);
    range.setEnd(node, at + 1);
    const rect = [...range.getClientRects()].find((each) => each.width > 0);
    if (!rect) return -1;
    const middle = (rect.top + rect.bottom) / 2;
    return lines.findIndex((line) => middle >= line.top && middle <= line.bottom);
  }

  // A text node's text as each of its lines holds it, its spaces collapsed to one. Where each line starts is
  // found by halving on the characters, about ten reads a line. A space at a break is drawn at the end of the
  // line before (where it hangs), so it ends that line's piece.
  function pieces(node, lines) {
    const text = node.textContent;
    const starts = [0];
    for (let k = 1; k < lines.length; k++) {
      let lo = starts[k - 1] + 1;
      let hi = text.length;
      while (lo < hi) {
        const mid = (lo + hi) >> 1;
        let at = mid;
        let line = -1;
        while (at < hi && (line = lineOf(node, at, lines)) === -1) at++;
        if (line === -1 || line >= k) hi = mid;
        else lo = at + 1;
      }
      starts.push(lo);
    }
    const out = starts.map((start, k) => text.slice(start, starts[k + 1]).replace(/\s+/g, " "));
    for (let k = 1; k < out.length; k++) {
      if (out[k].startsWith(" ")) {
        out[k] = out[k].slice(1);
        if (!out[k - 1].endsWith(" ")) out[k - 1] += " ";
      }
    }
    return out;
  }

  // A run set in tabular figures, which Figma cannot set: each digit's index and how much wider Chrome draws it
  // than in the font's own figures (a "1" in Inter's tabular figures is wider than its own), measured once per
  // font on a probe, ten of a digit at a time. The compiler makes it up with letter spacing (Matt's pick
  // "Tabular figures as spacing", 2026-12-11).
  const FIGURES = new Map();
  function figures(cs, text) {
    const numeric = cs.fontVariantNumeric || "normal";
    if (!numeric.includes("tabular-nums") || !/\d/.test(text)) return null;
    const font = `${cs.fontStyle} ${cs.fontWeight} ${cs.fontSize} ${cs.fontFamily} ${cs.fontFeatureSettings}`;
    let wider = FIGURES.get(font);
    if (!wider) {
      const probe = document.createElement("span");
      probe.style.cssText = "position:absolute;left:-9999px;top:0;visibility:hidden;white-space:pre";
      for (const p of ["fontFamily", "fontSize", "fontWeight", "fontStyle", "fontFeatureSettings"]) probe.style[p] = cs[p];
      document.body.appendChild(probe);
      const own = numeric.replace("tabular-nums", "").trim() || "normal";
      wider = {};
      for (const digit of "0123456789") {
        probe.textContent = digit.repeat(10);
        probe.style.fontVariantNumeric = numeric;
        const tabular = probe.getBoundingClientRect().width;
        probe.style.fontVariantNumeric = own;
        wider[digit] = (tabular - probe.getBoundingClientRect().width) / 10;
      }
      probe.remove();
      FIGURES.set(font, wider);
    }
    const out = [];
    for (let i = 0; i < text.length; i++) {
      const extra = wider[text[i]];
      if (extra !== undefined && Math.abs(extra) >= 0.005) out.push([i, Math.round(extra * 1000) / 1000]);
    }
    return out.length ? out : null;
  }

  // A list item's marker (its bullet or number), which CSS draws outside the item with no element of its
  // own: its text, look and box, placed as Chrome places one. A number with its ". " ends at the item's
  // border edge; a bullet starts two-thirds of its font's ascent and 8 px before that edge (Chrome's
  // list marker layout). It sits on the item's first line: the first text's line box.
  const BULLETS = { disc: "•", circle: "◦", square: "▪" };
  const COUNTERS = {
    decimal: (n) => String(n),
    "decimal-leading-zero": (n) => (n >= 0 && n < 10 ? "0" : "") + n,
    "lower-alpha": (n) => alpha(n), "lower-latin": (n) => alpha(n),
    "upper-alpha": (n) => alpha(n).toUpperCase(), "upper-latin": (n) => alpha(n).toUpperCase(),
    "lower-roman": (n) => roman(n), "upper-roman": (n) => roman(n).toUpperCase()
  };
  const MARKER_STYLE = ["fontFamily", "fontSize", "fontWeight", "fontStyle", "lineHeight", "letterSpacing",
    "fontVariantNumeric", "textTransform", "textDecorationLine"];

  function marker(el, cs, origin) {
    if (cs.display !== "list-item" || cs.listStylePosition !== "outside" || cs.listStyleImage !== "none") return null;
    const bullet = BULLETS[cs.listStyleType];
    const counter = COUNTERS[cs.listStyleType];
    if (!bullet && !counter) return null;
    const first = firstText(el);
    if (!first) return null;
    const ms = getComputedStyle(el, "::marker");
    const text = bullet || counter(ordinal(el)) + ".";
    const probe = document.createElement("span");
    probe.style.cssText = "position:absolute;left:0;top:0;visibility:hidden;white-space:pre";
    for (const p of ["fontFamily", "fontSize", "fontWeight", "fontStyle", "fontVariantNumeric", "letterSpacing"]) {
      probe.style[p] = ms[p];
    }
    document.body.appendChild(probe);
    probe.textContent = text + " ";
    const full = probe.getBoundingClientRect().width;
    probe.textContent = text;
    const own = probe.getBoundingClientRect().width;
    probe.remove();
    const edge = el.getBoundingClientRect().left;
    let left = edge - full;
    if (bullet) {
      const context = document.createElement("canvas").getContext("2d");
      context.font = `${ms.fontStyle} ${ms.fontWeight} ${ms.fontSize} ${ms.fontFamily}`;
      const ascent = Math.round(context.measureText(text).fontBoundingBoxAscent);
      left = edge - (Math.floor((ascent * 2) / 3) + 8);
    }
    const range = document.createRange();
    range.selectNodeContents(first);
    const line = range.getClientRects()[0];
    if (!line) return null;
    const lineHeight = parseFloat(ms.lineHeight) || line.height;
    const style = {};
    for (const p of MARKER_STYLE) style[p] = ms[p];
    return { text, color: ms.color, style, rect: { x: left - origin.left,
      y: line.top - (lineHeight - line.height) / 2 - origin.top, w: own, h: lineHeight } };
  }

  function firstText(el) {
    const texts = document.createTreeWalker(el, NodeFilter.SHOW_TEXT,
      { acceptNode: (n) => (n.textContent.trim() ? NodeFilter.FILTER_ACCEPT : NodeFilter.FILTER_SKIP) });
    return texts.nextNode();
  }

  // The item's number, as CSS counts list items: from the list's start (its length, reversed), a value
  // attribute setting it anew.
  function ordinal(li) {
    const list = li.parentElement;
    const ol = !!list && list.tagName === "OL";
    const items = list ? [...list.children].filter((c) => getComputedStyle(c).display === "list-item") : [li];
    const reversed = ol && list.reversed;
    let n = ol && list.hasAttribute("start") ? list.start : (reversed ? items.length : 1);
    for (const item of items) {
      if (item.hasAttribute("value")) n = item.value;
      if (item === li) return n;
      n += reversed ? -1 : 1;
    }
    return n;
  }

  function alpha(n) {
    if (n < 1) return String(n);
    let out = "";
    for (let left = n; left > 0; left = Math.floor((left - 1) / 26)) out = String.fromCharCode(97 + ((left - 1) % 26)) + out;
    return out;
  }

  function roman(n) {
    if (n < 1 || n > 3999) return String(n);
    const steps = [[1000, "m"], [900, "cm"], [500, "d"], [400, "cd"], [100, "c"], [90, "xc"], [50, "l"], [40, "xl"],
      [10, "x"], [9, "ix"], [5, "v"], [4, "iv"], [1, "i"]];
    let out = "";
    let left = n;
    for (const [value, letters] of steps) while (left >= value) { out += letters; left -= value; }
    return out;
  }

  // A closed panel (an accordion item's answer: [hidden], a *-content part)
  // is read open and marked hidden, then closed again: in Figma it is a
  // hidden layer, so its content reaches the design and comes back in the
  // view. Anything else display: none is drawn nowhere and left out.
  function closedPanel(el, origin) {
    if (!el.hasAttribute("hidden") || !/-content$/.test(el.getAttribute("data-slot") || "")) return null;
    const hidden = el.getAttribute("hidden");
    const closed = el.getAttribute("data-closed");
    el.removeAttribute("hidden");
    if (closed !== null) { el.removeAttribute("data-closed"); el.setAttribute("data-open", ""); }
    try {
      if (getComputedStyle(el).display === "none") return null;
      const read = element(el, origin);
      read.hidden = true;
      return read;
    } finally {
      el.setAttribute("hidden", hidden);
      if (closed !== null) { el.removeAttribute("data-open"); el.setAttribute("data-closed", closed); }
    }
  }

  // Each token resolved by the browser, in light and in dark: a probe
  // element whose color is the token computes to an absolute color, so
  // relative colors (oklch(from var(--x) ...)) arrive resolved.
  function probeTokens() {
    // A dark page's light probe would inherit .dark from the root: probe with the root light.
    const darkRoot = document.documentElement.classList.contains("dark");
    if (darkRoot) document.documentElement.classList.remove("dark");
    const out = {};
    const light = document.createElement("div");
    const dark = document.createElement("div");
    dark.className = "dark";
    document.body.append(light, dark);
    for (const name of tokenNames) {
      const values = {};
      for (const [mode, host] of [["light", light], ["dark", dark]]) {
        const probe = document.createElement("span");
        probe.style.color = `var(--${name})`;
        host.append(probe);
        values[mode] = getComputedStyle(probe).color;
        probe.remove();
      }
      out[name] = values;
    }
    const sizer = document.createElement("div");
    sizer.style.width = "var(--radius)";
    light.append(sizer);
    const radius = getComputedStyle(sizer).width;
    sizer.style.width = "var(--spacing)";
    const spacing = getComputedStyle(sizer).width;
    light.remove();
    dark.remove();
    if (darkRoot) document.documentElement.classList.add("dark");
    return { colors: out, radius, spacing };
  }

  // A cell's component, with what it draws outside itself: an open modal
  // draws in the top layer, away from its trigger, so the panel is the
  // variant; an open popover, menu or tooltip portals its panel out of the
  // component (into the cell's container), and the panel joins it. The
  // overlay is marked for the screenshot.
  const cells = [...document.querySelectorAll("[data-pf-cell]")].map((cell) => {
    const key = cell.getAttribute("data-pf-cell");
    const wanted = cell.getAttribute("data-pf-component");
    // A whole page is marked on <html>: its body is the screen.
    const first = cell === document.documentElement ? document.body : cell.firstElementChild;
    const home = (wanted && cell.querySelector(`[data-component="${wanted}"]`)) || first;
    const modal = [...cell.querySelectorAll("dialog")].find((dialog) => dialog.matches(":modal"));
    if (modal) {
      modal.setAttribute("data-pf-overlay", "");
      return { key, root: element(modal, modal.getBoundingClientRect()), modal: true };
    }
    const origin = home.getBoundingClientRect();
    const root = element(home, origin);
    const portal = cell.querySelector("[data-pf-portal]");
    for (const child of portal ? [...portal.children] : []) {
      const r = child.getBoundingClientRect();
      if (child.hidden || getComputedStyle(child).display === "none" || r.width === 0 || r.height === 0) continue;
      const node = element(child, origin);
      node.portaled = true;
      root.children.push(node);
      if (!cell.querySelector("[data-pf-overlay]")) child.setAttribute("data-pf-overlay", "");
    }
    return { key, root };
  });
  return { cells, tokens: probeTokens() };
})
