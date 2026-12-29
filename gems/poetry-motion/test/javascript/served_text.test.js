import { afterEach, beforeEach, describe, expect, it, vi } from "vitest"
import { Application } from "@hotwired/stimulus"

import { registerPoetryMotionControllers } from "@poetry/motion"
import { morphChildren } from "../../../poetry-core/test/javascript/support/morph.js"

// The effects that write over the server's text, through a Turbo morph:
// they end on the text the server rendered last, play a new one, and do
// not start over for one repeated.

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

describe.each([
  ["typewriter", (text) => `<span data-slot="typewriter" data-controller="${m("typewriter")}"
      data-${m("typewriter")}-speed-value="15" data-${m("typewriter")}-trigger-value="load">
    <span class="sr-only">${text}</span>
    <span data-slot="typewriter-display" aria-hidden="true" data-${m("typewriter")}-target="display">${text}</span></span>`],
  ["scramble", (text) => `<span data-slot="scramble" data-controller="${m("scramble")}"
      data-${m("scramble")}-duration-value="250" data-${m("scramble")}-trigger-value="load">
    <span class="sr-only">${text}</span>
    <span data-slot="scramble-display" aria-hidden="true" data-${m("scramble")}-target="display">${text}</span></span>`]
])("%s", (name, line) => {
  const FIRST = "The first line"
  const SECOND = "A second one entirely"
  const display = () => slot(`${name}-display`).textContent
  const read = () => document.querySelector(".sr-only").textContent
  const play = async () => {
    await mount(line(FIRST), m(name))
    await until(() => display() !== FIRST)
  }

  it("ends on the text a morph brought in the middle of it", async () => {
    await play()
    await morph(line(SECOND))
    expect(read()).toBe(SECOND)
    expect(display()).not.toBe(SECOND) // plays it too
    await until(() => display() === SECOND)
    await wait(120)
    expect(display()).toBe(SECOND)
  })

  it("plays a text a morph brought after it, and gives the cache that one", async () => {
    await play()
    await until(() => display() === FIRST)
    await wait(60)
    await morph(line(SECOND))
    await until(() => display() === SECOND)
    await wait(60)
    document.dispatchEvent(new Event("turbo:before-cache"))
    expect(display()).toBe(SECOND)
  })

  it("does not start over for a morph that repeats its text", async () => {
    await play()
    await until(() => display() === FIRST)
    await wait(60)
    await morph(line(FIRST))
    for (let i = 0; i < 10; i++) {
      expect(display()).toBe(FIRST)
      await wait(10)
    }
  })

  it("shows the new text at once where motion is reduced, before it or in the middle", async () => {
    await play()
    reduce = true
    await morph(line(SECOND))
    expect(display()).toBe(SECOND)

    await mount(line(FIRST), m(name))
    await morph(line(SECOND))
    expect(display()).toBe(SECOND)
    await wait(60)
    expect(display()).toBe(SECOND)
  })

  it("keeps the text of a morph another listener refused", async () => {
    await play()
    const refuse = (event) => { if (event.target === slot(`${name}-display`)) event.preventDefault() }

    document.addEventListener("turbo:before-morph-element", refuse)
    await morph(line(SECOND))
    document.removeEventListener("turbo:before-morph-element", refuse)
    await until(() => display() === FIRST)
  })
})
