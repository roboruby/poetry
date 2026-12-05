// What a designer changed, in their words, and whether a color edit still
// reads: the pure half of the plugin's review (no Figma API here, so it is
// tested on its own).

import { bindingsFor, type NodeState, type PaintState } from "./state"

export type Rgba = { r: number; g: number; b: number; a?: number }

const SIDES = ["top", "right", "bottom", "left"]
const CORNERS = ["top left", "top right", "bottom right", "bottom left"]

// A size, or the variable it is bound to.
const px = (x: number | string) => (typeof x === "number" ? `${Math.round(x * 100) / 100}` : x)
const moved = (a: number | string, b: number | string) =>
  typeof a === "number" && typeof b === "number" ? Math.abs(a - b) >= 0.5 : a !== b

function hex(paint: PaintState | undefined): string {
  if (!paint) return "none"
  if (paint.var) return paint.var
  const h = [paint.r, paint.g, paint.b].map((x) => Math.round(x * 255).toString(16).padStart(2, "0")).join("")
  return paint.opacity < 1 ? `#${h} at ${Math.round(paint.opacity * 100)}%` : `#${h}`
}

// A four-sided value that changed, as one line: sides that moved together are named together.
function sides(label: string, what: string, names: string[], before?: (number | string)[],
  after?: (number | string)[]): string[] {
  if (!before || !after) return []
  const changed = new Map<string, string[]>()
  names.forEach((name, i) => {
    if (!moved(before[i] ?? 0, after[i] ?? 0)) return
    const change = `${px(before[i] ?? 0)} → ${px(after[i] ?? 0)}`
    changed.set(change, [...(changed.get(change) || []), name])
  })
  return [...changed].map(([change, which]) =>
    `${label}: ${what}${which.length === names.length ? "" : ` ${which.join(" and ")}`} ${change}`)
}

function paints(label: string, what: string, before?: PaintState[], after?: PaintState[]): string[] {
  const a = before && before[0]
  const b = after && after[0]
  if (!a && !b) return []
  // Bound to a variable: the same binding is no change, whatever the token's value now.
  if (a && b && (a.var || b.var)) {
    return a.var === b.var && Math.abs(a.opacity - b.opacity) < 0.01 ? [] : [`${label}: ${what} ${hex(a)} → ${hex(b)}`]
  }
  const close = a && b && ["r", "g", "b", "opacity"].every((k) =>
    Math.abs((a as any)[k] - (b as any)[k]) <= 2 / 255 + 1e-9)
  if (close && (a!.var || "") === (b!.var || "")) return []
  return [`${label}: ${what} ${hex(a)} → ${hex(b)}`]
}

function number(label: string, what: string, before?: number | string, after?: number | string, unit = ""): string[] {
  if (before === undefined || after === undefined) return []
  if (typeof before === "number" && typeof after === "number" ? Math.abs(before - after) < (unit ? 0.5 : 0.01)
    : before === after) return []
  const show = (x: number | string) => (typeof x === "number" ? `${px(x)}${unit}` : x)
  return [`${label}: ${what} ${show(before)} → ${show(after)}`]
}

// The changes between a variant as the applier built it and as it is now.
export function changesBetween(before: NodeState, after: NodeState): string[] {
  const out: string[] = []
  walk(bindingsFor(before), bindingsFor(after), out)
  return out
}

function walk(a: NodeState, b: NodeState, out: string[]) {
  const label = b.name || a.name
  if (a.type !== b.type && !(a.type === "SLOT" || b.type === "SLOT")) {
    out.push(`${label}: a ${a.type.toLowerCase()} became a ${b.type.toLowerCase()}`)
    return
  }
  if (a.type !== b.type) out.push(`${label}: ${a.type === "SLOT" ? "no longer a slot" : "became a slot"}`)
  if (!!a.hidden !== !!b.hidden) out.push(`${label}: ${b.hidden ? "hidden" : "shown"}`)
  if (a.characters !== undefined && a.characters !== b.characters) out.push(`${label}: text "${a.characters}" → "${b.characters}"`)
  if (a.style !== b.style) out.push(`${label}: text style ${a.style} → ${b.style}`)
  out.push(...sides(label, "padding", SIDES, a.padding, b.padding))
  out.push(...number(label, "gap", a.gap, b.gap, "px"))
  out.push(...sides(label, "corner radius", CORNERS, a.radius, b.radius))
  out.push(...paints(label, a.type === "TEXT" ? "color" : "fill", a.fills, b.fills))
  out.push(...paints(label, "border color", a.strokes, b.strokes))
  out.push(...sides(label, "border width", SIDES, a.strokeWeights, b.strokeWeights))
  out.push(...number(label, "opacity", a.opacity, b.opacity))
  out.push(...number(label, "width", a.w, b.w, "px"))
  out.push(...number(label, "height", a.h, b.h, "px"))
  if (JSON.stringify(a.effects || []) !== JSON.stringify(b.effects || [])) out.push(`${label}: shadow changed`)
  if (a.layout !== b.layout) out.push(`${label}: layout ${a.layout} → ${b.layout}`)
  if (a.component !== b.component) out.push(`${label}: became ${b.component}`)
  for (const key of new Set([...Object.keys(a.props || {}), ...Object.keys(b.props || {})])) {
    const was = (a.props || {})[key]
    const now = (b.props || {})[key]
    if (was !== now) out.push(`${label}: ${key} ${was} → ${now}`)
  }
  const before = a.children || []
  const after = b.children || []
  const known = new Map(before.map((child) => [child.path, child]))
  for (const child of after) {
    if (!child.path || !known.has(child.path)) out.push(`${label}: added a layer "${child.name}"`)
  }
  const present = after.map((child) => child.path).filter((path) => path && known.has(path))
  for (const child of before) {
    if (!present.includes(child.path)) out.push(`${label}: removed the layer "${child.name}"`)
  }
  const order = before.map((child) => child.path).filter((path) => present.includes(path))
  if (order.join("|") !== present.join("|")) out.push(`${label}: layers reordered`)
  for (const child of after) {
    const was = child.path && known.get(child.path)
    if (was) walk(was, child, out)
  }
}

// --- contrast ----------------------------------------------------------------

export interface ContrastPair { fg: string; bg: string; bgAlpha?: number; bgOver?: string }
export interface ContrastResult { label: string; ratio: number; pass: boolean }

// WCAG 2's relative luminance of a gamma-encoded sRGB color.
export function luminance(color: Rgba): number {
  const linear = (c: number) => (c <= 0.04045 ? c / 12.92 : Math.pow((c + 0.055) / 1.055, 2.4))
  return 0.2126 * linear(color.r) + 0.7152 * linear(color.g) + 0.0722 * linear(color.b)
}

export function contrast(a: Rgba, b: Rgba): number {
  const [hi, lo] = [luminance(a), luminance(b)].sort((x, y) => y - x)
  return (hi + 0.05) / (lo + 0.05)
}

// The pairs a set of changed tokens touches, measured on the file's
// current colors against WCAG AA (4.5:1). A translucent surface is
// composited over the one it sits on first, as a browser blends.
export function checkContrast(pairs: ContrastPair[], colors: Map<string, Rgba>, changed: Set<string>,
  floor = 4.5): ContrastResult[] {
  const white = { r: 1, g: 1, b: 1 }
  return pairs.filter((pair) => [pair.fg, pair.bg, pair.bgOver].some((name) => name && changed.has(name)))
    .flatMap((pair) => {
      const fg = pair.fg === "white" ? white : colors.get(pair.fg)
      let bg = colors.get(pair.bg)
      if (!fg || !bg) return []
      if (pair.bgAlpha !== undefined && pair.bgOver) {
        const under = colors.get(pair.bgOver)
        if (!under) return []
        const alpha = pair.bgAlpha
        bg = { r: alpha * bg.r + (1 - alpha) * under.r, g: alpha * bg.g + (1 - alpha) * under.g,
          b: alpha * bg.b + (1 - alpha) * under.b }
      }
      const ratio = contrast(fg, bg)
      const over = pair.bgAlpha !== undefined ? `/${Math.round(pair.bgAlpha * 100)}% over ${pair.bgOver}` : ""
      return [{ label: `${pair.fg} on ${pair.bg}${over}`, ratio: Math.round(ratio * 100) / 100, pass: ratio >= floor }]
    })
}
