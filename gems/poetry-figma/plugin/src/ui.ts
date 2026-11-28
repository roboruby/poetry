// The plugin's UI: the only part that can reach the network, so it is
// the bridge client. It polls the Poetry bridge on this machine for
// commands, fetches a plan when a command names one, hands each command
// to the main thread, and posts the main thread's answer back.
//
// Every request has a time limit, and every attempt and error is shown in
// the window, so a stuck connection is visible and retried instead of
// waiting forever.

const BRIDGE = "http://localhost:4141"
const state = document.getElementById("state") as HTMLElement
const log = document.getElementById("log") as HTMLElement
const button = document.getElementById("reconnect") as HTMLButtonElement
const waiting = new Map<string, (result: unknown) => void>()
let attempts = 0
let current: AbortController | null = null

function say(line: string) {
  log.textContent = `${new Date().toLocaleTimeString()} ${line}\n${log.textContent || ""}`.slice(0, 6000)
}

function show(text: string, on: boolean) {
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
  for (;;) {
    attempts++
    show(`Polling the Poetry bridge at ${BRIDGE} (attempt ${attempts})...`, false)
    try {
      const response = await request(`${BRIDGE}/poll`, {}, 25)
      show(`Connected to the Poetry bridge at ${BRIDGE}`, true)
      if (response.status === 200) await handle(await response.json())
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

say("started")
loop()
