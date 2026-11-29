// How the applier treats a variable's value in one mode, given three
// values: the one Poetry last wrote (the base, kept in the variable's shared
// plugin data), the one the file holds now, and the one the plan wants.
// A designer's edit is never overwritten by an unchanged plan: it waits in
// the file until a pull brings it into code. When the code and the file both
// changed the value since the base, nothing is written and the conflict is
// reported; `force` takes the plan's value.

export type Rgba = { r: number; g: number; b: number; a: number }
export type Value = number | Rgba

// unchanged: nothing to do. write: set the plan's value. adopt: the file
// already holds the plan's value; record it as the base. keep: the file was
// edited and the plan did not change; leave the edit. conflict: both changed.
export type Verdict = "unchanged" | "write" | "adopt" | "keep" | "conflict"

// Colors within two 8-bit steps on every channel, sizes within a hundredth
// of a pixel, are the same value: a color that went to code and back is
// rounded through OKLCH on the way.
const COLOR = 2 / 255
const SIZE = 0.01

export function same(left: unknown, right: unknown): boolean {
  if (left === undefined || right === undefined || left === null || right === null) return false
  if (typeof left === "number" || typeof right === "number") {
    return typeof left === "number" && typeof right === "number" && Math.abs(left - right) <= SIZE
  }
  const l = left as Partial<Rgba>
  const r = right as Partial<Rgba>
  if (l.r === undefined || r.r === undefined) return false
  return (["r", "g", "b", "a"] as const).every((k) => Math.abs((l[k] ?? 1) - (r[k] ?? 1)) <= COLOR)
}

// The file's value may also be an alias to another variable (a designer
// pointing a token at another one), which is an edit like any other.
export function reconcile(base: Value | undefined, current: unknown, wanted: Value, force = false): Verdict {
  if (current === undefined || current === null) return "write"
  const alias = isAlias(current)
  if (!alias && same(current, wanted)) return base !== undefined && same(base, wanted) ? "unchanged" : "adopt"
  // A file built before bases were kept, or a forced run: the plan wins.
  if (force || base === undefined) return "write"
  if (!alias && same(current, base)) return "write"
  return same(wanted, base) ? "keep" : "conflict"
}

export function isAlias(value: unknown): value is { type: "VARIABLE_ALIAS"; id: string } {
  return typeof value === "object" && value !== null && (value as { type?: string }).type === "VARIABLE_ALIAS"
}

// A value as text for a report: a color as hex (with its alpha), a size in pixels.
export function describe(value: unknown): string {
  if (isAlias(value)) return "an alias to another variable"
  if (typeof value === "number") return `${Math.round(value * 100) / 100}px`
  const v = value as Partial<Rgba> | undefined
  if (!v || v.r === undefined) return String(value)
  const hex = [v.r, v.g ?? 0, v.b ?? 0].map((x) => Math.round(x * 255).toString(16).padStart(2, "0")).join("")
  return v.a !== undefined && v.a < 1 ? `#${hex} at ${Math.round(v.a * 100)}%` : `#${hex}`
}
