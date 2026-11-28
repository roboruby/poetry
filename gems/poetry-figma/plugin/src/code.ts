// The Poetry plugin's main thread. It does what the UI relays from the
// bridge (poetry-figma bridge, on this machine) and answers with a result:
//
//   status   the file, its Poetry page and what is on it
//   apply    reconcile the file to a build plan (see apply.ts)
//   export   every built variant as a PNG at 2x, for the parity check
//   read     the file's Poetry objects and their hashes, as a snapshot
//   eval     Plugin API code an agent sends (the agent-built route)

import { apply, message, poetryPage } from "./apply"
import { pngName } from "./names"
import type { Plan } from "./plan"

const NS = "poetry"

figma.showUI(__html__, { width: 380, height: 260, title: "Poetry" })

figma.ui.onmessage = async (msg: { type: string; id: string; op: string; payload: any }) => {
  if (msg.type !== "command") return
  try {
    const result = await run(msg.op, msg.payload || {})
    figma.ui.postMessage({ type: "result", id: msg.id, result: { ok: true, ...result } })
  } catch (error) {
    const stack = error instanceof Error && error.stack ? error.stack : ""
    figma.ui.postMessage({ type: "result", id: msg.id, result: { ok: false, error: message(error), stack } })
  }
}

async function run(op: string, payload: { plan?: Plan }): Promise<Record<string, unknown>> {
  switch (op) {
    case "status":
      return status()
    case "apply": {
      if (!payload.plan) throw new Error("apply needs a plan")
      const report = await apply(payload.plan)
      figma.notify(`Poetry: ${report.created} created, ${report.updated} updated, ${report.unchanged} unchanged`)
      return { report, plan: payload.plan.hash }
    }
    case "export":
      return exportVariants()
    case "read":
      return read()
    case "eval":
      return evaluate(String((payload as { code?: string }).code || ""))
    default:
      throw new Error(`no such command: ${op}`)
  }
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
  await figma.loadAllPagesAsync()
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

function variantNodes(page: PageNode): ComponentNode[] {
  return page.findAll((n) => n.type === "COMPONENT" && n.getSharedPluginData(NS, "variant") !== "") as ComponentNode[]
}

async function exportVariants() {
  const page = await poetryPage(false)
  const images: { name: string; png: string; w: number; h: number }[] = []
  const errors: string[] = []
  for (const node of variantNodes(page)) {
    const id = node.getSharedPluginData(NS, "variant")
    const [component, key] = id.split("#")
    try {
      const bytes = await node.exportAsync({ format: "PNG", constraint: { type: "SCALE", value: 2 },
        useAbsoluteBounds: true })
      images.push({ name: pngName(component, key), png: figma.base64Encode(bytes), w: node.width, h: node.height })
    } catch (error) {
      errors.push(`${id}: ${message(error)}`)
    }
  }
  return { images, errors }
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
