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

say("started")
loop()
