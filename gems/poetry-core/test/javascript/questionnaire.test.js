import { afterEach, describe, expect, it } from "vitest"
import { Application } from "@hotwired/stimulus"
import { registerPoetryControllers } from "@poetry/controllers"
import { morphChildren } from "./support/morph"

// poetry--core--questionnaire JS-unit, through a Turbo morph and a form
// reset: every stamp says what the answers say, the question a person went
// to stays open, and neither sends an event. The rest of the machine is
// the browser gates'.

const nextFrame = () => new Promise((resolve) => setTimeout(resolve, 0))
const frame = () => new Promise((resolve) => requestAnimationFrame(() => resolve()))
const NAMES = ["one", "some", "words"]

const choice = (name, type, value, checked) => {
  const mark = checked ? "data-checked" : "data-unchecked"
  return `<label data-slot="questionnaire-choice" ${mark}><input data-slot="questionnaire-choice-input" type="${type}"
    name="${name}" value="${value}" ${mark} ${checked ? "checked" : ""}></label>`
}

const button = (name, visible) =>
  `<button type="button" id="${name}" data-poetry--core--questionnaire-target="${name}"
     ${name === "submit" ? "" : `data-action="poetry--core--questionnaire#${name}"`}
     ${visible ? "data-visible" : 'hidden inert tabindex="-1" aria-hidden="true" data-hidden'}>${name}</button>`

// The form as the server renders it: what is taken, and which question is open.
const page = ({ one = "a", some = ["a"], words = "", open = "one", names = NAMES, opens } = {}) => {
  const answers = {
    one: ["a", "b", "c"].map((value) => choice("one", "radio", value, value === one)).join(""),
    some: ["a", "b", "c"].map((value) => choice("some[]", "checkbox", value, some.includes(value))).join(""),
    words: `<input id="words" type="text" data-slot="questionnaire-input" name="words" value="${words}" ${words ? "data-filled" : "data-empty"}>`
  }
  const answered = { one: one !== "", some: some.length > 0, words: words !== "" }
  const index = names.indexOf(open)
  const items = names.map((name) => `
    <fieldset id="item-${name}" data-slot="questionnaire-item" data-name="${name}" data-status="${answered[name] ? "answered" : "unanswered"}"
      ${name === open ? "data-active" : 'hidden inert="inert"'} ${name === "one" ? "data-required" : ""}>
      ${answers[name]}<p id="error-${name}" data-slot="questionnaire-error" hidden>Missing</p></fieldset>`).join("")

  return `<form id="quiz" data-controller="poetry--core--questionnaire" ${opens ? `data-poetry--core--questionnaire-default-item-value="${opens}"` : ""}
      data-action="reset->poetry--core--questionnaire#reset change->poetry--core--questionnaire#change input->poetry--core--questionnaire#input">
    <div id="progress" data-poetry--core--questionnaire-target="progress">Question ${index + 1} of ${names.length}</div>${items}
    ${button("previous", index > 0)}${button("skip", open !== "one")}${button("next", index < names.length - 1)}${button("submit", index === names.length - 1)}
  </form>`
}

const el = (id) => document.getElementById(id)
const taken = (name) => {
  const choices = [...el(`item-${name}`).querySelectorAll("[data-slot=questionnaire-choice]")]
  const values = (test) => choices.filter((label) => test(label, label.firstElementChild)).map((label) => label.firstElementChild.value).join()
  return [...new Set([
    values((label, input) => input.checked),
    values((label) => label.hasAttribute("data-checked")), values((label) => !label.hasAttribute("data-unchecked")),
    values((label, input) => input.hasAttribute("data-checked")), values((label, input) => !input.hasAttribute("data-unchecked"))
  ])]
}
const questions = (test) => NAMES.filter((name) => el(`item-${name}`) && test(el(`item-${name}`)))
const open = () => [...new Set([
  questions((item) => item.hasAttribute("data-active")).join(), questions((item) => !item.hidden).join(), questions((item) => !item.inert).join()
])]
const buttons = () => {
  const all = ["previous", "skip", "next", "submit"]
  return [...new Set([
    all.filter((name) => !el(name).hidden).join(), all.filter((name) => !el(name).inert).join(),
    all.filter((name) => el(name).getAttribute("aria-hidden") !== "true").join(), all.filter((name) => el(name).hasAttribute("data-visible")).join()
  ])]
}
const pick = (name, value) => el(`item-${name}`).querySelector(`[value="${value}"]`).click()

describe("poetry--core--questionnaire under a morph and a form reset", () => {
  let application
  let heard

  const start = async (options) => {
    document.body.innerHTML = page(options)
    application = Application.start()
    registerPoetryControllers(application)
    await nextFrame()
    heard = []
    for (const name of ["item-change", "status-change"]) {
      el("quiz").addEventListener(`poetry:questionnaire:${name}`, () => heard.push(name))
    }
  }
  const serve = async (options) => {
    await nextFrame()
    heard.length = 0
    await morphChildren(document.body, page(options))
    expect(heard).toEqual([])
  }

  afterEach(async () => {
    document.body.replaceChildren()
    await nextFrame()
    application.stop()
  })

  it("draws the one choice that is taken, the person's or the server's", async () => {
    await start()
    pick("one", "b")
    await serve({ one: "c" })
    expect(taken("one")).toEqual(["b"])
    // The server comes to agree, and is followed from then on.
    await serve({ one: "b" })
    await serve({ one: "a" })
    expect(taken("one")).toEqual(["a"])
  })

  it("draws each of several choices, and a text, as they are", async () => {
    await start()
    pick("some", "b")
    el("words").value = "mine"
    el("words").dispatchEvent(new Event("input", { bubbles: true }))
    await serve({ some: ["c"] })
    expect(taken("some")).toEqual(["b,c"])
    expect(el("words").value).toBe("mine")
    expect(el("words").hasAttribute("data-filled")).toBe(true)
    expect(el("words").hasAttribute("data-empty")).toBe(false)
    expect(el("item-words").dataset.status).toBe("answered")
  })

  it("a reset draws the server's last", async () => {
    await start()
    pick("one", "b")
    pick("some", "b")
    await serve({ one: "c", some: ["c"] })
    el("quiz").reset()
    await frame()
    expect(taken("one")).toEqual(["c"])
    expect(taken("some")).toEqual(["c"])
  })

  it("a reset an app prevented changes nothing", async () => {
    await start({ open: "some", opens: "some" })
    pick("some", "b")
    el("next").click()
    el("skip").click()
    const before = el("quiz").innerHTML
    const told = []
    el("quiz").addEventListener("poetry:questionnaire:item-change", () => told.push("item-change"))

    el("quiz").addEventListener("reset", (event) => event.preventDefault(), { once: true })
    el("quiz").reset()
    await frame()
    expect(el("quiz").innerHTML).toBe(before)
    expect(open()).not.toEqual(["some"])
    expect(told).toEqual([])

    el("quiz").reset()
    await frame()
    expect(open()).toEqual(["some"])
  })

  it("a reset goes back to the question the server opens the form on, its last word on it", async () => {
    const reset = async () => {
      el("quiz").reset()
      await frame()
      return open()
    }

    await start({ open: "some", opens: "some" })
    el("next").click()
    expect(open()).toEqual(["words"])
    expect(await reset()).toEqual(["some"])
    expect(buttons()).toEqual(["previous,skip,next"])

    el("previous").click()
    await serve({ open: "words", opens: "words" })
    expect(open()).toEqual(["one"])
    expect(await reset()).toEqual(["words"])

    // One that is not asked, or none named: the first.
    await serve({ open: "one", opens: "gone" })
    expect(await reset()).toEqual(["one"])
    el("next").click()
    await serve()
    expect(await reset()).toEqual(["one"])
  })

  it("opens the question the server opens while the person has gone nowhere", async () => {
    await start()
    await serve({ open: "words" })
    expect(open()).toEqual(["words"])
    expect(buttons()).toEqual(["previous,skip,submit"])
    expect(el("progress").textContent).toBe("Question 3 of 3")
  })

  it("the question a person went to stays open, whatever the server opens", async () => {
    await start()
    el("next").click()
    for (const name of ["one", "words"]) {
      await serve({ open: name })
      expect(open()).toEqual(["some"])
      expect(buttons()).toEqual(["previous,skip,next"])
      expect(el("progress").textContent).toBe("Question 2 of 3")
      expect(el("progress").getAttribute("aria-valuenow")).toBe("2")
    }
  })

  it("the server's question is open once the person's is gone", async () => {
    await start()
    el("next").click()
    el("next").click()
    await serve({ names: ["one", "some"], open: "some" })
    expect(open()).toEqual(["some"])
    expect(buttons()).toEqual(["previous,skip,submit"])
  })

  it("keeps a skip, and what a person was told is missing", async () => {
    await start({ one: "", some: [] })
    el("next").click()
    const missing = () => [
      el("item-one").hasAttribute("data-invalid"), !el("error-one").hidden, el("error-one").getAttribute("role"),
      el("item-one").querySelector("input").getAttribute("aria-invalid")
    ]
    expect(missing()).toEqual([true, true, "alert", "true"])
    await serve({ one: "", some: [] })
    expect(missing()).toEqual([true, true, "alert", "true"])

    pick("one", "a")
    el("next").click()
    el("skip").click()
    await serve({ one: "", some: [] })
    expect(el("item-some").dataset.status).toBe("skipped")
    expect(missing()).toEqual([false, false, null, null])
  })
})
