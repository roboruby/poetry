import { afterEach, beforeEach, describe, expect, it, vi } from "vitest"
import { Application } from "@hotwired/stimulus"
import { registerPoetryControllers } from "@poetry/controllers"
import { morphChildren } from "./support/morph"

const nextFrame = () => new Promise((resolve) => setTimeout(resolve, 0))

const STEPPER_LABELS = { increment: "Increase %{label}", decrement: "Decrease %{label}" }

function mount({ value = "", min, max, step, snap, format, wheel, labels, before = "", input = "" } = {}) {
  const values = [
    min !== undefined && `data-poetry--core--number-field-min-value="${min}"`,
    max !== undefined && `data-poetry--core--number-field-max-value="${max}"`,
    step !== undefined && `data-poetry--core--number-field-step-value="${step}"`,
    snap ? 'data-poetry--core--number-field-snap-value="true"' : null,
    wheel ? 'data-poetry--core--number-field-wheel-value="true"' : null,
    format && `data-poetry--core--number-field-format-value='${JSON.stringify(format)}'`,
    labels && `data-poetry--core--number-field-stepper-labels-value='${JSON.stringify(labels)}'`
  ].filter(Boolean).join(" ")

  document.body.innerHTML = `${before}
    <div id="root" data-controller="poetry--core--number-field" ${values}
         data-poetry--core--number-field-locale-value="en-US">
      <button id="dec" aria-label="Decrease" data-poetry--core--number-field-target="decrement"
              data-action="pointerdown->poetry--core--number-field#press click->poetry--core--number-field#tap pointerleave->poetry--core--number-field#leave">-</button>
      <input id="input" type="text" data-poetry--core--number-field-target="input" ${input}
             data-action="keydown->poetry--core--number-field#keydown input->poetry--core--number-field#input blur->poetry--core--number-field#blur">
      <button id="inc" aria-label="Increase" data-poetry--core--number-field-target="increment"
              data-action="pointerdown->poetry--core--number-field#press click->poetry--core--number-field#tap pointerleave->poetry--core--number-field#leave">+</button>
      <input id="hidden" type="number" hidden value="${value}"
             data-poetry--core--number-field-target="hidden"
             data-action="change->poetry--core--number-field#hiddenChanged">
    </div>`
}

const el = (id) => document.getElementById(id)
const type = (text) => {
  el("input").value = text
  el("input").dispatchEvent(new Event("input", { bubbles: true }))
}
const key = (props) => el("input").dispatchEvent(
  new KeyboardEvent("keydown", { bubbles: true, cancelable: true, ...props })
)

describe("poetry--core--number-field", () => {
  let application

  beforeEach(async () => {
    application = Application.start()
    registerPoetryControllers(application)
  })

  // stop() alone never disconnects a controller: the field is removed
  // first, so its disconnect runs and nothing it scheduled (a waiting
  // announcement) outlives its test.
  afterEach(async () => {
    vi.useRealTimers()
    document.body.innerHTML = ""
    await nextFrame()
    application.stop()
  })

  it("formats the server value on connect and syncs the two-input pair", async () => {
    mount({ value: "1234.5", format: { style: "currency", currency: "USD" } })
    await nextFrame()

    expect(el("input").value).toBe("$1,234.50")
    expect(el("hidden").value).toBe("1234.5")
    expect(el("root").hasAttribute("data-filled")).toBe(true)
  })

  it("arrows step with Shift large / Alt small and commit each press", async () => {
    mount({ value: "10" })
    await nextFrame()

    const commits = []
    el("root").addEventListener("poetry:number-field:commit", (e) => commits.push(e.detail.value))

    key({ key: "ArrowUp" })
    expect(el("hidden").value).toBe("11")
    key({ key: "ArrowUp", shiftKey: true })
    expect(el("hidden").value).toBe("21")
    key({ key: "ArrowDown", altKey: true })
    expect(el("hidden").value).toBe("20.9")
    expect(commits).toEqual([11, 21, 20.9])
  })

  it("steps from empty by seeding 0 clamped into range", async () => {
    mount({ min: -100, max: -5 })
    await nextFrame()

    key({ key: "ArrowUp" })

    expect(el("hidden").value).toBe("-5")
  })

  it("float noise is cleaned: 0.1 + 0.2 steps to 0.3", async () => {
    mount({ value: "0.2", step: 0.1 })
    await nextFrame()

    key({ key: "ArrowUp" })

    expect(el("hidden").value).toBe("0.3")
  })

  it("Home/End jump to the defined bounds only", async () => {
    mount({ value: "50", min: 5, max: 95 })
    await nextFrame()

    key({ key: "End" })
    expect(el("hidden").value).toBe("95")
    key({ key: "Home" })
    expect(el("hidden").value).toBe("5")
  })

  it("typing goes live only when parseable and never rewrites the display", async () => {
    mount()
    await nextFrame()

    const changes = []
    el("root").addEventListener("poetry:number-field:change", (e) => changes.push(e.detail.value))

    type("-")
    expect(changes).toEqual([])
    type("-4")
    expect(changes).toEqual([-4])
    expect(el("input").value).toBe("-4")
    expect(el("hidden").value).toBe("-4")
  })

  it("blur clamps, normalizes the display, and commits; unparseable text is left alone", async () => {
    mount({ min: 0, max: 10 })
    await nextFrame()

    type("42")
    el("input").dispatchEvent(new Event("blur"))
    expect(el("input").value).toBe("10")
    expect(el("hidden").value).toBe("10")

    type("10abc") // gate bypassed via direct set - the input event path
    el("input").value = "abc"
    el("input").dispatchEvent(new Event("blur"))

    expect(el("input").value).toBe("abc")
    expect(el("hidden").value).toBe("10")
  })

  it("blur on an emptied field clears to null", async () => {
    mount({ value: "7" })
    await nextFrame()

    type("")
    el("input").dispatchEvent(new Event("blur"))

    expect(el("hidden").value).toBe("")
    expect(el("root").hasAttribute("data-filled")).toBe(false)
  })

  it("press-and-hold repeats after 400ms every 60ms, stops at the bound, commits once", async () => {
    vi.useFakeTimers()
    mount({ value: "0", max: 5 })
    await vi.advanceTimersByTimeAsync(0)

    const commits = []
    el("root").addEventListener("poetry:number-field:commit", () => commits.push(el("hidden").value))

    el("inc").dispatchEvent(new MouseEvent("pointerdown", { bubbles: true, button: 0 }))
    expect(el("hidden").value).toBe("1")

    await vi.advanceTimersByTimeAsync(400 + 60 * 3)
    expect(el("hidden").value).toBe("4")

    await vi.advanceTimersByTimeAsync(60 * 10) // reaches 5, then boundary stops the repeat
    expect(el("hidden").value).toBe("5")
    expect(el("inc").disabled).toBe(true)

    window.dispatchEvent(new MouseEvent("pointerup", { bubbles: true }))
    expect(commits).toEqual(["5"])
  })

  it("stops the press-and-hold repeat when the input is disabled mid-hold", async () => {
    vi.useFakeTimers()
    mount({ value: "0", max: 100 })
    await vi.advanceTimersByTimeAsync(0)

    el("inc").dispatchEvent(new MouseEvent("pointerdown", { bubbles: true, button: 0 }))
    await vi.advanceTimersByTimeAsync(400 + 60 * 2)
    const before = el("hidden").value
    expect(Number(before)).toBeGreaterThan(1)

    // A server morph disables the control while the pointer is still down.
    el("input").disabled = true
    await vi.advanceTimersByTimeAsync(60 * 5)
    expect(el("hidden").value).toBe(before)

    window.dispatchEvent(new MouseEvent("pointerup", { bubbles: true }))
  })

  it("a quick tap (click without prior pointerdown tick) steps exactly once", async () => {
    mount({ value: "1" })
    await nextFrame()

    el("inc").dispatchEvent(new MouseEvent("pointerdown", { bubbles: true, button: 0 }))
    el("inc").dispatchEvent(new MouseEvent("click", { bubbles: true }))
    expect(el("hidden").value).toBe("2")

    el("inc").dispatchEvent(new MouseEvent("click", { bubbles: true }))
    expect(el("hidden").value).toBe("3")
  })

  it("snap mode floors/ceils to step multiples directionally", async () => {
    mount({ value: "7", step: 5, snap: true, min: 0 })
    await nextFrame()

    key({ key: "ArrowUp" })
    expect(el("hidden").value).toBe("10")
    key({ key: "ArrowDown" })
    expect(el("hidden").value).toBe("5")
  })

  it("keydown gates characters: letters blocked, format symbols and one minus allowed", async () => {
    mount({ min: -10 })
    await nextFrame()

    expect(key({ key: "x" })).toBe(false) // preventDefault -> dispatch returns false
    expect(key({ key: "7" })).toBe(true)
    expect(key({ key: "-" })).toBe(true)
    el("input").value = "-7"
    expect(key({ key: "-" })).toBe(false) // second minus blocked

    mount({ min: 0 })
    await nextFrame()

    expect(key({ key: "-" })).toBe(false) // min >= 0 blocks minus entirely
  })

  it("percent format parses display text back to the fraction", async () => {
    mount({ value: "0.25", format: { style: "percent" } })
    await nextFrame()

    expect(el("input").value).toBe("25%")
    type("40%")
    expect(el("hidden").value).toBe("0.4")
  })

  it("locale group separators parse: en-US thousands", async () => {
    mount({ format: { useGrouping: true } })
    await nextFrame()

    type("1,234,567.5")

    expect(el("hidden").value).toBe("1234567.5")
  })

  it("wheel steps only when opted in and focused; ctrl+wheel passes through", async () => {
    mount({ value: "5", wheel: true })
    await nextFrame()

    el("input").dispatchEvent(new WheelEvent("wheel", { deltaY: -1, cancelable: true }))
    expect(el("hidden").value).toBe("5") // not focused

    el("input").focus()
    el("input").dispatchEvent(new WheelEvent("wheel", { deltaY: -1, cancelable: true }))
    expect(el("hidden").value).toBe("6")
    el("input").dispatchEvent(new WheelEvent("wheel", { deltaY: 1, ctrlKey: true, cancelable: true }))
    expect(el("hidden").value).toBe("6")
  })

  it("wheel: the dominant axis decides - a sideways swipe passes through, Shift+horizontal steps", async () => {
    mount({ value: "5", wheel: true })
    await nextFrame()
    el("input").focus()

    // A precision touchpad emits sub-pixel cross-axis noise during a sideways swipe.
    const sideways = new WheelEvent("wheel", { deltaX: 30, deltaY: 0.4, cancelable: true })
    el("input").dispatchEvent(sideways)
    expect(el("hidden").value).toBe("5")
    expect(sideways.defaultPrevented).toBe(false) // the page keeps its scroll

    // No movement at all: nothing steps, nothing is cancelled.
    const still = new WheelEvent("wheel", { deltaX: 0, deltaY: 0, cancelable: true })
    el("input").dispatchEvent(still)
    expect(el("hidden").value).toBe("5")
    expect(still.defaultPrevented).toBe(false)

    // Some browsers deliver Shift+wheel on the horizontal axis: positive is
    // "down", the large step, and cross-axis noise never flips it.
    const shifted = new WheelEvent("wheel", { deltaX: 30, deltaY: -0.4, shiftKey: true, cancelable: true })
    el("input").dispatchEvent(shifted)
    expect(el("hidden").value).toBe("-5")
    expect(shifted.defaultPrevented).toBe(true)

    el("input").dispatchEvent(new WheelEvent("wheel", { deltaY: -1, shiftKey: true, cancelable: true }))
    expect(el("hidden").value).toBe("5")
  })

  it("the user's focus keeps the browser's selection; a stepper press parks the caret at the end", async () => {
    mount({ value: "123" })
    await nextFrame()
    const input = el("input")

    // Tab selects the whole value; nothing in the controller undoes it.
    input.focus()
    input.setSelectionRange(0, 3)
    input.dispatchEvent(new FocusEvent("focus"))
    expect([input.selectionStart, input.selectionEnd]).toEqual([0, 3])

    input.blur()
    el("inc").dispatchEvent(new MouseEvent("pointerdown", { bubbles: true, button: 0 }))
    expect(document.activeElement).toBe(input)
    expect(input.value).toBe("124")
    expect([input.selectionStart, input.selectionEnd]).toEqual([3, 3])
  })

  it("autofill on the hidden input is adopted and clamped", async () => {
    mount({ min: 0, max: 50 })
    await nextFrame()

    el("hidden").value = "120"
    el("hidden").dispatchEvent(new Event("change", { bubbles: true }))

    expect(el("input").value).toBe("50")
    expect(el("hidden").value).toBe("50")
  })

  describe("the steppers' names", () => {
    const names = () => [el("dec"), el("inc")].map((button) => button.getAttribute("aria-label"))

    it("each stepper is named after its field, from the field's <label>", async () => {
      mount({ labels: STEPPER_LABELS, before: `<label for="input">Quantity</label>` })
      await nextFrame()

      expect(names()).toEqual(["Decrease Quantity", "Increase Quantity"])
    })

    it("the field's name is read as a reader reads it: aria-labelledby, then aria-label, then the label", async () => {
      mount({
        labels: STEPPER_LABELS,
        before: `<label for="input">Visible</label><span id="a">Guests</span><span id="b">per table</span>`,
        input: `aria-labelledby="a b" aria-label="Named"`
      })
      await nextFrame()
      expect(names()).toEqual(["Decrease Guests per table", "Increase Guests per table"])

      mount({ labels: STEPPER_LABELS, before: `<label for="input">Visible</label>`, input: `aria-label="Seats"` })
      await nextFrame()
      expect(names()).toEqual(["Decrease Seats", "Increase Seats"])
    })

    it("a field with no name, or no templates, keeps the plain names", async () => {
      mount({ labels: STEPPER_LABELS })
      await nextFrame()
      expect(names()).toEqual(["Decrease", "Increase"])

      mount({ before: `<label for="input">Quantity</label>` })
      await nextFrame()
      expect(names()).toEqual(["Decrease", "Increase"])
    })
  })

  // The visible input is a textbox, which a reader does not re-read when
  // a key or a stepper changes it, so the new value is said through the
  // shared polite live region, once a burst of steps has settled.
  describe("saying the new value", () => {
    const polite = () => document.querySelector('[data-poetry-announce-region="polite"]')?.textContent ?? ""
    const heard = (text) => vi.waitFor(() => expect(polite()).toBe(text))
    const listen = () => {
      const said = []
      const observer = new MutationObserver(() => {
        const text = polite()
        if (text !== "" && said.at(-1) !== text) said.push(text)
      })
      observer.observe(document.body, { childList: true, characterData: true, subtree: true })
      return { said, stop: () => observer.disconnect() }
    }

    it("an arrow key's value is said politely, once for a burst of presses", async () => {
      mount({ value: "4", format: { style: "currency", currency: "USD" } })
      await nextFrame()
      const { said, stop } = listen()

      key({ key: "ArrowUp" })
      key({ key: "ArrowUp" })
      key({ key: "ArrowUp" })
      await heard("$7.00")
      await new Promise((resolve) => setTimeout(resolve, 250))
      stop()

      expect(said).toEqual(["$7.00"])
      expect(document.querySelector('[data-poetry-announce-region="polite"]').getAttribute("aria-live")).toBe("polite")
    })

    it("a stepper press and Home/End are said too", async () => {
      mount({ value: "4", min: 0, max: 10 })
      await nextFrame()

      el("inc").dispatchEvent(new MouseEvent("pointerdown", { bubbles: true, button: 0 }))
      window.dispatchEvent(new MouseEvent("pointerup", { bubbles: true }))
      await heard("5")

      key({ key: "End" })
      await heard("10")
    })

    it("a negative value is said with a minus sign a reader speaks", async () => {
      mount({ value: "-2" })
      await nextFrame()

      key({ key: "ArrowDown" })

      await heard("−3")
    })

    it("typing, leaving the field, and a press at the bound say nothing", async () => {
      mount({ value: "10", max: 10 })
      await nextFrame()
      const { said, stop } = listen()

      type("8")
      el("input").dispatchEvent(new Event("blur"))
      type("10")
      el("input").dispatchEvent(new Event("blur"))
      key({ key: "ArrowUp" }) // already at max: nothing changes
      await new Promise((resolve) => setTimeout(resolve, 400))
      stop()

      expect(said).toEqual([])
    })
  })

  describe("under a morph and a form reset", () => {
    const DOLLARS = { style: "currency", currency: "USD" }
    // The field as the server renders it: the raw number in both inputs.
    const render = (value, options = {}) => {
      mount({ value, format: DOLLARS, input: `value="${value}"`, ...options })
      const html = `<div id="host"><form id="form">${document.body.innerHTML}</form></div>`
      document.body.replaceChildren()
      return html
    }
    const morph = async (html) => {
      const template = document.createElement("template")
      template.innerHTML = html
      await morphChildren(el("host"), template.content.firstElementChild.innerHTML)
    }
    const says = () => [el("input").value, el("hidden").value]

    it("an untouched field shows the amount it posts", async () => {
      const [ten, thirty] = [render("10", { max: 30 }), render("30", { max: 30 })]
      document.body.innerHTML = ten
      await nextFrame()
      expect(says()).toEqual(["$10.00", "10"])

      await morph(thirty)
      expect(says()).toEqual(["$30.00", "30"])
      expect(el("inc").disabled).toBe(true)

      await morph(ten)
      expect(says()).toEqual(["$10.00", "10"])
      expect(el("inc").disabled).toBe(false)
    })

    it("keeps the person's amount with no event, and a reset shows the server's last, formatted", async () => {
      const [ten, thirty] = [render("10"), render("30")]
      document.body.innerHTML = ten
      await nextFrame()
      type("20")
      el("input").dispatchEvent(new Event("blur"))
      const heard = []
      for (const name of ["change", "commit"]) el("root").addEventListener(`poetry:number-field:${name}`, () => heard.push(name))

      await morph(ten)
      expect(says()).toEqual(["$20.00", "20"])
      await morph(thirty)
      expect(says()).toEqual(["$20.00", "20"])

      el("form").reset()
      await new Promise((resolve) => requestAnimationFrame(resolve))
      expect(says()).toEqual(["$30.00", "30"])
      expect(heard).toEqual([])
      key({ key: "ArrowUp" })
      expect(says()).toEqual(["$31.00", "31"])
    })

    it("text still being typed stays while the amount does", async () => {
      const [ten, thirty] = [render("10"), render("30")]
      document.body.innerHTML = ten
      await nextFrame()
      type("10.")
      await morph(ten)
      expect(says()).toEqual(["10.", "10"])
      await morph(thirty)
      expect(says()).toEqual(["$30.00", "30"])
    })

    it("the steppers keep the field's name, and take the server's new one", async () => {
      const named = (label) => render("10", { labels: STEPPER_LABELS, before: `<label for="input">${label}</label>` })
      const [seats, chairs] = [named("Seats"), named("Chairs")]
      const names = () => ["dec", "inc"].map((id) => el(id).getAttribute("aria-label"))
      document.body.innerHTML = seats
      await nextFrame()
      expect(names()).toEqual(["Decrease Seats", "Increase Seats"])
      await morph(seats)
      expect(names()).toEqual(["Decrease Seats", "Increase Seats"])
      await morph(chairs)
      expect(names()).toEqual(["Decrease Chairs", "Increase Chairs"])
    })

    it("a field the server empties shows nothing", async () => {
      const [ten, none] = [render("10"), render("").replaceAll('value=""', "")]
      document.body.innerHTML = ten
      await nextFrame()
      await morph(none)
      expect(says()).toEqual(["", ""])
    })
  })
})
