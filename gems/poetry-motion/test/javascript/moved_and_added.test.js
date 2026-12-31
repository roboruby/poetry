import { afterEach, beforeEach, describe, expect, it, vi } from "vitest"
import { Application } from "@hotwired/stimulus"

import { registerPoetryMotionControllers } from "@poetry/motion"
import { morphChildren } from "../../../poetry-core/test/javascript/support/morph.js"

// What a stream or a morph does to an effect that is under way: an item it
// adds takes part, one it takes away leaves nothing behind, and an element
// it moves connects again and does not play again.

let application
let reduce = false
const wait = (ms) => new Promise((resolve) => setTimeout(resolve, ms))
const m = (name) => `poetry--motion--${name}`
const until = (met) => vi.waitFor(met, { timeout: 2000, interval: 5 })

beforeEach(async () => {
  reduce = false
  window.matchMedia = vi.fn((query) => ({
    get matches() { return query.includes("reduced-motion") ? reduce : false },
    addEventListener: () => {},
  }))
  document.documentElement.style.setProperty("--motion-duration-normal", "60ms")
  document.documentElement.style.setProperty("--motion-spring-snappy", "400 40 1")
  document.documentElement.style.setProperty("--motion-spring-gentle", "170 26 1")
  application = Application.start()
  await registerPoetryMotionControllers(application)
})

afterEach(async () => {
  document.body.innerHTML = ""
  await wait(0)
  application.stop()
})

const mount = async (html, name) => {
  document.body.innerHTML = html
  const element = document.body.firstElementChild
  for (let i = 0; i < 200 && !application.getControllerForElementAndIdentifier(element, m(name)); i++) await wait(5)
  return element
}
const fragment = (html) => document.createRange().createContextualFragment(html)
const move = (element) => document.body.append(document.createElement("p"), element)

describe("swipe cards", () => {
  const card = (name, id = true) =>
    `<div data-slot="swipe-cards-card" ${id ? `id="${name}"` : ""} data-${m("swipe-cards")}-target="card">${name}</div>`
  const stack = (names, id) => `<div data-slot="swipe-cards" data-controller="${m("swipe-cards")}">${
    names.map((name) => card(name, id)).join("")}</div>`
  const cards = () => [...document.querySelectorAll("[data-slot=swipe-cards-card]")]
  // Each card by its name, the one on top starred and the swiped ones struck.
  const said = () => cards().map((each) => `${each.textContent}${each.hasAttribute("data-top") ? "*" : ""}${each.hidden ? "-" : ""}`).join(" ")
  const pointer = (element, type, clientX) => element.dispatchEvent(Object.assign(new Event(type, { bubbles: true }),
    { pointerId: 1, pointerType: "mouse", button: 0, clientX, clientY: 0 }))
  const drag = async (name) => {
    const element = cards().find((each) => each.textContent === name)
    pointer(element, "pointerdown", 0)
    pointer(element, "pointermove", 150)
    expect(element.style.getPropertyValue("--swipe-rotate")).toBe("7.5deg")
    pointer(element, "pointerup", 150)
    await until(() => expect(element.hidden).toBe(true))
    await wait(0)
  }

  it("swipes a card a stream appends, and shows the stack is not empty", async () => {
    const root = await mount(stack(["a"]), "swipe-cards")
    await drag("a")
    expect(root.hasAttribute("data-empty")).toBe(true)

    root.append(fragment(card("b")))
    await wait(0)
    expect([said(), root.hasAttribute("data-empty")]).toEqual(["a- b*", false])
    await drag("b")
    expect([said(), root.hasAttribute("data-empty")]).toEqual(["a- b-", true])
  })

  it("keeps the top card on top of one put before it, which comes next", async () => {
    const root = await mount(stack(["a", "b"]), "swipe-cards")
    root.prepend(fragment(card("x")))
    await wait(0)
    expect(said()).toBe("x a* b")
    await drag("a")
    expect(said()).toBe("x* a- b")
    await drag("x")
    expect(said()).toBe("x- a- b*")
  })

  it("goes on to the next card when the top one is taken away, and tells no one", async () => {
    const root = await mount(stack(["a", "b"]), "swipe-cards")
    const told = []
    for (const type of ["swipe", "empty"]) root.addEventListener(`${m("swipe-cards")}:${type}`, () => told.push(type))
    const [a, b] = cards()
    a.remove()
    await wait(0)
    expect(said()).toBe("b*")

    // Nothing of the stack is left on the card.
    pointer(a, "pointerdown", 0)
    pointer(a, "pointermove", 150)
    expect([a.style.length, "dragging" in a.dataset]).toEqual([0, false])

    b.remove()
    await wait(0)
    expect(root.hasAttribute("data-empty")).toBe(true)
    expect(told).toEqual([])
  })

  it.each([true, false])("follows its cards through a morph that puts one before them (ids: %s)", async (ids) => {
    await mount(stack(["a", "b", "c"], ids), "swipe-cards")
    await drag("a")
    await morphChildren(document.body, stack(["x", "a", "b", "c", "d"], ids))
    expect(said()).toBe("x a- b* c d")
    await drag("b")
    expect(said()).toBe("x* a- b- c d")
    await drag("d")
    expect(said()).toBe("x* a- b- c d-")
  })

  it("keeps the card on top where the server only writes it anew", async () => {
    const root = await mount(stack(["a", "b"], false), "swipe-cards")
    root.prepend(fragment(card("x", false)))
    await wait(0)
    await morphChildren(document.body, stack(["x", "a, seen", "b"], false))
    expect(said()).toBe("x a, seen* b")
  })

  it("keeps what was swiped when the stack itself is moved", async () => {
    const root = await mount(stack(["a", "b", "c"]), "swipe-cards")
    await drag("a")
    move(root)
    await wait(0)
    expect(said()).toBe("a- b* c")
    await drag("b")
    expect(said()).toBe("a- b- c*")
  })
})

describe("word rotate", () => {
  const word = (text, on) => `<b ${on ? "data-active" : ""} data-${m("word-rotate")}-target="word">${text}</b>`
  const rotate = (words, { interval = 40, rounds = 1 } = {}) => `<div data-controller="${m("word-rotate")}"
    data-${m("word-rotate")}-interval-value="${interval}" data-${m("word-rotate")}-rounds-value="${rounds}">${
    words.map((text, index) => word(text, index === 0)).join("")}</div>`
  const active = () => [...document.querySelectorAll("b[data-active]")].map((each) => each.textContent).join("+")
  const hold = (root) => root.dispatchEvent(new Event("pointerenter"))
  const go = (root) => root.dispatchEvent(new Event("pointerleave"))
  // Every word shown from now on until the rotation has been still for a while.
  const shown = async () => {
    const seen = [active()]
    for (let still = 0; still < 40; still++) {
      await wait(5)
      if (seen.at(-1) !== active()) { seen.push(active()); still = 0 }
    }
    return seen
  }

  it("gives a word a stream appends its turn, and ends on the first after it", async () => {
    const root = await mount(rotate(["a", "b"]), "word-rotate")
    root.append(fragment(word("c")))
    expect((await shown()).slice(-3)).toEqual(["b", "c", "a"])
  })

  it("starts to turn when a second word comes, and stops when one is left", async () => {
    const root = await mount(rotate(["a"], { rounds: 0 }), "word-rotate")
    await wait(100)
    expect(active()).toBe("a")
    root.append(fragment(word("b")))
    await until(() => expect(active()).toBe("b"))
    root.firstElementChild.remove()
    expect(await shown()).toEqual(["b"])
  })

  it("shows the next word at once when the one showing is taken away", async () => {
    const root = await mount(rotate(["a", "b", "c"]), "word-rotate")
    await until(() => expect(active()).toBe("b"))
    hold(root)
    root.children[1].remove()
    await wait(0)
    expect(active()).toBe("c")

    // The last one gone, it is back at the start: the round is done.
    root.children[1].remove()
    root.append(fragment(word("d")))
    await wait(0)
    go(root)
    expect((await shown()).at(-1)).toBe("a")
  })

  it("does not count a round when the first word is taken away", async () => {
    const root = await mount(rotate(["a", "b", "c"], { interval: 60 }), "word-rotate")
    root.firstElementChild.remove()
    await wait(0)
    expect(await shown()).toEqual(["b", "c", "b"])
  })

  it("stays on its word through a morph that puts words around it", async () => {
    const root = await mount(rotate(["a", "b", "c"]), "word-rotate")
    await until(() => expect(active()).toBe("b"))
    hold(root)
    await morphChildren(document.body, rotate(["x", "a", "b", "c", "d"]))
    expect(active()).toBe("b")
    go(root)
    expect(await shown()).toEqual(["b", "c", "d", "x"])
  })

  it("shows the first word in the page Turbo caches, and its own again when that page stays and is morphed", async () => {
    const root = await mount(rotate(["a", "b", "c"]), "word-rotate")
    await until(() => expect(active()).toBe("b"))
    hold(root)
    document.dispatchEvent(new Event("turbo:before-cache"))
    expect(active()).toBe("a")

    await morphChildren(document.body, rotate(["a", "b", "c"]))
    expect(active()).toBe("b")
    go(root)
    expect(await shown()).toEqual(["b", "c", "a"])
  })

  it("goes on from its word when it is moved, and stays done once it is done", async () => {
    const root = await mount(rotate(["a", "b", "c"]), "word-rotate")
    await until(() => expect(active()).toBe("b"))
    move(root)
    expect(await shown()).toEqual(["b", "c", "a"])
    move(root)
    root.append(fragment(word("d")))
    expect(await shown()).toEqual(["a"])
  })
})

describe("an effect whose element moves", () => {
  const text = (name, says, value = "") => `<span data-controller="${m(name)}" data-${m(name)}-trigger-value="load" ${value}>
    <i aria-hidden="true" data-${m(name)}-target="display">${says}</i></span>`
  const effects = [
    ["typewriter", `data-${m("typewriter")}-speed-value="20"`], ["scramble", `data-${m("scramble")}-duration-value="300"`]
  ]
  const display = () => document.querySelector("i").textContent
  // What the display shows until it stands on the text.
  const watch = async (end) => {
    const seen = []
    await until(() => {
      seen.push(display())
      expect(display()).toBe(end)
    })
    return seen
  }

  it.each(effects)("%s does not play again, nor start again in the middle", async (name, value) => {
    const root = await mount(text(name, "Hello there you", value), name)
    await until(() => expect(display()).toMatch(/^Hello.*/))
    expect(display()).not.toBe("Hello there you")
    move(root)
    await wait(0)
    const seen = await watch("Hello there you")
    expect(seen.length).toBeGreaterThan(1)
    expect(seen.every((each) => each.startsWith("Hello"))).toBe(true)

    move(root)
    await wait(30)
    expect(display()).toBe("Hello there you")
  })

  it.each(effects)("%s plays another text the morph that moved it brings", async (name, value) => {
    const root = await mount(text(name, "Hello", value), name)
    await watch("Hello")
    const passed = morphChildren(document.body, text(name, "Good evening", value))
    move(root)
    await passed
    await wait(5)
    expect(display()).not.toBe("Good evening")
    await watch("Good evening")
  })

  it.each(effects)("%s that showed its text at once does not play it later", async (name, value) => {
    reduce = true
    const root = await mount(text(name, "Hello", value), name)
    reduce = false
    move(root)
    await wait(30)
    expect(display()).toBe("Hello")
  })

  it.each(effects)("%s shows another text at once where motion is reduced since, and leaves it so", async (name, value) => {
    const root = await mount(text(name, "Hello", value), name)
    await watch("Hello")
    reduce = true
    await morphChildren(document.body, text(name, "Good evening", value))
    expect(display()).toBe("Good evening")
    reduce = false
    move(root)
    await wait(30)
    expect(display()).toBe("Good evening")
  })

  describe("number ticker", () => {
    const name = "number-ticker"
    const ticker = `<span data-controller="${m(name)}" data-${m(name)}-value-value="1000" data-${m(name)}-trigger-value="load">
      <i aria-hidden="true" data-${m(name)}-target="display">1,000</i></span>`
    const number = () => Number(display().replace(",", ""))

    it("goes on counting from the number it showed, and does not count again", async () => {
      const root = await mount(ticker, name)
      await until(() => {
        expect(number()).toBeGreaterThan(200)
        expect(number()).toBeLessThan(900)
      })
      const before = number()
      move(root)
      await wait(0)
      const seen = (await watch("1,000")).map((each) => Number(each.replace(",", "")))
      expect(seen[0]).toBeLessThan(1000)
      expect(Math.min(...seen)).toBeGreaterThanOrEqual(before)

      // The spring may still settle by a digit; what it never does is start again.
      move(root)
      const after = []
      for (let i = 0; i < 10; i++) {
        await wait(5)
        after.push(number())
      }
      expect(Math.min(...after)).toBeGreaterThan(990)
      await until(() => expect(display()).toBe("1,000"))
    })

    it("counts on to a number that changed as it moved", async () => {
      const root = await mount(ticker, name)
      await until(() => expect(number()).toBeLessThan(900))
      await watch("1,000")
      root.setAttribute(`data-${m(name)}-value-value`, "2000")
      root.querySelector("i").textContent = "2,000"
      move(root)
      await wait(0)
      const seen = (await watch("2,000")).map((each) => Number(each.replace(",", "")))
      expect(seen[0]).toBeLessThan(2000)
      expect(Math.min(...seen)).toBeGreaterThanOrEqual(1000)
    })
  })
})
