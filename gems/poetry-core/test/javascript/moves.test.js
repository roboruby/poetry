import { afterEach, beforeEach, describe, expect, it, vi } from "vitest"
import { Application, Controller } from "@hotwired/stimulus"
import { useMoves } from "@poetry/controllers/behaviors/moves"
import { hasScope, teardown } from "@poetry/controllers/helpers/scope"

// The moves behavior on rows that are not a list's: table rows in a
// tbody, with slots, labels and keys of their own. What this file proves
// is the seam - the behavior reads rows only through what the controller
// hands it - and each part of the saving half on that markup: one move at
// a time, a drag's move sent through the row's own form, the four
// answers, the status line, the announcement, and nothing left behind.

const ID = "moves-probe"
const MESSAGES = {
  before: "{label} is now before {other}.", after: "{label} is now after {other}.",
  first: "{label} is now first.", last: "{label} is now last.",
  unmoved: "{label} stayed.", failed: "{label} was refused."
}

const wait = (ms = 0) => new Promise((resolve) => setTimeout(resolve, ms))
const el = (id) => document.getElementById(id)
const polite = () => document.querySelector("[aria-live=polite]")?.textContent ?? ""
const announced = (text) => vi.waitFor(() => expect(polite()).toContain(text), { timeout: 2000 })

const names = (row) => row?.querySelector("th")?.textContent ?? ""
const ids = (row) => row?.getAttribute("data-id") ?? ""

let seen
// What a test hands the probe beyond the options every test uses.
let more

class ProbeController extends Controller {
  connect() {
    this.moves = useMoves(this, {
      row: "tr[data-id]", form: "form.move", field: "input.where",
      messages: () => MESSAGES,
      status: () => this.element.querySelector("caption"),
      label: names,
      find: (key) => this.element.querySelector(`tr[data-id="${key}"]`),
      arrived: (move, row) => {
        seen.arrived.push([move.to, move.key, row?.id ?? null])
        if (move.to === "first") return !row?.previousElementSibling
        if (move.to === "last") return !row?.nextElementSibling
        return ids(move.to === "before" ? row?.nextElementSibling : row?.previousElementSibling) === move.key
      },
      refused: (move) => seen.refused.push(move),
      ...more
    })
  }

  disconnect() {
    teardown(this)
  }

  submit(event) {
    this.moves.submit(event)
  }

  submitEnd(event) {
    this.moves.submitEnd(event)
  }
}

const row = (id, name, { form = true } = {}) => `
  <tr id="row-${id}" data-id="${id}">
    <th>${name}</th>
    <td>${form ? `
      <form class="move" id="form-${id}" action="/rows/${id}" method="post">
        <input type="hidden" name="place" class="where" disabled>
        <button type="submit" name="place" value="first" data-move="top" id="top-${id}">Top</button>
        <button type="submit" name="place" value='{"after":"c"}' data-move="after-c" id="after-c-${id}">After c</button>
        <button type="submit" name="place" value="not json" data-move="odd" id="odd-${id}">Odd</button>
      </form>` : ""}</td>
  </tr>`

const table = (rows = [["a", "Alpha"], ["b", "Bravo"], ["c", "Charlie"]], id = "grid", inner = "") => `
  <table id="${id}" data-controller="${ID}" data-action="submit->${ID}#submit turbo:submit-end->${ID}#submitEnd">
    <caption id="status-${id}"></caption>
    <tbody id="body-${id}">${rows.map(([key, name]) => row(key, name)).join("")}${inner}</tbody>
  </table>`

let application
let sent
let refused

async function mount(html = table()) {
  document.body.innerHTML = html
  application = Application.start()
  application.register(ID, ProbeController)
  await wait()
}

// The page is taken away while the application still runs, so the
// controller disconnects and its busy timer goes with it.
async function unmount() {
  document.body.innerHTML = ""
  await wait()
  application?.stop()
}

const probe = (id = "grid") => application.getControllerForElementAndIdentifier(el(id), ID)

// Turbo's place: a submit that reaches the document is recorded and not
// sent, unless the behavior refused it first.
const turbo = (event) => {
  if (event.defaultPrevented) {
    refused.push(event.target.id)
    return
  }
  event.preventDefault()
  sent.push({ form: event.target.id, place: new FormData(event.target, event.submitter).get("place") })
}

const submitEnd = (formId, detail) => {
  el(formId).dispatchEvent(new CustomEvent("turbo:submit-end", { bubbles: true, detail }))
}

const refreshes = () => document.querySelectorAll('turbo-stream[action="refresh"]').length

const drawStream = async (action, draw) => {
  const stream = document.createElement("turbo-stream")
  stream.setAttribute("action", action)
  document.body.append(stream)
  const event = new CustomEvent("turbo:before-stream-render", { bubbles: true, cancelable: true, detail: { render: async () => draw() } })
  stream.dispatchEvent(event)
  await event.detail.render(stream)
  stream.remove()
}

describe("useMoves", () => {
  beforeEach(() => {
    sent = []
    refused = []
    seen = { arrived: [], refused: [] }
    more = {}
    document.addEventListener("submit", turbo)
  })

  afterEach(async () => {
    // The moves are kept beside the controllers: one a test answered and
    // never drew is settled here, or the next test's root, with the same
    // ids, would arrive as its answer.
    document.dispatchEvent(new Event("turbo:render"))
    await wait(40)
    document.removeEventListener("submit", turbo)
    await unmount()
  })

  it("is busy from a button's submit, and refuses a second move until the order is back", async () => {
    await mount()

    expect(probe().moves.busy()).toBe(false)
    el("top-b").click()
    expect(sent).toEqual([{ form: "form-b", place: "first" }])
    expect(el("grid").getAttribute("aria-busy")).toBe("true")
    expect(el("grid").hasAttribute("data-busy")).toBe(true)
    expect(probe().moves.busy()).toBe(true)

    el("top-c").click()
    expect(refused).toEqual(["form-c"])
    expect(sent).toHaveLength(1)
  })

  it("sends a drag's move through the row's own form: JSON for a record, the word for an end", async () => {
    await mount()

    expect(probe().moves.send(el("row-a"), { to: "after", key: "b", other: "Bravo" })).toBe(true)
    expect(sent).toEqual([{ form: "form-a", place: '{"after":"b"}' }])
    expect(el("form-a").querySelector(".where").disabled, "the field is off again").toBe(true)
    expect(el("grid").getAttribute("aria-busy")).toBe("true")

    submitEnd("form-a", { success: true, fetchResponse: { redirected: false, contentType: "" } })
    el("row-b").after(el("row-a"))
    document.dispatchEvent(new Event("turbo:morph"))
    await announced("Alpha is now after Bravo.")
    expect(seen.arrived).toEqual([["after", "b", "row-a"]])

    expect(probe().moves.send(el("row-c"), { to: "first" })).toBe(true)
    expect(sent[1]).toEqual({ form: "form-c", place: "first" })
  })

  it("says a row with no form cannot be sent, and sends nothing", async () => {
    await mount(table([["a", "Alpha"]], "grid", row("z", "Zulu", { form: false })))

    expect(probe().moves.send(el("row-z"), { to: "first" })).toBe(false)
    expect(sent).toEqual([])
    expect(el("grid").hasAttribute("aria-busy")).toBe(false)
  })

  it("hands a refused move to the controller with what the drag recorded, says so and asks for the server's order", async () => {
    await mount()

    probe().moves.send(el("row-a"), { to: "after", key: "c", other: "Charlie" }, { from: ["a", "b", "c"] })
    submitEnd("form-a", { success: false, fetchResponse: { redirected: false, contentType: "" } })
    expect(seen.refused).toHaveLength(1)
    expect(seen.refused[0]).toMatchObject({ to: "after", key: "c", label: "Alpha", from: ["a", "b", "c"], failed: true })
    expect(refreshes()).toBe(1)
    expect(el("grid").getAttribute("aria-busy"), "busy until the server's order is drawn").toBe("true")

    document.dispatchEvent(new Event("turbo:render"))
    await announced("Alpha was refused.")
    expect(el("status-grid").textContent).toBe("Alpha was refused.")
    expect(el("grid").hasAttribute("aria-busy")).toBe(false)
    expect(seen.arrived, "a refused move is not read from the rows").toEqual([])
  })

  it("reads a refusal that holds a stream as answered by it: no refresh, and the line is written once it is drawn", async () => {
    await mount()

    probe().moves.send(el("row-a"), { to: "after", key: "c", other: "Charlie" }, { from: ["a", "b", "c"] })
    submitEnd("form-a", { success: false, fetchResponse: {
      redirected: false, contentType: "text/vnd.turbo-stream.html; charset=utf-8",
      responseText: Promise.resolve('<turbo-stream action="append" target="notice"><template>No.</template></turbo-stream>')
    } })
    expect(seen.refused, "the controller sees the refusal as it is read").toHaveLength(1)
    await wait(60)
    expect(refreshes(), "the stream is the answer").toBe(0)
    expect(el("grid").getAttribute("aria-busy"), "waiting until the stream is drawn").toBe("true")
    expect(el("status-grid").textContent).toBe("")

    await drawStream("append", () => document.body.insertAdjacentHTML("beforeend", '<p id="notice">No.</p>'))
    await announced("Alpha was refused.")
    expect(el("status-grid").textContent).toBe("Alpha was refused.")
    expect(el("grid").hasAttribute("aria-busy")).toBe(false)
    expect(seen.arrived, "a refused move is not read from the rows").toEqual([])
    await wait(60)
    expect(refreshes(), "and nothing asks for the page after it").toBe(0)
    expect(el("notice").textContent, "what the stream drew stays").toBe("No.")
    el("notice").remove()
  })

  it("asks for a refresh after a refusal typed as a stream that holds none, whatever its body is", async () => {
    await mount()
    const typed = (responseText) => ({
      success: false, fetchResponse: { redirected: false, contentType: "text/vnd.turbo-stream.html", responseText }
    })
    const bodies = [
      ["nothing", () => Promise.resolve("")],
      ["words", () => Promise.resolve("The move was refused.")],
      ["words that name a stream", () => Promise.resolve("No turbo-stream here.")],
      ["a tag that only starts like a stream", () => Promise.resolve("<turbo-streamer></turbo-streamer>")],
      ["a body that cannot be read", () => Promise.reject(new Error("gone"))]
    ]

    for (const [name, body] of bodies) {
      const before = refreshes()
      el("top-b").click()
      submitEnd("form-b", typed(body()))
      await wait(20)
      expect(refreshes() - before, name).toBe(1)
      document.dispatchEvent(new Event("turbo:render"))
      await vi.waitFor(() => expect(el("grid").hasAttribute("aria-busy"), name).toBe(false), { timeout: 2000 })
      expect(el("status-grid").textContent, name).toBe("Bravo was refused.")
    }

    const before = refreshes()
    el("top-b").click()
    submitEnd("form-b", { success: false, fetchResponse: { contentType: "text/vnd.turbo-stream.html", get responseText() { throw new Error("used") } } })
    await wait(20)
    expect(refreshes() - before, "a body already taken").toBe(1)
  })

  it("asks for a refresh at once after a refusal that is not typed as a stream, and never reads its body", async () => {
    await mount()
    let read = 0
    const page = { redirected: false, contentType: "text/html; charset=utf-8", get responseText() { read += 1; return Promise.resolve("<turbo-stream action=\"append\"></turbo-stream>") } }

    el("top-b").click()
    submitEnd("form-b", { success: false, fetchResponse: page })
    expect(refreshes(), "asked for in the same turn").toBe(1)
    expect(read).toBe(0)
    document.dispatchEvent(new Event("turbo:render"))
    await announced("Bravo was refused.")

    el("top-c").click()
    submitEnd("form-c", { success: false, error: new Error("offline") })
    expect(refreshes(), "a request that got no answer at all asks in the same turn too").toBe(2)
  })

  it("reads a stream written with its attributes on the next line as a stream", async () => {
    await mount()

    el("top-b").click()
    submitEnd("form-b", { success: false, fetchResponse: {
      contentType: "text/vnd.turbo-stream.html", responseText: Promise.resolve("\n<turbo-stream\n  action=\"remove\" target=\"x\"></turbo-stream>")
    } })
    await wait(40)
    expect(refreshes()).toBe(0)
    await drawStream("remove", () => {})
    await announced("Bravo was refused.")
  })

  it("clears the status line when the next move settles", async () => {
    await mount()

    el("top-b").click()
    submitEnd("form-b", { success: false, fetchResponse: {} })
    document.dispatchEvent(new Event("turbo:render"))
    await announced("Bravo was refused.")

    el("top-c").click()
    submitEnd("form-c", { success: true, fetchResponse: { redirected: false, contentType: "" } })
    el("body-grid").prepend(el("row-c"))
    document.dispatchEvent(new Event("turbo:morph"))
    await announced("Charlie is now first.")
    expect(el("status-grid").textContent).toBe("")
  })

  it("asks for a refresh after a 204, leaves a redirect to Turbo and reads a stream as the answer", async () => {
    await mount()

    el("top-b").click()
    submitEnd("form-b", { success: true, fetchResponse: { redirected: false, contentType: "" } })
    expect(refreshes(), "a 204 asks for the page again").toBe(1)
    el("body-grid").prepend(el("row-b"))
    document.dispatchEvent(new Event("turbo:morph"))
    await announced("Bravo is now first.")

    el("top-c").click()
    submitEnd("form-c", { success: true, fetchResponse: { redirected: true, contentType: "text/html" } })
    expect(refreshes(), "Turbo follows a redirect").toBe(1)
    el("body-grid").prepend(el("row-c"))
    document.dispatchEvent(new Event("turbo:render"))
    await announced("Charlie is now first.")

    el("top-a").click()
    submitEnd("form-a", { success: true, fetchResponse: {
      redirected: false, contentType: "text/vnd.turbo-stream.html; charset=utf-8",
      responseText: Promise.resolve('<turbo-stream action="update" target="rows"><template></template></turbo-stream>')
    } })
    expect(refreshes(), "a stream is the answer").toBe(1)
    await wait(60)
    expect(el("grid").getAttribute("aria-busy"), "waiting until the stream is drawn").toBe("true")
    await drawStream("update", () => el("body-grid").prepend(el("row-a")))
    await announced("Alpha is now first.")
    expect(el("grid").hasAttribute("aria-busy")).toBe(false)
    expect(refreshes(), "and nothing asked for the page while it waited").toBe(1)
  })

  it("asks for a refresh after a failure that answers a move the root no longer holds, and marks nothing", async () => {
    await mount()

    submitEnd("form-b", { success: false, fetchResponse: { redirected: false, contentType: "" } })
    expect(refreshes(), "the page is asked for all the same").toBe(1)
    expect(seen.refused, "no move to hand to the controller").toEqual([])
    document.dispatchEvent(new Event("turbo:render"))
    await wait(60)
    expect(el("status-grid").textContent).toBe("")
  })

  it("asks for a refresh after a failure a redirect led to: only a success is left to Turbo's visit", async () => {
    await mount()

    el("top-b").click()
    submitEnd("form-b", { success: false, fetchResponse: { redirected: true, contentType: "text/html" } })
    expect(refreshes()).toBe(1)
    document.dispatchEvent(new Event("turbo:render"))
    await announced("Bravo was refused.")
  })

  it("asks for a refresh after a move the server took and answered with nothing to draw, typed as a stream or not", async () => {
    await mount()
    const taken = (fetchResponse) => ({ success: true, fetchResponse: { redirected: false, ...fetchResponse } })
    const answers = [
      ["a bare 200 sent to a Turbo form", () => ({ contentType: "text/vnd.turbo-stream.html; charset=utf-8", responseText: Promise.resolve("") })],
      ["a stream's type over words", () => ({ contentType: "text/vnd.turbo-stream.html", responseText: Promise.resolve("ok") })],
      ["a stream's type over a body that cannot be read", () => ({ contentType: "text/vnd.turbo-stream.html", responseText: Promise.reject(new Error("gone")) })],
      ["a page", () => ({ contentType: "text/html; charset=utf-8", responseText: Promise.resolve("<p>Saved</p>") })]
    ]
    const rows = ["b", "c", "a", "b"]

    for (const [index, [name, answer]] of answers.entries()) {
      const before = refreshes()
      el(`top-${rows[index]}`).click()
      submitEnd(`form-${rows[index]}`, taken(answer()))
      await wait(20)
      expect(refreshes() - before, name).toBe(1)
      expect(el("grid").getAttribute("aria-busy"), `${name}: busy until the page is drawn`).toBe("true")

      el("body-grid").prepend(el(`row-${rows[index]}`))
      document.dispatchEvent(new Event("turbo:morph"))
      await vi.waitFor(() => expect(el("grid").hasAttribute("aria-busy"), name).toBe(false), { timeout: 2000 })
      await announced(`${names(el(`row-${rows[index]}`))} is now first.`)
      expect(el("status-grid").textContent, `${name}: nothing is said to have failed`).toBe("")
    }
  })

  it("does not settle on a refresh stream's render, which only starts a visit", async () => {
    await mount()

    el("top-b").click()
    submitEnd("form-b", { success: true, fetchResponse: { redirected: false, contentType: "" } })
    await drawStream("refresh", () => {})
    await wait(60)
    expect(el("grid").getAttribute("aria-busy")).toBe("true")
  })

  it("names the row a button's move goes after from the row the controller finds, and says when the page does not show the move", async () => {
    await mount()

    el("after-c-a").click()
    expect(sent).toEqual([{ form: "form-a", place: '{"after":"c"}' }])
    submitEnd("form-a", { success: true, fetchResponse: { redirected: false, contentType: "" } })
    document.dispatchEvent(new Event("turbo:morph"))
    await announced("Alpha stayed.")

    el("after-c-a").click()
    submitEnd("form-a", { success: true, fetchResponse: { redirected: false, contentType: "" } })
    el("row-c").after(el("row-a"))
    document.dispatchEvent(new Event("turbo:morph"))
    await announced("Alpha is now after Charlie.")
  })

  it("reads a value it does not know as a move that never arrives", async () => {
    await mount()

    el("odd-a").click()
    submitEnd("form-a", { success: true, fetchResponse: { redirected: false, contentType: "" } })
    document.dispatchEvent(new Event("turbo:morph"))
    await announced("Alpha stayed.")
    expect(seen.arrived).toEqual([["unknown", undefined, "row-a"]])
  })

  it("does not settle a move still out when another render lands", async () => {
    await mount()

    el("top-b").click()
    document.dispatchEvent(new Event("turbo:morph"))
    await wait(60)
    expect(el("grid").getAttribute("aria-busy"), "someone else's render is not the answer").toBe("true")
    expect(polite()).not.toContain("Bravo")
  })

  it("settles a move when the server's answer is a new root with the same rows", async () => {
    await mount()

    el("top-c").click()
    submitEnd("form-c", { success: true, fetchResponse: { redirected: false, contentType: "text/vnd.turbo-stream.html", responseText: Promise.resolve('<turbo-stream action="update" target="rows"><template></template></turbo-stream>') } })
    const fresh = document.createElement("div")
    fresh.innerHTML = table([["c", "Charlie"], ["a", "Alpha"], ["b", "Bravo"]])
    el("grid").replaceWith(fresh.firstElementChild)
    await announced("Charlie is now first.")
    expect(el("grid").hasAttribute("aria-busy")).toBe(false)
  })

  // A morph's part: it asks before it takes an attribute the server did
  // not render, and takes it unless told to leave it.
  const morphTakes = (target, name) => {
    const event = new CustomEvent("turbo:before-morph-attribute", {
      bubbles: true, cancelable: true, detail: { attributeName: name, mutationType: "remove" }
    })
    const taken = target.dispatchEvent(event)

    if (taken) target.removeAttribute(name)
    return taken
  }

  it("keeps its busy marks from a morph while a move waits to be settled, and no other attribute", async () => {
    await mount()

    el("top-b").click()
    expect([morphTakes(el("grid"), "data-busy"), morphTakes(el("grid"), "aria-busy")], "a move waits").toEqual([false, false])
    el("grid").setAttribute("data-odd", "")
    expect(morphTakes(el("grid"), "data-odd"), "another attribute is the morph's").toBe(true)
    el("row-b").setAttribute("data-busy", "")
    expect(morphTakes(el("row-b"), "data-busy"), "and so is a row's").toBe(true)

    submitEnd("form-b", { success: false, fetchResponse: {} })
    expect(morphTakes(el("grid"), "aria-busy"), "answered, not yet settled").toBe(false)
    document.dispatchEvent(new Event("turbo:morph"))
    await announced("Bravo was refused.")
    expect(el("grid").hasAttribute("data-busy")).toBe(false)
    el("grid").setAttribute("data-busy", "")
    expect(morphTakes(el("grid"), "data-busy"), "settled: the mark is the morph's again").toBe(true)
  })

  it("is never read as no longer busy before a refusal's line is written, through a morph", async () => {
    await mount()
    const seen = []
    const observer = new MutationObserver(() => seen.push([el("grid").hasAttribute("data-busy"), el("status-grid").textContent]))
    observer.observe(el("grid"), { attributes: true, subtree: true, childList: true, characterData: true })

    el("top-b").click()
    submitEnd("form-b", { success: false, fetchResponse: {} })
    morphTakes(el("grid"), "aria-busy")
    morphTakes(el("grid"), "data-busy")
    document.dispatchEvent(new Event("turbo:morph"))
    expect(el("grid").getAttribute("aria-busy"), "busy through the morph").toBe("true")
    await announced("Bravo was refused.")
    observer.disconnect()

    expect(seen.at(-1)).toEqual([false, "Bravo was refused."])
    expect(seen.filter(([busy, line]) => !busy && line === ""), "never without the mark and without the line").toEqual([])
  })

  it("leaves a nested root's busy marks to that root", async () => {
    await mount(table([["a", "Alpha"]], "grid", `<tr><td>${table([["x", "Xray"], ["y", "Yankee"]], "inner")}</td></tr>`))

    el("top-y").click()
    el("grid").setAttribute("data-busy", "")
    expect(morphTakes(el("grid"), "data-busy"), "the outer root has no move of its own").toBe(true)
    expect(morphTakes(el("inner"), "data-busy")).toBe(false)
  })

  it("a root that arrives as the answer is busy until what the answer said is written on it", async () => {
    await mount()
    const frames = []
    const frame = vi.spyOn(window, "requestAnimationFrame").mockImplementation((callback) => frames.push(callback))

    try {
      el("top-c").click()
      submitEnd("form-c", { success: false, fetchResponse: {
        contentType: "text/vnd.turbo-stream.html",
        responseText: Promise.resolve('<turbo-stream action="replace" target="grid"><template></template></turbo-stream>')
      } })
      const fresh = document.createElement("div")
      fresh.innerHTML = table()
      el("grid").replaceWith(fresh.firstElementChild)
      await wait()

      expect(frames, "the new root waits for its frame").not.toEqual([])
      expect([el("grid").getAttribute("aria-busy"), el("grid").hasAttribute("data-busy")], "the new root, before it settles").toEqual(["true", true])
      expect(el("status-grid").textContent).toBe("")
      frames.splice(0).forEach((callback) => callback())
      expect([el("grid").hasAttribute("aria-busy"), el("grid").hasAttribute("data-busy")]).toEqual([false, false])
      expect(el("status-grid").textContent).toBe("Charlie was refused.")
    } finally {
      frame.mockRestore()
    }
  })

  it("a root that arrives holding the moved row answers for the move, whatever its own id", async () => {
    await mount()

    el("top-c").click()
    submitEnd("form-c", { success: true, fetchResponse: {
      redirected: false, contentType: "text/vnd.turbo-stream.html",
      responseText: Promise.resolve('<turbo-stream action="replace" target="grid"><template></template></turbo-stream>')
    } })
    const fresh = document.createElement("div")
    fresh.innerHTML = table([["c", "Charlie"], ["a", "Alpha"], ["b", "Bravo"]], "renamed")
    el("grid").replaceWith(fresh.firstElementChild)

    await announced("Charlie is now first.")
    expect(el("renamed").hasAttribute("aria-busy")).toBe(false)
  })

  it("a root that arrives beside another root's answer stays as it is", async () => {
    await mount(`${table()}<div id="aside"></div>`)

    el("top-c").click()
    submitEnd("form-c", { success: true, fetchResponse: { redirected: false, contentType: "" } })
    el("aside").innerHTML = table([["x", "Xray"]], "other")
    await wait()

    expect(el("other").hasAttribute("data-busy"), "it answers for no move").toBe(false)
    expect(el("grid").hasAttribute("data-busy"), "the root that waits still waits").toBe(true)
  })

  it("puts focus back on the moved row's button when the new root dropped it to the page", async () => {
    await mount()

    el("top-c").focus()
    el("top-c").click()
    submitEnd("form-c", { success: true, fetchResponse: { redirected: false, contentType: "text/vnd.turbo-stream.html", responseText: Promise.resolve('<turbo-stream action="update" target="rows"><template></template></turbo-stream>') } })
    const fresh = document.createElement("div")
    fresh.innerHTML = table([["c", "Charlie"], ["a", "Alpha"], ["b", "Bravo"]])
    el("grid").replaceWith(fresh.firstElementChild)
    expect(document.activeElement).toBe(document.body)

    await vi.waitFor(() => expect(document.activeElement?.id).toBe("top-c"), { timeout: 2000 })
  })

  it("leaves a nested root's forms to that root", async () => {
    await mount(table([["a", "Alpha"]], "grid", `<tr><td>${table([["x", "Xray"], ["y", "Yankee"]], "inner")}</td></tr>`))

    el("top-y").click()
    expect(el("inner").getAttribute("aria-busy")).toBe("true")
    expect(el("grid").hasAttribute("aria-busy"), "the outer root is not busy").toBe(false)
  })

  it("ignores a submit that is not a row's form", async () => {
    await mount(`${table()}<form id="other" action="/x" method="post"><button id="go">Go</button></form>`)
    el("grid").append(el("other"))

    el("go").click()
    expect(el("grid").hasAttribute("aria-busy")).toBe(false)
    submitEnd("other", { success: false })
    expect(refreshes()).toBe(0)
  })

  it("records what the controller adds to a button's move, as the move is sent and not when it is refused", async () => {
    const added = []
    more = {
      sent: (row, button, form) => {
        added.push([row.id, button.id, form.id])
        return { from: "a button", focus: "row" }
      },
      refused: (move) => seen.refused.push(move)
    }
    await mount()

    el("top-b").click()
    el("top-c").click()
    expect(added, "the second move was refused while the first waits").toEqual([["row-b", "top-b", "form-b"]])

    submitEnd("form-b", { success: false, fetchResponse: {} })
    expect(seen.refused[0]).toMatchObject({ to: "first", label: "Bravo", from: "a button", focus: "row" })
  })

  it("lets the controller say where focus returns, only when a move asked for it and focus fell to the page", async () => {
    const returned = []
    more = { sent: () => ({ focus: "row" }), refocus: (move, row) => returned.push([move.focus, row.id]) }
    await mount(`${table()}<button id="elsewhere">Elsewhere</button>`)

    el("top-b").click()
    submitEnd("form-b", { success: true, fetchResponse: { redirected: false, contentType: "" } })
    el("body-grid").prepend(el("row-b"))
    document.dispatchEvent(new Event("turbo:morph"))
    await announced("Bravo is now first.")
    expect(returned).toEqual([["row", "row-b"]])

    el("top-c").click()
    el("elsewhere").focus()
    submitEnd("form-c", { success: true, fetchResponse: { redirected: false, contentType: "" } })
    el("body-grid").prepend(el("row-c"))
    document.dispatchEvent(new Event("turbo:morph"))
    await announced("Charlie is now first.")
    expect(returned, "the person moved focus: it stays").toHaveLength(1)

    el("elsewhere").blur()
    probe().moves.send(el("row-a"), { to: "first" })
    submitEnd("form-a", { success: true, fetchResponse: { redirected: false, contentType: "" } })
    el("body-grid").prepend(el("row-a"))
    document.dispatchEvent(new Event("turbo:morph"))
    await announced("Alpha is now first.")
    expect(returned, "a drag asked for no focus").toHaveLength(1)
  })

  it("tells the controller when a move ends, refused or not, before the rows are read", async () => {
    const order = []
    more = {
      settled: (move, row) => order.push(["settled", move.to, row?.id ?? null]),
      arrived: (move, row) => {
        order.push(["arrived", move.to])
        return !row.previousElementSibling
      }
    }
    await mount()

    el("top-b").click()
    submitEnd("form-b", { success: true, fetchResponse: { redirected: false, contentType: "" } })
    el("body-grid").prepend(el("row-b"))
    document.dispatchEvent(new Event("turbo:morph"))
    await announced("Bravo is now first.")
    expect(order).toEqual([["settled", "first", "row-b"], ["arrived", "first"]])

    el("top-c").click()
    submitEnd("form-c", { success: false, fetchResponse: {} })
    document.dispatchEvent(new Event("turbo:render"))
    await announced("Charlie was refused.")
    expect(order.at(-1)).toEqual(["settled", "first", "row-c"])
  })

  it("announces the message the controller names for a move that arrived, filled with the tokens the move recorded", async () => {
    const verdicts = ["inside", true, "", false]
    more = {
      messages: () => ({ ...MESSAGES, inside: "{label} is now inside {folder}, {other}." }),
      arrived: () => verdicts.shift()
    }
    await mount()

    probe().moves.send(el("row-a"), { to: "after", key: "b", other: "after Bravo" }, { tokens: { folder: "Reports", label: "never this" } })
    submitEnd("form-a", { success: true, fetchResponse: { redirected: false, contentType: "" } })
    document.dispatchEvent(new Event("turbo:morph"))
    await announced("Alpha is now inside Reports, after Bravo.")

    for (const said of ["Bravo is now first.", "Bravo stayed.", "Bravo stayed."]) {
      el("top-b").click()
      submitEnd("form-b", { success: true, fetchResponse: { redirected: false, contentType: "" } })
      document.dispatchEvent(new Event("turbo:morph"))
      await announced(said)
      // Emptied, so the same words said again are seen to be said again.
      document.querySelector("[aria-live=polite]").textContent = ""
    }
  })

  it("stops waiting after eight seconds, and leaves nothing behind at teardown", async () => {
    await mount()
    vi.useFakeTimers()
    try {
      el("top-b").click()
      expect(el("grid").getAttribute("aria-busy")).toBe("true")
      await vi.advanceTimersByTimeAsync(7900)
      expect(el("grid").getAttribute("aria-busy")).toBe("true")
      await vi.advanceTimersByTimeAsync(200)
      expect(el("grid").hasAttribute("aria-busy"), "no answer came").toBe(false)

      el("top-c").click()
      const controller = probe()
      el("grid").remove()
      await vi.advanceTimersByTimeAsync(20)
      expect(hasScope(controller)).toBe(false)
      expect(vi.getTimerCount(), "the busy timer went with the scope").toBe(0)
    } finally {
      vi.useRealTimers()
    }
  })
})
