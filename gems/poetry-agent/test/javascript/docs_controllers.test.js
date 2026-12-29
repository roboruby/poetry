// The docs site's own controllers (gems/poetry-docs), which have no package
// to test them in: what each marked on its page still says what is true
// after a live update that changes nothing, and on a page Turbo kept in
// its cache, which is new markup under a new controller.
import { afterEach, describe, expect, it, vi } from "vitest"
import { Application } from "@hotwired/stimulus"
import { registerPoetryControllers } from "@poetry/controllers"
import { morphChildren } from "../../../poetry-core/test/javascript/support/morph.js"

const modules = import.meta.glob("../../../poetry-docs/app/javascript/poetry_docs/controllers/*_controller.js")
// Loads one by its identifier: docs-search imports Turbo, so not all at once.
const load = async (identifier) => {
  const file = Object.keys(modules).find((name) => name.endsWith(`/${identifier.replaceAll("-", "_")}_controller.js`))
  return (await modules[file]()).default
}
const settled = () => new Promise((resolve) => setTimeout(resolve, 0))
const one = (selector) => document.querySelector(selector)
const texts = (selector) => [...document.querySelectorAll(selector)].map((each) => each.textContent)
const type = (selector, value) => {
  one(selector).value = value
  one(selector).dispatchEvent(new Event("input", { bubbles: true }))
}

describe("the docs' controllers", () => {
  let application
  let served

  async function mount(identifier, html) {
    served = html
    document.body.innerHTML = `<div id="page">${html}</div>`
    application = Application.start()
    registerPoetryControllers(application)
    application.register(identifier, await load(identifier))
    await settled()
    return application.getControllerForElementAndIdentifier(one(`[data-controller="${identifier}"]`), identifier)
  }

  // The same page, rendered again, once what was done on it is noted.
  const morph = async () => {
    await settled()
    await morphChildren(one("#page"), served)
  }

  // Turbo keeps a clone of the page as it was left, and Back shows it.
  async function back() {
    const kept = one("#page").cloneNode(true)
    one("#page").remove()
    await settled()
    document.body.append(kept)
    await settled()
  }

  afterEach(() => {
    application.stop()
    document.body.innerHTML = ""
    vi.useRealTimers()
    vi.unstubAllGlobals()
  })

  it("the search puts its Reference group back when a live update takes it out", async () => {
    vi.stubGlobal("fetch", vi.fn(async () => ({ ok: true, text: async () => '<div data-slot="command-group">Headings</div>' })))
    vi.stubGlobal("requestIdleCallback", (callback) => setTimeout(callback, 0))
    await mount("docs-search", `<div data-controller="docs-search" data-docs-search-reference-url-value="/reference">
      <div data-slot="command-list"><div data-slot="command-group">Pages</div><hr data-slot="command-separator"></div></div>`)
    const groups = () => texts("[data-slot=command-group]")
    await vi.waitFor(() => expect(groups()).toEqual(["Pages", "Headings"]))

    await morph()
    await vi.waitFor(() => expect(groups()).toEqual(["Pages", "Headings"]))
    expect(document.querySelectorAll("hr")).toHaveLength(2)
    expect(fetch).toHaveBeenCalledTimes(1)
  })

  it("the gallery's filter counts the cards it shows after a live update", async () => {
    const card = (words) => `<li data-gallery-filter-target="card" data-words="${words}"></li>`
    await mount("gallery-filter", `<div data-controller="gallery-filter" data-gallery-filter-noun-value="charts">
      <div data-action="input->gallery-filter#filter"><input id="filter"></div>
      <p data-gallery-filter-target="count">3 charts</p>
      <section data-gallery-filter-target="group"><ul>${card("line chart")}${card("bar chart")}</ul></section>
      <section data-gallery-filter-target="group"><ul>${card("pie")}</ul></section>
      <p hidden data-gallery-filter-target="empty">None</p></div>`)
    type("#filter", "bar")
    expect(texts("[data-gallery-filter-target=count]")).toEqual(["1 of 3 charts"])
    await morph()

    expect(texts("[data-gallery-filter-target=count]")).toEqual(["1 of 3 charts"])
    expect([...document.querySelectorAll("li, section, p")].map((each) => each.hidden))
      .toEqual([false, false, true, false, true, true, true])
    type("#filter", "")
    expect(texts("[data-gallery-filter-target=count]")).toEqual(["3 charts"])
  })

  it("the community's picker counts the boxes still ticked after a live update", async () => {
    const row = (name) => `<li data-community-picker-target="row" data-text="${name}">
      <input type="checkbox" value="${name}" data-community-picker-target="box" data-action="change->community-picker#count"></li>`
    await mount("community-picker", `<form data-controller="community-picker"><input type="hidden" disabled data-community-picker-target="joined">
      <input type="search" id="search" data-community-picker-target="search" data-action="input->community-picker#narrow">
      <ul>${row("acme")}${row("beta")}</ul><p hidden data-community-picker-target="empty">None</p>
      <span data-community-picker-target="summary">0 chosen</span></form>`)
    type("#search", "be")
    one("[value=beta]").click()
    await morph()

    expect(texts("span")).toEqual(["1 chosen"])
    expect([...document.querySelectorAll("li")].map((each) => each.hidden)).toEqual([true, false])
  })

  describe("a community item's running demo", () => {
    const figure = `<figure data-controller="community-demo" data-community-demo-url-value="http://demos.test/card/"
      data-action="turbo:before-morph-element->community-demo#keep"><div data-community-demo-target="box"><img class="shot" data-community-demo-target="shot">
      <iframe class="invisible" data-community-demo-target="frame"></iframe></div>
      <span data-community-demo-target="still">Still</span><span hidden data-community-demo-target="live">Live</span></figure>`
    const shown = () => [one("iframe").classList.contains("invisible"), one("img").classList.contains("invisible"),
      one("[data-community-demo-target=still]").hidden, one("[data-community-demo-target=live]").hidden, one("div div").style.height]
    const report = () => window.dispatchEvent(new MessageEvent("message", {
      origin: "http://demos.test", source: one("iframe").contentWindow, data: { height: 300 }
    }))

    it("goes on running through a page refresh, for which Turbo keeps the page in its cache first", async () => {
      await mount("community-demo", figure)
      report()
      expect(shown()).toEqual([false, true, true, false, "300px"])
      const { src } = one("iframe")
      document.dispatchEvent(new CustomEvent("turbo:before-cache"))
      await morph()

      expect(shown()).toEqual([false, true, true, false, "300px"])
      expect(one("iframe").src).toBe(src)
    })

    it("starts from the screenshot on a page from the cache, until the demo answers again", async () => {
      await mount("community-demo", figure)
      report()
      await back()

      expect(shown()).toEqual([true, false, false, true, ""])
      expect(one("iframe").src).toContain("http://demos.test/card/#scheme=")
      report()
      expect(shown()).toEqual([false, true, true, false, "300px"])
    })
  })

  describe("the page menu", () => {
    const menu = `<div data-controller="page-menu" data-page-menu-url-value="/docs.md"><button data-action="page-menu#copy">
      <span id="label" data-page-menu-target="label">Copy page</span></button><span id="status" data-page-menu-target="status"></span></div>`
    const copy = async () => {
      vi.stubGlobal("fetch", async () => new Response("# Docs"))
      vi.stubGlobal("navigator", { clipboard: { writeText: async () => {} } })
      one("button").click()
      await vi.waitFor(() => expect(texts("#label, #status")).toEqual(["Copied", "Copied"]))
    }

    it("says what it copied through a live update, then gives its own words back", async () => {
      const controller = await mount("page-menu", menu)
      vi.useFakeTimers({ toFake: ["setTimeout", "clearTimeout"], shouldAdvanceTime: true })
      await copy()
      served = served.replace("Copy page", "Copy this page")
      await morph()
      expect(texts("#label, #status")).toEqual(["Copied", "Copied"])
      vi.advanceTimersByTime(2000)

      expect(texts("#label, #status")).toEqual(["Copy this page", ""])
      expect(controller.labelTarget.hasAttribute("data-words")).toBe(false)
      await morph()
      expect(texts("#label, #status")).toEqual(["Copy this page", ""])
    })

    it("has its own words on a page left just after a copy and come back to", async () => {
      await mount("page-menu", menu)
      await copy()
      await back()

      expect(texts("#label, #status")).toEqual(["Copy page", ""])
    })
  })

  it("the agent's page keeps its status through a live update", async () => {
    vi.stubGlobal("sessionStorage", { getItem: () => null, removeItem: () => {} })
    await mount("agent-demo", `<div data-controller="agent-demo"><button data-action="agent-demo#deactivate"></button>
      <p data-agent-demo-target="status"></p></div>`)
    one("button").click()
    await morph()

    expect(texts("p")).toEqual(["Agent deactivated and its key cleared."])
  })

  it("the WebMCP inspector keeps its tools, what is typed for one, and its log through a live update", async () => {
    const context = Object.assign(new EventTarget(), {
      getTools: async () => [{ name: "tabs.show", description: "Shows a tab", inputSchema: {} }], executeTool: async () => "done"
    })
    document.modelContext = context
    await mount("webmcp-inspector", `<div data-controller="webmcp-inspector"><p data-webmcp-inspector-target="status">Checking</p>
      <ul id="tools" data-webmcp-inspector-target="list"></ul><ul id="log" data-webmcp-inspector-target="log"></ul></div>`)
    await vi.waitFor(() => expect(texts("#tools code")).toEqual(["tabs.show"]))
    one("#tools button").click()
    await vi.waitFor(() => expect(texts("#log li")).toHaveLength(1))
    type("#tools input", '{"tab":"two"}')
    await morph()

    expect(one("div > div > p").textContent).toContain("1 tool registered")
    expect(one("#tools input").value).toBe('{"tab":"two"}')
    expect(texts("#log li")).toEqual(["tabs.show({}) → done"])
    delete document.modelContext
  })

  it("the MCP App demo keeps the app's messages and the bridge's log through a live update", async () => {
    const controller = await mount("mcp-app-demo", `<div data-controller="mcp-app-demo">
      <ul data-mcp-app-demo-target="messages"></ul><ol data-mcp-app-demo-target="log"></ol></div>`)
    controller.message({ detail: { params: { content: [{ type: "text", text: "Pro" }] } } })
    controller.log("app", "connected")
    await morph()

    expect(texts("li")).toEqual(["user: Pro", "app  connected"])
  })

  it("the font weight's hint names the weight still chosen after a live update", async () => {
    const item = (value, on) => `<button data-value="${value}" role="radio" aria-checked="${on}"></button>`
    await mount("demo-font-weight", `<div data-controller="demo-font-weight" data-action="chosen->demo-font-weight#update">
      ${item("normal", true)}${item("bold", false)}<code data-demo-font-weight-target="readout">font-normal</code></div>`)
    one("[data-value=normal]").setAttribute("aria-checked", "false")
    one("[data-value=bold]").setAttribute("aria-checked", "true")
    one("[data-value=bold]").dispatchEvent(new CustomEvent("chosen", { bubbles: true, detail: { value: "bold" } }))
    await morph()

    expect(texts("code")).toEqual(["font-bold"])

    // The element made anew around the group a page refresh kept.
    one("code").textContent = "font-normal"
    await back()
    expect(texts("code")).toEqual(["font-bold"])
  })

  it("the select lines up as its switch says after a live update", async () => {
    const value = "data-poetry--core--select-align-item-with-trigger-value"
    await mount("demo-select-align", `<div data-controller="demo-select-align" data-action="change->demo-select-align#toggle">
      <button role="switch" aria-checked="true"></button><input type="checkbox" checked>
      <div id="select" data-demo-select-align-target="select" ${value}="true"></div></div>`)
    one("[role=switch]").setAttribute("aria-checked", "false")
    one("input").click()
    expect(one("#select").getAttribute(value)).toBe("false")
    await morph()
    expect(one("#select").getAttribute(value)).toBe("false")

    // The element made anew around the switch a page refresh kept.
    one("#select").setAttribute(value, "true")
    await back()
    expect(one("#select").getAttribute(value)).toBe("false")
  })

  it("the promise toast settles on a page left while it loaded and come back to", async () => {
    const toast = (variant) => `<li id="promise-toast" data-variant="${variant}">${variant}</li>`
    vi.useFakeTimers({ toFake: ["setTimeout", "clearTimeout"], shouldAdvanceTime: true })
    await mount("demo-toast", `<div data-controller="demo-toast"><button data-action="demo-toast#create"></button>
      <ol data-demo-toast-target="toaster"></ol><template data-demo-toast-target="loading">${toast("loading")}</template>
      <template data-demo-toast-target="settled">${toast("success")}</template></div>`)
    one("button").click()
    await back()
    expect(texts("ol li")).toEqual(["loading"])
    vi.advanceTimersByTime(2000)

    expect(texts("ol li")).toEqual(["success"])

    // A page refresh sets the toaster it kept in the new page once that is up.
    one("button").click()
    const kept = one("ol")
    kept.remove()
    await back()
    one("[data-controller]").append(kept)
    await settled()
    vi.advanceTimersByTime(2000)
    expect(texts("ol li")).toEqual(["success"])
  })

  it("the copy button's tooltip offers to copy on a page left just after a copy", async () => {
    await mount("demo-copy-tooltip", `<div data-controller="demo-copy-tooltip"><button data-demo-copy-tooltip-target="trigger"></button>
      <span data-demo-copy-label>Copied!</span></div>`)

    expect(texts("span")).toEqual(["Copy to clipboard"])
  })

  describe("the scripted chat", () => {
    const turn = (n) => `<template data-demo-chat-target="turn" data-demo-preview="Question ${n}"><p data-message-id="turn-${n}-user">Q${n}</p>
      <p data-message-id="turn-${n}-assistant"><b data-demo-text="A long answer ${n}"></b></p></template>`
    const chat = `<div data-controller="demo-chat"><div id="empty" data-demo-chat-target="empty">Morning!</div>
      <div id="chat" hidden data-demo-chat-target="chat"><div data-slot="message-scroller-content"><i data-slot="message-scroller-spacer"></i></div></div>
      <div id="queue" data-demo-chat-target="queue"></div><button id="send" data-demo-chat-target="send" data-action="demo-chat#send"></button>
      <button id="reset" data-action="demo-chat#reset"></button>${turn(1)}${turn(2)}</div>`
    const now = () => ({ chat: one("#chat").hidden, empty: one("#empty").hidden, rows: texts("#chat p").map((text) => text.trim()),
      queue: texts("#queue")[0], sending: one("#send").disabled })

    it("keeps its rows, its reply and the next message through a live update", async () => {
      vi.useFakeTimers({ toFake: ["setInterval", "clearInterval"] })
      await mount("demo-chat", chat)
      await morph()
      expect(now()).toEqual({ chat: true, empty: false, rows: [], queue: "Question 1", sending: false })
      one("#send").click()
      vi.advanceTimersByTime(90)
      await morph()
      expect(now()).toEqual({ chat: false, empty: true, rows: ["Q1", "A long"], queue: "Question 2", sending: true })
      vi.advanceTimersByTime(90)

      expect(now()).toEqual({ chat: false, empty: true, rows: ["Q1", "A long answer 1"], queue: "Question 2", sending: false })
    })

    it("goes on from its last message on a page come back to, and resets to none", async () => {
      vi.useFakeTimers({ toFake: ["setInterval", "clearInterval"] })
      await mount("demo-chat", chat)
      one("#send").click()
      vi.advanceTimersByTime(45)
      await back()
      expect(now()).toEqual({ chat: false, empty: true, rows: ["Q1", "A long answer 1"], queue: "Question 2", sending: false })
      expect(one("[aria-busy]")).toBeNull()
      one("#reset").click()

      expect(now()).toEqual({ chat: true, empty: false, rows: [], queue: "Question 1", sending: false })
    })
  })
})
