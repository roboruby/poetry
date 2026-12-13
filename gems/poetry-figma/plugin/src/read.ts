// The reader: walks a frame (or the selection) back into a snapshot the
// Ruby side turns into ERB. A Poetry instance is read as what it is - the
// component's id, its variant, its text and swap properties, and what its
// slots hold - never as the layers it draws. Frames around instances are
// read as layout (direction, gap, padding, alignment, the variables bound
// to them). Anything else is named and reported, never guessed at.

import { loadPages } from "./pages"

const NS = "poetry"

export interface LayoutSnap {
  mode: string; gap: number; gapVar?: string; primary: string; counter: string; wrap: boolean
  padding: { t: number; r: number; b: number; l: number }; paddingVars: Record<string, string>
  grid?: { columns: number; rows: number; columnGap: number; rowGap: number }
}
// A frame's own surface: its fill, border, corner radius and shadow.
export interface PaintSnap { var?: string; hex?: string; opacity: number }
export interface SurfaceSnap {
  fill?: PaintSnap; stroke?: PaintSnap; weights?: number[]; radius?: number; radiusVar?: string
  shadows?: { x: number; y: number; blur: number; spread: number; alpha: number }[]
}
// A slot as an instance fills it; grow: it fills the instance's main axis where its main's does not.
export interface SlotSnap { layout: LayoutSnap; children: Snap[]; grow?: boolean }

export type Snap =
  | { kind: "component"; id: string; name: string; variant: Record<string, string>; texts: Record<string, string>
      swaps: Record<string, string>; slots: Record<string, SlotSnap>
      // Its booleans, and the components it holds as instances (a menu's trigger Button), by layer name.
      booleans?: Record<string, boolean>; nested?: Record<string, Snap>
      sizing: { h: string; v: string }; width: number
      look?: SurfaceSnap; textColor?: string }
  | { kind: "icon"; name: string; size?: number; color?: PaintSnap }
  | { kind: "frame"; name: string; layout: LayoutSnap; fill?: string; width: number; height: number
      sizing: { h: string; v: string }; surface: SurfaceSnap; children: Snap[] }
  | { kind: "text"; name: string; characters: string; style: string | null; fill?: string; hex?: string; opacity?: number }
  | { kind: "unknown"; type: string; name: string }

export async function read(target?: string): Promise<{ root: Snap; name: string }> {
  await loadPages()
  let node: SceneNode | undefined
  if (target) {
    for (const page of figma.root.children) {
      await page.loadAsync()
      node = page.findOne((n) => n.name === target || n.id === target) || undefined
      if (node) break
    }
  } else {
    node = figma.currentPage.selection[0]
  }
  if (!node) throw new Error(target ? `no layer named ${target}` : "nothing is selected")
  return { root: await readNode(node), name: node.name }
}

async function readNode(node: SceneNode): Promise<Snap> {
  if (node.type === "INSTANCE") {
    const main = await node.getMainComponentAsync()
    const id = main ? poetryId(main) : ""
    if (id.startsWith("icon/")) return readIcon(node, id)
    if (id) return readInstance(node, id)
    return { kind: "unknown", type: "INSTANCE", name: node.name }
  }
  // A Poetry component selected where it is defined (a Badge variant on the library page, or the whole set) is
  // read as a copy of it placed with its defaults: exporting it means its helper call, not the layers it draws.
  if (node.type === "COMPONENT" || node.type === "COMPONENT_SET") {
    const main = node.type === "COMPONENT_SET" ? node.defaultVariant : node
    const id = poetryId(main)
    // An icon as it is drawn here is black; in code it takes the color of the text around it.
    if (id.startsWith("icon/")) return { kind: "icon", name: id.slice(5), size: Math.round(main.width) }
    if (id) return readMain(main, id)
  }
  if (node.type === "TEXT") {
    const style = typeof node.textStyleId === "string" && node.textStyleId
      ? await figma.getStyleByIdAsync(node.textStyleId) : null
    const paint = await paintOf(node.fills)
    return { kind: "text", name: node.name, characters: node.characters, style: style ? style.name : null,
      fill: paint && paint.var, hex: paint && paint.hex, opacity: paint && paint.opacity < 1 ? paint.opacity : undefined }
  }
  if (node.type === "FRAME" || node.type === "COMPONENT" || node.type === "SLOT") {
    return { kind: "frame", name: node.name, layout: await layoutOf(node), fill: await paintVar(node.fills),
      width: node.width, height: node.height, sizing: sizingOf(node), surface: await surfaceOf(node),
      children: await readChildren(node) }
  }
  return { kind: "unknown", type: node.type, name: node.name }
}

// The Poetry id a component carries: its set's, for a variant.
function poetryId(main: ComponentNode): string {
  const owner = main.parent && main.parent.type === "COMPONENT_SET" ? main.parent : main
  return owner.getSharedPluginData(NS, "id")
}

// The icon's drawing carries its color; its box, its size.
async function readIcon(node: InstanceNode, id: string): Promise<Snap> {
  const vector = node.findOne((n) => "fills" in n && Array.isArray((n as GeometryMixin).fills) &&
    ((n as GeometryMixin).fills as Paint[]).length > 0) as GeometryMixin | null
  const strokeOnly = node.findOne((n) => "strokes" in n && Array.isArray((n as GeometryMixin).strokes) &&
    ((n as GeometryMixin).strokes as Paint[]).length > 0) as GeometryMixin | null
  const color = (vector && await paintOf(vector.fills)) || (strokeOnly && await paintOf(strokeOnly.strokes)) || undefined
  return { kind: "icon", name: id.slice(5), size: Math.round(node.width), color }
}

// A main component as a copy placed with its defaults would read: its variant, and the default of each text,
// boolean and swap property; its slots hold what the component shows in them.
async function readMain(node: ComponentNode, id: string): Promise<Snap> {
  const set = node.parent && node.parent.type === "COMPONENT_SET" ? node.parent : null
  const variant: Record<string, string> = { ...(set ? node.variantProperties || {} : {}) }
  const texts: Record<string, string> = {}
  const swaps: Record<string, string> = {}
  const booleans: Record<string, boolean> = {}
  for (const [key, definition] of Object.entries((set || node).componentPropertyDefinitions)) {
    const name = key.split("#")[0]
    if (definition.type === "BOOLEAN") booleans[name] = Boolean(definition.defaultValue)
    else if (definition.type === "TEXT") texts[name] = String(definition.defaultValue)
    else if (definition.type === "INSTANCE_SWAP" && drawsSwap(node, key)) {
      const swapped = await figma.getNodeByIdAsync(String(definition.defaultValue))
      const swappedId = swapped && "getSharedPluginData" in swapped ? swapped.getSharedPluginData(NS, "id") : ""
      swaps[name] = swappedId.startsWith("icon/") ? swappedId.slice(5) : (swapped ? swapped.name : "")
    }
  }
  const slots: Record<string, SlotSnap> = {}
  for (const slot of ownSlots(node)) slots[slot.name] = { layout: await layoutOf(slot), children: await readChildren(slot) }
  const nested: Record<string, Snap> = {}
  const held = node.findAll((n) => n.type === "INSTANCE" && !inSlot(n, node) && !insideHeld(n, node)) as InstanceNode[]
  for (const inner of held) {
    const snap = await readNode(inner)
    if (snap.kind === "component") nested[inner.name] = snap
  }
  return { kind: "component", id, name: set ? set.name : node.name, variant, texts, swaps, slots, booleans, nested,
    sizing: sizingOf(node), width: node.width }
}

async function readInstance(node: InstanceNode, id: string): Promise<Snap> {
  const variant: Record<string, string> = {}
  const texts: Record<string, string> = {}
  const swaps: Record<string, string> = {}
  const booleans: Record<string, boolean> = {}
  for (const [key, property] of Object.entries(node.componentProperties)) {
    const name = key.split("#")[0]
    if (property.type === "BOOLEAN") booleans[name] = Boolean(property.value)
    if (property.type === "VARIANT") variant[name] = String(property.value)
    else if (property.type === "TEXT") texts[name] = String(property.value)
    else if (property.type === "INSTANCE_SWAP" && drawsSwap(node, key)) {
      const swapped = await figma.getNodeByIdAsync(String(property.value))
      const swappedId = swapped && "getSharedPluginData" in swapped ? swapped.getSharedPluginData(NS, "id") : ""
      swaps[name] = swappedId.startsWith("icon/") ? swappedId.slice(5) : (swapped ? swapped.name : "")
    }
  }
  const slots: Record<string, SlotSnap> = {}
  for (const slot of ownSlots(node)) {
    slots[slot.name] = { layout: await layoutOf(slot), children: await readChildren(slot) }
    if (await grows(slot)) slots[slot.name].grow = true
  }
  // Components it holds itself (not in a slot, not inside another held one).
  const nested: Record<string, Snap> = {}
  const held = node.findAll((n) => n.type === "INSTANCE" && !inSlot(n, node) && !insideHeld(n, node)) as InstanceNode[]
  for (const inner of held) {
    const snap = await readNode(inner)
    if (snap.kind === "component") nested[inner.name] = snap
  }
  const main = await node.getMainComponentAsync()
  const look = main ? await lookOverride(node, main) : undefined
  return { kind: "component", id, name: node.name, variant, texts, swaps, slots, booleans, nested, sizing: sizingOf(node),
    width: node.width, look, textColor: main ? await textColorOverride(node, main) : undefined }
}

function inSlot(node: BaseNode, root: BaseNode): boolean {
  for (let up = node.parent; up && up !== root; up = up.parent) if (up.type === "SLOT") return true
  return false
}

// Whether the instance draws the icon a swap property drives (a text-size
// button has the set's Leading swap but no icon layer).
// Whether a layer is drawn in the instance: it and every layer above it are visible
// (a text button's leading icon sits in a frame its boolean hides).
function drawn(layer: SceneNode, top: BaseNode): boolean {
  let current: BaseNode | null = layer
  while (current && current !== top) {
    if ("visible" in current && !(current as SceneNode).visible) return false
    current = current.parent
  }
  return true
}

// Whether a layer sits inside another instance below the top one.
function insideHeld(layer: BaseNode, top: BaseNode): boolean {
  let current = layer.parent
  while (current && current !== top) {
    if (current.type === "INSTANCE") return true
    current = current.parent
  }
  return false
}

function drawsSwap(node: InstanceNode | ComponentNode, key: string): boolean {
  return !!node.findOne((n) => drawn(n, node) && n.type === "INSTANCE" &&
    !!(n as unknown as { componentPropertyReferences: Record<string, string> | null }).componentPropertyReferences &&
    (n as unknown as { componentPropertyReferences: Record<string, string> }).componentPropertyReferences.mainComponent === key)
}

// The instance's own surface where it differs from its main's (the page
// restyled it: a card on the primary surface).
async function lookOverride(node: InstanceNode, main: ComponentNode): Promise<SurfaceSnap | undefined> {
  const mine = await surfaceOf(node)
  const theirs = await surfaceOf(main)
  const out: SurfaceSnap = {}
  if (JSON.stringify(mine.fill) !== JSON.stringify(theirs.fill)) out.fill = mine.fill
  if (JSON.stringify(mine.stroke) !== JSON.stringify(theirs.stroke)) out.stroke = mine.stroke
  if (JSON.stringify(mine.shadows) !== JSON.stringify(theirs.shadows)) out.shadows = mine.shadows || []
  return Object.keys(out).length ? out : undefined
}

// The color the instance's texts were given where the main's differ.
async function textColorOverride(node: InstanceNode, main: ComponentNode): Promise<string | undefined> {
  // The component's own texts, not what a designer put in its slots (a badge dropped in an action slot).
  const own = (root: BaseNode) => (root as ChildrenMixin).findAll((n) => n.type === "TEXT" && !inSlot(n, root)) as TextNode[]
  const theirs = own(main)
  const mine = own(node)
  // The first text the page recolored (a card's title) leads: the rest inherit it.
  for (let i = 0; i < Math.min(mine.length, theirs.length); i++) {
    const a = await paintVar(mine[i].fills)
    const b = await paintVar(theirs[i].fills)
    if (a && a !== b) return a
  }
  return undefined
}

// Whether a slot fills its instance's main axis where its main's does not
// (a pricing card's body, grown so the buttons line up at the bottom).
async function grows(slot: SlotNode): Promise<boolean> {
  if (slot.layoutGrow !== 1) return false
  const mainSlot = await figma.getNodeByIdAsync(slot.id.split(";").pop() || "")
  return !(mainSlot && "layoutGrow" in mainSlot && (mainSlot as SlotNode).layoutGrow === 1)
}

// The slots that belong to this instance, not to an instance nested in it.
function ownSlots(node: InstanceNode | ComponentNode): SlotNode[] {
  const out: SlotNode[] = []
  const walk = (parent: BaseNode & ChildrenMixin) => {
    for (const child of parent.children) {
      if (child.type === "SLOT") out.push(child)
      else if (child.type !== "INSTANCE" && "children" in child) walk(child as BaseNode & ChildrenMixin)
    }
  }
  walk(node)
  return out
}

async function readChildren(node: BaseNode & ChildrenMixin): Promise<Snap[]> {
  const out: Snap[] = []
  // Hidden layers come too, marked: a closed accordion item's panel is its content, not shown.
  for (const child of node.children) {
    const snap = await readNode(child)
    if (!child.visible) (snap as { hidden?: boolean }).hidden = true
    out.push(snap)
  }
  return out
}

async function layoutOf(node: FrameNode | ComponentNode | SlotNode): Promise<LayoutSnap> {
  const bound = (node.boundVariables || {}) as Record<string, VariableAlias | undefined>
  const nameOf = async (field: string) => {
    const alias = bound[field]
    if (!alias) return undefined
    const variable = await figma.variables.getVariableByIdAsync(alias.id)
    return variable ? variable.name : undefined
  }
  const paddingVars: Record<string, string> = {}
  for (const [side, field] of [["t", "paddingTop"], ["r", "paddingRight"], ["b", "paddingBottom"], ["l", "paddingLeft"]]) {
    const name = await nameOf(field)
    if (name) paddingVars[side] = name
  }
  return {
    mode: node.layoutMode, gap: node.itemSpacing, gapVar: await nameOf("itemSpacing"),
    primary: node.primaryAxisAlignItems, counter: node.counterAxisAlignItems, wrap: node.layoutWrap === "WRAP",
    padding: { t: node.paddingTop, r: node.paddingRight, b: node.paddingBottom, l: node.paddingLeft }, paddingVars,
    grid: node.layoutMode === "GRID" ? { columns: node.gridColumnCount, rows: node.gridRowCount,
      columnGap: node.gridColumnGap, rowGap: node.gridRowGap } : undefined
  }
}

function sizingOf(node: SceneNode): { h: string; v: string } {
  const n = node as FrameNode
  return { h: n.layoutSizingHorizontal || "FIXED", v: n.layoutSizingVertical || "FIXED" }
}

async function paintOf(paints: ReadonlyArray<Paint> | PluginAPI["mixed"]): Promise<PaintSnap | undefined> {
  if (!Array.isArray(paints)) return undefined
  const paint = (paints as Paint[]).find((p) => p.visible !== false && p.type === "SOLID") as SolidPaint | undefined
  if (!paint) return undefined
  const alias = paint.boundVariables && paint.boundVariables.color
  const variable = alias ? await figma.variables.getVariableByIdAsync(alias.id) : null
  const hex = "#" + [paint.color.r, paint.color.g, paint.color.b].map((x) => Math.round(x * 255).toString(16).padStart(2, "0")).join("")
  return { var: variable ? variable.name : undefined, hex: variable ? undefined : hex,
    opacity: Math.round((paint.opacity ?? 1) * 100) / 100 }
}

async function surfaceOf(node: FrameNode | ComponentNode | SlotNode | InstanceNode): Promise<SurfaceSnap> {
  const out: SurfaceSnap = {}
  const fill = await paintOf(node.fills)
  if (fill) out.fill = fill
  const stroke = await paintOf(node.strokes)
  const weights = [node.strokeTopWeight, node.strokeRightWeight, node.strokeBottomWeight, node.strokeLeftWeight]
  if (stroke && weights.some((w) => w > 0)) {
    out.stroke = stroke
    out.weights = weights
  }
  if (typeof node.cornerRadius === "number" && node.cornerRadius > 0) {
    out.radius = node.cornerRadius
    const alias = (node.boundVariables as Record<string, VariableAlias | undefined> | undefined)?.topLeftRadius
    const variable = alias ? await figma.variables.getVariableByIdAsync(alias.id) : null
    if (variable) out.radiusVar = variable.name
  }
  const shadows = node.effects.filter((e) => e.visible && e.type === "DROP_SHADOW") as DropShadowEffect[]
  if (shadows.length) {
    out.shadows = shadows.map((e) => ({ x: e.offset.x, y: e.offset.y, blur: e.radius, spread: e.spread || 0,
      alpha: Math.round(e.color.a * 100) / 100 }))
  }
  return out
}

async function paintVar(fills: ReadonlyArray<Paint> | PluginAPI["mixed"]): Promise<string | undefined> {
  if (!Array.isArray(fills) || fills.length === 0) return undefined
  const paint = fills[0] as SolidPaint
  const alias = paint.boundVariables && paint.boundVariables.color
  if (!alias) return undefined
  const variable = await figma.variables.getVariableByIdAsync(alias.id)
  return variable ? variable.name : undefined
}
