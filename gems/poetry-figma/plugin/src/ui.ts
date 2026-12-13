// The plugin's UI: the only part that can reach the network, so it is
// the bridge client. It polls the Poetry bridge on this machine for
// commands, fetches a plan when a command names one, hands each command
// to the main thread, and posts the main thread's answer back.
//
// Every request has a time limit, and every attempt and error is shown in
// the window, so a stuck connection is visible and retried instead of
// waiting forever.
//
// It is also the designer's Review panel: it asks the main thread what
// changed since Poetry last built the file, shows it, and hands the review
// to the developer, through the bridge when one is running or as a file
// copied to the clipboard.
//
// And it is the designer's way in (Matt's "Designer's way in", 2026-12-12): Sync library and Import screen
// apply a plan the developer shared as a file or that their bridge has, and Export selection writes the
// selected frame as ERB with Poetry's own Ruby writer, run here as WebAssembly (export.ts).

import { DefaultRubyVM } from "@ruby/wasm-wasi/dist/browser"
import { RUNTIME, toRuby } from "./export"

// lib/poetry/figma/erb.rb, built in (build.mjs).
declare const POETRY_ERB_WRITER: string

const BRIDGE = "http://localhost:4141"
const state = document.getElementById("state") as HTMLElement
const log = document.getElementById("log") as HTMLElement
const button = document.getElementById("reconnect") as HTMLButtonElement
const waiting = new Map<string, (result: unknown) => void>()
const checkButton = document.getElementById("check") as HTMLButtonElement
const sendButton = document.getElementById("send") as HTMLButtonElement
const copyButton = document.getElementById("copy") as HTMLButtonElement
const results = document.getElementById("results") as HTMLElement
const when = document.getElementById("when") as HTMLElement
const sent = document.getElementById("sent") as HTMLElement
let reviewed: { library: string; file: unknown } | null = null
let attempts = 0
let connected = false
let current: AbortController | null = null
// This window's own id, and the library its file is marked with (the main
// thread tells it): the bridge hands a command that names a file to that
// file's plugin, so the plugin can be open in many files at once.
const plugin = Math.random().toString(36).slice(2, 10)
let library = ""
let told: () => void = () => {}
const toldOnce = new Promise<void>((resolve) => { told = resolve })

function say(line: string) {
  log.textContent = `${new Date().toLocaleTimeString()} ${line}\n${log.textContent || ""}`.slice(0, 6000)
}

function show(text: string, on: boolean) {
  if (on && !connected) void listPlans()
  connected = on
  sendButton.disabled = !on || !reviewed
  state.className = on ? "on" : "off"
  state.textContent = text
}

async function request(url: string, init: RequestInit = {}, seconds = 30): Promise<Response> {
  const controller = new AbortController()
  current = controller
  const timer = setTimeout(() => controller.abort(), seconds * 1000)
  try {
    return await fetch(url, { ...init, signal: controller.signal, cache: "no-store" })
  } finally {
    clearTimeout(timer)
    if (current === controller) current = null
  }
}

window.onmessage = (event: MessageEvent) => {
  const msg = event.data && event.data.pluginMessage
  if (msg && msg.type === "file") {
    library = msg.library || ""
    told()
    return
  }
  if (msg && msg.type === "reviewed") return showReview(msg.result)
  if (!msg || msg.type !== "result") return
  const resolve = waiting.get(msg.id)
  if (resolve) {
    waiting.delete(msg.id)
    resolve(msg.result)
  }
}

function toMain(id: string, op: string, payload: unknown): Promise<unknown> {
  return new Promise((resolve) => {
    waiting.set(id, resolve)
    parent.postMessage({ pluginMessage: { type: "command", id, op, payload } }, "*")
  })
}

async function handle(command: { id: string; op: string; payload: any }) {
  say(`${command.op} ...`)
  // Asked through the bridge for the selection as ERB, the panel writes it as its Export button does.
  if (command.op === "erb-selection") {
    const answer = await exportSelection().then((done) => ({ ok: true, ...done }),
      (error) => ({ ok: false, error: error instanceof Error ? error.message : String(error) }))
    await request(`${BRIDGE}/result/${command.id}`, { method: "POST", body: JSON.stringify(answer),
      headers: { "Content-Type": "text/plain" } }, 60)
    say(answer.ok ? "erb-selection done" : `erb-selection failed: ${(answer as { error: string }).error}`)
    return
  }
  let payload = command.payload || {}
  if (typeof payload.plan === "string") {
    const response = await request(payload.plan, {}, 60)
    payload = { ...payload, plan: await response.json() }
  }
  const result: any = await toMain(command.id, command.op, payload)
  await request(`${BRIDGE}/result/${command.id}`, { method: "POST", body: JSON.stringify(result),
    headers: { "Content-Type": "text/plain" } }, 60)
  say(result && result.ok === false ? `${command.op} failed: ${result.error}` : `${command.op} done`)
}

async function loop() {
  // The first poll waits to know its file, so a command meant for another file never reaches it.
  parent.postMessage({ pluginMessage: { type: "hello" } }, "*")
  await Promise.race([toldOnce, new Promise((resolve) => setTimeout(resolve, 3000))])
  for (;;) {
    attempts++
    // A poll in progress changes nothing: only an answer or a failure says whether the bridge is there.
    if (!connected) show(`Polling the Poetry bridge at ${BRIDGE} (attempt ${attempts})...`, false)
    try {
      // Whether this file is the tab in front: Figma keeps only that one surely connected to its servers.
      const visible = document.visibilityState === "visible" ? 1 : 0
      const query = `file=${encodeURIComponent(library)}&plugin=${plugin}&visible=${visible}`
      const response = await request(`${BRIDGE}/poll?${query}`, {}, 25)
      show(`Connected to the Poetry bridge at ${BRIDGE}${library ? ` for ${library}` : ""}`, true)
      if (response.status === 200) {
        const answer = await response.json()
        // Another file has work: Figma's few connections to the bridge are left to it for a while.
        if (answer.wait) await new Promise((resolve) => setTimeout(resolve, answer.wait * 1000))
        else await handle(answer)
      }
    } catch (error) {
      const why = error instanceof Error ? `${error.name}: ${error.message}` : String(error)
      show(`No bridge at ${BRIDGE} (run: poetry-figma bridge)`, false)
      say(`attempt ${attempts}: ${why}`)
      await new Promise((resolve) => setTimeout(resolve, 2000))
    }
  }
}

button.onclick = () => {
  say("reconnect")
  if (current) current.abort()
}

// --- the review ---------------------------------------------------------------

interface Summary {
  library: string
  tokens: { name: string; mode: string; from: string; to: string; derived: boolean; alias?: string }[]
  strays: { name: string; collection: string }[]
  components: { component: string; variant: string; changes: string[] }[]
  contrast: { label: string; ratio: number; pass: boolean }[]
  restored: number
}

function element(tag: string, text = "", className = ""): HTMLElement {
  const node = document.createElement(tag)
  node.textContent = text
  if (className) node.className = className
  return node
}

function list(title: string, lines: [string, string?][]) {
  if (lines.length === 0) return
  results.append(element("h2", title))
  const ul = element("ul")
  for (const [text, className] of lines) ul.append(element("li", text, className || ""))
  results.append(ul)
}

function showReview(result: { ok: boolean; error?: string; summary?: Summary; file?: unknown }) {
  checkButton.disabled = false
  results.textContent = ""
  results.className = ""
  if (!result.ok || !result.summary) {
    results.append(element("div", `The review failed: ${result.error}`, "bad"))
    return
  }
  const summary = result.summary
  when.textContent = `checked ${new Date().toLocaleTimeString()}`
  const count = summary.tokens.length + summary.components.length + summary.strays.length
  reviewed = count > 0 ? { library: summary.library, file: result.file } : null
  sendButton.disabled = !reviewed || !connected
  copyButton.disabled = !reviewed
  sent.textContent = ""
  if (count === 0) {
    results.append(element("div", "No changes since Poetry last built this file.", "muted"))
    return
  }
  if (summary.restored > 0) {
    results.append(element("div", `Restored the opacity Figma dropped from ${summary.restored} fills and borders ` +
      "when a token changed.", "muted"))
  }
  const failing = summary.contrast.filter((entry) => !entry.pass)
  list("Text that no longer reads (WCAG AA needs 4.5:1)",
    failing.map((entry) => [`${entry.label}: ${entry.ratio}:1`, "bad"]))
  list(`Tokens (${summary.tokens.length})`, summary.tokens.map((token) => [
    `${token.name} (${token.mode}): ${token.from} → ${token.to}` +
      (token.alias ? `, now ${token.alias}` : "") +
      (token.derived ? ". Poetry derives this one: change the token it comes from instead" : ""),
    token.derived ? "muted" : ""]))
  const passing = summary.contrast.length - failing.length
  if (summary.contrast.length && passing === summary.contrast.length) {
    results.append(element("div", `All ${passing} text pairs these edits touch still read.`, "good"))
  }
  list(`Components (${summary.components.length})`, summary.components.flatMap((entry) =>
    entry.changes.map((change) => [`${entry.component} · ${entry.variant}: ${change}`] as [string])))
  list("New variables (not Poetry tokens)", summary.strays.map((stray) => [`${stray.name} in ${stray.collection}`]))
}

checkButton.onclick = () => {
  checkButton.disabled = true
  results.className = "muted"
  results.textContent = "Checking..."
  parent.postMessage({ pluginMessage: { type: "review", id: `review-${Date.now()}` } }, "*")
}

// Through the bridge: the developer's poetry-figma bridge saves the review in its directory.
sendButton.onclick = async () => {
  if (!reviewed) return
  sendButton.disabled = true
  try {
    const response = await request(`${BRIDGE}/review`, { method: "POST", body: JSON.stringify(reviewed.file),
      headers: { "Content-Type": "text/plain" } }, 60)
    const answer = await response.json()
    sent.className = answer.ok ? "good" : "bad"
    sent.textContent = answer.ok ? `Sent: the developer runs poetry-figma review ${answer.path}` : `Not sent: ${answer.error}`
  } catch (error) {
    sent.className = "bad"
    sent.textContent = `Not sent (${error instanceof Error ? error.message : String(error)}); copy the review instead.`
  } finally {
    sendButton.disabled = !connected
  }
}

// Without a bridge: the review as a file's text, for the developer to save and run.
copyButton.onclick = () => {
  if (!reviewed) return
  const text = JSON.stringify(reviewed.file, null, 2)
  const area = document.createElement("textarea")
  area.value = text
  document.body.append(area)
  area.select()
  const copied = document.execCommand("copy")
  area.remove()
  sent.className = copied ? "good" : "bad"
  sent.textContent = copied
    ? `Copied (${Math.round(text.length / 1024)} kB): save it as a .json file for the developer's poetry-figma review.`
    : "The clipboard refused the copy."
}

// --- the designer's way in ------------------------------------------------------

const byId = (id: string) => document.getElementById(id) as HTMLElement
const pick = byId("pick") as HTMLInputElement
const syncPlans = byId("sync-plans") as HTMLSelectElement
const screenPlans = byId("screen-plans") as HTMLSelectElement
const syncBridge = byId("sync-bridge") as HTMLButtonElement
const screenBridge = byId("screen-bridge") as HTMLButtonElement
const exportButton = byId("export") as HTMLButtonElement
const copyErbButton = byId("copy-erb") as HTMLButtonElement
const erbArea = byId("erb") as HTMLTextAreaElement

function tell(target: HTMLElement, text: string, className = "muted") {
  target.className = className
  target.textContent = text
}

// A plan file the designer picks: the developer's push or capture left it, and shared it.
function pickPlan(): Promise<any> {
  return new Promise((resolve, reject) => {
    pick.value = ""
    pick.onchange = async () => {
      const file = pick.files && pick.files[0]
      if (!file) return reject(new Error("no file was picked"))
      try {
        resolve(JSON.parse(await file.text()))
      } catch (error) {
        reject(new Error(`${file.name} is not a plan (${error instanceof Error ? error.message : error})`))
      }
    }
    pick.click()
  })
}

// A plan applied to this file, by the same applier the bridge's pushes use.
async function applyPlan(plan: any, kind: "library" | "screen", status: HTMLElement) {
  const screens = Array.isArray(plan && plan.screens) ? plan.screens.length : 0
  const components = Array.isArray(plan && plan.components) ? plan.components.length : 0
  if (!plan || plan.format !== 1) return tell(status, "That is not a Poetry plan.", "bad")
  if (kind === "library" && components === 0) return tell(status, "That plan holds no library: import it as a screen.", "bad")
  if (kind === "screen" && screens === 0) return tell(status, "That plan holds no screen: sync it as the library.", "bad")
  tell(status, kind === "library" ? `Syncing ${components} components...` : "Importing the screen...")
  const result: any = await toMain(`${kind}-${Date.now()}`, "apply", { plan })
  if (!result || result.ok === false) return tell(status, `Stopped: ${result ? result.error : "no answer"}`, "bad")
  const report = result.report
  const kept = [report.pending.length ? `${report.pending.length} of your edits kept, waiting for the developer` : "",
    report.conflicts.length ? `${report.conflicts.length} changed on both sides, yours kept` : ""].filter(Boolean)
  tell(status, `Done: ${report.created} created, ${report.updated} updated, ${report.unchanged} unchanged` +
    (kept.length ? `; ${kept.join("; ")}.` : "."), "good")
}

// The plans the developer's bridge has: its app's libraries and captured screens.
async function listPlans() {
  try {
    const response = await fetch(`${BRIDGE}/plans`, { cache: "no-store" })
    const answer = await response.json()
    fill(syncPlans, syncBridge, answer.plans || [], `${library.replace(/·/g, "-")}.plan.json`)
    fill(screenPlans, screenBridge, answer.screens || [], "")
  } catch {
    fill(syncPlans, syncBridge, [], "")
    fill(screenPlans, screenBridge, [], "")
  }
}

function fill(select: HTMLSelectElement, button: HTMLButtonElement, names: string[], preferred: string) {
  select.textContent = ""
  for (const name of names) {
    const option = document.createElement("option")
    option.value = name
    option.textContent = name.replace(/^screens\//, "").replace(/(\/plan)?\.plan\.json$|\/plan\.json$/, "")
    option.selected = name === preferred
    select.append(option)
  }
  select.disabled = names.length === 0
  button.disabled = names.length === 0
}

async function fromBridge(select: HTMLSelectElement, kind: "library" | "screen", status: HTMLElement) {
  try {
    const response = await fetch(`${BRIDGE}/files/${select.value}`, { cache: "no-store" })
    await applyPlan(await response.json(), kind, status)
  } catch (error) {
    tell(status, `The bridge did not answer: ${error instanceof Error ? error.message : error}`, "bad")
  }
}

byId("sync-file").onclick = () => pickPlan().then((plan) => applyPlan(plan, "library", byId("sync-status")),
  (error) => tell(byId("sync-status"), error.message, "bad"))
byId("screen-file").onclick = () => pickPlan().then((plan) => applyPlan(plan, "screen", byId("screen-status")),
  (error) => tell(byId("screen-status"), error.message, "bad"))
syncBridge.onclick = () => fromBridge(syncPlans, "library", byId("sync-status"))
screenBridge.onclick = () => fromBridge(screenPlans, "screen", byId("screen-status"))

// Ruby, loaded once, the first time a selection is exported: the runtime from the CDN, then the writer.
let ruby: Promise<any> | null = null

function loadRuby(): Promise<any> {
  if (!ruby) {
    ruby = (async () => {
      const response = await fetch(RUNTIME)
      if (!response.ok) throw new Error(`Ruby did not load (${response.status} from the CDN)`)
      const module = await WebAssembly.compile(await response.arrayBuffer())
      const { vm } = await DefaultRubyVM(module, { consolePrint: false })
      vm.eval(POETRY_ERB_WRITER)
      return vm
    })()
    // A load that failed is tried again on the next export.
    ruby.catch(() => { ruby = null })
  }
  return ruby
}

async function exportSelection(): Promise<{ name: string; erb: string; warnings: string[] }> {
  const selected: any = await toMain(`selection-${Date.now()}`, "selection", {})
  if (!selected || selected.ok === false) throw new Error(selected ? selected.error : "no answer")
  if (selected.components === 0) throw new Error("this file holds no Poetry library: sync it first")
  const vm = await loadRuby()
  vm.eval(`$poetry_erb = Poetry::Figma::Erb.new(${toRuby(selected.plan)})`)
  const erb = vm.eval(`$poetry_erb.render(${toRuby(selected.snapshot.root)})`).toString()
  const warnings = vm.eval(`$poetry_erb.warnings.join("\\n")`).toString().split("\n").filter(Boolean)
  return { name: selected.name, erb, warnings }
}

exportButton.onclick = async () => {
  const status = byId("export-status")
  exportButton.disabled = true
  tell(status, ruby ? "Writing..." : "Loading Ruby (the first time, a few MB)...")
  try {
    const { name, erb, warnings } = await exportSelection()
    erbArea.value = erb
    erbArea.hidden = false
    copyErbButton.disabled = false
    tell(status, `${name}: ${erb.trimEnd().split("\n").length} lines of ERB` +
      (warnings.length ? `. Check: ${warnings.join("; ")}` : "."), warnings.length ? "muted" : "good")
  } catch (error) {
    tell(status, error instanceof Error ? error.message : String(error), "bad")
  } finally {
    exportButton.disabled = false
  }
}

copyErbButton.onclick = () => {
  erbArea.select()
  const copied = document.execCommand("copy")
  tell(byId("export-status"), copied ? "Copied the ERB." : "The clipboard refused the copy.", copied ? "good" : "bad")
}

say("started")
loop()
