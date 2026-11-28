// The in-page half of Poetry's Figma compiler. Runs in a page Chrome has
// rendered and laid out, and collects facts only: each element's box,
// computed style, attributes and text runs, under every [data-pf-cell].
// It decides nothing. The Ruby compiler (Poetry::Figma::Compiler) turns
// the facts into Figma nodes, with the declared values Chrome's DevTools
// protocol reports for each element (matched by the data-pf-id this
// walker writes).
//
// Returns { cells: [{ key, root }], tokens: { name: { light, dark } }, sizes }.
(function (tokenNames) {
  const STYLE = [
    "display", "position", "boxSizing", "flexDirection", "flexWrap", "justifyContent", "alignItems",
    "alignSelf", "alignContent", "flexGrow", "flexShrink", "flexBasis", "rowGap", "columnGap",
    "gridTemplateColumns", "gridTemplateRows", "gridColumnStart", "gridColumnEnd", "gridRowStart",
    "gridRowEnd", "gridAutoFlow", "paddingTop", "paddingRight", "paddingBottom", "paddingLeft",
    "marginTop", "marginRight", "marginBottom", "marginLeft", "borderTopWidth", "borderRightWidth",
    "borderBottomWidth", "borderLeftWidth", "borderTopStyle", "borderRightStyle", "borderBottomStyle",
    "borderLeftStyle", "borderTopLeftRadius", "borderTopRightRadius", "borderBottomRightRadius",
    "borderBottomLeftRadius", "backgroundImage", "opacity", "boxShadow", "fontFamily", "fontSize",
    "fontWeight", "fontStyle", "lineHeight", "letterSpacing", "textAlign", "textTransform",
    "textDecorationLine", "whiteSpace", "overflowX", "overflowY", "width", "height", "minWidth",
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
    for (const a of el.attributes) if (KEPT.test(a.name) && a.name !== "data-pf-id") node.attrs[a.name] = a.value;
    if (node.tag === "svg") {
      node.svg = svgMarkup(el, cs);
      return node;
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
    for (const child of el.childNodes) {
      if (child.nodeType === Node.TEXT_NODE) {
        const text = child.textContent.replace(/\s+/g, " ").trim();
        if (!text) continue;
        const range = document.createRange();
        range.selectNodeContents(child);
        const r = range.getBoundingClientRect();
        // Whether CSS kept a space before or after the run, for joining runs into one text.
        node.children.push({ kind: "text", text, lines: range.getClientRects().length,
          spaceBefore: /^\s/.test(child.textContent), spaceAfter: /\s$/.test(child.textContent),
          rect: { x: r.left - origin.left, y: r.top - origin.top, w: r.width, h: r.height } });
      } else if (child.nodeType === Node.ELEMENT_NODE) {
        const childStyle = getComputedStyle(child);
        if (childStyle.display === "none") continue;
        // Visually hidden (a screen-reader-only label): drawn nowhere, so left out.
        const childBox = child.getBoundingClientRect();
        if (childStyle.position === "absolute" && childBox.width <= 1 && childBox.height <= 1) continue;
        node.children.push(element(child, origin));
      }
    }
    return node;
  }

  // Each token resolved by the browser, in light and in dark: a probe
  // element whose color is the token computes to an absolute color, so
  // relative colors (oklch(from var(--x) ...)) arrive resolved.
  function probeTokens() {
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
    return { colors: out, radius, spacing };
  }

  const cells = [...document.querySelectorAll("[data-pf-cell]")].map((cell) => {
    const wanted = cell.getAttribute("data-pf-component");
    const root = (wanted && cell.querySelector(`[data-component="${wanted}"]`)) || cell.firstElementChild;
    const origin = root.getBoundingClientRect();
    return { key: cell.getAttribute("data-pf-cell"), root: element(root, origin) };
  });
  return { cells, tokens: probeTokens() };
})
