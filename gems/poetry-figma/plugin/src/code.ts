// The Poetry plugin's main thread. It does what the UI relays from the
// bridge (poetry-figma bridge, on this machine) and answers with a result:
//
//   status   the file, its Poetry page and what is on it
//   apply    reconcile the file to a build plan (see apply.ts)
//   export   every built variant as a PNG at 2x, for the parity check
//   read     the file's Poetry objects and their hashes, as a snapshot
//   eval     Plugin API code an agent sends (the agent-built route)
//   review   what a designer changed since Poetry last built the file (see review.ts)
//   selection  the selected frame as the ERB writer reads it, with its plan (see export.ts)
//
// The window's own Review panel asks for the same review directly.

import { apply, exportVariants, message, type Options, poetryPage, variantNodes } from "./apply"
import { review } from "./review"
import { read as readDesign } from "./read"
import { erbPlan, type ErbRecord } from "./export"
import { pngName } from "./names"
import { loadPages } from "./pages"
import type { Plan } from "./plan"

const NS = "poetry"

figma.showUI(__html__, { width: 400, height: 660, title: "Poetry" })

// The library this file is marked with, which the window polls the bridge
// with: the plugin can be open in many files at once, and a command that
// names a file goes to that file's plugin. Sent again after every command,
// since applying a plan marks a new file.
function announce() {
  figma.ui.postMessage({ type: "file", library: figma.root.getSharedPluginData(NS, "library") })
}

figma.ui.onmessage = async (msg: { type: string; id: string; op: string; payload: any }) => {
  if (msg.type === "hello") return announce()
  if (msg.type === "review") {
    try {
      figma.ui.postMessage({ type: "reviewed", id: msg.id, result: { ok: true, ...(await review()) } })
    } catch (error) {
      figma.ui.postMessage({ type: "reviewed", id: msg.id, result: { ok: false, error: message(error) } })
    }
    return
  }
  if (msg.type !== "command") return
  try {
    const result = await run(msg.op, msg.payload || {})
    announce()
    figma.ui.postMessage({ type: "result", id: msg.id, result: { ok: true, ...result } })
  } catch (error) {
    const stack = error instanceof Error && error.stack ? error.stack : ""
    announce()
    figma.ui.postMessage({ type: "result", id: msg.id, result: { ok: false, error: message(error), stack } })
  }
}

async function run(op: string, payload: { plan?: Plan; options?: Options }): Promise<Record<string, unknown>> {
  switch (op) {
    case "status":
      return status()
    case "apply": {
      if (!payload.plan) throw new Error("apply needs a plan")
      const report = await apply(payload.plan, payload.options || {})
      figma.notify(`Poetry: ${report.created} created, ${report.updated} updated, ${report.unchanged} unchanged`)
      return { report, plan: payload.plan.hash }
    }
    case "export":
      return exportVariants()
    case "read":
      return read()
    case "review": {
      // Asked for through the bridge, the review also refreshes the window's panel.
      const result = await review()
      figma.ui.postMessage({ type: "reviewed", id: "bridge", result: { ok: true, ...result } })
      return result as unknown as Record<string, unknown>
    }
    case "eval":
      return evaluate(String((payload as { code?: string }).code || ""))
    case "selection":
      return selection()
    default:
      throw new Error(`no such command: ${op}`)
  }
}

// Export selection: the selected frame as the ERB writer reads it, and the plan it is written against, made of
// what each apply left on its components and of the file's text styles (export.ts). The panel runs the writer.
async function selection() {
  const { root, name } = await readDesign()
  // The library's page, found without turning to it: the designer stays where the selection is.
  await loadPages()
  const page = figma.root.children.find((candidate) => candidate.getSharedPluginData(NS, "id") === "page/library")
  if (page) await page.loadAsync()
  const components: { id: string; name: string; record: ErbRecord }[] = []
  for (const node of page ? page.children : []) {
    const id = node.getSharedPluginData(NS, "id")
    const record = node.getSharedPluginData(NS, "erb")
    if (id && record) components.push({ id, name: node.name, record: JSON.parse(record) })
  }
  const styles = (await figma.getLocalTextStylesAsync()).map((style) => ({
    name: style.name, size: style.fontSize,
    lineHeight: style.lineHeight.unit === "PIXELS" ? style.lineHeight.value : null
  }))
  return { name, snapshot: { root }, plan: erbPlan(components, styles), components: components.length }
}

// The agent-built route: Plugin API code an agent sends through the bridge,
// run in this file as an async function body with figma in scope. Only the
// bridge on this machine can send it, and only while this window is open.
async function evaluate(code: string) {
  if (!code) throw new Error("eval needs code")
  const run = new Function("figma", `return (async () => {\n${code}\n})()`)
  const value = await run(figma)
  return { value: value === undefined ? null : JSON.parse(JSON.stringify(value)) }
}

async function status() {
  await loadPages()
  const page = figma.root.children.find((p) => p.getSharedPluginData(NS, "id") === "page/library")
  return {
    file: figma.root.name,
    page: figma.currentPage.name,
    poetryPage: !!page,
    collections: (await figma.variables.getLocalVariableCollectionsAsync()).map((c) => ({ name: c.name,
      modes: c.modes.map((m) => m.name), variables: c.variableIds.length })),
    textStyles: (await figma.getLocalTextStylesAsync()).length
  }
}

async function read() {
  const page = await poetryPage(false)
  const variants = variantNodes(page).map((node) => ({
    id: node.getSharedPluginData(NS, "variant"), hash: node.getSharedPluginData(NS, "hash"), key: node.key,
    w: Math.round(node.width * 100) / 100, h: Math.round(node.height * 100) / 100
  }))
  const sets = page.children.filter((n) => n.getSharedPluginData(NS, "id") !== "").map((n) => ({
    id: n.getSharedPluginData(NS, "id"), type: n.type, name: n.name,
    properties: n.type === "COMPONENT_SET" || n.type === "COMPONENT"
      ? Object.entries((n as ComponentSetNode).componentPropertyDefinitions).map(([k, d]) => `${k}:${d.type}`) : []
  }))
  return { variants, sets }
}
