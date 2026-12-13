// The applier: reconciles the open file to a Poetry build plan, and nothing
// else. Every object it makes carries its plan id in shared plugin data
// (namespace "poetry"); on the next run it finds the object by that id,
// skips it when the plan's hash for it is unchanged, and otherwise updates
// it in place. A main component is never deleted and recreated, so its key
// and every instance of it in other files survive a sync.

import type {
  Effect, FrameSpec, IconSpec, InstanceSpec, Layout, NodeSpec, Paint, Plan, PlanCollection, PlanComponent, PlanIcon,
  PlanInteraction, PlanProperty, PlanScreen, PlanTextStyle, Sizing, TextRange, TextSpec, NestedSpec, Underline,
  LayerOverride
} from "./plan"
import { libraryRefusal } from "./files"
import { matchVariants } from "./variants"
import { oneLineWidth } from "./lines"
import { nearestStyle, pngName } from "./names"
import { loadPages } from "./pages"
import { scaleStrokes } from "./strokes"
import { leftoverStyle } from "./styles"
import { erbRecord } from "./export"
import { describe as describeValue, isAlias, reconcile, type Value } from "./variables"
import {
  alike, forgetBuild, matchesBuilt, matchesKept, names, nodeState, readsAsEdited, stateDigest, type Names, type NodeState,
  type PaintState
} from "./state"

const NS = "poetry"

// pending: designers' edits to variables the plan left alone, waiting to be pulled into code.
// conflicts: variables both the code and the file changed since Poetry last wrote them.
export interface Report {
  created: number; updated: number; unchanged: number; warnings: string[]
  pending?: string[]; conflicts?: string[]; removed?: number; restored?: number; ms?: number
}

interface Context {
  // The components rebuilt in this apply, whose instances elsewhere take their mains' paint opacity again.
  rebuilt?: string[]
  vars: Map<string, Variable>
  styles: Map<string, TextStyle>
  icons: Map<string, ComponentNode>
  components: Map<string, { spec: PlanComponent; node: ComponentSetNode | ComponentNode }>
  report: Report
  slotOwner: ComponentNode | null
  page: PageNode
  slotKeys: [string | undefined, string][]
  // The slots of a component being rebuilt, kept so its instances keep what they put in them.
  keptSlots?: Map<string, SlotNode>
  force: boolean
  fresh?: boolean
  names?: Names
  // Whether the variant being built is its set's default (false for any other; unset outside a set).
  atDefault?: boolean
}

type Parent = FrameNode | ComponentNode | SlotNode

// force: rebuild every variant; fresh: clear and build them from nothing, not in place (an escape hatch);
// adopt: apply into a file holding a Poetry library from before files were marked.
export interface Options { force?: boolean; fresh?: boolean; adopt?: boolean }

export async function apply(plan: Plan, options: Options = {}): Promise<Report> {
  if (plan.format !== 1) throw new Error(`this plugin reads plan format 1, the plan is format ${plan.format}`)
  const started = Date.now()
  const report: Report = { created: 0, updated: 0, unchanged: 0, warnings: [], pending: [], conflicts: [], removed: 0,
    restored: 0 }
  const mode = plan.mode || "light"
  holdsLibrary(`${plan.theme}·${mode}`, !!options.adopt)
  // The file says which library it holds, so a tool moving between open files can tell them apart. Marked
  // before the page is made: a first apply into a new file lost Figma's connection after making the page
  // (2026-12-11), and the file, holding a library with no mark, refused the apply sent again.
  figma.root.setSharedPluginData(NS, "library", `${plan.theme}·${mode}`)
  const page = await poetryPage()
  // A file per theme and mode (one variable mode on Starter): the page says which.
  const title = plan.theme === "default" && mode === "light" ? "Poetry" : `Poetry · ${plan.theme} · ${mode}`
  if (page.name !== title) page.name = title
  // The text pairs Poetry holds to AA, for the plugin's review to check a designer's color edits.
  if (plan.contrast) figma.root.setSharedPluginData(NS, "contrast", JSON.stringify(plan.contrast))
  const fonts = await familyFonts()
  for (const style of plan.textStyles) await figma.loadFontAsync(fonts(style.family, style.weight, style.italic))
  // A plan that builds components owns the file's variables and text styles. A
  // screen's plan (a page of an app) only uses them: it adds what the file
  // lacks and never rewrites a value, so a page read with another theme, or
  // without its stylesheet, cannot repaint the library.
  const owns = (plan.components || []).length > 0
  const ctx: Context = {
    page,
    vars: await applyVariables(plan.collections, report, !!options.force, owns),
    styles: await applyTextStyles(plan.textStyles, fonts, report, owns),
    icons: await applyIcons(plan.icons, page, report, owns),
    components: new Map(),
    report,
    slotOwner: null,
    slotKeys: [],
    force: !!options.force || !!options.fresh,
    fresh: !!options.fresh
  }
  for (const component of plan.components) {
    const placed = page.children.some((n) => n.getSharedPluginData(NS, "id") === component.id)
    const node = await applyComponent(component, page, ctx)
    // What Export selection's writer reads of the component (export.ts), kept on it: a file holds no plan.
    const record = JSON.stringify(erbRecord(component as PlanComponent & { code?: unknown }))
    if (node.getSharedPluginData(NS, "erb") !== record) node.setSharedPluginData(NS, "erb", record)
    if (!placed) {
      // A new component goes below everything on the page; one that was there keeps its place.
      const others = page.children.filter((n) => n !== node)
      node.x = 0
      node.y = Math.max(200, ...others.map((n) => n.y + n.height)) + 120
    }
  }
  await rematchInstances(page)
  for (const screen of plan.screens || []) await applyScreen(screen, ctx)
  if (owns) await removeLeftoverStyles(plan.textStyles, report)
  report.ms = Date.now() - started
  return report
}

// A layer a rebuilt main gains (a button's inset background) reaches its instances elsewhere
// (a tooltip's trigger) at its variable's alpha, not the main's opacity: a white at 4.5% came out
// solid. Figma also puts an instance back at its variable's alpha on its own: after it restarted
// (2026-12-04) the outline buttons in five dark files' Button Groups, Tooltips and Paginations were
// at 15% while their main stayed at 4.5%, though nothing of theirs was rebuilt. So every instance
// takes its main's opacity again on each apply, not only those of a component rebuilt here.
async function rematchInstances(page: PageNode) {
  for (const instance of page.findAllWithCriteria({ types: ["INSTANCE"] })) {
    const main = await instance.getMainComponentAsync()
    if (main) matchMainOpacity(instance, main)
  }
}

// --- the page --------------------------------------------------------------

// Refuses, before anything is written, a plan for a library this file does not hold (libraryRefusal).
function holdsLibrary(library: string, adopt = false) {
  const holds = figma.root.children.some((p) => p.getSharedPluginData(NS, "id") === "page/library")
  const refusal = libraryRefusal(figma.root.getSharedPluginData(NS, "library"), holds, library, adopt)
  if (refusal) throw new Error(refusal)
}

export async function poetryPage(create = true): Promise<PageNode> {
  await loadPages()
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

// Each family's styles as this Figma has them, by weight: a family it lacks is drawn in Inter.
async function familyFonts(): Promise<(family: string, weight: number, italic?: boolean) => FontName> {
  const styles = new Map<string, string[]>()
  for (const { fontName } of await figma.listAvailableFontsAsync()) {
    styles.set(fontName.family, [...(styles.get(fontName.family) || []), fontName.style])
  }
  // An italic the family lacks is drawn upright.
  return (family: string, weight: number, italic = false) => {
    for (const name of [family || "Inter", "Inter"]) {
      const style = (italic && nearestStyle(styles.get(name) || [], weight, true)) ||
        nearestStyle(styles.get(name) || [], weight)
      if (style) return { family: name, style }
    }
    return { family: "Inter", style: "Regular" }
  }
}

// --- variables -------------------------------------------------------------

async function applyVariables(collections: PlanCollection[], report: Report,
  force: boolean, owns = true): Promise<Map<string, Variable>> {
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
        try {
          variable = figma.variables.createVariable(v.name, target, v.type)
        } catch (error) {
          report.warnings.push(`${v.name}: not created (${message(error)}); what binds it keeps its value`)
          continue
        }
        variable.setSharedPluginData(NS, "id", v.id)
        created = true
      } else if (!owns) {
        out.set(v.name, variable)
        report.unchanged++
        continue
      }
      // Each mode's value is reconciled against the base, the value Poetry last wrote there.
      const base = readJSON<Record<string, Value>>(variable, "base") || {}
      let rebased = false
      for (const [mode, value] of Object.entries(v.values)) {
        const modeId = modes[mode]
        if (!modeId) continue
        const current = variable.valuesByMode[modeId]
        const verdict = reconcile(base[mode], current, value as Value, force)
        if (verdict === "write") {
          variable.setValueForMode(modeId, value as VariableValue)
          changed = true
        }
        if (verdict === "write" || verdict === "adopt") {
          base[mode] = value as Value
          rebased = true
        } else if (verdict === "keep") {
          report.pending!.push(`${v.name} (${mode}): the file's ${describeValue(current)} waits to be pulled; ` +
            `Poetry has ${describeValue(value)}`)
        } else if (verdict === "conflict") {
          report.conflicts!.push(`${v.name} (${mode}): the file has ${describeValue(current)}, Poetry had ` +
            `${describeValue(base[mode])} and now has ${describeValue(value)}; kept the file's (--force takes Poetry's)`)
        }
      }
      if (rebased) variable.setSharedPluginData(NS, "base", JSON.stringify(base))
      const derived = v.derived ? "1" : ""
      if (variable.getSharedPluginData(NS, "derived") !== derived) variable.setSharedPluginData(NS, "derived", derived)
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

function readJSON<T>(node: BaseNode | Variable, key: string): T | undefined {
  const raw = node.getSharedPluginData(NS, key)
  if (!raw) return undefined
  try {
    return JSON.parse(raw) as T
  } catch {
    return undefined
  }
}

// --- tokens back -----------------------------------------------------------

// What a pull needs from the file: every variable in Poetry's collections
// with its value in each of the collection's modes (an alias followed to the
// value it lands on), the base Poetry last wrote, its CSS source, and
// whether Poetry derives it from another token. Variables a designer added to
// those collections come back as strays.
export async function tokenState() {
  const collections = await figma.variables.getLocalVariableCollectionsAsync()
  const ours = collections.filter((c) => c.getSharedPluginData(NS, "id").startsWith("poetry/"))
  const all = await figma.variables.getLocalVariablesAsync()
  const byId = new Map(all.map((v) => [v.id, v]))
  const collectionOf = new Map(collections.map((c) => [c.id, c]))
  const variables: unknown[] = []
  const strays: { name: string; collection: string }[] = []
  for (const collection of ours) {
    for (const variable of all.filter((x) => x.variableCollectionId === collection.id)) {
      const id = variable.getSharedPluginData(NS, "id")
      if (!id) {
        strays.push({ name: variable.name, collection: collection.name })
        continue
      }
      const values: Record<string, unknown> = {}
      const aliases: Record<string, string> = {}
      for (const mode of collection.modes) {
        let value: unknown = variable.valuesByMode[mode.modeId]
        for (let hops = 0; isAlias(value) && hops < 10; hops++) {
          const target = byId.get(value.id)
          aliases[mode.name] = target ? target.name : "a variable from another file"
          const home = target && collectionOf.get(target.variableCollectionId)
          if (!target || !home) {
            value = undefined
            break
          }
          const same = home.modes.find((m) => m.name === mode.name)
          value = target.valuesByMode[same ? same.modeId : home.defaultModeId]
        }
        values[mode.name] = value
      }
      variables.push({
        id,
        name: variable.name,
        collection: collection.getSharedPluginData(NS, "id"),
        type: variable.resolvedType,
        derived: variable.getSharedPluginData(NS, "derived") === "1",
        values,
        aliases,
        base: readJSON(variable, "base") || null,
        css: readJSON(variable, "css") || null
      })
    }
  }
  return { library: figma.root.getSharedPluginData(NS, "library"), variables, strays }
}

// --- text styles -----------------------------------------------------------

async function applyTextStyles(styles: PlanTextStyle[],
  fonts: (family: string, weight: number, italic?: boolean) => FontName,
  report: Report, owns = true): Promise<Map<string, TextStyle>> {
  const out = new Map<string, TextStyle>()
  const existing = await figma.getLocalTextStylesAsync()
  for (const spec of styles) {
    let style = existing.find((s) => s.getSharedPluginData(NS, "id") === spec.id) || existing.find((s) => s.name === spec.name)
    const created = !style
    if (style && !owns) {
      out.set(spec.name, style)
      report.unchanged++
      continue
    }
    if (!style) {
      style = figma.createTextStyle()
      style.setSharedPluginData(NS, "id", spec.id)
    }
    const font = fonts(spec.family, spec.weight, spec.italic)
    const lineHeight: LineHeight = spec.lineHeight ? { unit: "PIXELS", value: spec.lineHeight } : { unit: "AUTO" }
    const textCase = spec.textCase || "ORIGINAL"
    // A style with no case keeps the state it had before styles carried one, so it is not rewritten.
    const wanted = JSON.stringify([spec.name, font, spec.size, lineHeight, spec.letterSpacing,
      ...(spec.textCase ? [spec.textCase] : [])])
    const changed = style.getSharedPluginData(NS, "state") !== wanted
    if (changed) {
      style.name = spec.name
      style.fontName = font
      style.fontSize = spec.size
      style.lineHeight = lineHeight
      style.letterSpacing = { unit: "PIXELS", value: spec.letterSpacing }
      style.textCase = textCase
      style.setSharedPluginData(NS, "state", wanted)
    }
    count(report, created, changed)
    out.set(spec.name, style)
  }
  return out
}

// Deletes the text styles an earlier plan named that nothing in the file uses any more (leftoverStyle), once
// this apply's components have taken the plan's. Run after them: a style a component not yet rebuilt still
// uses is kept, and goes in a later apply.
async function removeLeftoverStyles(styles: PlanTextStyle[], report: Report) {
  const named = new Set(styles.map((style) => style.id))
  for (const style of await figma.getLocalTextStylesAsync()) {
    const poetryId = style.getSharedPluginData(NS, "id")
    // The cheap tests first: finding a style's layers reads the whole file.
    if (!leftoverStyle(poetryId, named, false)) continue
    if (!leftoverStyle(poetryId, named, (await style.getStyleConsumersAsync()).length > 0)) continue
    report.warnings.push(`text style ${style.name} removed: no plan names it and no layer uses it`)
    style.remove()
  }
}

// --- icons -----------------------------------------------------------------

// Whether a variant holds an instance whose main component was removed.
async function holdsRemoved(component: ComponentNode): Promise<boolean> {
  for (const node of component.findAll((n) => n.type === "INSTANCE") as InstanceNode[]) {
    const main = await node.getMainComponentAsync()
    // Figma keeps a removed variant as a component with no parent, not marked removed.
    if (!main || main.removed || !main.parent) return true
  }
  return false
}

// Redrawing an icon drops every color its instances were given, so each
// variant drawing it is marked stale, to be rebuilt by whichever apply next
// reaches it. The mark is kept on the variant, not for this apply: the agent
// route applies the icons in one call and each component in its own.
async function markUsersStale(icon: ComponentNode) {
  for (const instance of await icon.getInstancesAsync()) {
    let node: BaseNode | null = instance.parent
    while (node && node.type !== "COMPONENT") node = node.parent
    if (node && node.getSharedPluginData(NS, "variant")) node.setSharedPluginData(NS, "stale", "icon")
  }
}

// Whether a variant was built before an icon it draws was redrawn.
function stale(component: ComponentNode): boolean {
  return component.getSharedPluginData(NS, "stale") !== ""
}

// The shapes an icon draws, as data: what its svg draws, whatever attributes the svg carries.
function drawing(node: FrameNode | ComponentNode): string {
  return JSON.stringify([node.width, node.height, shapes(node).map((shape) => [
    shape.type, "vectorPaths" in shape ? shape.vectorPaths.map((path) => path.data) : null,
    shape.x, shape.y, shape.width, shape.height, shape.strokeWeight
  ])])
}

// A screen's plan (owns false) uses the library's icons as they are drawn and
// only adds the ones it lacks: a page draws the same icon at its own size, and
// redrawing it there would drop its colors throughout the library.
async function applyIcons(icons: PlanIcon[], page: PageNode, report: Report,
  owns = true): Promise<Map<string, ComponentNode>> {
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
    if (icon && (!owns || icon.getSharedPluginData(NS, "hash") === hash)) {
      report.unchanged++
      out.set(spec.name, icon)
      continue
    }
    const drawn = figma.createNodeFromSvg(spec.svg)
    // An svg that draws the same shapes (an attribute changed) keeps the icon as it is:
    // redrawing it drops every color its instances were given.
    if (icon && drawing(icon) === drawing(drawn)) {
      drawn.remove()
      icon.setSharedPluginData(NS, "hash", hash)
      report.unchanged++
      out.set(spec.name, icon)
      continue
    }
    if (icon) await markUsersStale(icon)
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
  ctx.atDefault = undefined
  const existing = page.children.find((n) => n.getSharedPluginData(NS, "id") === spec.id) as
    ComponentSetNode | ComponentNode | undefined
  if (spec.axes.length === 0) {
    const variant = spec.variants[0]
    let component = existing as ComponentNode | undefined
    let built = false
    if (component && !ctx.force && component.getSharedPluginData(NS, "hash") === variant.hash && !stale(component)) {
      ctx.report.unchanged++
      if (await edited(component, ctx)) waiting(ctx, spec.name)
    } else if (component && !ctx.force && await edited(component, ctx) &&
        !(await matchesPlan(component, variant.tree, ctx))) {
      bothChanged(ctx, spec.name)
    } else {
      built = true
      const created = !component
      const inPlace = !!component && !ctx.fresh && builtWithPaths(component)
      if (component) forgetBuild(component)
      if (!component) {
        component = figma.createComponent()
        page.appendChild(component)
        ctx.keptSlots = undefined
      } else if (!inPlace) {
        clear(component, ctx)
      }
      ctx.slotOwner = component
      ctx.slotKeys = []
      if (inPlace) await updateRoot(component, variant.tree, ctx)
      else await buildRoot(component, variant.tree, ctx)
      ctx.slotOwner = null
      dropUnusedSlots(component, ctx)
      dropOrphanSlotProperties(component)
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
      component.setSharedPluginData(NS, "stale", "")
      count(ctx.report, created, true)
    }
    describe(component, spec)
    bindProperties(component, spec, [component], ctx)
    await keepFingerprint(component, built, ctx)
    if (built) (ctx.rebuilt = ctx.rebuilt || []).push(component.id)
    ctx.components.set(spec.id, { spec, node: component })
    return component
  }

  // A component that had no axes before is the resting variant now: same node, same key.
  const lone = existing && existing.type === "COMPONENT" ? existing as ComponentNode : undefined
  let set = lone ? undefined : existing as ComponentSetNode | undefined
  const variants: ComponentNode[] = []
  const rebuilt = new Set<ComponentNode>()
  // Whether each variant was edited, read before any is rebuilt: a rebuild renames what the
  // set shares (a slot's layer takes its property's name in every variant until the set's
  // slots are joined again), and a variant read after that looks edited and is kept.
  const editedAtStart = new Map<string, boolean>()
  if (!ctx.force) {
    for (const member of (set ? set.children : lone ? [lone] : []) as ComponentNode[]) {
      editedAtStart.set(member.id, await edited(member, ctx))
    }
  }
  const wasEdited = async (component: ComponentNode) =>
    editedAtStart.get(component.id) ?? await edited(component, ctx)
  const members = (set ? set.children : lone ? [lone] : []) as ComponentNode[]
  const matched = matchVariants(spec.variants, members, (n) => n.getSharedPluginData(NS, "variant"))
  const taken = new Set(matched.values())
  // A set whose variants differ in their properties is in error, and Figma then reads none of its
  // properties, which building a slot does: Collapsible's old open=false and open=true left beside
  // its new variants stopped every apply partway and left one more variant each time. So before
  // anything is built, a variant the plan no longer has goes (unless a designer edited it) and
  // each node takes its variant's name.
  if (set) {
    for (const member of [...set.children] as ComponentNode[]) {
      if (taken.has(member)) continue
      if (await wasEdited(member)) {
        ctx.report.pending!.push(`${spec.name} · ${member.name}: no longer in the plan, but edited in the file; kept`)
        continue
      }
      member.remove()
      ctx.report.removed = (ctx.report.removed || 0) + 1
    }
    for (const [variant, member] of matched) if (member.name !== variant.key) member.name = variant.key
  }
  for (const variant of spec.variants) {
    let component = matched.get(variant)
    if (component && !ctx.force && component.getSharedPluginData(NS, "hash") === variant.hash &&
        component.getSharedPluginData(NS, "variant") === variant.id && !stale(component) &&
        !(await holdsRemoved(component))) {
      ctx.report.unchanged++
      if (await wasEdited(component)) waiting(ctx, `${spec.name} · ${variant.key}`)
      variants.push(component)
      continue
    }
    // A variant holding an instance of a component since removed (Checkbox's old
    // variant, before its checked axis) draws a component that no longer exists:
    // rebuilt, whatever else it holds.
    const orphaned = !!component && await holdsRemoved(component)
    if (orphaned) ctx.report.warnings.push(`${spec.name} · ${variant.key}: rebuilt, it held a removed component`)
    // Edited in the file and changed in code: rebuilt only when the code now draws what the designer did.
    if (component && !ctx.force && !orphaned && await wasEdited(component) &&
        !(await matchesPlan(component, variant.tree, ctx))) {
      bothChanged(ctx, `${spec.name} · ${variant.key}`)
      variants.push(component)
      continue
    }
    const created = !component
    const inPlace = !!component && !ctx.fresh && builtWithPaths(component)
    if (component) forgetBuild(component)
    if (!component) {
      component = figma.createComponent()
      // Named before it joins the set: a variant named otherwise puts the set in error.
      component.name = variant.key
      if (set) set.appendChild(component)
      else page.appendChild(component)
      ctx.keptSlots = undefined
    } else if (!inPlace) {
      clear(component, ctx)
    }
    // Slots are made in each variant and joined into one property per name once the set exists.
    ctx.atDefault = spec.axes.every((axis) => variant.props[axis.name] === axis.default)
    ctx.slotOwner = component
    ctx.slotKeys = []
    try {
      if (inPlace) await updateRoot(component, variant.tree, ctx)
      else await buildRoot(component, variant.tree, ctx)
    } finally {
      // Building names the root for its layer; a variant must keep its name, or the whole set is in error.
      ctx.slotOwner = null
      component.name = variant.key
      dropUnusedSlots(component, ctx)
    }
    component.setSharedPluginData(NS, "variant", variant.id)
    component.setSharedPluginData(NS, "hash", variant.hash)
    component.setSharedPluginData(NS, "stale", "")
    count(ctx.report, created, true)
    variants.push(component)
    rebuilt.add(component)
  }
  if (!set) {
    const place = lone ? { x: lone.x, y: lone.y } : null
    set = figma.combineAsVariants(variants, page)
    set.setSharedPluginData(NS, "id", spec.id)
    if (place) {
      set.x = place.x
      set.y = place.y
    }
  }
  set.name = spec.name
  describe(set, spec)
  unifySlots(set, ctx)
  arrange(set, spec, variants)
  bindProperties(set, spec, variants, ctx)
  await interact(set, spec, ctx)
  // Fingerprints last: joining the slots and binding the properties rename layers.
  for (const variant of variants) await keepFingerprint(variant, rebuilt.has(variant), ctx)
  for (const variant of variants) if (rebuilt.has(variant)) (ctx.rebuilt = ctx.rebuilt || []).push(variant.id)
  ctx.components.set(spec.id, { spec, node: set })
  return set
}

// --- a designer's edits ----------------------------------------------------

// Whether a designer changed the variant since the applier built it.
async function edited(component: ComponentNode, ctx: Context): Promise<boolean> {
  const built = component.getSharedPluginData(NS, "built")
  if (!built) return false
  ctx.names = ctx.names || await names()
  const restored = await restoreBoundOpacity(component)
  if (restored) ctx.report.restored = (ctx.report.restored || 0) + restored
  return readsAsEdited(await nodeState(component, ctx.names), built, component.getSharedPluginData(NS, "built-state"))
}

// Figma puts a paint bound to a color variable back to the variable's own
// alpha whenever the variable's value changes, dropping the opacity Poetry
// gave it: a token edit turns every hover's primary at 90% solid. Each such
// paint gets its opacity back from the state the applier built. Returns how
// many paints were restored.
async function restoreBoundOpacity(component: ComponentNode): Promise<number> {
  const before = readJSON<NodeState>(component, "built-state")
  return before ? restoreNode(component, before) : 0
}

// Figma's own paint and effect (the plan's Paint and Effect are other types).
type Effect2 = DropShadowEffect | InnerShadowEffect
type FigmaPaint = Exclude<GeometryMixin["fills"], PluginAPI["mixed"]>[number]

async function restoreNode(node: SceneNode, before: NodeState): Promise<number> {
  let restored = 0
  for (const field of ["fills", "strokes"] as const) {
    const was = before[field]
    const current = (node as GeometryMixin)[field]
    if (!was || !Array.isArray(current)) continue
    let index = 0
    let changed = false
    const next: FigmaPaint[] = []
    for (const paint of current as FigmaPaint[]) {
      if (paint.type !== "SOLID" || paint.visible === false) {
        next.push(paint)
        continue
      }
      const built = was[index++]
      const alias = paint.boundVariables && paint.boundVariables.color
      const opacity = paint.opacity ?? 1
      if (built && built.var && alias && Math.abs(opacity - built.opacity) > 0.001 &&
          Math.abs(opacity - await variableAlpha(alias.id)) < 0.001) {
        next.push({ ...paint, opacity: built.opacity })
        changed = true
        restored++
      } else {
        next.push(paint)
      }
    }
    if (changed) {
      // Assigned twice: the first assignment of a bound paint takes the variable's alpha.
      (node as GeometryMixin)[field] = next
      ;(node as GeometryMixin)[field] = next
    }
  }
  if ("children" in node && before.children) {
    const byPath = new Map(before.children.map((child) => [child.path, child]))
    for (const child of node.children) {
      const was = byPath.get(child.getSharedPluginData(NS, "path"))
      if (was) restored += await restoreNode(child, was)
    }
  }
  return restored
}

async function variableAlpha(id: string): Promise<number> {
  const variable = await figma.variables.getVariableByIdAsync(id)
  const value = variable && Object.values(variable.valuesByMode)[0]
  return value && typeof value === "object" && "a" in value ? (value as RGBA).a : 1
}

function waiting(ctx: Context, what: string) {
  ctx.report.pending!.push(`${what}: edited in the file since it was built; waits to be pulled (send pull-components)`)
}

function bothChanged(ctx: Context, what: string) {
  ctx.report.conflicts!.push(`${what}: edited in the file, and the code changed it too; kept the file's ` +
    "(pull the edit first, or --force rebuilds it)")
  ctx.report.unchanged++
}

// Whether the plan's variant, built aside, draws what the file holds: the
// designer's edit has come back through code. Compared by value, so a
// value the designer typed matches the token the code now names for it.
async function matchesPlan(component: ComponentNode, tree: FrameSpec, ctx: Context): Promise<boolean> {
  ctx.keptSlots = undefined
  const aside = figma.createComponent()
  ctx.page.appendChild(aside)
  const report = ctx.report
  ctx.report = { created: 0, updated: 0, unchanged: 0, warnings: [], pending: [], conflicts: [] }
  try {
    ctx.slotOwner = aside
    ctx.slotKeys = []
    await buildRoot(aside, tree, ctx)
    ctx.names = ctx.names || await names()
    return alike(byValue(await nodeState(aside, ctx.names)), byValue(await nodeState(component, ctx.names)))
  } finally {
    ctx.slotOwner = null
    ctx.report = report
    aside.remove()
  }
}

// A node's state without layer names or variable bindings.
function byValue(state: NodeState): unknown {
  const { name: _name, vars: _vars, ...rest } = state
  const out: Record<string, unknown> = { ...rest }
  const unbound = (list?: PaintState[]) => list && list.map(({ var: _var, ...paint }) => paint)
  if (state.fills) out.fills = unbound(state.fills)
  if (state.strokes) out.strokes = unbound(state.strokes)
  if (state.children) out.children = state.children.map(byValue)
  return out
}

// The fingerprint of a variant as built, and of one built before fingerprints were kept.
// Kept with it, the variant's state as built, so the plugin's review can say
// what a designer changed (left out past 90 kB, Figma's limit being 100 kB).
// A variant from before states were kept gets one only while it still
// matches its fingerprint: an edited one has no honest record of what was built.
async function keepFingerprint(component: ComponentNode, built: boolean, ctx: Context) {
  const had = component.getSharedPluginData(NS, "built")
  if (!built && had && had.startsWith("2:") && component.getSharedPluginData(NS, "built-state")) return
  ctx.names = ctx.names || await names()
  const state = await nodeState(component, ctx.names)
  if (!built && had && !matchesKept(state, had, component.getSharedPluginData(NS, "built-state"))) return
  component.setSharedPluginData(NS, "built", stateDigest(state))
  const text = JSON.stringify(state)
  component.setSharedPluginData(NS, "built-state", text.length < 90000 ? text : "")
}

// The variants of one component a designer has edited since they were
// built, each as the file holds it now; a pull compares them with the plan.
export async function componentEdits(id: string) {
  const page = await poetryPage(false)
  const node = page.children.find((n) => n.getSharedPluginData(NS, "id") === id)
  if (!node || (node.type !== "COMPONENT_SET" && node.type !== "COMPONENT")) return null
  const n = await names()
  const variants = node.type === "COMPONENT_SET" ? node.children as ComponentNode[] : [node]
  const out = { id, name: node.name, edited: [] as unknown[], unfingerprinted: 0, restored: 0 }
  for (const variant of variants) {
    const built = variant.getSharedPluginData(NS, "built")
    if (!built) {
      out.unfingerprinted++
      continue
    }
    out.restored += await restoreBoundOpacity(variant)
    const state = await nodeState(variant, n)
    if (matchesKept(state, built, variant.getSharedPluginData(NS, "built-state"))) continue
    out.edited.push({ variant: variant.getSharedPluginData(NS, "variant"), key: variant.name,
      hash: variant.getSharedPluginData(NS, "hash"), tree: state,
      before: readJSON<NodeState>(variant, "built-state") || null })
  }
  return out
}

// Every variant made its own slot for each slotted part; the set keeps one
// property per part, named for it, and every variant's slot points at it.
function unifySlots(set: ComponentSetNode, ctx: Context) {
  const groups = new Map<string, SlotNode[]>()
  for (const variant of set.children as ComponentNode[]) {
    for (const slot of variant.findAll((n) => n.type === "SLOT") as SlotNode[]) {
      const name = slot.getSharedPluginData(NS, "slot")
      if (name) groups.set(name, [...(groups.get(name) || []), slot])
    }
  }
  if (groups.size === 0) return
  try {
    const used = new Set<string>()
    for (const [name, slots] of groups) {
      const keys = slots.map((s) => slotRef(s))
        .filter((k): k is string => !!k)
      const keep = keys.find((k) => k.split("#")[0] === name) || keys[0]
      if (!keep) continue
      used.add(keep)
      for (const slot of slots) {
        if (slotRef(slot) !== keep) setSlotRef(slot, keep)
      }
    }
    const definitions = set.componentPropertyDefinitions
    for (const key of Object.keys(definitions)) {
      if (definitions[key].type === "SLOT" && !used.has(key)) set.deleteComponentProperty(key)
    }
    for (const [name] of groups) {
      const key = Object.keys(set.componentPropertyDefinitions).find((k) => used.has(k) &&
        groups.get(name)!.some((s) => slotRef(s) === k))
      // Figma refuses a rename to the name it already has.
      if (key && key.split("#")[0] !== name) set.editComponentProperty(key, { name })
    }
  } catch (error) {
    ctx.report.warnings.push(`${set.name}: slots (${message(error)})`)
  }
}

// A slot's property, which the typings do not name yet.
type SlotRefs = { componentPropertyReferences: Record<string, string> | null }
function slotRef(slot: SlotNode): string | undefined {
  const refs = (slot as unknown as SlotRefs).componentPropertyReferences
  return refs ? refs.slotContentId : undefined
}
function setSlotRef(slot: SlotNode, key: string) {
  (slot as unknown as SlotRefs).componentPropertyReferences = { slotContentId: key }
}

// Prototype interactions between the variants: hovering, pressing, opening
// and closing change the instance to the variant that shows it.
async function interact(set: ComponentSetNode, spec: PlanComponent, ctx: Context) {
  const list = spec.interactions || []
  const digest = JSON.stringify(list)
  if (!ctx.force && set.getSharedPluginData(NS, "interactions") === digest) return
  const byKey = new Map((set.children as ComponentNode[]).map((n) => [n.name, n]))
  const wanted = new Map<SceneNode, Reaction[]>()
  for (const entry of list) {
    const from = byKey.get(entry.from)
    const to = byKey.get(entry.to)
    if (!from || !to) continue
    const hosts: SceneNode[] = entry.layer
      ? from.findAll((n) => n.name === entry.layer) as SceneNode[]
      : [from]
    for (const host of hosts) wanted.set(host, [...(wanted.get(host) || []), reaction(entry, to)])
  }
  // Every node this set's interactions touch is rewritten, the rest cleared of ours.
  const touched = new Set(wanted.keys())
  for (const variant of set.children as ComponentNode[]) {
    for (const node of [variant, ...variant.findAll(() => true)] as SceneNode[]) {
      if (!("reactions" in node) || touched.has(node)) continue
      if (node.getSharedPluginData(NS, "reactions") === "1") {
        await (node as FrameNode).setReactionsAsync([])
        node.setSharedPluginData(NS, "reactions", "")
      }
    }
  }
  for (const [node, reactions] of wanted) {
    try {
      await (node as FrameNode).setReactionsAsync(reactions)
      node.setSharedPluginData(NS, "reactions", "1")
    } catch (error) {
      ctx.report.warnings.push(`${spec.name}: interaction on ${node.name} (${message(error)})`)
    }
  }
  set.setSharedPluginData(NS, "interactions", digest)
}

function reaction(entry: PlanInteraction, to: ComponentNode): Reaction {
  const trigger: Trigger = entry.trigger === "ON_KEY_DOWN"
    ? { type: "ON_KEY_DOWN", device: "KEYBOARD", keyCodes: entry.keys || [27] }
    : { type: entry.trigger } as Trigger
  const transition: Transition | null = entry.transition === "SMART_ANIMATE"
    ? { type: "SMART_ANIMATE", easing: { type: "EASE_OUT" }, duration: 0.15 }
    : entry.transition === "DISSOLVE" ? { type: "DISSOLVE", easing: { type: "EASE_OUT" }, duration: 0.15 } : null
  // Cast: the DOM library's Navigation interface shadows the plugin typings' type of that name.
  const action = {
    type: "NODE", destinationId: to.id, navigation: "CHANGE_TO", transition, resetVideoPosition: false
  } as unknown as Action
  return {
    trigger,
    actions: [action]
  }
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
  const extents = new Map(variants.map((v) => [v, extent(v)]))
  const width = Math.max(...[...extents.values()].map((e) => e.right - e.left))
  const height = Math.max(...[...extents.values()].map((e) => e.bottom - e.top))
  let row = 0
  for (const members of rows.values()) {
    members.forEach((node, column) => {
      const e = extents.get(node)!
      node.x = gap + column * (width + gap) - e.left
      node.y = gap + row * (height + gap) - e.top
    })
    row++
  }
  const columns = Math.max(...[...rows.values()].map((r) => r.length))
  set.resizeWithoutConstraints(gap + columns * (width + gap), gap + rows.size * (height + gap))
}

// A variant's box with the open panels it draws outside itself.
function extent(variant: ComponentNode) {
  const e = { left: 0, top: 0, right: variant.width, bottom: variant.height }
  for (const child of variant.children) {
    if (child.getSharedPluginData(NS, "overlay") !== "1") continue
    e.left = Math.min(e.left, child.x)
    e.top = Math.min(e.top, child.y)
    e.right = Math.max(e.right, child.x + child.width)
    e.bottom = Math.max(e.bottom, child.y + child.height)
  }
  return e
}

// The component's TEXT and INSTANCE_SWAP properties, defined once on the
// set (or the lone component) and bound in every variant.
function bindProperties(owner: ComponentSetNode | ComponentNode, spec: PlanComponent, variants: ComponentNode[],
  ctx: Context) {
  for (const property of spec.properties) {
    if (property.type === "SLOT") continue
    const key = ensureProperty(owner, property, ctx)
    if (!key) continue
    // A boolean shows the layers it toggles (a text button's leading icon).
    if (property.type === "BOOLEAN") {
      for (const variant of variants) {
        for (const node of variant.findAll((n) => n.getSharedPluginData(NS, "toggle") === property.name)) {
          if (insideInstance(node, variant)) continue
          const refs = (node as SceneNode & { componentPropertyReferences: Record<string, string> | null })
            .componentPropertyReferences
          if (!refs || refs.visible !== key) {
            (node as FrameNode).componentPropertyReferences = { ...(refs || {}), visible: key }
          }
        }
      }
      continue
    }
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
  // A property the plan no longer has (Card's footer was text before it was a slot) goes.
  const wanted = new Set(spec.properties.map((property) => `${property.name}:${property.type}`))
  const definitions = owner.componentPropertyDefinitions
  for (const [key, definition] of Object.entries(definitions)) {
    if (!["TEXT", "BOOLEAN", "INSTANCE_SWAP"].includes(definition.type)) continue
    if (wanted.has(`${key.split("#")[0]}:${definition.type}`)) continue
    try {
      owner.deleteComponentProperty(key)
    } catch (error) {
      ctx.report.warnings.push(`${spec.name}: ${key} not removed (${message(error)})`)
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
  if (key && property.type === "TEXT" && definitions[key].defaultValue !== String(property.default || "")) {
    owner.editComponentProperty(key, { defaultValue: String(property.default || "") })
  }
  if (key) return key
  if (property.type === "TEXT") return owner.addComponentProperty(property.name, "TEXT", String(property.default || ""))
  if (property.type === "BOOLEAN") return owner.addComponentProperty(property.name, "BOOLEAN", property.default === true)
  if (property.type === "INSTANCE_SWAP") {
    const fallback = ctx.icons.get(String(property.default || ""))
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

// A rebuild clears the component but keeps its slots, set aside on its
// root: a slot rebuilt new would be a new property, and every instance
// would lose what a designer put in it (a screen's cards their content).
function clear(component: ComponentNode, ctx: Context) {
  const kept = new Map<string, SlotNode>()
  for (const slot of component.findAll((n) => n.type === "SLOT") as SlotNode[]) {
    const name = slot.getSharedPluginData(NS, "slot")
    if (!name || kept.has(name) || insideInstance(slot, component)) continue
    component.appendChild(slot)
    kept.set(name, slot)
  }
  for (const child of [...component.children]) {
    if (!(child.type === "SLOT" && kept.get(child.getSharedPluginData(NS, "slot")) === child)) child.remove()
  }
  ctx.keptSlots = kept
}

// Slots the rebuilt component no longer has go, with their properties.
function dropUnusedSlots(component: ComponentNode, ctx: Context) {
  for (const slot of ctx.keptSlots ? ctx.keptSlots.values() : []) {
    const key = slotRef(slot)
    slot.remove()
    const owner = component.parent && component.parent.type === "COMPONENT_SET" ? null : component
    if (owner && key && owner.componentPropertyDefinitions[key]) owner.deleteComponentProperty(key)
  }
  ctx.keptSlots = undefined
}

// --- in place ----------------------------------------------------------------

// A component built with paths is updated in place: its layers are kept
// and restyled, never cleared, so every override a designer made on its
// instances (a title's color, a hidden layer) survives a change in Poetry.
// One built before paths is cleared and built once.
function builtWithPaths(component: ComponentNode): boolean {
  return component.children.some((child) => child.getSharedPluginData(NS, "path") !== "")
}

async function updateRoot(component: ComponentNode, tree: FrameSpec, ctx: Context) {
  styleFrame(component, tree, ctx)
  await reconcileChildren(component, tree.children || [], tree.layout, ctx, "")
  placeGrid(component, tree, ctx)
  size(component, tree.sizing, null)
  placeAfterSizing(component, tree.children || [])
}

// The plan's children against a frame's: each kept node (found by its name
// and its place among same-named siblings, a slot by its slot) is updated
// in place, new ones are built, the rest removed, and the order is the plan's.
async function reconcileChildren(parent: Parent, specs: NodeSpec[], layout: Layout | undefined, ctx: Context, base: string) {
  const pool = new Map<string, SceneNode[]>()
  for (const child of parent.children) {
    const key = child.type === "SLOT" ? `slot:${child.getSharedPluginData(NS, "slot")}` : child.name
    pool.set(key, [...(pool.get(key) || []), child])
  }
  const used = new Set<SceneNode>()
  for (let i = 0; i < specs.length; i++) {
    const spec = specs[i]
    const path = base ? `${base}/${i}` : String(i)
    const key = spec.type === "FRAME" && wantsSlot(spec, parent, ctx) ? `slot:${spec.slot}` : spec.name
    const found = (pool.get(key) || []).shift()
    let node: SceneNode | null = found && compatible(found, spec, parent, ctx) ? await update(found, spec, parent, layout, ctx, path) : null
    if (!node) node = await buildNode(spec, parent, layout, ctx, path)
    used.add(node)
    if (parent.children.indexOf(node) !== i) parent.insertChild(i, node)
  }
  for (const child of [...parent.children]) if (!used.has(child)) child.remove()
}

function wantsSlot(spec: FrameSpec, parent: Parent, ctx: Context): boolean {
  return !!spec.slot && !!ctx.slotOwner && !(parent.type === "SLOT" || insideSlot(parent, ctx.slotOwner))
}

function compatible(node: SceneNode, spec: NodeSpec, parent: Parent, ctx: Context): boolean {
  switch (spec.type) {
    // A text still bound to a property the plan no longer gives it is built afresh: released in place, its
    // case set again unlinked its style (an open drawer's SUBMIT drawn without its letter spacing).
    case "TEXT": return node.type === "TEXT" && !(!(spec as TextSpec).property && !!node.componentPropertyReferences?.characters)
    case "INSTANCE": return node.type === "INSTANCE"
    case "ICON": return node.type === "INSTANCE" && !!spec.icon && ctx.icons.has(`icon/${spec.icon}`)
    default: return node.type === (wantsSlot(spec, parent, ctx) ? "SLOT" : "FRAME")
  }
}

// One kept node brought to its spec; nil when it cannot be (then it is built anew).
async function update(node: SceneNode, spec: NodeSpec, parent: Parent, layout: Layout | undefined, ctx: Context,
  path: string): Promise<SceneNode | null> {
  switch (spec.type) {
    case "TEXT":
      await styleText(node as TextNode, spec, parent, ctx)
      break
    case "ICON": {
      const master = ctx.icons.get(`icon/${spec.icon}`)!
      const instance = node as InstanceNode
      if ((await instance.getMainComponentAsync()) !== master) instance.swapComponent(master)
      instance.name = spec.name
      if (Math.abs(instance.width - spec.w) > 0.01 || Math.abs(instance.height - spec.h) > 0.01) instance.resize(spec.w, spec.h)
      scaleStrokes(instance.width, master.width, strokePairs(instance, master))
      if (spec.color) await recolor(instance, spec.color, ctx)
      instance.setSharedPluginData(NS, "property", spec.swap || "")
      size(instance, spec.sizing, parent)
      break
    }
    case "INSTANCE": {
      const instance = node as InstanceNode
      const target = ctx.components.get(spec.component)
      let main: ComponentNode | undefined
      if (target && target.node.type === "COMPONENT_SET") {
        const wanted = target.spec.axes.map((a) => `${a.name}=${spec.props[a.name] || a.default}`).join(", ")
        main = (target.node.children.find((c) => c.name === wanted) || target.node.defaultVariant) as ComponentNode
      } else {
        main = target ? target.node as ComponentNode : existingMain(spec, ctx)
      }
      if (!main) return null
      if ((await instance.getMainComponentAsync()) !== main) {
        instance.swapComponent(main)
        matchMainOpacity(instance, main)
      }
      instance.name = spec.name
      for (const [name, value] of Object.entries(spec.texts || {})) {
        const key = Object.keys(instance.componentProperties).find((k) => k.split("#")[0] === name)
        if (key) instance.setProperties({ [key]: value })
      }
      // Its icon and the booleans that show it, as the variant has them (a pager's chevron).
      setNested(instance, { toggles: spec.toggles, swaps: spec.swaps }, ctx, spec.name)
      await applyAt(instance, main, spec, ctx)
      alignLines(instance, main, spec.align)
      size(instance, spec.sizing, parent)
      holdHeight(instance, main, spec, parent)
      // A fixed size the page gave it, set once it is fixed: an input that filled a column and is
      // fixed now keeps the width the column had left it unless it is given its own.
      if (spec.sizing && (spec.sizing.h === "FIXED" || spec.sizing.v === "FIXED")) {
        const w = spec.sizing.h === "FIXED" ? spec.w : instance.width
        const h = spec.sizing.v === "FIXED" ? spec.h : instance.height
        if (Math.abs(instance.width - w) > 0.01 || Math.abs(instance.height - h) > 0.01) instance.resize(w, h)
      }
      break
    }
    default: {
      const frame = node as FrameNode | SlotNode
      styleFrame(frame, spec, ctx)
      // Styling names the layer, and so a slot's property; it is named for the slot again after the build.
      if (frame.type === "SLOT") ctx.slotKeys.push([slotRef(frame), spec.slot!])
      await reconcileChildren(frame, spec.children || [], spec.layout, ctx, path)
      placeGrid(frame, spec, ctx)
      size(frame, spec.sizing, parent)
      placeAfterSizing(frame, spec.children || [])
    }
  }
  placeNode(node, spec, layout, ctx, path)
  return node
}

function attempt(change: () => void) {
  try { change() } catch (_error) { /* left as it is; a later step settles it */ }
}

// A lone component's slot properties no slot points at any more.
function dropOrphanSlotProperties(component: ComponentNode) {
  if (component.parent && component.parent.type === "COMPONENT_SET") return
  const used = new Set((component.findAll((n) => n.type === "SLOT") as SlotNode[]).map((slot) => slotRef(slot)))
  for (const [key, definition] of Object.entries(component.componentPropertyDefinitions)) {
    if (definition.type === "SLOT" && !used.has(key)) component.deleteComponentProperty(key)
  }
}

// --- nodes -----------------------------------------------------------------

async function buildRoot(component: ComponentNode, tree: FrameSpec, ctx: Context) {
  styleFrame(component, tree, ctx)
  const kids = tree.children || []
  for (let i = 0; i < kids.length; i++) await buildNode(kids[i], component, tree.layout, ctx, String(i))
  placeGrid(component, tree, ctx)
  size(component, tree.sizing, null)
  placeAfterSizing(component, kids)
}

// Each node keeps its path in the plan's tree ("0/2": the root's first child's third child), which
// is how a designer's edit to it is traced back to the rule that drew it.
async function buildNode(spec: NodeSpec, parent: Parent, layout: Layout | undefined, ctx: Context,
  path: string): Promise<SceneNode> {
  let node: SceneNode
  switch (spec.type) {
    case "TEXT":
      node = await buildText(spec, parent, ctx)
      break
    case "ICON":
      node = await buildIcon(spec, parent, ctx)
      break
    case "INSTANCE":
      node = await buildInstance(spec, parent, ctx, path)
      break
    default:
      node = await buildFrame(spec, parent, ctx, path)
  }
    placeNode(node, spec, layout, ctx, path)
    return node
  }

  // Where a node sits in its parent, built or updated: its path, a position in
  // a frame without auto layout, an overlay's mark, out of the flow when absolute.
  function placeNode(node: SceneNode, spec: NodeSpec, layout: Layout | undefined, ctx: Context, path: string) {
    node.setSharedPluginData(NS, "path", path)
    if (layout && layout.mode === "NONE") {
      node.x = spec.x
      node.y = spec.y
    }
    node.setSharedPluginData(NS, "overlay", spec.overlay ? "1" : "")
    const visible = spec.visible !== false
    if (node.visible !== visible) node.visible = visible
    if (layout && layout.mode === "NONE") {
      // placed above
    } else if (spec.absolute && layout && "layoutPositioning" in node) {
    // Out of the flow in CSS: out of auto layout here, where Chrome put it.
    try {
      (node as FrameNode).layoutPositioning = "ABSOLUTE"
      node.x = spec.x
      node.y = spec.y
      // Set every time: a pin the plan no longer has goes back to the start.
      if ("constraints" in node) {
        const pin = spec.constraints
        ;(node as FrameNode).constraints = { horizontal: pin ? pin.h : "MIN", vertical: pin ? pin.v : "MIN" }
      }
    } catch (error) {
      ctx.report.warnings.push(`${spec.name}: absolute position (${message(error)})`)
    }
  }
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
    for (const [, node] of placed) {
      const cell = node as FrameNode
      if (cell.gridRowSpan !== 1) cell.gridRowSpan = 1
      if (cell.gridColumnSpan !== 1) cell.gridColumnSpan = 1
    }
    frame.gridRowCount = rows + placed.length
    placed.forEach(([, node], index) => (node as FrameNode).setGridChildPosition(rows + index, 0))
    for (const [child, node] of placed) {
      const grid = child.grid!
      const cell = node as FrameNode
      cell.setGridChildPosition(grid.row, grid.column)
      if (grid.rowSpan && grid.rowSpan > 1) cell.gridRowSpan = grid.rowSpan
      if (grid.columnSpan && grid.columnSpan > 1) cell.gridColumnSpan = grid.columnSpan
      // Where it sits in its cell; set every time, so a kept child lets go of an alignment the plan dropped.
      cell.gridChildVerticalAlign = grid.vAlign || "AUTO"
      cell.gridChildHorizontalAlign = grid.hAlign || "AUTO"
    }
    const grid = spec.layout.grid
    frame.gridRowCount = grid ? grid.rows.length : rows
    if (grid && frame.gridColumnCount !== grid.columns.length) frame.gridColumnCount = grid.columns.length
  } catch (error) {
    ctx.report.warnings.push(`${spec.name}: grid placement (${message(error)})`)
  }
}

async function buildFrame(spec: FrameSpec, parent: Parent, ctx: Context, path: string): Promise<SceneNode> {
  let frame: FrameNode | SlotNode
  // A slot inside a slot (Breadcrumb's separators, in its items) is built,
  // but Figma later turns it into a plain frame on its own, unprompted, and
  // the variant reads as edited: it is a frame from the start, still named
  // for its slot.
  const nested = !!spec.slot && !!ctx.slotOwner && (parent.type === "SLOT" || insideSlot(parent, ctx.slotOwner))
  if (nested) {
    frame = figma.createFrame()
    parent.appendChild(frame)
    frame.setSharedPluginData(NS, "slot", spec.slot!)
  } else if (spec.slot && ctx.keptSlots && ctx.keptSlots.has(spec.slot)) {
    // The slot this component had: same node, same property, its default content built again.
    frame = ctx.keptSlots.get(spec.slot)!
    ctx.keptSlots.delete(spec.slot)
    parent.appendChild(frame)
    for (const child of [...frame.children]) child.remove()
    // Back in a grid it is placed afresh; the spans it had would collide while it is parked.
    if (parent.type !== "SLOT" && "layoutMode" in parent && (parent as FrameNode).layoutMode === "GRID") {
      try {
        frame.gridRowSpan = 1
        frame.gridColumnSpan = 1
      } catch (error) {
        ctx.report.warnings.push(`${spec.name}: spans not reset (${message(error)})`)
      }
    }
    // Styling names the layer, and so the property; it is named for the slot again after the build.
    ctx.slotKeys.push([slotRef(frame), spec.slot])
  } else if (spec.slot && ctx.slotOwner) {
    const owner = ctx.slotOwner
    // A variant's properties are its set's: Figma reads them only there.
    const holder = owner.parent && owner.parent.type === "COMPONENT_SET" ? owner.parent : owner
    const before = new Set(Object.keys(holder.componentPropertyDefinitions))
    frame = owner.createSlot()
    parent.appendChild(frame)
    frame.setSharedPluginData(NS, "slot", spec.slot)
    ctx.slotKeys.push([Object.keys(holder.componentPropertyDefinitions).find((k) => !before.has(k)), spec.slot])
  } else {
    if (spec.slot) ctx.report.warnings.push(`${spec.name}: slots are built only on a single component in this spike`)
    frame = figma.createFrame()
    parent.appendChild(frame)
  }
  styleFrame(frame, spec, ctx)
  const kids = spec.children || []
  for (let i = 0; i < kids.length; i++) await buildNode(kids[i], frame, spec.layout, ctx, `${path}/${i}`)
  placeGrid(frame, spec, ctx)
  size(frame, spec.sizing, parent)
  placeAfterSizing(frame, kids)
  return frame
}

// A frame is styled at Chrome's size and takes its own sizing after its children: a layer the plan places
// where Figma lays the frame out (see afterSizing) is set again then. Stretching with the frame as it came
// to hug, a link Button's underline lost the width of the icons the button hides.
function placeAfterSizing(frame: Parent, specs: NodeSpec[]) {
  specs.forEach((spec, i) => {
    const node = frame.children[i]
    if (!spec.afterSizing || !node || node.name !== spec.name || !("resize" in node)) return
    node.x = spec.x
    node.y = spec.y
    ;(node as FrameNode).resize(Math.max(spec.w, 0.01), Math.max(spec.h, 0.01))
  })
}

function styleFrame(frame: FrameNode | ComponentNode | SlotNode, spec: FrameSpec, ctx: Context) {
  // A variant's name is its axis values; named for its layer, it would put the whole set in error.
  const variant = frame.type === "COMPONENT" && !!frame.parent && frame.parent.type === "COMPONENT_SET"
  if (!variant) frame.name = spec.name
  // Set every time, so a layer the plan no longer toggles lets go of its boolean.
  frame.setSharedPluginData(NS, "toggle", spec.toggle || "")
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
  release(frame, spec, ctx)
  // Square corners are set too: a kept layer keeps the radius an earlier plan gave it.
  const corners = spec.radius || { tl: 0, tr: 0, br: 0, bl: 0 }
  frame.topLeftRadius = corners.tl
  frame.topRightRadius = corners.tr
  frame.bottomRightRadius = corners.br
  frame.bottomLeftRadius = corners.bl
  if (spec.radius) {
    for (const [corner, name] of Object.entries(spec.radiusVars || {})) bind(frame, RADIUS_FIELDS[corner], name, ctx)
  }
  if (spec.image) {
    try {
      const image = figma.createImage(figma.base64Decode(spec.image.data))
      const below = frame.fills === figma.mixed ? [] : (frame.fills as unknown as ReadonlyArray<SolidPaint | GradientPaint | ImagePaint>)
      const fill: ImagePaint = { type: "IMAGE", imageHash: image.hash, scaleMode: spec.image.scaleMode }
      frame.fills = [...below, fill]
    } catch (error) {
      ctx.report.warnings.push(`${spec.name}: image not drawn (${message(error)})`)
    }
  }
  frame.effects = figmaEffects(spec.effects)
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
    // A kept grid's children still sit in their old cells, which a smaller
    // count cannot delete: it keeps the larger one until placeGrid has moved them.
    attempt(() => { frame.gridColumnCount = grid.columns.length })
    attempt(() => { frame.gridRowCount = grid.rows.length })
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
  for (const [side, name] of Object.entries(pad.vars || {})) bind(frame, PADDING_FIELDS[side], name, ctx)
  frame.resize(Math.max(spec.w, 0.01), Math.max(spec.h, 0.01))
  if (spec.vars && spec.vars.w) bind(frame, "width", spec.vars.w, ctx)
  if (spec.vars && spec.vars.h) bind(frame, "height", spec.vars.h, ctx)
}

async function buildText(spec: TextSpec, parent: Parent, ctx: Context): Promise<TextNode> {
  const text = figma.createText()
  parent.appendChild(text)
  await styleText(text, spec, parent, ctx)
  return text
}

// A text's look, whether it was just made or is being updated in place.
async function styleText(text: TextNode, spec: TextSpec, parent: Parent, ctx: Context) {
  const style = ctx.styles.get(spec.style)
  if (style) {
    await text.setTextStyleIdAsync(style.id)
  } else {
    ctx.report.warnings.push(`${spec.name}: no text style ${spec.style}`)
  }
  text.name = spec.name
  // A text bound to a TEXT property shows the property; setting its characters
  // would rewrite the default every variant of the set shares.
  // A text the plan no longer binds (its characters unlike the property's default) lets go first:
  // set while still bound, its characters would rewrite the default every variant shares.
  const refs = text.componentPropertyReferences
  if (!spec.property && refs && refs.characters) {
    const { characters: _released, ...rest } = refs
    text.componentPropertyReferences = rest
  }
  const bound = text.componentPropertyReferences && text.componentPropertyReferences.characters
  if (!bound && text.characters !== spec.characters) text.characters = spec.characters
  setPaints(text, "fills", spec.fills, ctx)
  text.textAlignHorizontal = spec.align
  // Set only when they differ: Figma unlinks a text from its style when its
  // case is set at all, even to the value the style already has.
  const textCase = spec.case || "ORIGINAL"
  if (text.textCase !== textCase) text.textCase = textCase
  const valign = spec.alignVertical || "TOP"
  if (text.textAlignVertical !== valign) text.textAlignVertical = valign
  // A text bound to a TEXT property has one decoration across its set: setting it
  // in one variant sets it in every one (measured, a range too). The default
  // variant's decides; the others leave it.
  if (!spec.property || ctx.atDefault !== false) {
    const decoration = spec.decoration || "NONE"
    if (text.textDecoration !== decoration) text.textDecoration = decoration
    if (decoration !== "NONE") underline(text, spec.underline, ctx)
  }
  text.setSharedPluginData(NS, "property", spec.property || "")
  // As a frame does: a text a boolean shows is bound to it, and lets go when the plan stops asking.
  text.setSharedPluginData(NS, "toggle", spec.toggle || "")
  // An inline run's pieces keep their own look (a link's color, code's font).
  for (const range of spec.ranges || []) {
    const style = range.style ? ctx.styles.get(range.style) : undefined
    if (style) await text.setRangeTextStyleIdAsync(range.start, range.end, style.id)
    if (range.fills) text.setRangeFills(range.start, range.end, paints(range.fills, ctx))
    if (range.decoration) decorateRange(text, range, ctx)
    // After its style, which sets a spacing of its own: an inline box's padding (Matt's "Space only").
    if (range.letterSpacing !== undefined) {
      text.setRangeLetterSpacing(range.start, range.end, { unit: "PIXELS", value: range.letterSpacing })
    }
  }
  const sizing = spec.sizing || { h: "HUG", v: "HUG" }
  // A text that filled its row and no longer does (an update) lets go first.
  if (sizing.h !== "FILL" && isAuto(parent) && text.layoutSizingHorizontal === "FILL") text.layoutSizingHorizontal = "FIXED"
  if (sizing.h === "FIXED" && sizing.wrap === false) {
    // One line at Chrome's width, or the least width that holds it where it would wrap there (see oneLineWidth).
    // Its height is the line's own (Chrome's run is the glyphs' box, shorter).
    text.textAutoResize = "WIDTH_AND_HEIGHT"
    const natural = text.width
    const oneLine = text.height
    const line = spec.minHeight || spec.maxHeight || oneLine
    // Measured each time from NONE: within HEIGHT, a second resize leaves the height as it was set (a 40 px
    // "Control" read one line), and the switch to HEIGHT lays the text out again, as NONE will draw it.
    const wraps = (width: number) => {
      text.textAutoResize = "NONE"
      text.resize(Math.max(width, 1), oneLine)
      text.textAutoResize = "HEIGHT"
      return text.height > oneLine + 0.5
    }
    const width = oneLineWidth(spec.w, natural, wraps)
    text.textAutoResize = "NONE"
    text.resize(Math.max(width, 1), Math.max(line, 1))
  } else if (sizing.h === "FIXED") {
    text.textAutoResize = "HEIGHT"
    text.resize(Math.max(spec.w, 1), text.height)
  } else if (sizing.h === "HUG") {
    text.textAutoResize = "WIDTH_AND_HEIGHT"
  }
  if (sizing.h === "FILL" && isAuto(parent)) {
    text.layoutSizingHorizontal = "FILL"
    text.textAutoResize = "HEIGHT"
  }
  // Figma rounds an auto-sized text's height up to a whole pixel (a 19.25px line is a 20px box), pushing what
  // follows down: one line is held to the height the plan gives it, a cap or a floor, so that what follows sits
  // where Chrome draws it. It still hugs its width, so a longer label grows sideways; a label made to wrap shows
  // its first line. Both are let go before either is set, as a floor above a cap is refused. Several lines that
  // wrap (their height their own) are held the same way: Sera's Sheet description, two lines of 22.75, was 46.
  const auto = isAuto(parent) && (text.textAutoResize === "WIDTH_AND_HEIGHT" || text.textAutoResize === "HEIGHT")
  const cap = auto && spec.maxHeight ? spec.maxHeight : null
  const floor = auto && spec.minHeight ? spec.minHeight : null
  if (text.maxHeight !== cap || text.minHeight !== floor) {
    text.maxHeight = null
    text.minHeight = null
    if (cap) text.maxHeight = cap
    if (floor) text.minHeight = floor
  }
}

async function buildIcon(spec: IconSpec, parent: Parent, ctx: Context): Promise<SceneNode> {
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
  if (master && node.type === "INSTANCE") scaleStrokes(node.width, master.width, strokePairs(node, master))
  if (spec.color) await recolor(node, spec.color, ctx)
  size(node, spec.sizing, parent)
  return node
}

// An icon's shapes beside its master's, for its strokes to be scaled from them (see strokes.ts).
function strokePairs(instance: InstanceNode, main: ComponentNode) {
  const sources = shapes(main)
  return shapes(instance).map((shape, index) => ({ shape, source: sources[index] })).filter((pair) => !!pair.source)
}

// The shapes an icon draws with.
function shapes(node: InstanceNode | FrameNode | ComponentNode): VectorNode[] {
  return node.findAll((n) => "strokes" in n && n.type !== "FRAME" && n.type !== "INSTANCE") as VectorNode[]
}

// An icon takes its color shape by shape, each at the opacity its svg gave
// it (a chart's area at 12% under its line): read from the drawn svg, which
// for an instance is its main's, so a kept icon recolored again keeps it.
async function recolor(node: InstanceNode | FrameNode, color: Paint, ctx: Context) {
  const main = node.type === "INSTANCE" ? await node.getMainComponentAsync() : null
  const sources = main ? shapes(main) : shapes(node)
  const alpha = (paints: ReadonlyArray<{ opacity?: number }> | PluginAPI["mixed"]) =>
    Array.isArray(paints) && paints.length > 0 ? (paints[0].opacity ?? 1) : 1
  shapes(node).forEach((shape, index) => {
    const source = sources[index] || shape
    if (shape.strokes.length > 0) setPaints(shape, "strokes", [{ ...color, opacity: color.opacity * alpha(source.strokes) }], ctx)
    if (Array.isArray(shape.fills) && shape.fills.length > 0) {
      setPaints(shape, "fills", [{ ...color, opacity: color.opacity * alpha(source.fills) }], ctx)
    }
  })
}

// An underlined text's line as the plan draws it, each part set only when it
// differs (setting a text's case at all unlinks it from its style; these are
// left alone where they already hold): AUTO where the plan says nothing.
function underline(text: TextNode, look: Underline | undefined, ctx: Context) {
  try {
    const color: TextDecorationColor = look && look.color
      ? { value: { type: "SOLID", color: { r: look.color.r, g: look.color.g, b: look.color.b }, opacity: look.color.opacity } }
      : { value: "AUTO" }
    if (!sameDecorationColor(text.textDecorationColor, color)) text.textDecorationColor = color
    const offset: TextDecorationOffset = look && look.offset !== undefined ? { value: look.offset, unit: "PIXELS" } : { unit: "AUTO" }
    if (!sameMeasure(text.textDecorationOffset, offset)) text.textDecorationOffset = offset
    const thickness: TextDecorationThickness = look && look.thickness !== undefined
      ? { value: look.thickness, unit: "PIXELS" } : { unit: "AUTO" }
    if (!sameMeasure(text.textDecorationThickness, thickness)) text.textDecorationThickness = thickness
  } catch (error) {
    ctx.report.warnings.push(`${text.name}: underline not drawn as planned (${message(error)})`)
  }
}

// A run's line under or through it within its text (a link's underline in a paragraph, a deleted word's
// line), with its color, offset and thickness as the plan draws them.
function decorateRange(text: TextNode, range: TextRange, ctx: Context) {
  try {
    text.setRangeTextDecoration(range.start, range.end, range.decoration || "NONE")
    const look = range.underline
    if (look && look.color) {
      text.setRangeTextDecorationColor(range.start, range.end, { value: { type: "SOLID",
        color: { r: look.color.r, g: look.color.g, b: look.color.b }, opacity: look.color.opacity } })
    }
    if (look && look.offset !== undefined) {
      text.setRangeTextDecorationOffset(range.start, range.end, { value: look.offset, unit: "PIXELS" })
    }
    if (look && look.thickness !== undefined) {
      text.setRangeTextDecorationThickness(range.start, range.end, { value: look.thickness, unit: "PIXELS" })
    }
  } catch (error) {
    ctx.report.warnings.push(`${text.name}: a run's line not drawn as planned (${message(error)})`)
  }
}

function sameDecorationColor(current: TextDecorationColor | null | PluginAPI["mixed"], wanted: TextDecorationColor): boolean {
  if (!current || typeof current === "symbol") return false
  if (current.value === "AUTO" || wanted.value === "AUTO") return current.value === wanted.value
  const a = current.value as SolidPaint
  const b = wanted.value as SolidPaint
  return (["r", "g", "b"] as const).every((k) => Math.abs(a.color[k] - b.color[k]) < 1e-3) &&
    Math.abs((a.opacity ?? 1) - (b.opacity ?? 1)) < 1e-3
}

function sameMeasure(current: TextDecorationOffset | TextDecorationThickness | null | PluginAPI["mixed"],
  wanted: TextDecorationOffset | TextDecorationThickness): boolean {
  if (!current || typeof current === "symbol" || current.unit !== wanted.unit) return false
  return current.unit === "AUTO" || Math.abs(current.value - (wanted as { value: number }).value) < 1e-3
}

// A nested instance set as the page has it: its variant, then its texts,
// booleans and icons (by property name), and the parts it leaves out.
function setNested(held: InstanceNode, inner: NestedSpec, ctx: Context, label: string) {
  const keyOf = (name: string) => Object.keys(held.componentProperties).find((k) => k.split("#")[0] === name)
  try {
    if (inner.props && Object.keys(inner.props).length > 0) held.setProperties(inner.props)
  } catch (error) {
    ctx.report.warnings.push(`${label}: variant not set (${message(error)})`)
  }
  for (const [name, value] of [...Object.entries(inner.texts || {}), ...Object.entries(inner.toggles || {})]) {
    const key = keyOf(name)
    if (key) held.setProperties({ [key]: value })
  }
  for (const [name, icon] of Object.entries(inner.swaps || {})) {
    const main = ctx.icons.get(icon)
    const key = keyOf(name)
    if (main && key) held.setProperties({ [key]: main.id })
    else ctx.report.warnings.push(`${label}: no ${icon} to swap into ${name}`)
  }
  for (const name of inner.hidden || []) {
    const layer = held.findOne((n) => n.name === name)
    if (layer) layer.visible = false
  }
}

async function buildInstance(spec: InstanceSpec, parent: Parent, ctx: Context, path: string): Promise<SceneNode> {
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
  // An instance takes each bound paint at its variable's alpha, not its main's opacity (a badge's
  // success at 10% comes out solid): give it the main's back.
  matchMainOpacity(instance, main)
  for (const [name, value] of Object.entries(spec.texts || {})) {
    const key = Object.keys(instance.componentProperties).find((k) => k.split("#")[0] === name)
    if (key) instance.setProperties({ [key]: value })
  }
  alignLines(instance, main, spec.align)
  // A layer the page shows (a button's leading icon), by its component's boolean.
  for (const [name, value] of Object.entries(spec.toggles || {})) {
    const key = Object.keys(instance.componentProperties).find((k) => k.split("#")[0] === name)
    if (key) instance.setProperties({ [key]: value })
    else ctx.report.warnings.push(`${spec.name}: no ${name} to turn on`)
  }
  // A swappable icon takes the page's (a button's leading icon).
  for (const [name, icon] of Object.entries(spec.swaps || {})) {
    const main = ctx.icons.get(icon)
    const key = Object.keys(instance.componentProperties).find((k) => k.split("#")[0] === name)
    if (main && key) instance.setProperties({ [key]: main.id })
    else ctx.report.warnings.push(`${spec.name}: no ${icon} to swap into ${name}`)
  }
  // A screen's instance: the page leaves some parts out, and fills its slots.
  for (const name of spec.hidden || []) {
    const layer = instance.findOne((n) => n.name === name)
    if (layer) layer.visible = false
  }
  // A component it holds (a menu's trigger Button) takes the page's variant and content.
  for (const [name, inner] of Object.entries(spec.nested || {})) {
    const held = instance.findOne((n) => n.type === "INSTANCE" && n.name === name) as InstanceNode | null
    if (!held) {
      ctx.report.warnings.push(`${spec.name}: no ${name} inside to set`)
      continue
    }
    setNested(held, inner, ctx, `${spec.name} › ${name}`)
    // What it shows of its own (an account menu's trigger, its avatar).
    const heldMain = inner.at ? await held.getMainComponentAsync() : null
    if (heldMain) await applyAt(held, heldMain, { name: `${spec.name} › ${name}`, at: inner.at } as InstanceSpec, ctx)
  }
  await applyAt(instance, main, spec, ctx)
  // A slot the page leaves empty hugs nothing, so its column or row collapses.
  for (const name of spec.empty || []) {
    const slot = instance.findOne((n) => n.type === "SLOT" && n.name === name) as FrameNode | null
    if (!slot) continue
    for (const child of [...slot.children]) child.remove()
    try {
      slot.layoutSizingHorizontal = "HUG"
      slot.layoutSizingVertical = "HUG"
    } catch (error) {
      ctx.report.warnings.push(`${spec.name}: ${name} does not collapse (${message(error)})`)
    }
  }
  for (const [name, nodes] of Object.entries(spec.slots || {})) {
    const slot = instance.findOne((n) => n.type === "SLOT" && n.name === name) as SlotNode | null
    if (!slot) {
      ctx.report.warnings.push(`${spec.name}: no ${name} slot to fill`)
      continue
    }
    for (const child of [...slot.children]) child.remove()
    const layout = slot.layoutMode === "NONE" ? { mode: "NONE", padding: { t: 0, r: 0, b: 0, l: 0 } } as Layout : undefined
    for (let i = 0; i < nodes.length; i++) await buildNode(nodes[i], slot, layout, ctx, `${path}/${name}/${i}`)
  }
  // The page restyles the component (a card on the primary surface): the instance overrides its look.
  const look = spec.overrides
  if (look) {
    if (look.fills) setPaints(instance, "fills", look.fills, ctx)
    if (look.strokes) setPaints(instance, "strokes", look.strokes, ctx)
    if (look.strokeWeights && typeof look.strokeWeights.t === "number") {
      instance.strokeTopWeight = look.strokeWeights.t
      instance.strokeRightWeight = look.strokeWeights.r
      instance.strokeBottomWeight = look.strokeWeights.b
      instance.strokeLeftWeight = look.strokeWeights.l
    }
    if (look.effects) instance.effects = figmaEffects(look.effects)
    if (look.radius) {
      instance.topLeftRadius = look.radius.tl
      instance.topRightRadius = look.radius.tr
      instance.bottomRightRadius = look.radius.br
      instance.bottomLeftRadius = look.radius.bl
      for (const [corner, name] of Object.entries(look.radiusVars || {})) bind(instance, RADIUS_FIELDS[corner], name, ctx)
    }
  }
  await setTextLooks(instance, spec, ctx)
  // A fixed size the page gave it (a card stretched to its grid row).
  if (spec.sizing && (spec.sizing.h === "FIXED" || spec.sizing.v === "FIXED")) {
    instance.resize(spec.sizing.h === "FIXED" ? spec.w : instance.width, spec.sizing.v === "FIXED" ? spec.h : instance.height)
  }
  for (const name of spec.grow || []) {
    const slot = instance.findOne((n) => n.type === "SLOT" && n.name === name) as FrameNode | null
    try {
      if (slot) slot.layoutSizingVertical = "FILL"
    } catch (error) {
      ctx.report.warnings.push(`${spec.name}: ${name} does not grow here (${message(error)})`)
    }
  }
  size(instance, spec.sizing, parent)
  holdHeight(instance, main, spec, parent)
  return instance
}

// An instance that hugs what it holds, held a little shorter or taller than its main so that the
// layer after it sits where Chrome draws it (a Fieldset's second row of Fields after a Field 71.5
// px tall, drawn from 178). It still hugs: a cap or a floor, as a text's. Without one it takes its
// main's. Both are let go before either is set, as a floor above a cap is refused.
function holdHeight(instance: InstanceNode, main: ComponentNode, spec: InstanceSpec, parent: Parent | null) {
  const held = !!parent && isAuto(parent) && instance.layoutSizingVertical === "HUG"
  const cap = held && spec.maxHeight ? spec.maxHeight : main.maxHeight
  const floor = held && spec.minHeight ? spec.minHeight : main.minHeight
  if (instance.maxHeight === cap && instance.minHeight === floor) return
  instance.maxHeight = null
  instance.minHeight = null
  if (cap) instance.maxHeight = cap
  if (floor) instance.minHeight = floor
}

// What an instance shows of its own (a table's pager: three pages, the second current), layer by
// layer. What an earlier build changed is put back first, from the main, so a plan that changes
// less leaves nothing behind; the changes made are kept on the instance for the next build.
async function applyAt(instance: InstanceNode, main: ComponentNode, spec: InstanceSpec, ctx: Context) {
  const now = JSON.stringify(spec.at || [])
  const before = instance.getSharedPluginData(NS, "at")
  if (before && before !== now) {
    for (const change of JSON.parse(before) as LayerOverride[]) {
      const layer = layerAt(instance, change.path)
      const original = layerAt(main, change.path)
      if (!layer || !original) continue
      if (change.visible !== undefined) layer.visible = original.visible
      if (change.nested && layer.type === "INSTANCE") layer.resetOverrides()
      if (layer.type === "TEXT" && original.type === "TEXT") {
        if (change.characters !== undefined) layer.characters = original.characters
        if (change.fills) layer.fills = original.fills
      }
      if (change.image && layer.type === "FRAME" && original.type === "FRAME") {
        layer.fills = original.fills
        layer.topLeftRadius = original.topLeftRadius
        layer.topRightRadius = original.topRightRadius
        layer.bottomRightRadius = original.bottomRightRadius
        layer.bottomLeftRadius = original.bottomLeftRadius
      }
    }
  }
  for (const change of spec.at || []) {
    const layer = layerAt(instance, change.path)
    if (!layer || (change.name !== null && layer.name !== change.name)) {
      ctx.report.warnings.push(`${spec.name}: no ${change.name} at ${change.path.join("/")}`)
      continue
    }
    if (change.visible !== undefined) layer.visible = change.visible
    if (change.nested && layer.type === "INSTANCE") {
      setNested(layer, change.nested, ctx, `${spec.name} › ${change.name}`)
      await setTextLooks(layer, change.nested, ctx)
    }
    if (change.characters !== undefined && layer.type === "TEXT") layer.characters = change.characters
    if (change.fills && layer.type === "TEXT") setPaints(layer, "fills", change.fills, ctx)
    if (change.image && layer.type === "FRAME") {
      try {
        const image = figma.createImage(figma.base64Decode(change.image.data))
        layer.fills = [{ type: "IMAGE", imageHash: image.hash, scaleMode: change.image.scaleMode }]
        // The image takes the box's size: Figma keeps an instance layer at its main's size (resize,
        // minimum sizes and padding on a held instance's box were all ignored or erratic, measured).
        const corners = change.radius || { tl: 0, tr: 0, br: 0, bl: 0 }
        layer.topLeftRadius = corners.tl
        layer.topRightRadius = corners.tr
        layer.bottomRightRadius = corners.br
        layer.bottomLeftRadius = corners.bl
      } catch (error) {
        ctx.report.warnings.push(`${spec.name}: image not drawn in ${change.name} (${message(error)})`)
      }
    }
  }
  instance.setSharedPluginData(NS, "at", spec.at && spec.at.length > 0 ? now : "")
}

// Its text layers as the page sets them, by name: their color, and their type (a table's links
// underlined, a pager's labels in bold capitals).
async function setTextLooks(instance: InstanceNode, spec: { textFills?: InstanceSpec["textFills"]; textLooks?: InstanceSpec["textLooks"] },
  ctx: Context) {
  for (const [name, fills] of Object.entries(spec.textFills || {})) {
    for (const layer of instance.findAll((n) => n.type === "TEXT" && n.name === name)) setPaints(layer, "fills", fills, ctx)
  }
  for (const [name, look] of Object.entries(spec.textLooks || {})) {
    for (const layer of instance.findAll((n) => n.type === "TEXT" && n.name === name) as TextNode[]) {
      const style = look.style ? ctx.styles.get(look.style) : undefined
      if (style) await layer.setTextStyleIdAsync(style.id)
      if (look.case && layer.textCase !== look.case) layer.textCase = look.case
      if (look.decoration && layer.textDecoration !== look.decoration) layer.textDecoration = look.decoration
      if (look.underline && layer.textDecoration === "UNDERLINE") underline(layer, look.underline, ctx)
    }
  }
}

// A layer by its place under a main or an instance of it: child indexes from the root.
function layerAt(root: InstanceNode | ComponentNode, path: number[]): SceneNode | undefined {
  let node: SceneNode = root
  for (const index of path) {
    const next: SceneNode | undefined = "children" in node ? (node as FrameNode).children[index] : undefined
    if (!next) return undefined
    node = next
  }
  return node
}

// The lines an instance's root sets that hug their text (a button's label): a main that hugs them sets
// them left, as Chrome draws them; an instance stretched wider centres them as its layout does. With
// no alignment of its own, each takes its main's back.
function alignLines(instance: InstanceNode, main: ComponentNode, align: InstanceSpec["align"]) {
  instance.children.forEach((child, i) => {
    const own = main.children[i]
    if (child.type !== "TEXT" || !own || own.type !== "TEXT" || child.textAutoResize !== "WIDTH_AND_HEIGHT") return
    const want = align || own.textAlignHorizontal
    if (child.textAlignHorizontal !== want) child.textAlignHorizontal = want
  })
}

function matchMainOpacity(node: SceneNode, main: SceneNode) {
  for (const field of ["fills", "strokes"] as const) {
    const mine = (node as GeometryMixin)[field]
    const theirs = (main as GeometryMixin)[field]
    if (!Array.isArray(mine) || !Array.isArray(theirs) || mine.length !== theirs.length) continue
    const paints = mine as FigmaPaint[]
    const wanted = theirs as FigmaPaint[]
    // Only a paint bound to its main's variable: a look a page gives the instance (a card on the
    // primary surface) is its own.
    const off = (paint: FigmaPaint, i: number) =>
      sameVariable(paint, wanted[i]) && (paint.opacity ?? 1) !== (wanted[i].opacity ?? 1)
    if (!paints.some(off)) continue
    const next = paints.map((paint, i) => (off(paint, i) ? { ...paint, opacity: wanted[i].opacity ?? 1 } : paint))
    ;(node as GeometryMixin)[field] = next
    ;(node as GeometryMixin)[field] = next
  }
  if (node.type === "SLOT" || !("children" in node) || !("children" in main)) return
  const kids = (main as FrameNode).children
  ;(node as FrameNode).children.forEach((child, i) => {
    if (kids[i] && kids[i].type === child.type) matchMainOpacity(child, kids[i])
  })
}

// Whether two paints are the same variable's solid color.
function sameVariable(paint: FigmaPaint, wanted: FigmaPaint | undefined): boolean {
  if (!wanted || paint.type !== "SOLID" || wanted.type !== "SOLID") return false
  const id = paint.boundVariables?.color?.id
  return !!id && id === wanted.boundVariables?.color?.id
}

// A component an earlier slice built, found on the Poetry page by its plan
// id; in a set, the variant whose name carries every prop asked for.
function existingMain(spec: InstanceSpec, ctx: Context): ComponentNode | undefined {
  const node = ctx.page.children.find((n) => n.getSharedPluginData(NS, "id") === spec.component)
  if (!node) return undefined
  if (node.type === "COMPONENT") return node
  if (node.type !== "COMPONENT_SET") return undefined
  const wanted = Object.entries(spec.props).map(([axis, value]) => `${axis}=${value}`)
  const matches = node.children.filter((child) => {
    const parts = child.name.split(", ")
    return wanted.every((pair) => parts.includes(pair))
  })
  // The page's style values; every other axis at rest.
  const match = matches.find((child) => child.name.split(", ").every((pair) =>
    wanted.includes(pair) || /=(default|false)$/.test(pair))) || matches[0]
  return (match || node.defaultVariant) as ComponentNode
}

// --- screens -------------------------------------------------------------------

// A screen is rebuilt on each apply: it is a capture of a page, and its
// instances reach the library's components on the Poetry page by plan id.
async function applyScreen(screen: PlanScreen, ctx: Context) {
  let page = figma.root.children.find((p) => p.getSharedPluginData(NS, "id") === "page/screens")
  if (!page) {
    page = figma.createPage()
    page.name = "Screens"
    page.setSharedPluginData(NS, "id", "page/screens")
  }
  await page.loadAsync()
  const old = page.children.find((n) => n.getSharedPluginData(NS, "id") === screen.id)
  const place = old ? { x: old.x, y: old.y } : {
    x: page.children.reduce((right, n) => Math.max(right, n.x + n.width + 160), 0), y: 0 }
  if (old) old.remove()
  const frame = figma.createFrame()
  page.appendChild(frame)
  frame.setSharedPluginData(NS, "id", screen.id)
  styleFrame(frame, screen.tree, ctx)
  frame.name = screen.name
  const kids = screen.tree.children || []
  for (let i = 0; i < kids.length; i++) await buildNode(kids[i], frame, screen.tree.layout, ctx, String(i))
  placeGrid(frame, screen.tree, ctx)
  size(frame, screen.tree.sizing, null)
  frame.x = place.x
  frame.y = place.y
  old ? ctx.report.updated++ : ctx.report.created++
}

// Every screen as a PNG at 2x, for parity with the page Chrome drew.
// The screens on the Screens page, by plan id ("screen/pricing@1440").
export async function screenIds(): Promise<string[]> {
  const page = figma.root.children.find((p) => p.getSharedPluginData(NS, "id") === "page/screens")
  if (!page) return []
  await page.loadAsync()
  return page.children.map((node) => node.getSharedPluginData(NS, "id")).filter((id) => id.startsWith("screen/"))
}

// Each screen as a PNG at 2x; only the ones named when a list is given (a page of
// an app can take minutes on its own, so the command line sends one at a time).
export async function exportScreens(only?: string[]): Promise<{ images: { name: string; png: string }[] }> {
  const page = figma.root.children.find((p) => p.getSharedPluginData(NS, "id") === "page/screens")
  if (!page) return { images: [] }
  await page.loadAsync()
  const images = []
  for (const node of page.children) {
    const id = node.getSharedPluginData(NS, "id")
    if (!id.startsWith("screen/") || (only && !only.includes(id))) continue
    const bytes = await (node as FrameNode).exportAsync({ format: "PNG", constraint: { type: "SCALE", value: 2 } })
    images.push({ name: `${id.slice("screen/".length).replace(/@.*/, "")}.png`, png: figma.base64Encode(bytes) })
  }
  return { images }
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

function figmaEffects(effects: Effect[] | undefined): Effect2[] {
  return (effects || []).map((e) => e.type === "DROP_SHADOW"
    ? { type: "DROP_SHADOW", color: e.color, offset: { x: e.x, y: e.y }, radius: e.blur, spread: e.spread,
        visible: true, blendMode: "NORMAL", showShadowBehindNode: false } as DropShadowEffect
    : { type: "INNER_SHADOW", color: e.color, offset: { x: e.x, y: e.y }, radius: e.blur, spread: e.spread,
        visible: true, blendMode: "NORMAL" } as InnerShadowEffect)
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

const RADIUS_FIELDS: Record<string, VariableBindableNodeField> = { tl: "topLeftRadius", tr: "topRightRadius",
  br: "bottomRightRadius", bl: "bottomLeftRadius" }
const PADDING_FIELDS: Record<string, VariableBindableNodeField> = { t: "paddingTop", r: "paddingRight",
  b: "paddingBottom", l: "paddingLeft" }

// The variables a frame's plan binds, by field.
function plannedBindings(spec: FrameSpec): Set<string> {
  const fields = new Set<string>()
  if (spec.radius) for (const corner of Object.keys(spec.radiusVars || {})) fields.add(RADIUS_FIELDS[corner])
  const layout = spec.layout
  if (layout && (layout.mode === "HORIZONTAL" || layout.mode === "VERTICAL") && layout.gap && layout.gap.var) {
    fields.add("itemSpacing")
  }
  if (layout && layout.mode === "GRID" && layout.grid) {
    if (layout.grid.columnGap.var) fields.add("gridColumnGap")
    if (layout.grid.rowGap.var) fields.add("gridRowGap")
  }
  if (layout) for (const side of Object.keys(layout.padding.vars || {})) fields.add(PADDING_FIELDS[side])
  if (spec.vars && spec.vars.w) fields.add("width")
  if (spec.vars && spec.vars.h) fields.add("height")
  return fields
}

// A kept layer keeps every variable an earlier plan bound (a button's
// corners kept a radius its theme no longer has): each field the plan no
// longer binds lets go first, and then takes the plan's value.
function release(frame: FrameNode | ComponentNode | SlotNode, spec: FrameSpec, ctx: Context) {
  const bound = (frame.boundVariables || {}) as Record<string, unknown>
  const keep = plannedBindings(spec)
  const fields = [...Object.values(RADIUS_FIELDS), ...Object.values(PADDING_FIELDS), "itemSpacing", "gridColumnGap",
    "gridRowGap", "width", "height"] as VariableBindableNodeField[]
  for (const field of fields) {
    if (!bound[field] || keep.has(field)) continue
    try {
      frame.setBoundVariable(field, null)
    } catch (error) {
      ctx.report.warnings.push(`${frame.name}: ${field} not released (${message(error)})`)
    }
  }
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

export function variantNodes(page: PageNode): ComponentNode[] {
  return page.findAll((n) => n.type === "COMPONENT" && n.getSharedPluginData(NS, "variant") !== "") as ComponentNode[]
}

// Every built variant as a PNG at 2x (only one component's, when named), for the parity check.
export async function exportVariants(only?: string) {
  const page = await poetryPage(false)
  const images: { name: string; png: string; w: number; h: number }[] = []
  const errors: string[] = []
  for (const node of variantNodes(page)) {
    const id = node.getSharedPluginData(NS, "variant")
    const [component, key] = id.split("#")
    if (only && component !== only) continue
    try {
      // An open variant is compared by its panel, as Chrome's picture of it is.
      const overlay = node.findOne((n) => n.getSharedPluginData(NS, "overlay") === "1")
      const bytes = await (overlay || node).exportAsync({ format: "PNG", constraint: { type: "SCALE", value: 2 },
        useAbsoluteBounds: true })
      images.push({ name: pngName(component, key), png: figma.base64Encode(bytes), w: node.width, h: node.height })
    } catch (error) {
      errors.push(`${id}: ${message(error)}`)
    }
  }
  return { images, errors }
}

// The plan ids of the components built on the Poetry page.
export async function componentIds(): Promise<string[]> {
  const page = await poetryPage(false)
  return page.children.map((n) => n.getSharedPluginData(NS, "id")).filter((id) => id !== "" && !id.startsWith("frame/") && !id.startsWith("icon/"))
}
