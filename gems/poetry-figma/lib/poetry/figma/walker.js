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
    "minHeight", "visibility", "textOverflow", "aspectRatio"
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
        node.children.push({ kind: "text", text, lines: range.getClientRects().length,
          spaceBefore: !pre && /^\s/.test(child.textContent), spaceAfter: !pre && /\s$/.test(child.textContent),
          rect: { x: r.left - origin.left, y: r.top - origin.top, w: r.width, h: r.height } });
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
