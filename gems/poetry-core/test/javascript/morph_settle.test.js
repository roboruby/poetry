// A morph that changes nothing changes nothing: what a controller had
// written on its own elements still says what is true afterwards, and
// where the server did change something, its word stands and every part
// agrees with it. poetry-ui's test:morph_state gate proves the same with
// Turbo in a browser.
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest"
import fs from "node:fs"
import path from "node:path"
import { fileURLToPath } from "node:url"
import { Application } from "@hotwired/stimulus"
import { registerPoetryControllers } from "@poetry/controllers"
import { useMorphSettle, useMorphStyle } from "@poetry/controllers/behaviors/morph_settle"
import ScrollSpyController from "@poetry/controllers/scroll_spy_controller"
import { teardown } from "@poetry/controllers/helpers/scope"
import { morphChildren } from "./support/morph"

const nextFrame = () => new Promise((resolve) => setTimeout(resolve, 0))
const el = (id) => document.getElementById(id)
const id = (name) => `poetry--core--${name}`
const key = (target, name) => target.dispatchEvent(new KeyboardEvent("keydown", { key: name, bubbles: true, cancelable: true }))
const type = (input, value) => {
  input.value = value
  input.dispatchEvent(new Event("input", { bubbles: true }))
}

describe("useMorphSettle", () => {
  let host

  beforeEach(() => {
    document.body.innerHTML = `<div id="host"><p id="one">One</p><p id="two">Two</p></div>`
    host = { element: el("host") }
  })

  afterEach(() => teardown(host))

  const reach = (element) => element.dispatchEvent(new CustomEvent("turbo:before-morph-element", { bubbles: true }))

  it("notes before the first write and settles once, after the last", async () => {
    const said = []

    useMorphSettle(host, (noted) => said.push([noted, el("one").textContent]), { note: () => el("one").textContent })
    reach(el("one"))
    el("one").textContent = "Uno"
    reach(el("two"))
    expect(said).toEqual([])
    await nextFrame()

    expect(said).toEqual([["One", "Uno"]])
    reach(el("two"))
    await nextFrame()
    expect(said).toEqual([["One", "Uno"], ["Uno", "Uno"]])
  })

  it("leaves an element the morph took away alone, and stops with the controller", async () => {
    const settle = vi.fn()

    useMorphSettle(host, settle)
    reach(el("one"))
    host.element.remove()
    await nextFrame()
    expect(settle).not.toHaveBeenCalled()

    document.body.append(host.element)
    teardown(host)
    reach(el("one"))
    await nextFrame()
    expect(settle).not.toHaveBeenCalled()
  })

  it("useMorphStyle puts a script's own properties back, but for one the server now sets", async () => {
    useMorphStyle(host, el("one"), ["--at", "translate"])
    el("one").style.cssText = "color: red; --at: 4; translate: 3px"
    reach(el("one"))
    el("one").style.cssText = "color: blue; translate: 9px"
    await nextFrame()

    expect(el("one").style.getPropertyValue("--at")).toBe("4")
    expect(el("one").style.translate).toBe("9px")
    expect(el("one").style.color).toBe("blue")
  })
})

describe("a morph over what a controller wrote", () => {
  let application
  let served

  async function mount(html) {
    served = html
    document.body.innerHTML = `<div id="page">${html}</div>`
    application = Application.start()
    registerPoetryControllers(application)
    application.register(id("scroll-spy"), ScrollSpyController)
    await nextFrame()
    await nextFrame()
  }

  // A turn first: what a person did is noted once the task it happened in ends.
  const morph = async (html = served) => {
    await nextFrame()
    await morphChildren(el("page"), html)
  }
  // The page as it reads, whatever order the attributes were written in.
  const drawn = () => [...el("page").querySelectorAll("*")].map((element) =>
    [element.id, ...[...element.attributes].map(({ name, value }) => `${name}="${value}"`).sort()].join(" "))

  // The events an app listens to, heard at the page from here on.
  function hear(...names) {
    const heard = []

    for (const name of names) el("page").addEventListener(name, () => heard.push(name))
    return heard
  }

  afterEach(async () => {
    document.body.replaceChildren()
    await nextFrame()
    application?.stop()
    application = null
  })

  const accordion = (open, { collapsible = false, type: kind = "single" } = {}) => `
    <div id="root" data-controller="${id("accordion")}" data-${id("accordion")}-type-value="${kind}"
         data-${id("accordion")}-collapsible-value="${collapsible}">
      ${["a", "b", "c"].map((value) => `
        <div id="item-${value}" data-slot="accordion-item" ${open.includes(value) ? "data-open" : "data-closed"}>
          <button id="trigger-${value}" data-slot="accordion-trigger" aria-expanded="${open.includes(value)}"
                  data-action="${id("accordion")}#toggle">${value}</button>
          <div id="panel-${value}" data-slot="accordion-content" ${open.includes(value) ? "data-open" : "data-closed hidden"}>${value}</div>
        </div>`).join("")}
    </div>`

  const panels = () => ["a", "b", "c"].map((value) => {
    const [item, trigger, panel] = ["item", "trigger", "panel"].map((part) => el(`${part}-${value}`))
    const says = [item.hasAttribute("data-open"), !item.hasAttribute("data-closed"),
      trigger.getAttribute("aria-expanded") === "true", trigger.hasAttribute("data-panel-open"),
      !panel.hidden, panel.hasAttribute("data-open"), !panel.hasAttribute("data-closed")]

    return new Set(says).size === 1 ? says[0] : says
  })

  it("Accordion: each trigger and panel says what its item does", async () => {
    await mount(accordion(["a"]))
    const before = drawn()

    await morph()
    expect(drawn()).toEqual(before)

    el("trigger-b").click()
    const heard = hear("poetry:state-change", "poetry:accordion:open", "poetry:accordion:close")
    await morph()
    expect(panels()).toEqual([false, true, false])
    expect(el("trigger-b").getAttribute("aria-disabled")).toBe("true")
    expect(el("trigger-a").hasAttribute("aria-disabled")).toBe(false)
    expect(heard).toEqual([])
  })

  it("Accordion: another item the server opens is opened, and one a person has open stays the only one", async () => {
    await mount(accordion(["a"]))
    await morph(accordion(["c"]))
    expect(panels()).toEqual([false, false, true])

    el("trigger-b").click()
    await morph(accordion(["a"]))
    expect(panels()).toEqual([false, true, false])
  })

  it("Accordion: with several open at once each item is its own", async () => {
    await mount(accordion(["a"], { type: "multiple" }))
    el("trigger-b").click()
    await morph(accordion(["a", "c"], { type: "multiple" }))

    expect(panels()).toEqual([true, true, true])
  })

  it("Accordion: leaves one inside a panel to its own controller", async () => {
    const nested = accordion(["a"]).replace(">a</div>", `>${accordion(["b"]).replaceAll('id="', 'id="in-')}</div>`)

    await mount(nested)
    const before = drawn()
    await morph()

    expect(drawn()).toEqual(before)
  })

  const collapsible = (open) => `
    <div id="root" data-controller="${id("state")}" ${open ? "data-open" : "data-closed"}>
      <button id="trigger" data-${id("state")}-target="trigger" data-action="${id("state")}#toggle"
              aria-expanded="${open}">More</button>
      <div id="content" data-${id("state")}-target="content" ${open ? "data-open" : "data-closed hidden"}>Text</div>
    </div>`

  it("Collapsible: the content keeps the sizes it rests at, and follows the element", async () => {
    await mount(collapsible(true))
    const before = drawn()

    expect(el("content").style.getPropertyValue("--collapsible-panel-height")).toBe("auto")
    await morph()
    expect(drawn()).toEqual(before)

    const heard = hear("poetry:state-change")
    await morph(collapsible(false))
    expect(el("content").hidden).toBe(true)
    expect(el("trigger").getAttribute("aria-expanded")).toBe("false")
    expect(el("trigger").hasAttribute("data-panel-open")).toBe(false)
    await morph(collapsible(true))
    expect(el("content").hidden).toBe(false)
    expect(el("content").style.getPropertyValue("--collapsible-panel-height")).toBe("auto")
    expect(el("trigger").hasAttribute("data-panel-open")).toBe(true)
    expect(heard).toEqual([])
  })

  it("Collapsible: one on its way open goes on by the size it was given", async () => {
    await mount(collapsible(false))
    await nextFrame()
    el("trigger").click()
    el("content").style.setProperty("--collapsible-panel-height", "80px")
    await nextFrame()
    await morphChildren(el("page"), served)

    expect(el("content").hidden).toBe(false)
    expect(el("content").style.getPropertyValue("--collapsible-panel-height")).toBe("80px")
    await vi.waitFor(() => expect(el("content").style.getPropertyValue("--collapsible-panel-height")).toBe("auto"))
  })

  it("Accordion: a panel on its way open goes on by the height it was given", async () => {
    await mount(accordion([], { collapsible: true }))
    el("trigger-b").click()
    el("panel-b").style.setProperty("--accordion-panel-height", "80px")
    expect(el("panel-b").hasAttribute("data-transitioning")).toBe(true)
    await nextFrame()
    await morphChildren(el("page"), served)

    expect(el("panel-b").style.getPropertyValue("--accordion-panel-height")).toBe("80px")
    expect(el("panel-b").hasAttribute("data-transitioning")).toBe(true)
  })

  it("Collapsible: one whose server says nothing of its state keeps the one it was given", async () => {
    await mount(`<div id="root" data-controller="${id("state")}" data-${id("state")}-state-value="open"></div>`)
    await morph()

    expect(el("root").hasAttribute("data-open")).toBe(true)
  })

  const tabs = (active, values = ["one", "two", "three"]) => `
    <div id="root" data-controller="${id("tabs")}">
      <div id="list" role="tablist" data-controller="${id("roving-focus")}">
        ${values.map((value) => `<button id="tab-${value}" data-slot="tabs-trigger" data-poetry-collection-item data-value="${value}"
          ${value === active ? 'data-active aria-selected="true" tabindex="0"' : 'aria-selected="false" tabindex="-1"'}
          data-action="click->${id("tabs")}#activate">${value}</button>`).join("")}
      </div>
      ${values.map((value) => `<div id="pane-${value}" data-slot="tabs-content" data-value="${value}"
          ${value === active ? "" : "hidden data-hidden"}>${value}</div>`).join("")}
    </div>`

  const shown = (values = ["one", "two", "three"]) => ({
    active: values.filter((value) => el(`tab-${value}`).hasAttribute("data-active")).join(),
    selected: values.filter((value) => el(`tab-${value}`).getAttribute("aria-selected") === "true").join(),
    stop: values.filter((value) => el(`tab-${value}`).getAttribute("tabindex") === "0").join(),
    pane: values.filter((value) => !el(`pane-${value}`).hidden).join()
  })
  const only = (value) => ({ active: value, selected: value, stop: value, pane: value })

  it("Tabs: the tab a person went to stays until the server shows another", async () => {
    await mount(tabs("one"))
    el("tab-two").click()
    const heard = hear("poetry:state-change", "poetry:tabs:change")

    await morph()
    expect(shown()).toEqual(only("two"))
    await morph(tabs("three"))
    expect(shown()).toEqual(only("three"))
    await morph(tabs("three"))
    expect(shown()).toEqual(only("three"))
    expect(heard).toEqual([])
  })

  it("Tabs: a tab that is gone gives way to the server's", async () => {
    await mount(tabs("one"))
    el("tab-three").click()
    await morph(tabs("one", ["one", "two"]))

    expect(shown(["one", "two"])).toEqual(only("one"))
  })

  it("a group with a roving tab stop says its direction again", async () => {
    await mount(`<div id="root" data-controller="${id("roving-focus")}" data-${id("roving-focus")}-orientation-value="vertical">
      <button data-poetry-collection-item>A</button><button data-poetry-collection-item>B</button></div>`)
    const before = drawn()

    expect(el("root").getAttribute("data-orientation")).toBe("vertical")
    await morph()
    expect(drawn()).toEqual(before)
  })

  it("Carousel: the button with nothing left on its side stays disabled, and no slide is told of", async () => {
    await mount(`<div data-controller="${id("carousel")}">
      <div data-${id("carousel")}-target="viewport"><div data-slot="carousel-item"></div><div data-slot="carousel-item"></div></div>
      <button id="previous" data-${id("carousel")}-target="previous"></button>
      <button id="next" data-${id("carousel")}-target="next"></button></div>`)
    const before = drawn()
    const heard = hear("poetry:carousel:select")

    expect(el("previous").disabled).toBe(true)
    await morph()
    expect(drawn()).toEqual(before)
    expect(heard).toEqual([])
  })

  const split = (left) => `<div id="group" data-controller="${id("resizable")}" data-orientation="horizontal">
    <div id="left" data-slot="resizable-panel" style="flex: ${left} 1 0px"></div>
    <div id="handle" data-slot="resizable-handle" role="separator" tabindex="0" data-action="keydown->${id("resizable")}#keydown"></div>
    <div id="right" data-slot="resizable-panel" style="flex: ${100 - left} 1 0px"></div></div>`
  const sizes = () => [el("left").style.flexGrow, el("right").style.flexGrow, el("handle").getAttribute("aria-valuenow")].map(Number)

  it("Resizable: the sizes a person set stay until the server renders others", async () => {
    await mount(split(50))
    await morph()
    expect(sizes()).toEqual([50, 50, 50])

    key(el("handle"), "End")
    const set = sizes()
    const heard = hear("poetry:resizable:resize")
    expect(set[0]).toBeGreaterThan(50)
    await morph()
    expect(sizes()).toEqual(set)
    await morph(split(30))
    expect(sizes()).toEqual([30, 70, 30])
    await morph(split(30))
    expect(sizes()).toEqual([30, 70, 30])
    expect(heard).toEqual([])
  })

  const palette = (items = ["Calendar", "Calculator", "Mail"]) => `<div id="root" data-controller="${id("command")}">
    <input id="input" data-slot="command-input" aria-controls="list" data-action="input->${id("command")}#filterInput keydown->${id("command")}#keydown">
    <div id="list" data-slot="command-list">${items.map((name) =>
      `<div id="${name}" role="option" data-slot="command-item" data-poetry-collection-item data-value="${name}">${name}</div>`).join("")}</div></div>`
  const offered = () => [...el("list").children].filter((item) => !item.hidden).map((item) => item.id)
  const lit = () => [...el("list").querySelectorAll("[data-highlighted]")].map((item) => item.id)

  it("Command: the highlight keeps its place, and the options stay filtered by what was typed", async () => {
    await mount(palette())
    key(el("input"), "ArrowDown")
    expect(lit()).toEqual(["Calculator"])
    await morph()
    expect(lit()).toEqual(["Calculator"])
    expect(el("input").getAttribute("aria-activedescendant")).toBe("Calculator")

    type(el("input"), "mail")
    expect(offered()).toEqual(["Mail"])
    await morph()
    expect(offered()).toEqual(["Mail"])
    expect(lit()).toEqual(["Mail"])
  })

  it("Search field: it is not empty while a person's text is in it", async () => {
    await mount(`<div id="field" data-controller="${id("search-field")}" data-empty>
      <input id="input" data-${id("search-field")}-target="input" data-action="input->${id("search-field")}#changed">
      <button id="clear" hidden data-${id("search-field")}-target="clear"></button></div>`)
    type(el("input"), "ruby")
    await morph()

    expect(el("input").value).toBe("ruby")
    expect(el("field").hasAttribute("data-empty")).toBe(false)
    expect(el("clear").hidden).toBe(false)
  })

  it("Sensitive input: a value a person revealed stays shown", async () => {
    const name = id("sensitive-input")

    await mount(`<div id="root" data-controller="${name}" data-state="masked" data-${name}-masked-label-value="Key, masked.">
      <span id="mask" data-${name}-target="mask" data-action="keydown->${name}#maskKeydown">•••</span>
      <input id="input" type="password" value="s3cret" data-${name}-target="input"></div>`)
    const masked = drawn()

    await morph()
    expect(drawn()).toEqual(masked)

    key(el("mask"), "Enter")
    const revealed = drawn()
    expect(el("input").type).toBe("text")
    await morph()
    expect(drawn()).toEqual(revealed)
  })

  describe("Sensitive input: a reveal is of the value that was revealed", () => {
    const name = id("sensitive-input")
    const secret = (value) => `<div id="root" data-controller="${name}" data-state="${value ? "masked" : "empty"}"
      data-${name}-masked-label-value="Key, masked." data-${name}-hidden-message-value="Value hidden"
      data-action="focusout->${name}#blurred">
      <span id="mask" data-${name}-target="mask" data-action="keydown->${name}#maskKeydown">•••</span>
      <input id="input" type="password" value="${value}" data-${name}-target="input" data-action="input->${name}#changed">
      <button id="eye" type="button" data-${name}-target="toggle" hidden>eye</button></div>`
    let heard

    const field = async (value, beside = "") => {
      heard = []
      await mount(secret(value) + beside)
      for (const act of ["reveal", "mask"]) el("root").addEventListener(`poetry:sensitive-input:${act}`, () => heard.push(act))
    }

    const expectMasked = () => {
      expect(el("root").dataset.state).toBe("masked")
      expect(el("input").type).toBe("password")
      expect(el("input").getAttribute("aria-hidden")).toBe("true")
      expect(el("eye").hidden).toBe(true)
      expect(heard).toEqual([])
    }

    it.each(["input", "eye"])("another value from the server is masked, and focus on the %s goes to the mask", async (focused) => {
      await field("s3cret")
      key(el("mask"), "Enter")
      el(focused).focus()
      heard.length = 0
      await morphChildren(el("page"), secret("rotated"))
      await nextFrame()

      expect(el("input").value).toBe("rotated")
      expectMasked()
      expect(document.activeElement).toBe(el("mask"))
    })

    it("leaves focus that was elsewhere where it was", async () => {
      await field("s3cret", `<button id="other">Other</button>`)
      key(el("mask"), "Enter")
      heard.length = 0
      // Where a script moved it, without the field hearing it go.
      el("root").removeAttribute("data-action")
      await nextFrame()
      el("other").focus()
      await morphChildren(el("page"), `${secret("rotated")}<button id="other">Other</button>`)

      expectMasked()
      expect(document.activeElement).toBe(el("other"))
    })

    it("a value from the server is masked in a field a person typed in and emptied", async () => {
      await field("")
      type(el("input"), "abc")
      type(el("input"), "")
      await morphChildren(el("page"), secret("rotated"))

      expect(el("input").value).toBe("rotated")
      expectMasked()
    })

    it("text a person typed over the server's stays shown", async () => {
      await field("s3cret")
      key(el("mask"), "Enter")
      type(el("input"), "my own")
      await morphChildren(el("page"), secret("rotated"))

      expect(el("input").value).toBe("my own")
      expect(el("root").dataset.state).toBe("revealed")
      expect(el("input").type).toBe("text")
      expect(el("eye").hidden).toBe(false)
    })

    it("a field the server empties is empty, and keeps focus in it", async () => {
      await field("s3cret")
      key(el("mask"), "Enter")
      el("eye").focus()
      await morphChildren(el("page"), secret(""))

      expect(el("root").dataset.state).toBe("empty")
      expect(document.activeElement).toBe(el("input"))
    })
  })

  it("Tag Group: an empty one is still a group that takes focus", async () => {
    await mount(`<div id="grid" data-controller="${id("tag-group")}" role="grid" aria-live="off"></div>`)
    expect(el("grid").getAttribute("role")).toBe("group")
    el("grid").focus()
    expect(el("grid").getAttribute("aria-live")).toBe("polite")
    const before = drawn()
    await morph()

    expect(drawn()).toEqual(before)
  })

  it("Scroll spy: the section on screen stays marked, and is not told of again", async () => {
    const name = id("scroll-spy")

    await mount(`<nav data-controller="${name}"><a id="link" href="#usage" data-${name}-target="link">Usage</a></nav>
      <section id="usage"></section>`)
    const heard = hear(`${name}:changed`)
    expect(el("link").hasAttribute("data-active")).toBe(true)
    await morph()

    expect(el("link").hasAttribute("data-active")).toBe(true)
    expect(heard).toEqual([])
  })

  it("a copy button keeps its tick for as long as it had left", async () => {
    vi.stubGlobal("navigator", Object.assign(Object.create(navigator), { clipboard: { writeText: async () => {} } }))
    await mount(`<div id="copy" data-controller="${id("clipboard-text")}" data-${id("clipboard-text")}-text-value="abc">
      <button id="button" data-action="${id("clipboard-text")}#copy">Copy</button></div>`)
    await morph()
    expect(el("copy").hasAttribute("data-copied")).toBe(false)

    el("button").click()
    await nextFrame()
    await morph()
    expect(el("copy").hasAttribute("data-copied")).toBe(true)
    vi.unstubAllGlobals()
  })
})

// What writes on its own elements asks what a morph leaves of it. The
// sweep reads each controller's source, so a new one that forgets is
// caught; that it is answered rightly is held by the tests above, by each
// controller's own and by the browser gate.
describe("every controller that writes on its elements", () => {
  const FOLDER = path.join(path.dirname(fileURLToPath(import.meta.url)), "../../app/javascript/poetry/core")
  const WRITES = /\.(set|toggle|remove)Attribute\(|\b(set|mark)State\(|\.style\.|\.(hidden|disabled|textContent) = |\bdataset\.\w+ = |setProperty\(/
  const ANSWERS = /\buseMorph(Settle|Choice|Style)\(|"turbo:(before-)?morph/

  const POPUP = "writes for an open popup; what one closed says is the server's"
  const MARKUP = "answers from the component's markup, as its turbo:morph-element action"
  const GUARDED = "writes only what the morph guard keeps"

  // The controllers that write and do not hear a morph, each with why.
  const HEARS_NONE = {
    autocomplete: POPUP,
    composer: MARKUP,
    composer_menu: MARKUP,
    context_menu: POPUP,
    dialog: GUARDED,
    dictation: MARKUP,
    dismissable: POPUP,
    drawer: POPUP,
    focus_scope: POPUP,
    hover_card: POPUP,
    menu: POPUP,
    menubar: POPUP,
    navigation_menu: POPUP,
    popover: POPUP,
    popper: POPUP,
    pressed: GUARDED,
    reply_announcer: "silences a finished row for the moment of the change alone",
    sheet: POPUP,
    table_resize: MARKUP,
    table_tree: MARKUP,
    toast: "lives in the toaster, which no morph reaches",
    toaster: "is data-turbo-permanent: no morph reaches it",
    tooltip: POPUP
  }

  it("hears a morph, or says here why it need not", () => {
    const silent = fs.readdirSync(FOLDER).filter((file) => file.endsWith("_controller.js")).filter((file) => {
      const source = fs.readFileSync(path.join(FOLDER, file), "utf8")
      return WRITES.test(source) && !ANSWERS.test(source)
    })

    expect(silent.map((file) => file.replace("_controller.js", ""))).toEqual(Object.keys(HEARS_NONE))
  })
})
