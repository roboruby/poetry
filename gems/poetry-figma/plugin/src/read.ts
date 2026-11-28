// The reader: walks a frame (or the selection) back into a snapshot the
// Ruby side turns into ERB. A Poetry instance is read as what it is - the
// component's id, its variant, its text and swap properties, and what its
// slots hold - never as the layers it draws. Frames around instances are
// read as layout (direction, gap, padding, alignment, the variables bound
// to them). Anything else is named and reported, never guessed at.

const NS = "poetry"

export interface LayoutSnap {
  mode: string; gap: number; gapVar?: string; primary: string; counter: string; wrap: boolean
  padding: { t: number; r: number; b: number; l: number }; paddingVars: Record<string, string>
}
export type Snap =
  | { kind: "component"; id: string; name: string; variant: Record<string, string>; texts: Record<string, string>
      swaps: Record<string, string>; slots: Record<string, { layout: LayoutSnap; children: Snap[] }>
      sizing: { h: string; v: string } }
  | { kind: "icon"; name: string }
  | { kind: "frame"; name: string; layout: LayoutSnap; fill?: string; width: number
      sizing: { h: string; v: string }; children: Snap[] }
  | { kind: "text"; name: string; characters: string; style: string | null; fill?: string }
  | { kind: "unknown"; type: string; name: string }

export async function read(target?: string): Promise<{ root: Snap; name: string }> {
  await figma.loadAllPagesAsync()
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
    const owner = main && main.parent && main.parent.type === "COMPONENT_SET" ? main.parent : main
    const id = owner ? owner.getSharedPluginData(NS, "id") : ""
    if (id.startsWith("icon/")) return { kind: "icon", name: id.slice(5) }
    if (id) return readInstance(node, id)
    return { kind: "unknown", type: "INSTANCE", name: node.name }
  }
  if (node.type === "TEXT") {
    const style = typeof node.textStyleId === "string" && node.textStyleId
      ? await figma.getStyleByIdAsync(node.textStyleId) : null
    return { kind: "text", name: node.name, characters: node.characters, style: style ? style.name : null,
      fill: await paintVar(node.fills) }
  }
  if (node.type === "FRAME" || node.type === "COMPONENT" || node.type === "SLOT") {
    return { kind: "frame", name: node.name, layout: await layoutOf(node), fill: await paintVar(node.fills),
      width: node.width, sizing: sizingOf(node), children: await readChildren(node) }
  }
  return { kind: "unknown", type: node.type, name: node.name }
}

async function readInstance(node: InstanceNode, id: string): Promise<Snap> {
  const variant: Record<string, string> = {}
  const texts: Record<string, string> = {}
  const swaps: Record<string, string> = {}
  for (const [key, property] of Object.entries(node.componentProperties)) {
    const name = key.split("#")[0]
    if (property.type === "VARIANT") variant[name] = String(property.value)
    else if (property.type === "TEXT") texts[name] = String(property.value)
    else if (property.type === "INSTANCE_SWAP") {
      const swapped = await figma.getNodeByIdAsync(String(property.value))
      const swappedId = swapped && "getSharedPluginData" in swapped ? swapped.getSharedPluginData(NS, "id") : ""
      swaps[name] = swappedId.startsWith("icon/") ? swappedId.slice(5) : (swapped ? swapped.name : "")
    }
  }
  const slots: Record<string, { layout: LayoutSnap; children: Snap[] }> = {}
  for (const slot of ownSlots(node)) {
    slots[slot.name] = { layout: await layoutOf(slot), children: await readChildren(slot) }
  }
  return { kind: "component", id, name: node.name, variant, texts, swaps, slots, sizing: sizingOf(node) }
}

// The slots that belong to this instance, not to an instance nested in it.
function ownSlots(node: InstanceNode): SlotNode[] {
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
  for (const child of node.children) if (child.visible) out.push(await readNode(child))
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
    padding: { t: node.paddingTop, r: node.paddingRight, b: node.paddingBottom, l: node.paddingLeft }, paddingVars
  }
}

function sizingOf(node: SceneNode): { h: string; v: string } {
  const n = node as FrameNode
  return { h: n.layoutSizingHorizontal || "FIXED", v: n.layoutSizingVertical || "FIXED" }
}

async function paintVar(fills: ReadonlyArray<Paint> | PluginAPI["mixed"]): Promise<string | undefined> {
  if (!Array.isArray(fills) || fills.length === 0) return undefined
  const paint = fills[0] as SolidPaint
  const alias = paint.boundVariables && paint.boundVariables.color
  if (!alias) return undefined
  const variable = await figma.variables.getVariableByIdAsync(alias.id)
  return variable ? variable.name : undefined
}
