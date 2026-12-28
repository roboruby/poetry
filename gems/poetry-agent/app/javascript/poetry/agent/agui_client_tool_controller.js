import { Controller } from "@hotwired/stimulus"
import { executeRegisteredTool } from "@poetry/agent/webmcp_controller"

// The calls this browser page has answered, run or declined, by what they
// ask for. Kept beside the elements, for an element does not last: a live
// update writes the server's attributes over it or puts another in its
// place, and a visit renders the page anew, all of them for a call that
// may be answered already. It goes when the browser loads a page in full.
const answered = new Set()

// One text for a value, whatever order an object's keys come in.
const written = (value) => JSON.stringify(value, (key, part) =>
  part && typeof part === "object" && !Array.isArray(part)
    ? Object.fromEntries(Object.keys(part).sort().map((name) => [name, part[name]]))
    : part)

// What makes a call the one it is: its id, its tool and its arguments.
const identityOf = ({ toolCallId, name, args }) => written([toolCallId, name, args ?? {}])

/**
 * The AG-UI client-tool bridge: the relay appends one of these per tool
 * call the agent made to a FRONTEND tool - a component tool the page
 * declared - and this controller executes it through the registrar (the
 * same dispatch a WebMCP call takes, so it works in every browser,
 * modelContext or not), then POSTs the result to the continue URL. The
 * server folds the tool message into the transcript and answers with the
 * next run's streams, which Turbo renders. A tool declared to ask first
 * renders the host's approval prompt inside the element and waits: its
 * approve action runs the call, its deny action answers it as declined
 * without running it, and either answer hides the prompt.
 *
 * One call, one answer: a live update that repeats an answered call, an
 * element put back and a page left and come back to all leave it
 * answered. A call is its id, its tool and its arguments, so one whose
 * arguments the server changed after the answer is another call: it asks
 * where it asks, and runs once where it does not. An id is one call's,
 * as the protocol has it: a conversation begun again names its calls
 * anew.
 */
export default class extends Controller {
  static values = {
    // The pending tool call: its id, name and arguments.
    call: Object,
    // Where the tool result is posted.
    url: String,
    // Whether the call has already been answered (written here for the page to
    // read; rendered true by a server that has the answer, the call stays inert).
    done: Boolean,
    // Whether the call waits for the user's approve or deny before anything runs.
    confirm: Boolean
  }

  static events = ["poetry:agui:client-tool-executed", "poetry:agui:client-tool-declined"]

  /**
   * Runs the pending client tool once, unless it waits for the user or
   * has its answer already.
   *
   * @returns {Promise<void>}
   */
  async connect() {
    await take(this)
  }

  /**
   * Takes another call where a live update gave the element one.
   *
   * @returns {Promise<void>}
   */
  async callValueChanged() {
    if (this.identity && this.identity !== identityOf(this.callValue)) await take(this)
  }

  /**
   * Marks the call as answered again where a live update that repeats it
   * wrote the server's attributes over the mark.
   */
  doneValueChanged() {
    if (this.identity && !this.doneValue && isAnswered(this)) putAway(this)
  }

  /**
   * Runs the call the user approved.
   *
   * @returns {Promise<void>}
   */
  async approve() {
    if (!isAsking(this)) return take(this)
    await run(this)
  }

  /**
   * Answers the call as declined: the tool never runs, and the agent is told so.
   *
   * @returns {Promise<void>}
   */
  async deny() {
    if (!isAsking(this)) return take(this)

    const { toolCallId, name } = this.callValue
    const url = this.urlValue
    answer(this)
    const body = { toolCallId, name, declined: true }
    this.dispatch("client-tool-declined", { prefix: "poetry:agui", detail: { ...body } })
    await post(url, body)
  }
}

// Takes the call the element holds: one with its answer is put away, one
// that asks nothing runs, and one that asks waits for the user.
const take = async (bridge) => {
  const before = bridge.identity
  bridge.identity = identityOf(bridge.callValue)
  if (bridge.doneValue) answered.add(bridge.identity)
  if (isAnswered(bridge)) return putAway(bridge)
  if (!bridge.confirmValue) return run(bridge)
  // The prompt was put away for the answer to the call before.
  if (answered.has(before)) bridge.element.hidden = false
}

// Whether the call the element holds now has its answer.
const isAnswered = (bridge) => answered.has(identityOf(bridge.callValue))

// Whether an answer now is for the call the prompt asked about: it has
// none yet, and no update has put another in its place since.
const isAsking = (bridge) => bridge.identity === identityOf(bridge.callValue) && !isAnswered(bridge)

// Takes the call's one answer.
const answer = (bridge) => {
  answered.add(identityOf(bridge.callValue))
  putAway(bridge)
}

// Shows an answered call as one: marked, its prompt out of sight.
const putAway = (bridge) => {
  bridge.doneValue = true
  bridge.element.hidden = true
}

// Executes the bridge's call through the registrar, once, and posts what it
// answered (its content, and its error when it failed) where the call said,
// which a live update may have changed by then.
const run = async (bridge) => {
  const { toolCallId, name, args } = bridge.callValue
  const url = bridge.urlValue
  answer(bridge)

  let content
  let error
  try {
    content = await executeRegisteredTool(bridge.application, name, args ?? {})
  } catch (failure) {
    error = failure?.message ?? String(failure)
  }
  if (typeof content === "string" && content.startsWith("Error:")) error = content
  const text = typeof content === "string" ? content : JSON.stringify(content ?? null)

  const body = { toolCallId, name, content: text }
  if (error) body.error = error
  bridge.dispatch("client-tool-executed", { prefix: "poetry:agui", detail: { ...body } })
  await post(url, body)
}

// Posts an answer to a call's continue URL and renders the Turbo Streams
// the response carries.
const post = async (url, body) => {
  const response = await fetch(url, {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      Accept: "text/vnd.turbo-stream.html, text/html",
      "X-CSRF-Token": document.querySelector('meta[name="csrf-token"]')?.content ?? ""
    },
    body: JSON.stringify(body)
  })
  const streams = await response.text()
  const type = response.headers.get("content-type") || ""
  if (response.ok && type.includes("text/vnd.turbo-stream.html")) globalThis.Turbo?.renderStreamMessage?.(streams)
}
