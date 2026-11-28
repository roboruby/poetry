// The applier: reconciles the open file to a Poetry build plan, and nothing
// else. Every object it makes carries its plan id in shared plugin data
// (namespace "poetry"); on the next run it finds the object by that id,
// skips it when the plan's hash for it is unchanged, and otherwise updates
// it in place. A main component is never deleted and recreated, so its key
// and every instance of it in other files survive a sync.

import type {
  FrameSpec, IconSpec, InstanceSpec, Layout, NodeSpec, Paint, Plan, PlanCollection, PlanComponent, PlanIcon,
  PlanProperty, PlanTextStyle, Sizing, TextSpec
} from "./plan"
import { INTER_STYLES } from "./names"

const NS = "poetry"

export interface Report { created: number; updated: number; unchanged: number; warnings: string[]; ms?: number }

interface Context {
  vars: Map<string, Variable>
  styles: Map<string, TextStyle>
  icons: Map<string, ComponentNode>
  components: Map<string, { spec: PlanComponent; node: ComponentSetNode | ComponentNode }>
  report: Report
  slotOwner: ComponentNode | null
  page: PageNode
  slotKeys: [string | undefined, string][]
  force: boolean
}

type Parent = FrameNode | ComponentNode | SlotNode

export interface Options { force?: boolean }

export async function apply(plan: Plan, options: Options = {}): Promise<Report> {
  if (plan.format !== 1) throw new Error(`this plugin reads plan format 1, the plan is format ${plan.format}`)
  const started = Date.now()
  const report: Report = { created: 0, updated: 0, unchanged: 0, warnings: [] }
  const page = await poetryPage()
  const fonts = await interFonts()
  for (const style of new Set(plan.textStyles.map((s) => s.weight))) await figma.loadFontAsync(fonts(style))
  const ctx: Context = {
    page,
    vars: await applyVariables(plan.collections, report),
    styles: await applyTextStyles(plan.textStyles, fonts, report),
    icons: await applyIcons(plan.icons, page, report),
    components: new Map(),
    report,
    slotOwner: null,
    slotKeys: [],
    force: !!options.force
  }
  for (const component of plan.components) {
    const placed = page.children.some((n) => n.getSharedPluginData(NS, "id") === component.id)
    const node = await applyComponent(component, page, ctx)
    if (!placed) {
      // A new component goes below everything on the page; one that was there keeps its place.
      const others = page.children.filter((n) => n !== node)
      node.x = 0
      node.y = Math.max(200, ...others.map((n) => n.y + n.height)) + 120
    }
  }
  report.ms = Date.now() - started
  return report
}

// --- the page --------------------------------------------------------------

export async function poetryPage(create = true): Promise<PageNode> {
  await figma.loadAllPagesAsync()
  let page = figma.root.children.find((p) => p.getSharedPluginData(NS, "id") === "page/library")
  if (!page && create) {
    page = figma.createPage()
    page.name = "Poetry"
    page.setSharedPluginData(NS, "id", "page/library")
  }
  if (!page) throw new Error("this file has no Poetry page yet")
  await page.loadAsync()
  await figma.setCurrentPageAsync(page)
  return page
}

// Inter's styles as this Figma has them, by weight.
async function interFonts(): Promise<(weight: number) => FontName> {
  const available = (await figma.listAvailableFontsAsync()).filter((f) => f.fontName.family === "Inter")
  const plain = (s: string) => s.toLowerCase().replace(/\s+/g, "")
  return (weight: number) => {
    const wanted = plain(INTER_STYLES[weight] || "Regular")
    const found = available.find((f) => plain(f.fontName.style) === wanted)
    return found ? found.fontName : { family: "Inter", style: "Regular" }
  }
}

// --- variables -------------------------------------------------------------

async function applyVariables(collections: PlanCollection[], report: Report): Promise<Map<string, Variable>> {
  const out = new Map<string, Variable>()
  const existing = await figma.variables.getLocalVariableCollectionsAsync()
  const all = await figma.variables.getLocalVariablesAsync()
  for (const spec of collections) {
    let collection = existing.find((c) => c.getSharedPluginData(NS, "id") === spec.id) ||
      existing.find((c) => c.name === spec.name)
    if (!collection) {
      collection = figma.variables.createVariableCollection(spec.name)
      collection.setSharedPluginData(NS, "id", spec.id)
      report.created++
    }
    const target = collection
    const modes: Record<string, string> = {}
    spec.modes.forEach((mode, index) => {
      const found = target.modes.find((m) => m.name === mode)
      if (found) {
        modes[mode] = found.modeId
      } else if (index === 0 && target.modes.length === 1 && !spec.modes.includes(target.modes[0].name)) {
        target.renameMode(target.modes[0].modeId, mode)
        modes[mode] = target.modes[0].modeId
      } else {
        try {
          modes[mode] = target.addMode(mode)
        } catch (error) {
          report.warnings.push(`${spec.name}: no ${mode} mode, this Figma plan allows fewer modes (${message(error)})`)
        }
      }
    })
    for (const v of spec.variables) {
      let variable = all.find((x) => x.variableCollectionId === target.id &&
        (x.getSharedPluginData(NS, "id") === v.id || x.name === v.name))
      let created = false
      let changed = false
      if (!variable) {
        variable = figma.variables.createVariable(v.name, target, v.type)
        variable.setSharedPluginData(NS, "id", v.id)
        created = true
      }
      for (const [mode, value] of Object.entries(v.values)) {
        const modeId = modes[mode]
        if (!modeId) continue
        if (!sameValue(variable.valuesByMode[modeId], value)) {
          variable.setValueForMode(modeId, value as VariableValue)
          changed = true
        }
      }
      if (variable.codeSyntax.WEB !== v.codeSyntax) {
        variable.setVariableCodeSyntax("WEB", v.codeSyntax)
        changed = true
      }
      if ([...variable.scopes].sort().join() !== [...v.scopes].sort().join()) {
        try {
          variable.scopes = v.scopes
          changed = true
        } catch (error) {
          report.warnings.push(`${v.name}: scopes not set (${message(error)})`)
        }
      }
      const description = v.derived ? "Derived in Poetry's theme from another token; change that token instead." : ""
      if (variable.description !== description) {
        variable.description = description
        changed = true
      }
      if (v.css) variable.setSharedPluginData(NS, "css", JSON.stringify(v.css))
      count(report, created, changed)
      out.set(v.name, variable)
    }
  }
  return out
}

function sameValue(current: VariableValue | undefined, wanted: unknown): boolean {
  if (current === undefined) return false
  if (typeof wanted === "number") return typeof current === "number" && Math.abs(current - wanted) < 1e-4
  const w = wanted as { r: number; g: number; b: number; a: number }
  const c = current as { r?: number; g?: number; b?: number; a?: number }
  if (typeof c !== "object" || c.r === undefined) return false
  return ["r", "g", "b", "a"].every((k) => Math.abs((c as any)[k] - (w as any)[k]) < 1e-4)
}

// --- text styles -----------------------------------------------------------

async function applyTextStyles(styles: PlanTextStyle[], fonts: (w: number) => FontName,
  report: Report): Promise<Map<string, TextStyle>> {
  const out = new Map<string, TextStyle>()
  const existing = await figma.getLocalTextStylesAsync()
  for (const spec of styles) {
    let style = existing.find((s) => s.getSharedPluginData(NS, "id") === spec.id) || existing.find((s) => s.name === spec.name)
    const created = !style
    if (!style) {
      style = figma.createTextStyle()
      style.setSharedPluginData(NS, "id", spec.id)
    }
    const font = fonts(spec.weight)
    const lineHeight: LineHeight = spec.lineHeight ? { unit: "PIXELS", value: spec.lineHeight } : { unit: "AUTO" }
    const wanted = JSON.stringify([spec.name, font, spec.size, lineHeight, spec.letterSpacing])
    const changed = style.getSharedPluginData(NS, "state") !== wanted
    if (changed) {
      style.name = spec.name
      style.fontName = font
      style.fontSize = spec.size
      style.lineHeight = lineHeight
      style.letterSpacing = { unit: "PIXELS", value: spec.letterSpacing }
      style.setSharedPluginData(NS, "state", wanted)
    }
    count(report, created, changed)
    out.set(spec.name, style)
  }
  return out
}

// --- icons -----------------------------------------------------------------

async function applyIcons(icons: PlanIcon[], page: PageNode, report: Report): Promise<Map<string, ComponentNode>> {
  const out = new Map<string, ComponentNode>()
  let frame = page.children.find((n) => n.getSharedPluginData(NS, "id") === "frame/icons") as FrameNode | undefined
  if (!frame) {
    frame = figma.createFrame()
    frame.name = "Icons"
    frame.setSharedPluginData(NS, "id", "frame/icons")
    frame.layoutMode = "HORIZONTAL"
    frame.itemSpacing = 16
    frame.paddingTop = frame.paddingBottom = frame.paddingLeft = frame.paddingRight = 16
    frame.layoutSizingHorizontal = "HUG"
    frame.layoutSizingVertical = "HUG"
    frame.fills = []
    page.appendChild(frame)
  }
  for (const spec of icons) {
    const hash = digest(spec.svg)
    let icon = frame.children.find((n) => n.getSharedPluginData(NS, "id") === spec.id) as ComponentNode | undefined
    if (icon && icon.getSharedPluginData(NS, "hash") === hash) {
      report.unchanged++
      out.set(spec.name, icon)
      continue
    }
    const drawn = figma.createNodeFromSvg(spec.svg)
    const created = !icon
    if (!icon) {
      icon = figma.createComponent()
      frame.appendChild(icon)
      icon.setSharedPluginData(NS, "id", spec.id)
    }
    for (const child of [...icon.children]) child.remove()
    icon.resize(drawn.width, drawn.height)
    icon.fills = []
    for (const child of [...drawn.children]) icon.appendChild(child)
    drawn.remove()
    icon.name = spec.name
    icon.setSharedPluginData(NS, "hash", hash)
    count(report, created, true)
    out.set(spec.name, icon)
  }
  return out
}

// --- components ------------------------------------------------------------

async function applyComponent(spec: PlanComponent, page: PageNode,
  ctx: Context): Promise<ComponentSetNode | ComponentNode> {
  const existing = page.children.find((n) => n.getSharedPluginData(NS, "id") === spec.id) as
    ComponentSetNode | ComponentNode | undefined
  if (spec.axes.length === 0) {
    const variant = spec.variants[0]
    let component = existing as ComponentNode | undefined
    if (component && !ctx.force && component.getSharedPluginData(NS, "hash") === variant.hash) {
      ctx.report.unchanged++
    } else {
      const created = !component
      if (!component) {
        component = figma.createComponent()
        page.appendChild(component)
      } else {
        clear(component)
      }
      ctx.slotOwner = component
      ctx.slotKeys = []
      await buildRoot(component, variant.tree, ctx)
      ctx.slotOwner = null
      // A slot property takes its layer's name as it is built; name it now, after the layer.
      for (const [key, name] of ctx.slotKeys) {
        const current = key && Object.keys(component.componentPropertyDefinitions).find((k) => k.split("#")[1] === key.split("#")[1])
        // Figma refuses a rename to the name it already has (the layer named it Items, say).
        if (current && current.split("#")[0] !== name) component.editComponentProperty(current, { name })
      }
      component.name = spec.name
      component.setSharedPluginData(NS, "id", spec.id)
      component.setSharedPluginData(NS, "variant", variant.id)
      component.setSharedPluginData(NS, "hash", variant.hash)
      count(ctx.report, created, true)
    }
    describe(component, spec)
    bindProperties(component, spec, [component], ctx)
    ctx.components.set(spec.id, { spec, node: component })
    return component
  }

  let set = existing as ComponentSetNode | undefined
  const variants: ComponentNode[] = []
  for (const variant of spec.variants) {
    let component = set && set.children.find((n) => n.getSharedPluginData(NS, "variant") === variant.id) as
      ComponentNode | undefined
    if (component && !ctx.force && component.getSharedPluginData(NS, "hash") === variant.hash) {
      ctx.report.unchanged++
      variants.push(component)
      continue
    }
    const created = !component
    if (!component) {
      component = figma.createComponent()
      if (set) set.appendChild(component)
      else page.appendChild(component)
    } else {
      clear(component)
    }
    await buildRoot(component, variant.tree, ctx)
    component.name = variant.key
    component.setSharedPluginData(NS, "variant", variant.id)
    component.setSharedPluginData(NS, "hash", variant.hash)
    count(ctx.report, created, true)
    variants.push(component)
  }
  if (!set) {
    set = figma.combineAsVariants(variants, page)
    set.setSharedPluginData(NS, "id", spec.id)
  }
  set.name = spec.name
  describe(set, spec)
  arrange(set, spec, variants)
  bindProperties(set, spec, variants, ctx)
  ctx.components.set(spec.id, { spec, node: set })
  return set
}

function describe(node: ComponentSetNode | ComponentNode, spec: PlanComponent) {
  if (node.description !== spec.description) node.description = spec.description
  if (spec.docs && !(node.documentationLinks[0] && node.documentationLinks[0].uri === spec.docs)) {
    node.documentationLinks = [{ uri: spec.docs }]
  }
}

// Variants in a grid: one row per value of the first axis.
function arrange(set: ComponentSetNode, spec: PlanComponent, variants: ComponentNode[]) {
  const gap = 24
  const first = spec.axes[0]
  const rows = new Map<string, ComponentNode[]>()
  spec.variants.forEach((variant, index) => {
    const key = variant.props[first.name]
    rows.set(key, [...(rows.get(key) || []), variants[index]])
  })
  const width = Math.max(...variants.map((v) => v.width))
  const height = Math.max(...variants.map((v) => v.height))
  let row = 0
  for (const members of rows.values()) {
    members.forEach((node, column) => {
      node.x = gap + column * (width + gap)
      node.y = gap + row * (height + gap)
    })
    row++
  }
  const columns = Math.max(...[...rows.values()].map((r) => r.length))
  set.resizeWithoutConstraints(gap + columns * (width + gap), gap + rows.size * (height + gap))
}

// The component's TEXT and INSTANCE_SWAP properties, defined once on the
// set (or the lone component) and bound in every variant.
function bindProperties(owner: ComponentSetNode | ComponentNode, spec: PlanComponent, variants: ComponentNode[],
  ctx: Context) {
  for (const property of spec.properties) {
    if (property.type === "SLOT") continue
    const key = ensureProperty(owner, property, ctx)
    if (!key) continue
    for (const variant of variants) {
      const nodes = variant.findAll((n) => n.getSharedPluginData(NS, "property") === property.name)
      for (const node of nodes) {
        // A layer inside a nested instance belongs to that instance's own properties.
        if (insideInstance(node, variant)) continue
        // Figma does not bind a property to a layer inside a slot's default content.
        if (insideSlot(node, variant)) {
          if (!ctx.report.warnings.includes(`${spec.name}: ${property.name} sits in a slot, so it stays unbound`)) {
            ctx.report.warnings.push(`${spec.name}: ${property.name} sits in a slot, so it stays unbound`)
          }
          continue
        }
        if (property.type === "TEXT" && node.type === "TEXT") {
          if (!node.componentPropertyReferences || node.componentPropertyReferences.characters !== key) {
            node.componentPropertyReferences = { characters: key }
          }
        } else if (property.type === "INSTANCE_SWAP" && node.type === "INSTANCE") {
          if (!node.componentPropertyReferences || node.componentPropertyReferences.mainComponent !== key) {
            node.componentPropertyReferences = { mainComponent: key }
          }
        }
      }
    }
  }
}

function insideInstance(node: BaseNode, top: BaseNode): boolean {
  let current = node.parent
  while (current && current !== top) {
    if (current.type === "INSTANCE") return true
    current = current.parent
  }
  return false
}

function insideSlot(node: BaseNode, top: BaseNode): boolean {
  let current = node.parent
  while (current && current !== top) {
    if (current.type === "SLOT") return true
    current = current.parent
  }
  return false
}

function ensureProperty(owner: ComponentSetNode | ComponentNode, property: PlanProperty, ctx: Context): string | null {
  const definitions = owner.componentPropertyDefinitions
  const key = Object.keys(definitions).find((k) => k.split("#")[0] === property.name &&
    definitions[k].type === property.type)
  if (key) return key
  if (property.type === "TEXT") return owner.addComponentProperty(property.name, "TEXT", property.default || "")
  if (property.type === "INSTANCE_SWAP") {
    const fallback = ctx.icons.get(property.default || "")
    if (!fallback) {
      ctx.report.warnings.push(`${property.name}: no icon ${property.default} to swap from`)
      return null
    }
    const preferredValues: InstanceSwapPreferredValue[] = (property.preferred || [])
      .map((name) => ctx.icons.get(name))
      .filter((icon): icon is ComponentNode => !!icon)
      .map((icon) => ({ type: "COMPONENT", key: icon.key }))
    return owner.addComponentProperty(property.name, "INSTANCE_SWAP", fallback.id, { preferredValues })
  }
  return null
}

function clear(component: ComponentNode) {
  // A variant's properties belong to its set; only a lone component owns slot properties.
  if (!component.parent || component.parent.type !== "COMPONENT_SET") {
    const definitions = component.componentPropertyDefinitions
    for (const key of Object.keys(definitions)) {
      if (definitions[key].type === "SLOT") component.deleteComponentProperty(key)
    }
  }
  for (const child of [...component.children]) child.remove()
}

// --- nodes -----------------------------------------------------------------

async function buildRoot(component: ComponentNode, tree: FrameSpec, ctx: Context) {
  styleFrame(component, tree, ctx)
  for (const child of tree.children || []) await buildNode(child, component, tree.layout, ctx)
  placeGrid(component, tree, ctx)
  size(component, tree.sizing, null)
}

async function buildNode(spec: NodeSpec, parent: Parent, layout: Layout | undefined, ctx: Context): Promise<SceneNode> {
  let node: SceneNode
  switch (spec.type) {
    case "TEXT":
      node = await buildText(spec, parent, ctx)
      break
    case "ICON":
      node = buildIcon(spec, parent, ctx)
      break
    case "INSTANCE":
      node = buildInstance(spec, parent, ctx)
      break
    default:
      node = await buildFrame(spec, parent, ctx)
  }
  if (layout && layout.mode === "NONE") {
    node.x = spec.x
    node.y = spec.y
  } else if (spec.absolute && layout && "layoutPositioning" in node) {
    // Out of the flow in CSS: out of auto layout here, where Chrome put it.
    try {
      (node as FrameNode).layoutPositioning = "ABSOLUTE"
      node.x = spec.x
      node.y = spec.y
    } catch (error) {
      ctx.report.warnings.push(`${spec.name}: absolute position (${message(error)})`)
    }
  }
  return node
}

// A grid's children go to their cells after all are built: each is parked in
// a spare row first, since Figma refuses to move a child into a cell another
// child was auto-placed in, then moved to its cell and given its spans.
function placeGrid(frame: FrameNode | ComponentNode | SlotNode, spec: FrameSpec, ctx: Context) {
  if (!spec.layout || spec.layout.mode !== "GRID") return
  const placed = (spec.children || []).map((child, index) => [child, frame.children[index]] as const)
    .filter(([child, node]) => child.grid && !child.absolute && node && "setGridChildPosition" in node)
  if (placed.length === 0) return
  const rows = frame.gridRowCount
  try {
    frame.gridRowCount = rows + placed.length
    placed.forEach(([, node], index) => (node as FrameNode).setGridChildPosition(rows + index, 0))
    for (const [child, node] of placed) {
      const grid = child.grid!
      const cell = node as FrameNode
      cell.setGridChildPosition(grid.row, grid.column)
      if (grid.rowSpan && grid.rowSpan > 1) cell.gridRowSpan = grid.rowSpan
      if (grid.columnSpan && grid.columnSpan > 1) cell.gridColumnSpan = grid.columnSpan
    }
    frame.gridRowCount = rows
  } catch (error) {
    ctx.report.warnings.push(`${spec.name}: grid placement (${message(error)})`)
  }
}

async function buildFrame(spec: FrameSpec, parent: Parent, ctx: Context): Promise<SceneNode> {
  let frame: FrameNode | SlotNode
  if (spec.slot && ctx.slotOwner) {
    const owner = ctx.slotOwner
    const before = new Set(Object.keys(owner.componentPropertyDefinitions))
    frame = owner.createSlot()
    parent.appendChild(frame)
    ctx.slotKeys.push([Object.keys(owner.componentPropertyDefinitions).find((k) => !before.has(k)), spec.slot])
  } else {
    if (spec.slot) ctx.report.warnings.push(`${spec.name}: slots are built only on a single component in this spike`)
    frame = figma.createFrame()
    parent.appendChild(frame)
  }
  styleFrame(frame, spec, ctx)
  for (const child of spec.children || []) await buildNode(child, frame, spec.layout, ctx)
  placeGrid(frame, spec, ctx)
  size(frame, spec.sizing, parent)
  return frame
}

function styleFrame(frame: FrameNode | ComponentNode | SlotNode, spec: FrameSpec, ctx: Context) {
  frame.name = spec.name
  setPaints(frame, "fills", spec.fills, ctx)
  setPaints(frame, "strokes", spec.strokes, ctx)
  if (spec.strokeWeights) {
    const w = spec.strokeWeights
    frame.strokeAlign = "INSIDE"
    if (w.t === w.r && w.r === w.b && w.b === w.l) {
      frame.strokeWeight = w.t
    } else {
      frame.strokeTopWeight = w.t
      frame.strokeRightWeight = w.r
      frame.strokeBottomWeight = w.b
      frame.strokeLeftWeight = w.l
    }
  }
  if (spec.radius) {
    frame.topLeftRadius = spec.radius.tl
    frame.topRightRadius = spec.radius.tr
    frame.bottomRightRadius = spec.radius.br
    frame.bottomLeftRadius = spec.radius.bl
    const fields: Record<string, VariableBindableNodeField> = { tl: "topLeftRadius", tr: "topRightRadius",
      br: "bottomRightRadius", bl: "bottomLeftRadius" }
    for (const [corner, name] of Object.entries(spec.radiusVars || {})) bind(frame, fields[corner], name, ctx)
  }
  frame.effects = (spec.effects || []).map((e) => e.type === "DROP_SHADOW"
    ? { type: "DROP_SHADOW", color: e.color, offset: { x: e.x, y: e.y }, radius: e.blur, spread: e.spread,
        visible: true, blendMode: "NORMAL", showShadowBehindNode: false } as DropShadowEffect
    : { type: "INNER_SHADOW", color: e.color, offset: { x: e.x, y: e.y }, radius: e.blur, spread: e.spread,
        visible: true, blendMode: "NORMAL" } as InnerShadowEffect)
  frame.opacity = spec.opacity === undefined ? 1 : spec.opacity
  frame.clipsContent = !!spec.clips

  const layout = spec.layout || { mode: "VERTICAL", padding: { t: 0, r: 0, b: 0, l: 0 } }
  frame.layoutMode = layout.mode
  frame.strokesIncludedInLayout = true
  if (layout.mode === "HORIZONTAL" || layout.mode === "VERTICAL") {
    frame.primaryAxisAlignItems = layout.primary || "MIN"
    frame.counterAxisAlignItems = layout.mode === "VERTICAL" && layout.counter === "BASELINE" ? "MIN"
      : layout.counter || "MIN"
    frame.itemSpacing = layout.gap ? layout.gap.value : 0
    if (layout.gap && layout.gap.var) bind(frame, "itemSpacing", layout.gap.var, ctx)
    frame.layoutWrap = layout.wrap ? "WRAP" : "NO_WRAP"
    if (layout.wrap && layout.crossGap) frame.counterAxisSpacing = layout.crossGap.value
  } else if (layout.mode === "GRID" && layout.grid) {
    const grid = layout.grid
    frame.gridColumnCount = grid.columns.length
    frame.gridRowCount = grid.rows.length
    grid.columns.forEach((track, index) => {
      const size = frame.gridColumnSizes[index]
      size.type = track.type
      if (track.value !== undefined && track.type !== "HUG") size.value = track.value
    })
    grid.rows.forEach((track, index) => {
      const size = frame.gridRowSizes[index]
      size.type = track.type
      if (track.value !== undefined && track.type !== "HUG") size.value = track.value
    })
    frame.gridColumnGap = grid.columnGap.value
    frame.gridRowGap = grid.rowGap.value
    if (grid.columnGap.var) bind(frame, "gridColumnGap", grid.columnGap.var, ctx)
    if (grid.rowGap.var) bind(frame, "gridRowGap", grid.rowGap.var, ctx)
  }
  const pad = layout.padding
  frame.paddingTop = pad.t
  frame.paddingRight = pad.r
  frame.paddingBottom = pad.b
  frame.paddingLeft = pad.l
  const sides: Record<string, VariableBindableNodeField> = { t: "paddingTop", r: "paddingRight", b: "paddingBottom",
    l: "paddingLeft" }
  for (const [side, name] of Object.entries(pad.vars || {})) bind(frame, sides[side], name, ctx)
  frame.resize(Math.max(spec.w, 0.01), Math.max(spec.h, 0.01))
  if (spec.vars && spec.vars.w) bind(frame, "width", spec.vars.w, ctx)
  if (spec.vars && spec.vars.h) bind(frame, "height", spec.vars.h, ctx)
}

async function buildText(spec: TextSpec, parent: Parent, ctx: Context): Promise<TextNode> {
  const text = figma.createText()
  parent.appendChild(text)
  const style = ctx.styles.get(spec.style)
  if (style) {
    await text.setTextStyleIdAsync(style.id)
  } else {
    ctx.report.warnings.push(`${spec.name}: no text style ${spec.style}`)
  }
  text.name = spec.name
  text.characters = spec.characters
  setPaints(text, "fills", spec.fills, ctx)
  text.textAlignHorizontal = spec.align
  if (spec.case) text.textCase = spec.case
  if (spec.decoration) text.textDecoration = spec.decoration
  if (spec.property) text.setSharedPluginData(NS, "property", spec.property)
  // An inline run's pieces keep their own look (a link's color, code's font).
  for (const range of spec.ranges || []) {
    const style = range.style ? ctx.styles.get(range.style) : undefined
    if (style) await text.setRangeTextStyleIdAsync(range.start, range.end, style.id)
    if (range.fills) text.setRangeFills(range.start, range.end, paints(range.fills, ctx))
  }
  const sizing = spec.sizing || { h: "HUG", v: "HUG" }
  if (sizing.h === "FIXED") {
    text.textAutoResize = "HEIGHT"
    text.resize(Math.max(spec.w, 1), text.height)
  } else if (sizing.h === "HUG") {
    text.textAutoResize = "WIDTH_AND_HEIGHT"
  }
  if (sizing.h === "FILL" && isAuto(parent)) {
    text.layoutSizingHorizontal = "FILL"
    text.textAutoResize = "HEIGHT"
  }
  return text
}

function buildIcon(spec: IconSpec, parent: Parent, ctx: Context): SceneNode {
  const master = spec.icon ? ctx.icons.get(`icon/${spec.icon}`) : undefined
  let node: InstanceNode | FrameNode
  if (master) {
    node = master.createInstance()
    parent.appendChild(node)
    if (spec.swap) node.setSharedPluginData(NS, "property", spec.swap)
  } else {
    node = figma.createNodeFromSvg(spec.svg)
    parent.appendChild(node)
  }
  node.name = spec.name
  if (Math.abs(node.width - spec.w) > 0.01 || Math.abs(node.height - spec.h) > 0.01) node.resize(spec.w, spec.h)
  if (spec.color) {
    for (const vector of node.findAll((n) => "strokes" in n && n.type !== "FRAME" && n.type !== "INSTANCE")) {
      const shape = vector as VectorNode
      if (shape.strokes.length > 0) setPaints(shape, "strokes", [spec.color], ctx)
      if (Array.isArray(shape.fills) && shape.fills.length > 0) setPaints(shape, "fills", [spec.color], ctx)
    }
  }
  size(node, spec.sizing, parent)
  return node
}

function buildInstance(spec: InstanceSpec, parent: Parent, ctx: Context): SceneNode {
  const target = ctx.components.get(spec.component)
  let main: ComponentNode | undefined
  if (target && target.node.type === "COMPONENT_SET") {
    const key = target.spec.axes.map((a) => `${a.name}=${spec.props[a.name] || a.default}`).join(", ")
    main = (target.node.children.find((c) => c.name === key) || target.node.defaultVariant) as ComponentNode
  } else if (target) {
    main = target.node as ComponentNode
  } else {
    // Built by an earlier slice of the plan: find it in the file.
    main = existingMain(spec, ctx)
  }
  if (!main) {
    ctx.report.warnings.push(`${spec.name}: ${spec.component} is not built yet; drawn as an empty frame`)
    const frame = figma.createFrame()
    parent.appendChild(frame)
    frame.resize(spec.w, spec.h)
    return frame
  }
  const instance = main.createInstance()
  parent.appendChild(instance)
  instance.name = spec.name
  for (const [name, value] of Object.entries(spec.texts || {})) {
    const key = Object.keys(instance.componentProperties).find((k) => k.split("#")[0] === name)
    if (key) instance.setProperties({ [key]: value })
  }
  size(instance, spec.sizing, parent)
  return instance
}

// A component an earlier slice built, found on the Poetry page by its plan
// id; in a set, the variant whose name carries every prop asked for.
function existingMain(spec: InstanceSpec, ctx: Context): ComponentNode | undefined {
  const node = ctx.page.children.find((n) => n.getSharedPluginData(NS, "id") === spec.component)
  if (!node) return undefined
  if (node.type === "COMPONENT") return node
  if (node.type !== "COMPONENT_SET") return undefined
  const wanted = Object.entries(spec.props).map(([axis, value]) => `${axis}=${value}`)
  const match = node.children.find((child) => {
    const parts = child.name.split(", ")
    return wanted.every((pair) => parts.includes(pair))
  })
  return (match || node.defaultVariant) as ComponentNode
}

// --- helpers ---------------------------------------------------------------

function size(node: SceneNode, sizing: Sizing | undefined, parent: Parent | null) {
  if (!sizing || !("layoutSizingHorizontal" in node)) return
  const inAuto = parent !== null && isAuto(parent)
  const ownAuto = "layoutMode" in node && (node as FrameNode).layoutMode !== "NONE"
  const pick = (want: "HUG" | "FILL" | "FIXED"): "HUG" | "FILL" | "FIXED" => {
    if (want === "FILL" && !inAuto) return "FIXED"
    if (want === "HUG" && !ownAuto && node.type !== "TEXT" && node.type !== "INSTANCE") return "FIXED"
    return want
  }
  try {
    node.layoutSizingHorizontal = pick(sizing.h)
    node.layoutSizingVertical = pick(sizing.v)
  } catch (error) {
    // An instance hugs only when its main component does; leave it fixed.
  }
}

function isAuto(node: BaseNode): boolean {
  return "layoutMode" in node && (node as FrameNode).layoutMode !== "NONE"
}

// Figma gives a paint the bound variable's own alpha when the paint is
// first assigned, whatever opacity it carried (measured 2026-11-28); a
// paint that is already bound keeps the opacity it is given. So: assign,
// then put each paint's opacity back and assign again.
function setPaints(node: SceneNode, field: "fills" | "strokes", list: Paint[] | undefined, ctx: Context) {
  const target = node as GeometryMixin
  target[field] = paints(list, ctx)
  const wanted = (list || []).map((p) => p.opacity)
  const current = target[field] as ReadonlyArray<Paint | SolidPaint>
  if (!Array.isArray(current) || current.every((paint, i) => Math.abs((paint.opacity ?? 1) - wanted[i]) < 1e-3)) return
  target[field] = (current as SolidPaint[]).map((paint, i) => ({ ...paint, opacity: wanted[i] }))
}

function paints(list: Paint[] | undefined, ctx: Context): SolidPaint[] {
  return (list || []).map((p) => {
    let paint: SolidPaint = { type: "SOLID", color: { r: p.r, g: p.g, b: p.b }, opacity: p.opacity }
    const variable = p.var ? ctx.vars.get(p.var) : undefined
    if (variable) paint = { ...figma.variables.setBoundVariableForPaint(paint, "color", variable), opacity: p.opacity }
    return paint
  })
}

function bind(node: SceneNode, field: VariableBindableNodeField, name: string, ctx: Context) {
  const variable = ctx.vars.get(name)
  if (!variable) {
    ctx.report.warnings.push(`${node.name}: no variable ${name}`)
    return
  }
  try {
    node.setBoundVariable(field, variable)
  } catch (error) {
    ctx.report.warnings.push(`${node.name}: ${field} not bound to ${name} (${message(error)})`)
  }
}

function count(report: Report, created: boolean, changed: boolean) {
  if (created) report.created++
  else if (changed) report.updated++
  else report.unchanged++
}

export function digest(text: string): string {
  let hash = 5381
  for (let i = 0; i < text.length; i++) hash = ((hash << 5) + hash + text.charCodeAt(i)) | 0
  return (hash >>> 0).toString(16)
}

export function message(error: unknown): string {
  return error instanceof Error ? error.message : String(error)
}
