import { describe, it, expect, beforeEach, afterEach, vi } from "vitest"
import { Application, Controller } from "@hotwired/stimulus"
import { registerPoetryAgent, executeRegisteredTool, installVersionedReplace, _registrations } from "@poetry/agent"

// The bridge executes a client tool through the registrar's in-page path
// (no modelContext needed) and POSTs the result to the continue URL; the
// response's Turbo Streams render when Turbo is present.
class FakeTabs extends Controller {
  static values = { value: String }
  setValue(value) { this.valueValue = String(value); return { value: this.valueValue, changed: true } }
}

const TOOLS = [
  { name: "set_value", description: "Activate.", inputSchema: { type: "object", properties: { value: { type: "string", enum: ["overview", "pricing"] } }, required: ["value"], additionalProperties: false },
    annotations: { readOnlyHint: false, untrustedContentHint: false }, executes: "poetry--core--fake-tabs#setValue" }
]

const CALL = "data-poetry--agent--agui-client-tool-call-value"
const DONE = "data-poetry--agent--agui-client-tool-done-value"

const flush = () => new Promise((resolve) => setTimeout(resolve, 0))

const mountPage = () => {
  document.head.innerHTML = '<meta name="csrf-token" content="tok">'
  document.body.innerHTML = `
    <div id="tabs" data-controller="poetry--core--fake-tabs poetry--agent--webmcp"
         data-poetry--agent--webmcp-name-value="sections"
         data-poetry--agent--webmcp-tools-value='${JSON.stringify(TOOLS)}'></div>
    <div id="chat"></div>`
}

const bridge = (call, url = "/agent/continue") => {
  const element = document.createElement("div")
  element.id = "bridge"
  element.setAttribute("data-controller", "poetry--agent--agui-client-tool")
  element.setAttribute("data-poetry--agent--agui-client-tool-call-value", JSON.stringify(call))
  element.setAttribute("data-poetry--agent--agui-client-tool-url-value", url)
  document.getElementById("chat").append(element)
  return element
}

describe("poetry--agent--agui-client-tool", () => {
  let application

  beforeEach(async () => {
    delete document.modelContext // no WebMCP in this browser: the in-page path must still work
    mountPage()
    application = Application.start()
    application.register("poetry--core--fake-tabs", FakeTabs)
    registerPoetryAgent(application)
    await flush()
  })

  afterEach(async () => {
    application.stop()
    document.body.innerHTML = ""
    document.head.innerHTML = ""
    delete globalThis.Turbo
    vi.restoreAllMocks()
    _registrations.clear()
    await flush()
  })

  it("executes the named tool through the registrar without modelContext", async () => {
    expect(await executeRegisteredTool(application, "poetry.sections.set_value", { value: "pricing" })).toEqual({ value: "pricing", changed: true })
    expect(document.getElementById("tabs").getAttribute("data-poetry--core--fake-tabs-value-value")).toBe("pricing")
    expect(await executeRegisteredTool(application, "poetry.sections.set_value", { value: "nope" })).toMatch(/must be one of/)
    expect(await executeRegisteredTool(application, "poetry.other.open", {})).toMatch(/no registered tool named poetry\.other\.open/)
  })

  it("posts the result to the continue URL and renders the streamed answer", async () => {
    globalThis.Turbo = { StreamActions: {}, renderStreamMessage: vi.fn() }
    const fetchMock = vi.spyOn(globalThis, "fetch").mockResolvedValue(
      new Response("<turbo-stream action=\"append\" target=\"chat\"><template>x</template></turbo-stream>",
        { status: 200, headers: { "content-type": "text/vnd.turbo-stream.html" } }))
    const executed = vi.fn()
    document.addEventListener("poetry:agui:client-tool-executed", (event) => executed(event.detail))

    bridge({ toolCallId: "c1", name: "poetry.sections.set_value", args: { value: "pricing" } })
    await flush()
    await flush()

    const [url, init] = fetchMock.mock.calls[0]
    expect(url).toBe("/agent/continue")
    expect(init.method).toBe("POST")
    expect(init.headers["X-CSRF-Token"]).toBe("tok")
    expect(JSON.parse(init.body)).toEqual({ toolCallId: "c1", name: "poetry.sections.set_value", content: '{"value":"pricing","changed":true}' })
    expect(executed).toHaveBeenCalledWith(expect.objectContaining({ toolCallId: "c1" }))
    expect(globalThis.Turbo.renderStreamMessage).toHaveBeenCalledWith(expect.stringContaining("turbo-stream"))
    expect(document.getElementById("bridge").getAttribute("data-poetry--agent--agui-client-tool-done-value")).toBe("true")
  })

  it("reports a tool problem as error and runs only once", async () => {
    const fetchMock = vi.spyOn(globalThis, "fetch").mockResolvedValue(new Response("", { status: 200 }))

    const element = bridge({ toolCallId: "c2", name: "poetry.sections.set_value", args: { value: "nope" } })
    await flush()
    await flush()
    const body = JSON.parse(fetchMock.mock.calls[0][1].body)
    expect(body.error).toMatch(/must be one of/)

    // A Turbo re-render reconnects the element; the done flag keeps it inert.
    element.remove()
    document.getElementById("chat").append(element)
    await flush()
    await flush()
    expect(fetchMock).toHaveBeenCalledTimes(1)
  })

  it("waits for approval when the tool asks first, then runs it", async () => {
    const fetchMock = vi.spyOn(globalThis, "fetch").mockResolvedValue(new Response("", { status: 200 }))

    const element = bridge({ toolCallId: "c3", name: "poetry.sections.set_value", args: { value: "pricing" } })
    element.setAttribute("data-poetry--agent--agui-client-tool-confirm-value", "true")
    element.innerHTML = '<button data-action="poetry--agent--agui-client-tool#approve">Approve</button>'
    await flush()
    expect(fetchMock).not.toHaveBeenCalled()
    expect(document.getElementById("tabs").getAttribute("data-poetry--core--fake-tabs-value-value")).toBeNull()

    expect(element.hidden).toBe(false)

    element.querySelector("button").click()
    await flush()
    await flush()
    expect(element.hidden).toBe(true)
    expect(JSON.parse(fetchMock.mock.calls[0][1].body)).toEqual({ toolCallId: "c3", name: "poetry.sections.set_value", content: '{"value":"pricing","changed":true}' })
    element.querySelector("button").click()
    await flush()
    expect(fetchMock).toHaveBeenCalledTimes(1)
  })

  it("answers a denied call as declined without running it", async () => {
    const fetchMock = vi.spyOn(globalThis, "fetch").mockResolvedValue(new Response("", { status: 200 }))
    const declined = vi.fn()
    document.addEventListener("poetry:agui:client-tool-declined", (event) => declined(event.detail))

    const element = bridge({ toolCallId: "c4", name: "poetry.sections.set_value", args: { value: "pricing" } })
    element.setAttribute("data-poetry--agent--agui-client-tool-confirm-value", "true")
    element.innerHTML = '<button data-action="poetry--agent--agui-client-tool#deny">Deny</button>'
    await flush()
    element.querySelector("button").click()
    await flush()
    await flush()

    expect(JSON.parse(fetchMock.mock.calls[0][1].body)).toEqual({ toolCallId: "c4", name: "poetry.sections.set_value", declined: true })
    expect(declined).toHaveBeenCalledWith(expect.objectContaining({ toolCallId: "c4", declined: true }))
    expect(document.getElementById("tabs").getAttribute("data-poetry--core--fake-tabs-value-value")).toBeNull()
  })

  // A live update writes the server's attributes over the element: the
  // call it says, and no mark.
  const update = async (element, call) => {
    element.removeAttribute(DONE)
    element.setAttribute(CALL, JSON.stringify(call))
    await flush()
    await flush()
  }
  const asking = (call, answers = "approve") => {
    const element = bridge(call)
    element.setAttribute("data-poetry--agent--agui-client-tool-confirm-value", "true")
    element.innerHTML = `<button data-action="poetry--agent--agui-client-tool#${answers}">Answer</button>`
    return element
  }
  const answers = () => {
    const posted = vi.spyOn(globalThis, "fetch").mockImplementation(async () => new Response("", { status: 200 }))
    return () => posted.mock.calls.map(([, init]) => { const body = JSON.parse(init.body); return body.declined ? "no" : body.content })
  }
  const press = async (element) => { element.querySelector("button").click(); await flush(); await flush() }
  const ran = (value) => `{"value":"${value}","changed":true}`
  const calls = (id, value) => ({ toolCallId: id, name: "poetry.sections.set_value", args: { value } })

  it("keeps an answered call answered through a live update that repeats it", async () => {
    const posted = answers()
    const element = asking(calls("again-1", "pricing"))
    await flush()
    await press(element)

    await update(element, { args: { value: "pricing" }, name: "poetry.sections.set_value", toolCallId: "again-1" })
    expect(element.getAttribute(DONE)).toBe("true")
    expect(element.hidden).toBe(true)
    await press(element)
    element.remove()
    await flush()
    document.getElementById("chat").append(element)
    await flush()
    expect(posted()).toEqual([ran("pricing")])
  })

  it("does not run an answered call for a press in the same task as the update", async () => {
    const posted = answers()
    const element = asking(calls("again-2", "pricing"), "deny")
    await flush()
    await press(element)
    element.removeAttribute(DONE)
    await press(element)
    expect(posted()).toEqual(["no"])
  })

  it("does not run an answered call another element holds", async () => {
    const posted = answers()
    bridge(calls("again-3", "pricing")).id = "first"
    await flush()
    await flush()
    const second = bridge(calls("again-3", "pricing"))
    await flush()
    expect(second.getAttribute(DONE)).toBe("true")
    expect(second.hidden).toBe(true)
    expect(posted()).toEqual([ran("pricing")])
  })

  it("asks again for a call the server changed after the answer, and once", async () => {
    const posted = answers()
    const element = asking(calls("new-1", "pricing"))
    await flush()
    await press(element)

    await update(element, calls("new-1", "overview"))
    expect(element.hidden).toBe(false)
    expect(element.hasAttribute(DONE)).toBe(false)
    expect(posted()).toEqual([ran("pricing")])
    await press(element)
    expect(posted()).toEqual([ran("pricing"), ran("overview")])

    await update(element, calls("new-1", "pricing"))
    await press(element)
    expect(element.hidden).toBe(true)
    expect(posted()).toEqual([ran("pricing"), ran("overview")])
  })

  it("does not give an answer to a call that changed under the press", async () => {
    const posted = answers()
    for (const say of ["approve", "deny"]) {
      const element = asking(calls(`under-${say}`, "pricing"), say)
      await flush()
      element.setAttribute(CALL, JSON.stringify(calls(`under-${say}`, "overview")))
      await press(element)
      expect(element.hidden).toBe(false)
    }
    expect(posted()).toEqual([])
  })

  it("asks for a call that changed while its element was off the page", async () => {
    answers()
    const element = asking(calls("new-2", "pricing"))
    await flush()
    await press(element)
    element.remove()
    await flush()
    await update(element, calls("new-2", "overview"))
    document.getElementById("chat").append(element)
    await flush()
    expect(element.hidden).toBe(false)
  })

  it("runs a changed call that asks nothing, once", async () => {
    const posted = answers()
    const element = bridge(calls("new-3", "pricing"))
    await flush()
    await flush()
    await update(element, calls("new-3", "overview"))
    await update(element, calls("new-3", "overview"))
    expect(element.getAttribute(DONE)).toBe("true")
    expect(posted()).toEqual([ran("pricing"), ran("overview")])
  })

  it("leaves a prompt nobody answered as the server renders it", async () => {
    const posted = answers()
    const element = asking(calls("new-4", "pricing"))
    element.hidden = true
    await flush()
    await update(element, calls("new-4", "overview"))
    expect(element.hidden).toBe(true)
    expect(posted()).toEqual([])
  })

  it("takes the server's word that a call is done", async () => {
    const posted = answers()
    const element = bridge(calls("done-1", "pricing"))
    element.setAttribute(DONE, "true")
    await flush()
    element.setAttribute(CALL, JSON.stringify(calls("done-1", "overview")))
    await flush()
    element.removeAttribute(DONE)
    await flush()
    expect(element.getAttribute(DONE)).toBe("true")
    expect(posted()).toEqual([])
  })

  it("posts an answer where its call said, whatever an update says by then", async () => {
    const posted = vi.spyOn(globalThis, "fetch").mockImplementation(async () => new Response("", { status: 200 }))
    const element = bridge(calls("url-1", "pricing"), "/first")
    document.addEventListener("poetry:agui:client-tool-executed", () => {
      element.setAttribute("data-poetry--agent--agui-client-tool-url-value", "/second")
    }, { once: true })
    await flush()
    await flush()
    expect(posted.mock.calls.map(([url]) => url)).toEqual(["/first"])
  })

  it("installs the versioned replace stream action once when Turbo is present", () => {
    const turbo = { StreamActions: {} }
    expect(installVersionedReplace(turbo)).toBe(true)
    expect(installVersionedReplace(turbo)).toBe(false)

    document.body.innerHTML = '<div id="row" data-version="3">old</div>'
    const template = document.createElement("template")
    template.innerHTML = '<div id="row" data-version="2">stale</div>'
    turbo.StreamActions.vreplace.call({ targetElements: [document.getElementById("row")], templateContent: template.content })
    expect(document.getElementById("row").textContent).toBe("old")
    template.innerHTML = '<div id="row" data-version="4">new</div>'
    turbo.StreamActions.vreplace.call({ targetElements: [document.getElementById("row")], templateContent: template.content })
    expect(document.getElementById("row").textContent).toBe("new")
  })
})
