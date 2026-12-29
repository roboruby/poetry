import { afterEach, beforeEach, describe, expect, it, vi } from "vitest"
import { Application } from "@hotwired/stimulus"
import { registerPoetryControllers } from "@poetry/controllers"
import { morphChildren } from "./support/morph"

// Dictation: a toggle that writes what the browser's recognizer hears
// into a field. The recognizer here is a script: each test says what it
// hears and when, and reads the field, the button and what was said.

const nextFrame = () => new Promise((resolve) => setTimeout(resolve, 0))

const DICTATION = "poetry--core--dictation"
const MESSAGES = {
  listening: "Listening", stopped: "Dictation stopped", refused: "The microphone was not allowed",
  unavailable: "No microphone was found", unheard: "Nothing was heard", failed: "Dictation is not available"
}

const el = (id) => document.getElementById(id)
const live = () => Array.from(document.querySelectorAll("[aria-live]")).map((region) => region.textContent).join("|")
const heard = (text) => vi.waitFor(() => expect(live()).toContain(text))

// One recognizer the page started, and what the test makes it report.
class Recognizer {
  static started = []

  constructor() {
    this.calls = []
  }

  start() {
    this.calls.push("start")
    Recognizer.started.push(this)
  }

  stop() {
    this.calls.push("stop")
  }

  abort() {
    this.calls.push("abort")
  }

  // The phrases so far: each is [text, settled].
  hears(...phrases) {
    this.onresult({ results: phrases.map(([transcript, isFinal]) => Object.assign([{ transcript }], { isFinal })) })
  }
}

const field = (value = "", attributes = "") => `
  <div id="root" data-controller="${DICTATION}" data-${DICTATION}-messages-value='${JSON.stringify(MESSAGES)}'
       data-action="turbo:morph-element->${DICTATION}#restore poetry:composer:sent->${DICTATION}#sent" ${attributes}>
    <textarea id="input" data-${DICTATION}-target="input" data-action="input->${DICTATION}#typed">${value}</textarea>
    <button id="mic" type="button" hidden aria-pressed="false" data-${DICTATION}-target="button"
            data-action="click->${DICTATION}#toggle">Dictate</button>
    <p id="status" role="alert" hidden data-${DICTATION}-target="status"></p>
  </div>`

describe("poetry--core--dictation", () => {
  let application
  let inputs
  let events

  const count = (event) => {
    if (event.target.id === "input") inputs += 1
  }
  const note = (event) => events.push([event.type.replace("poetry:dictation:", ""), event.detail])

  const mount = async (html, { engine = Recognizer, name = "SpeechRecognition" } = {}) => {
    if (engine) window[name] = engine
    document.body.innerHTML = `<div id="host"></div>`
    application = Application.start()
    registerPoetryControllers(application)
    await nextFrame()
    el("host").innerHTML = html
    await nextFrame()
  }

  // A press, and the recognizer saying it has begun, as it does once the
  // browser's question about the microphone is answered.
  const listen = () => {
    el("mic").click()
    const recognizer = Recognizer.started.at(-1)
    recognizer.onstart()
    return recognizer
  }

  beforeEach(() => {
    inputs = 0
    events = []
    Recognizer.started = []
    document.addEventListener("input", count)
    for (const name of ["start", "end", "error"]) document.addEventListener(`poetry:dictation:${name}`, note)
  })

  afterEach(async () => {
    document.removeEventListener("input", count)
    for (const name of ["start", "end", "error"]) document.removeEventListener(`poetry:dictation:${name}`, note)
    el("host")?.replaceChildren()
    await nextFrame()
    application.stop()
    delete window.SpeechRecognition
    delete window.webkitSpeechRecognition
    document.documentElement.removeAttribute("lang")
  })

  it("keeps the button hidden where the browser has no recognizer, and a press does nothing", async () => {
    await mount(field(), { engine: null })

    expect(el("mic").hidden).toBe(true)
    el("mic").click()

    expect(Recognizer.started).toEqual([])
    expect(el("input").value).toBe("")
  })

  it("shows the button under either name the recognizer goes by", async () => {
    await mount(field(), { name: "webkitSpeechRecognition" })

    expect(el("mic").hidden).toBe(false)
    expect(el("mic").getAttribute("aria-pressed")).toBe("false")
  })

  it("a press starts a recognizer that keeps listening and reports phrases as they form", async () => {
    document.documentElement.lang = "fr"
    await mount(field())

    el("mic").click()
    const recognizer = Recognizer.started.at(-1)

    expect(recognizer.calls).toEqual(["start"])
    expect([recognizer.lang, recognizer.continuous, recognizer.interimResults]).toEqual(["fr", true, true])
  })

  it("listens for the language the page names for it", async () => {
    document.documentElement.lang = "fr"
    await mount(field("", `data-${DICTATION}-lang-value="en-GB"`))

    el("mic").click()

    expect(Recognizer.started.at(-1).lang).toBe("en-GB")
  })

  it("the button is pressed once the recognizer listens, not at the press, and it is said", async () => {
    await mount(field())

    el("mic").click()
    expect(el("mic").getAttribute("aria-pressed")).toBe("false")

    Recognizer.started.at(-1).onstart()

    expect(el("mic").getAttribute("aria-pressed")).toBe("true")
    expect(events).toEqual([["start", {}]])
    await heard("Listening")
  })

  it("writes a phrase as it forms and rewrites it when the recognizer settles", async () => {
    await mount(field())
    const recognizer = listen()

    recognizer.hears(["ship the", false])
    expect(el("input").value).toBe("ship the")

    recognizer.hears(["ship the order", false])
    recognizer.hears(["Ship the order.", true], [" then call", false])

    expect(el("input").value).toBe("Ship the order. then call")
    expect(inputs).toBe(3)
    expect(el("input").selectionStart).toBe("Ship the order. then call".length)
  })

  it("puts the words where the caret was, with a space on each side that needs one", async () => {
    await mount(field("Call Lumen about the delay"))
    el("input").setSelectionRange(10, 10)
    const recognizer = listen()

    recognizer.hears(["Labs today", true])

    expect(el("input").value).toBe("Call Lumen Labs today about the delay")
    expect(el("input").selectionStart).toBe("Call Lumen Labs today".length)
  })

  it("writes over a selection, and adds no space before punctuation", async () => {
    await mount(field("Refund the order, please"))
    el("input").setSelectionRange(11, 16)
    const recognizer = listen()

    recognizer.hears(["invoice", true])

    expect(el("input").value).toBe("Refund the invoice, please")
  })

  it("the same phrase heard again writes nothing", async () => {
    await mount(field())
    const recognizer = listen()

    recognizer.hears(["hello", false])
    recognizer.hears(["hello", false])

    expect(inputs).toBe(1)
  })

  it("a second press stops, keeps what was heard, releases the button and says so", async () => {
    await mount(field())
    const recognizer = listen()
    recognizer.hears(["two orders are late", true])

    el("mic").click()
    expect(recognizer.calls).toEqual(["start", "stop"])
    recognizer.onend()

    expect(el("mic").getAttribute("aria-pressed")).toBe("false")
    expect(el("input").value).toBe("two orders are late")
    expect(events.at(-1)).toEqual(["end", { text: "two orders are late" }])
    await heard("Dictation stopped")

    el("mic").click()
    expect(Recognizer.started.length).toBe(2)
  })

  it("typing while listening ends it and keeps the field as typed", async () => {
    await mount(field())
    const recognizer = listen()
    recognizer.hears(["call the", false])

    el("input").value = "call the warehouse"
    el("input").dispatchEvent(new Event("input", { bubbles: true }))

    expect(recognizer.calls).toEqual(["start", "abort"])
    expect(el("mic").getAttribute("aria-pressed")).toBe("false")

    recognizer.hears(["call the office", true])
    recognizer.onend()

    expect(el("input").value).toBe("call the warehouse")
    expect(events.map(([name]) => name)).toEqual(["start"])
  })

  it("a message that goes ends listening", async () => {
    await mount(field())
    const recognizer = listen()

    el("root").dispatchEvent(new CustomEvent("poetry:composer:sent", { bubbles: true }))

    expect(recognizer.calls).toEqual(["start", "abort"])
    expect(el("mic").getAttribute("aria-pressed")).toBe("false")
  })

  it("a refused microphone is shown and reported, and the next press clears it", async () => {
    await mount(field())
    el("mic").click()
    const recognizer = Recognizer.started.at(-1)

    recognizer.onerror({ error: "not-allowed" })
    recognizer.onend()

    expect(el("status").hidden).toBe(false)
    expect(el("status").textContent).toBe("The microphone was not allowed")
    expect(el("mic").getAttribute("aria-pressed")).toBe("false")
    expect(events).toEqual([["error", { error: "not-allowed" }], ["end", { text: "" }]])
    expect(live()).not.toContain("Dictation stopped")

    el("mic").click()

    expect(el("status").hidden).toBe(true)
    expect(el("status").textContent).toBe("")
  })

  it("names each failure it knows and calls the rest unavailable", async () => {
    await mount(field())
    const shown = (error) => {
      el("mic").click()
      const recognizer = Recognizer.started.at(-1)
      recognizer.onerror({ error })
      recognizer.onend()
      return el("status").textContent
    }

    expect(shown("audio-capture")).toBe("No microphone was found")
    expect(shown("no-speech")).toBe("Nothing was heard")
    expect(shown("network")).toBe("Dictation is not available")
    expect(shown("service-not-allowed")).toBe("The microphone was not allowed")
  })

  it("a recognizer that will not start leaves the button as it was", async () => {
    class Refuses extends Recognizer {
      start() {
        throw new Error("already started")
      }
    }
    await mount(field(), { engine: Refuses })

    el("mic").click()
    expect(el("mic").getAttribute("aria-pressed")).toBe("false")

    window.SpeechRecognition = Recognizer
    el("mic").click()

    expect(Recognizer.started.length).toBe(1)
  })

  it("does not listen for a field that cannot be written in", async () => {
    await mount(field())
    el("input").disabled = true

    el("mic").click()

    expect(Recognizer.started).toEqual([])
  })

  it("a morph that hides the button again is undone, pressed or not", async () => {
    await mount(field())
    listen()

    el("mic").hidden = true
    el("mic").setAttribute("aria-pressed", "false")
    el("root").dispatchEvent(new CustomEvent("turbo:morph-element", { bubbles: true }))

    expect(el("mic").hidden).toBe(false)
    expect(el("mic").getAttribute("aria-pressed")).toBe("true")
  })

  it("stops listening when the field leaves the page", async () => {
    await mount(field())
    const recognizer = listen()

    el("root").remove()
    await nextFrame()

    expect(recognizer.calls).toEqual(["start", "abort"])
  })

  it("a morph that empties the reason shown is undone, until a press clears it", async () => {
    await mount(field())
    const recognizer = listen()
    recognizer.onerror({ error: "not-allowed" })
    recognizer.onend()
    await morphChildren(el("host"), field())

    expect(el("status").textContent).toBe("The microphone was not allowed")
    expect(el("status").hidden).toBe(false)

    el("mic").click()
    await morphChildren(el("host"), field())
    expect(el("status").hidden).toBe(true)
  })
})
