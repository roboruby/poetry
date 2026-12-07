// A component variant as the file holds it now, node by node: the values a
// designer can change (padding, gap, radius, fills, strokes, stroke weights,
// opacity, fixed sizes, a text's style and color, an instance's component
// and properties), the variables bound to them, and each node's path in the
// plan's tree. Its fingerprint, kept when the applier builds the variant,
// tells a later apply or a pull whether a designer has edited it since.

const NS = "poetry"

export interface Names { variables: Map<string, string>; styles: Map<string, string> }

export interface PaintState { r: number; g: number; b: number; opacity: number; var?: string }

export interface NodeState {
  name: string; type: string; path?: string; hidden?: boolean
  characters?: string; style?: string; fontSize?: number
  component?: string | null; props?: Record<string, string | boolean>
  layout?: string; padding?: number[]; gap?: number; crossGap?: number; radius?: number[]
  fills?: PaintState[]; strokes?: PaintState[]; strokeWeights?: number[]; opacity?: number
  effects?: { type: string; color: number[]; x: number; y: number; blur: number; spread: number }[]
  sizing?: string[]; w?: number; h?: number; vars?: Record<string, string>
  children?: NodeState[]
}

// The names of the file's variables and text styles, by id.
export async function names(): Promise<Names> {
  const variables = new Map<string, string>()
  for (const v of await figma.variables.getLocalVariablesAsync()) variables.set(v.id, v.name)
  const styles = new Map<string, string>()
  for (const s of await figma.getLocalTextStylesAsync()) styles.set(s.id, s.name)
  return { variables, styles }
}

const r2 = (x: number) => Math.round(x * 100) / 100
const r3 = (x: number) => Math.round(x * 1000) / 1000

// Fields a variable can be bound to on a frame, as Figma names them.
const BOUND = ["paddingTop", "paddingRight", "paddingBottom", "paddingLeft", "itemSpacing", "counterAxisSpacing",
  "topLeftRadius", "topRightRadius", "bottomRightRadius", "bottomLeftRadius", "width", "height",
  "strokeTopWeight", "strokeRightWeight", "strokeBottomWeight", "strokeLeftWeight", "opacity"]

function paints(list: unknown, n: Names): PaintState[] | undefined {
  if (!Array.isArray(list)) return undefined
  return (list as Paint[]).filter((p) => p.visible !== false && p.type === "SOLID").map((p) => {
    const solid = p as SolidPaint
    const bound = solid.boundVariables && solid.boundVariables.color
    const out: PaintState = { r: r3(solid.color.r), g: r3(solid.color.g), b: r3(solid.color.b), opacity: r3(solid.opacity ?? 1) }
    if (bound) out.var = n.variables.get(bound.id) || bound.id
    return out
  })
}

export async function nodeState(node: SceneNode, n: Names): Promise<NodeState> {
  const out: NodeState = { name: node.name, type: node.type }
  const path = node.getSharedPluginData(NS, "path")
  if (path) out.path = path
  if (!node.visible) out.hidden = true
  if (node.type === "TEXT") {
    out.characters = node.characters
    out.style = typeof node.textStyleId === "string" ? n.styles.get(node.textStyleId) || node.textStyleId : "mixed"
    out.fills = paints(node.fills, n)
    if (typeof node.fontSize === "number") out.fontSize = r2(node.fontSize)
    return out
  }
  if (node.type === "INSTANCE") {
    const main = await node.getMainComponentAsync()
    const owner = main && main.parent && main.parent.type === "COMPONENT_SET" ? main.parent : main
    out.component = owner ? owner.getSharedPluginData(NS, "id") || owner.name : null
    const props: Record<string, string | boolean> = {}
    for (const [key, prop] of Object.entries(node.componentProperties)) props[key.split("#")[0]] = prop.value
    out.props = props
    return out
  }
  if (!("layoutMode" in node)) return out
  const f = node as FrameNode
  out.layout = f.layoutMode
  out.padding = [f.paddingTop, f.paddingRight, f.paddingBottom, f.paddingLeft].map(r2)
  out.gap = r2(f.itemSpacing)
  if (f.layoutWrap === "WRAP") out.crossGap = r2(f.counterAxisSpacing || 0)
  out.radius = [f.topLeftRadius, f.topRightRadius, f.bottomRightRadius, f.bottomLeftRadius].map(r2)
  out.fills = paints(f.fills, n)
  out.strokes = paints(f.strokes, n)
  out.strokeWeights = [f.strokeTopWeight, f.strokeRightWeight, f.strokeBottomWeight, f.strokeLeftWeight].map(r2)
  out.opacity = r3(f.opacity)
  out.effects = f.effects.filter((e) => e.visible && (e.type === "DROP_SHADOW" || e.type === "INNER_SHADOW")).map((e) => {
    const s = e as DropShadowEffect
    return { type: s.type, color: [s.color.r, s.color.g, s.color.b, s.color.a].map(r3), x: r2(s.offset.x),
      y: r2(s.offset.y), blur: r2(s.radius), spread: r2(s.spread || 0) }
  })
  out.sizing = [f.layoutSizingHorizontal, f.layoutSizingVertical]
  if (f.layoutSizingHorizontal === "FIXED") out.w = r2(f.width)
  if (f.layoutSizingVertical === "FIXED") out.h = r2(f.height)
  const bound = (f.boundVariables || {}) as Record<string, VariableAlias | undefined>
  const vars: Record<string, string> = {}
  for (const field of BOUND) {
    const alias = bound[field]
    if (alias && alias.id) vars[field] = n.variables.get(alias.id) || alias.id
  }
  if (Object.keys(vars).length) out.vars = vars
  const children: NodeState[] = []
  for (const child of f.children) children.push(await nodeState(child, n))
  out.children = children
  return out
}

// Whether two states hold the same values: colors (r, g, b, opacity, 0 to 1)
// within two 8-bit steps, since a color that went to code and back is
// rounded through OKLCH; other numbers (pixels) within half a pixel.
export function alike(left: unknown, right: unknown, key = ""): boolean {
  if (typeof left === "number" && typeof right === "number") {
    return Math.abs(left - right) <= (["r", "g", "b", "opacity"].includes(key) ? 2 / 255 + 1e-9 : 0.5)
  }
  if (Array.isArray(left) && Array.isArray(right)) {
    return left.length === right.length && left.every((item, i) => alike(item, right[i], key))
  }
  if (left && right && typeof left === "object" && typeof right === "object") {
    const a = left as Record<string, unknown>
    const b = right as Record<string, unknown>
    const keys = new Set([...Object.keys(a), ...Object.keys(b)])
    return [...keys].every((k) => alike(a[k], b[k], k))
  }
  return left === right
}

export async function fingerprint(node: SceneNode, n: Names): Promise<string> {
  return stateDigest(await nodeState(node, n))
}

// The fingerprint sees a value bound to a variable as its binding, so a
// token's new value is not an edit to every component that uses it. "2:"
// marks it; a fingerprint without the mark is from before, when bound
// values were counted too.
export function stateDigest(state: NodeState): string {
  return `2:${digest(JSON.stringify(bindingsFor(state)))}`
}

// Whether a state still matches a kept fingerprint, of either kind.
export function matchesBuilt(state: NodeState, built: string): boolean {
  return built.startsWith("2:") ? stateDigest(state) === built : digest(JSON.stringify(state)) === built
}

// Whether a variant is still as built, read from its kept state when the
// fingerprints differ: a nested instance's properties count only where the
// state as built and now both have them, since its main can gain one later
// (Button's "Leading icon" boolean made every variant holding a Button
// read as edited, and Checkbox's checked axis every Field).
export function matchesKept(state: NodeState, built: string, kept: string): boolean {
  if (matchesBuilt(state, built)) return true
  if (!kept) return false
  let before: NodeState
  try {
    before = JSON.parse(kept) as NodeState
  } catch {
    return false
  }
  return built.startsWith("2:") ? sameState(bindingsFor(before), bindingsFor(state)) : sameState(before, state)
}

// Whether a component's state is a designer's edit: it no longer matches the fingerprint
// kept of its last build. One with no fingerprint (never given one, or a build cut off
// partway, see forgetBuild) is not an edit, and is built again.
export function readsAsEdited(state: NodeState, built: string, kept: string): boolean {
  return !!built && !matchesKept(state, built, kept)
}

// A component's record of its last build goes before it is built again. The plan's hash
// and the fingerprint are written only once a build finishes, so a build cut off partway
// (Figma dropping its connection mid-call, and the bridge sending the same call again)
// left a half-built component still holding its old fingerprint, which it no longer
// matched: the next apply read it as a designer's edit and kept it (Markdown in default
// dark and Mira light, its root renamed for its layer and its height fixed).
export function forgetBuild(node: { setSharedPluginData(ns: string, key: string, value: string): void }) {
  node.setSharedPluginData(NS, "built", "")
  node.setSharedPluginData(NS, "built-state", "")
}

function sameState(left: unknown, right: unknown, key = ""): boolean {
  if (Array.isArray(left) && Array.isArray(right)) {
    return left.length === right.length && left.every((item, i) => sameState(item, right[i]))
  }
  if (left && right && typeof left === "object" && typeof right === "object") {
    const a = left as Record<string, unknown>
    const b = right as Record<string, unknown>
    const keys = key === "props" ? Object.keys(a).filter((k) => k in b) : [...new Set([...Object.keys(a), ...Object.keys(b)])]
    return keys.every((k) => sameState(a[k], b[k], k))
  }
  return left === right
}

const PADDING = ["paddingTop", "paddingRight", "paddingBottom", "paddingLeft"]
const RADIUS = ["topLeftRadius", "topRightRadius", "bottomRightRadius", "bottomLeftRadius"]
const WEIGHTS = ["strokeTopWeight", "strokeRightWeight", "strokeBottomWeight", "strokeLeftWeight"]

// A state with each bound value replaced by the variable it is bound to.
export function bindingsFor(state: NodeState): NodeState {
  const vars = state.vars || {}
  const out: NodeState = { ...state }
  const sides = (list: number[] | undefined, fields: string[]) =>
    list && list.map((value, i) => (vars[fields[i]] as unknown as number) ?? value)
  out.padding = sides(state.padding, PADDING)
  out.radius = sides(state.radius, RADIUS)
  out.strokeWeights = sides(state.strokeWeights, WEIGHTS)
  if (vars.itemSpacing) out.gap = vars.itemSpacing as unknown as number
  if (vars.counterAxisSpacing) out.crossGap = vars.counterAxisSpacing as unknown as number
  if (vars.width) out.w = vars.width as unknown as number
  if (vars.height) out.h = vars.height as unknown as number
  const paints = (list?: PaintState[]) =>
    list && list.map((paint) => (paint.var ? { var: paint.var, opacity: paint.opacity } as PaintState : paint))
  out.fills = paints(state.fills)
  out.strokes = paints(state.strokes)
  if (state.children) out.children = state.children.map(bindingsFor)
  for (const key of Object.keys(out) as (keyof NodeState)[]) if (out[key] === undefined) delete out[key]
  return out
}

function digest(text: string): string {
  let hash = 5381
  for (let i = 0; i < text.length; i++) hash = ((hash << 5) + hash + text.charCodeAt(i)) | 0
  return (hash >>> 0).toString(16)
}
