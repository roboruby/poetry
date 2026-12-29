import { afterEach, beforeEach, describe, expect, it, vi } from "vitest"
import fs from "node:fs"
import path from "node:path"
import { fileURLToPath } from "node:url"
import { Application } from "@hotwired/stimulus"

import { registerPoetryMotionControllers } from "@poetry/motion"
import { morphChildren } from "../../../poetry-core/test/javascript/support/morph.js"

// A Turbo morph over an effect. The server renders none of what an effect
// writes, so a morph takes it away: what a reader sees stays as it was,
// and what the server did change is what they see next.

let application
let reduce = false
const wait = (ms) => new Promise((resolve) => setTimeout(resolve, ms))
const slot = (name) => document.querySelector(`[data-slot=${name}]`)
const m = (name) => `poetry--motion--${name}`

beforeEach(async () => {
  reduce = false
  window.matchMedia = vi.fn((query) => ({
    get matches() { return query.includes("reduced-motion") ? reduce : false },
    addEventListener: () => {},
  }))
  document.documentElement.style.setProperty("--motion-duration-normal", "60ms")
  document.documentElement.style.setProperty("--motion-spring-snappy", "400 40 1")
  application = Application.start()
  await registerPoetryMotionControllers(application)
})

afterEach(async () => {
  document.body.innerHTML = ""
  await wait(0)
  application.stop()
})

const mount = async (html, identifier) => {
  document.body.innerHTML = html
  const element = document.body.firstElementChild
  for (let i = 0; i < 100 && !application.getControllerForElementAndIdentifier(element, identifier); i++) await wait(10)
  return element
}
const morph = (html) => morphChildren(document.body, html)
const until = async (met) => {
  for (let i = 0; i < 200 && !met(); i++) await wait(5)
  expect(met()).toBe(true)
}
const pointer = (element, type, init = {}) =>
  element.dispatchEvent(Object.assign(new Event(type, { bubbles: true }),
    { pointerId: 1, pointerType: "mouse", button: 0, clientX: 0, clientY: 0, ...init }))

describe("what an effect wrote", () => {
  it.each([
    ["scroll-progress", "--scroll-progress"], ["text-reveal", "--reveal-progress"], ["parallax", "--parallax-y"]
  ])("%s keeps its place until the next scroll", async (name, property) => {
    const html = `<div data-slot="it" data-controller="${m(name)}" style="color: red;"></div>`
    const root = await mount(html, m(name))

    root.style.setProperty(property, "0.4")
    await morph(html)
    expect(root.style.getPropertyValue(property)).toBe("0.4")
    expect(root.style.color).toBe("red")
  })

  it("the spotlight stays under a pointer at rest", async () => {
    const html = `<div data-slot="spotlight-card" data-controller="${m("spotlight-card")}">x</div>`
    const root = await mount(html, m("spotlight-card"))
    root.getBoundingClientRect = () => ({ left: 0, top: 0, width: 200, height: 100 })
    pointer(root, "pointermove", { clientX: 150, clientY: 25 })
    await wait(40)
    await morph(html)

    expect(root.style.getPropertyValue("--spotlight-x")).toBe("150px")
    expect(root.style.getPropertyValue("--spotlight-opacity")).toBe("1")
  })

  it("a dock that reflows holds its sizes and its swell under a pointer at rest", async () => {
    const html = `<div data-slot="dock" data-reflow data-controller="${m("dock")}"><a>1</a><a>2</a></div>`
    const root = await mount(html, m("dock"))
    for (const item of root.children) item.getBoundingClientRect = () => ({ left: 0, top: 0, width: 40, height: 40 })
    pointer(root, "pointermove", { clientX: 20, clientY: 20 })
    const scale = () => Number(root.children[0].style.getPropertyValue("--dock-scale"))
    await until(() => scale() > 1.49)
    await wait(300)
    const before = [root, ...root.children].map((held) => [held.dataset.swelling, held.style.getPropertyValue("--dock-width")])
    await morph(html)

    expect(scale()).toBeGreaterThan(1.49)
    expect([root, ...root.children].map((held) => [held.dataset.swelling, held.style.getPropertyValue("--dock-width")])).toEqual(before)
    expect(root.dataset.swelling).toBe("")
  })

  it("what was dragged stays where it is, held or dropped", async () => {
    const html = `<div data-slot="draggable" data-controller="${m("draggable")}" data-${m("draggable")}-snap-back-value="false">x</div>`
    const root = await mount(html, m("draggable"))
    const place = () => [root.style.getPropertyValue("--motion-drag-x"), root.style.translate !== "", "dragging" in root.dataset]
    pointer(root, "pointerdown")
    pointer(root, "pointermove", { clientX: 40 })
    await morph(html)
    expect(place()).toEqual(["40px", true, true])
    pointer(root, "pointerup", { clientX: 40 })
    await morph(html)
    expect(place()).toEqual(["40px", true, false])
  })

  it("a canvas keeps the size it was drawn at", async () => {
    const html = `<div data-slot="particles" data-controller="${m("particles")}"><canvas data-${m("particles")}-target="canvas"></canvas></div>`
    HTMLCanvasElement.prototype.getContext = () => null
    const root = await mount(html, m("particles"))
    const canvas = root.firstElementChild
    canvas.width = 640
    canvas.height = 80
    canvas.setAttribute("title", "gone")
    await morph(html)

    expect([canvas.width, canvas.height, canvas.title]).toEqual([640, 80, ""])
  })

  it("the word on its way out goes on leaving", async () => {
    const word = (text, on) => `<b ${on ? "data-active" : ""} data-${m("word-rotate")}-target="word"
      style="transition-property: opacity; transition-duration: 300ms">${text}</b>`
    const html = `<div data-controller="${m("word-rotate")}" data-${m("word-rotate")}-interval-value="30">${word("a", true)}${word("b")}</div>`
    const root = await mount(html, m("word-rotate"))
    root.dispatchEvent(new Event("pointerleave"))
    await until(() => root.querySelector("[data-ending-style]") !== null)
    root.dispatchEvent(new Event("pointerenter"))
    const leaving = root.querySelector("[data-ending-style]").textContent
    await morph(html)

    expect(root.querySelector("[data-ending-style]")?.textContent).toBe(leaving)
  })
})

describe("marquee", () => {
  const marquee = (paused) => `<div data-slot="marquee" data-controller="${m("marquee")}"
      ${paused === null ? "" : `data-${m("marquee")}-paused-value="${paused}"`} ${paused ? "data-paused" : ""}>
    <button aria-pressed="${paused === true}" data-${m("marquee")}-target="pause" data-action="${m("marquee")}#toggle">Pause</button></div>`
  const held = () => [slot("marquee").hasAttribute("data-paused"), document.querySelector("button").getAttribute("aria-pressed")]

  it("a loop a person held stays held until the server renders another", async () => {
    await mount(marquee(null), m("marquee"))
    document.querySelector("button").click()
    await wait(0)
    await morph(marquee(null))
    expect(held()).toEqual([true, "true"])

    await morph(marquee(true))
    expect(held()).toEqual([true, "true"])
    await morph(marquee(false))
    expect(held()).toEqual([false, "false"])
  })
})

describe("swipe cards", () => {
  const stack = (cards, { ids = true } = {}) => `<div data-slot="swipe-cards" tabindex="0" data-controller="${m("swipe-cards")}">
    ${cards.map((card) => `<div data-slot="swipe-cards-card" ${ids ? `id="${card}"` : ""}
      data-${m("swipe-cards")}-target="card">${card}</div>`).join("")}</div>`
  const away = () => [...document.querySelectorAll("[data-slot=swipe-cards-card]")]
    .filter((card) => card.hidden && card.dataset.dismissed).map((card) => card.textContent)
  const top = () => document.querySelector("[data-top]")?.textContent
  const swipe = async (root) => {
    const before = away().length
    root.dispatchEvent(new KeyboardEvent("keydown", { key: "ArrowRight", bubbles: true }))
    await until(() => away().length > before)
  }

  it("a card swiped away stays away, and the next one is on top", async () => {
    const root = await mount(stack(["a", "b"]), m("swipe-cards"))
    await morph(stack(["a", "b"]))
    expect([away(), top()]).toEqual([[], "a"])

    await swipe(root)
    const told = []
    root.addEventListener(`${m("swipe-cards")}:swipe`, () => told.push("swipe"))
    root.addEventListener(`${m("swipe-cards")}:empty`, () => told.push("empty"))
    await morph(stack(["a", "b"]))
    expect([away(), top()]).toEqual([["a"], "b"])
    expect(root.hasAttribute("data-empty")).toBe(false)
    expect(told).toEqual([])

    await swipe(root)
    await morph(stack(["a", "b"]))
    expect([away(), top()]).toEqual([["a", "b"], undefined])
    expect(root.hasAttribute("data-empty")).toBe(true)
  })

  it("another card in a swiped one's place is there to be swiped", async () => {
    for (const ids of [true, false]) {
      const root = await mount(stack(["a", "b", "c"], { ids }), m("swipe-cards"))
      await swipe(root)
      // The server recorded the swipe, and renders the stack without that card.
      await morph(stack(["b", "c"], { ids }))
      expect([away(), top()]).toEqual([[], "b"])
    }
  })
})

describe("every effect that writes on its elements", () => {
  const FOLDER = path.join(path.dirname(fileURLToPath(import.meta.url)), "../../app/javascript/poetry/motion")
  const WRITES = /\.(set|toggle|remove)Attribute\(|\.(hidden|textContent) = |setProperty\(|\.style\.\w+ = |\buse(Spring|Drag|Canvas)\(/
  const ANSWERS = /\buse(Morph(Settle|Choice|Style)|ServedText|Spring|Drag|Canvas|CanvasThroughMorphs)\(|"turbo:(before-)?morph/

  // The effects that write and do not hear a morph, each with why.
  const HEARS_NONE = {
    number_ticker: "draws from its value, which a morph writes and which tells it of a change"
  }

  it("goes through a behavior that answers a morph, or hears it itself", () => {
    const silent = fs.readdirSync(FOLDER).filter((file) => file.endsWith("_controller.js")).filter((file) => {
      const source = fs.readFileSync(path.join(FOLDER, file), "utf8")
      return WRITES.test(source) && !ANSWERS.test(source)
    })

    expect(silent.map((file) => file.replace("_controller.js", ""))).toEqual(Object.keys(HEARS_NONE))
  })
})
