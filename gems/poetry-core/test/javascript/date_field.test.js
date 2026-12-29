import { beforeEach, describe, expect, it } from "vitest"
import { Application } from "@hotwired/stimulus"
import { registerPoetryControllers } from "@poetry/controllers"
import { morphChildren } from "./support/morph"

// The segmented date/time editor (the segment model):
// segments build from formatToParts in locale order, digits accumulate
// with maxValue auto-advance, arrows fill-then-step, the native input
// stays THE form value (ISO), and blur constrains February 31st. What
// jsdom cannot see (real caret behavior, IME composition, VoiceOver's
// spinbutton focus) belongs to the browser pass.

const nextFrame = () => new Promise((resolve) => setTimeout(resolve, 0))

const IDENTIFIER = "poetry--core--date-field"

const el = (id) => document.getElementById(id)

const fieldMarkup = ({ type = "date", value = "", extra = "", locale = "en-US", input = "" } = {}) => `
  <div id="field" data-controller="${IDENTIFIER}"
       data-${IDENTIFIER}-locale-value="${locale}"
       data-${IDENTIFIER}-placeholder-value="${{ date: "2026-07-13", time: "12:00" }[type] ?? "2026-07-13T12:00"}"
       data-${IDENTIFIER}-labels-value='{"empty":"Empty","year":"year","month":"month","day":"day","hour":"hour","minute":"minute","second":"second","dayPeriod":"AM/PM"}'
       data-${IDENTIFIER}-placeholders-value='{"year":"yyyy","month":"mm","day":"dd","hour":"--","minute":"--","second":"--"}'
       ${extra}>
    <span id="group" role="presentation" data-${IDENTIFIER}-target="group"
          data-action="click->${IDENTIFIER}#focusGap focusout->${IDENTIFIER}#settle"></span>
    <input id="native" type="${type}" name="when" value="${value}"
           data-${IDENTIFIER}-target="input" ${input}>
  </div>`

const segments = () => Array.from(document.querySelectorAll('[data-slot="date-field-segment"]'))
const segment = (type) => document.querySelector(`[data-slot="date-field-segment"][data-type="${type}"]`)

const press = (element, key, options = {}) =>
  element.dispatchEvent(new KeyboardEvent("keydown", { key, bubbles: true, cancelable: true, ...options }))

const type = (element, text) => {
  for (const char of text) {
    element.dispatchEvent(new InputEvent("beforeinput", {
      inputType: "insertText", data: char, bubbles: true, cancelable: true
    }))
  }
}

describe("poetry--core--date-field", () => {
  let application

  beforeEach(async () => {
    document.body.innerHTML = `<div id="host"></div>`
    application = Application.start()
    registerPoetryControllers(application)
    await nextFrame()
    return async () => {
      el("host")?.replaceChildren()
      await nextFrame()
      application.stop()
    }
  })

  async function mount(options = {}) {
    el("host").innerHTML = fieldMarkup(options)
    await nextFrame()
  }

  describe("build", () => {
    it("builds spinbutton segments in en-US order (month/day/year) with literals aria-hidden", async () => {
      await mount()

      expect(segments().map((s) => s.getAttribute("data-type"))).toEqual(["month", "day", "year"])
      expect(segments().every((s) => s.getAttribute("role") === "spinbutton")).toBe(true)
      expect(el("field").hasAttribute("data-enhanced")).toBe(true)

      const literal = document.querySelector('[data-slot="date-field-literal"]')

      expect(literal.getAttribute("aria-hidden")).toBe("true")
    })

    it("empty segments show their placeholder text, data-placeholder, and the Empty valuetext", async () => {
      await mount()

      expect(segment("year").textContent).toBe("yyyy")
      expect(segment("year").hasAttribute("data-placeholder")).toBe(true)
      expect(segment("year").getAttribute("aria-valuetext")).toBe("Empty")
      expect(segment("month").getAttribute("aria-valuemin")).toBe("1")
      expect(segment("month").getAttribute("aria-valuemax")).toBe("12")
    })

    it("a server value fills the segments (month enriched in valuetext)", async () => {
      await mount({ value: "2026-03-09" })

      expect(segment("year").textContent).toBe("2026")
      expect(segment("month").textContent).toBe("3")
      expect(segment("day").textContent).toBe("9")
      expect(segment("month").getAttribute("aria-valuetext")).toContain("March")
      expect(segment("month").hasAttribute("data-placeholder")).toBe(false)
    })

    it("a year-first locale reorders the segments AND keeps its digit style (en-CA pads to 2026-03-09)", async () => {
      await mount({ locale: "en-CA", value: "2026-03-09" })

      expect(segments().map((s) => s.getAttribute("data-type"))).toEqual(["year", "month", "day"])
      // The locale's own digit width, measured from the single-digit
      // probe: en-CA renders 2-digit month/day, en-US stays 1-digit.
      expect(segment("month").textContent).toBe("03")
      expect(segment("day").textContent).toBe("09")
      expect(segment("year").textContent).toBe("2026")
    })

    it("a time field builds hour/minute/dayPeriod under the en-US twelve-hour cycle", async () => {
      await mount({ type: "time", value: "13:05" })

      expect(segments().map((s) => s.getAttribute("data-type"))).toEqual(["hour", "minute", "dayPeriod"])
      expect(segment("hour").textContent).toBe("1")
      expect(segment("minute").textContent).toBe("05") // minutes pad
      expect(segment("dayPeriod").textContent).toBe("PM")
    })
  })

  describe("arrows (fill-then-step, wrap)", () => {
    it("the first ArrowUp on an empty segment lands on the placeholder value", async () => {
      await mount() // placeholder 2026-07-13

      press(segment("month"), "ArrowUp")
      expect(segment("month").textContent).toBe("7")

      press(segment("month"), "ArrowUp")
      expect(segment("month").textContent).toBe("8")
    })

    it("wraps at the limits and Home/End jump to them", async () => {
      await mount({ value: "2026-12-01" })

      press(segment("month"), "ArrowUp")
      expect(segment("month").textContent).toBe("1")

      press(segment("month"), "End")
      expect(segment("month").textContent).toBe("12")

      press(segment("month"), "Home")
      expect(segment("month").textContent).toBe("1")
    })

    it("PageUp steps by the page step, rounded to its multiple", async () => {
      await mount({ type: "time", value: "13:07" })

      press(segment("minute"), "PageUp")
      expect(segment("minute").textContent).toBe("15")
    })
  })

  // A chord is not a step. Alt, Ctrl or Meta with a key that changes a
  // segment belongs to the platform and to assistive technology (Alt with
  // ArrowDown opens a picker), so the segment leaves it to the browser.
  describe("chords (Alt, Ctrl or Meta with a key that changes the value)", () => {
    const CHORDS = [{ altKey: true }, { ctrlKey: true }, { metaKey: true }]
    const VALUE_KEYS = ["ArrowUp", "ArrowDown", "PageUp", "PageDown", "Home", "End"]
    const shown = () => segments().map((s) => s.textContent)

    it("change no segment of a date field, send no change, and are left to the browser", async () => {
      await mount({ value: "2026-06-15" })
      const changes = []

      el("native").addEventListener("change", () => changes.push(el("native").value))
      // press answers false once a handler has prevented the key.
      const left = VALUE_KEYS.flatMap((key) => CHORDS.map((chord) => press(segment("year"), key, chord)))

      expect(left).toEqual(Array(18).fill(true))
      expect(shown()).toEqual(["6", "15", "2026"])
      expect(segment("year").getAttribute("aria-valuenow")).toBe("2026")
      expect(el("native").value).toBe("2026-06-15")
      expect(changes).toEqual([])
    })

    it("leave the bare keys stepping, and Shift is no chord", async () => {
      await mount({ value: "2026-06-15" })

      press(segment("year"), "ArrowDown", { altKey: true })
      expect(press(segment("year"), "ArrowDown")).toBe(false)
      expect(shown()).toEqual(["6", "15", "2025"])

      press(segment("month"), "End", { ctrlKey: true })
      press(segment("month"), "End")
      expect(shown()).toEqual(["12", "15", "2025"])

      expect(press(segment("day"), "ArrowUp", { shiftKey: true })).toBe(false)
      expect(shown()).toEqual(["12", "16", "2025"])
      expect(el("native").value).toBe("2025-12-16")
    })

    it("fill no empty segment", async () => {
      await mount() // placeholder 2026-07-13

      CHORDS.forEach((chord) => press(segment("month"), "ArrowUp", chord))

      expect(segment("month").hasAttribute("data-placeholder")).toBe(true)
      expect(shown()).toEqual(["mm", "dd", "yyyy"])
      expect(el("native").value).toBe("")
    })

    it("change no segment of a time field", async () => {
      await mount({ type: "time", value: "09:30" })

      VALUE_KEYS.forEach((key) => CHORDS.forEach((chord) => press(segment("hour"), key, chord)))
      press(segment("dayPeriod"), "ArrowDown", { altKey: true })

      expect(shown()).toEqual(["9", "30", "AM"])
      expect(el("native").value).toBe("09:30")
    })

    it("still reach a wrapper, unprevented, so a picker can open on Alt with ArrowDown", async () => {
      await mount({ value: "2026-06-15" })
      const heard = []

      el("field").addEventListener("keydown", (event) => heard.push([event.key, event.altKey, event.defaultPrevented]))
      press(segment("day"), "ArrowDown", { altKey: true })
      press(segment("day"), "ArrowDown")

      expect(heard).toEqual([["ArrowDown", true, false], ["ArrowDown", false, true]])
    })
  })

  // The same rule for the keys that move between segments, advance and
  // erase: in a chord they are the platform's (Alt with ArrowLeft goes
  // back a page, Ctrl or Meta with Enter is a page's own shortcut, and a
  // chord's Backspace asks to delete a word or a line).
  describe("chords (Alt, Ctrl or Meta with a key that moves, advances or erases)", () => {
    const CHORDS = [{ altKey: true }, { ctrlKey: true }, { metaKey: true }]
    const KEYS = ["ArrowLeft", "ArrowRight", "Enter", "Backspace", "Delete"]
    const shown = () => segments().map((s) => s.textContent)
    // What the browser asks of an editable element; answers false once a
    // handler has refused it.
    const ask = (element, inputType) => element.dispatchEvent(
      new InputEvent("beforeinput", { inputType, bubbles: true, cancelable: true })
    )

    it("move no focus, erase nothing, send no change, and are left to the browser", async () => {
      await mount({ value: "2026-06-15" })
      const changes = []

      el("native").addEventListener("change", () => changes.push(el("native").value))
      segment("day").focus()
      // press answers false once a handler has prevented the key.
      const left = KEYS.flatMap((key) => CHORDS.map((chord) => press(segment("day"), key, chord)))

      expect(left).toEqual(Array(15).fill(true))
      expect(document.activeElement).toBe(segment("day"))
      expect(shown()).toEqual(["6", "15", "2026"])
      expect(el("native").value).toBe("2026-06-15")
      expect(changes).toEqual([])
    })

    it("leave the bare keys, and the keys with Shift, doing what they did", async () => {
      await mount({ value: "2026-06-15" })

      segment("day").focus()
      press(segment("day"), "ArrowLeft", { ctrlKey: true })
      expect(press(segment("day"), "ArrowLeft")).toBe(false)
      expect(document.activeElement).toBe(segment("month"))

      press(segment("month"), "ArrowRight", { shiftKey: true })
      expect(document.activeElement).toBe(segment("day"))

      press(segment("day"), "Enter", { metaKey: true })
      expect(document.activeElement).toBe(segment("day"))
      press(segment("day"), "Enter")
      expect(document.activeElement).toBe(segment("year"))

      press(segment("year"), "Backspace", { altKey: true })
      expect(press(segment("year"), "Backspace")).toBe(false)
      press(segment("year"), "Delete", { shiftKey: true })
      expect(shown()).toEqual(["6", "15", "20"])
    })

    it("refuse the deletion the browser asks for after a chord's Backspace or Delete", async () => {
      await mount({ value: "2026-06-15" })
      const requests = [
        ["Backspace", { altKey: true }, "deleteWordBackward"], ["Backspace", { ctrlKey: true }, "deleteWordBackward"],
        ["Backspace", { metaKey: true }, "deleteSoftLineBackward"], ["Delete", { altKey: true }, "deleteWordForward"],
        ["Delete", { ctrlKey: true }, "deleteWordForward"]
      ]

      const allowed = requests.map(([key, chord, inputType]) => {
        press(segment("year"), key, chord)
        return ask(segment("year"), inputType)
      })

      // Each request is prevented, so the browser deletes no text either.
      expect(allowed).toEqual([false, false, false, false, false])
      expect(shown()).toEqual(["6", "15", "2026"])
      expect(el("native").value).toBe("2026-06-15")
    })

    it("still erase on a deletion that follows no chord, as a phone's keyboard sends it", async () => {
      await mount({ value: "2026-06-15" })

      // A chord first, so the next key is seen to clear what it left behind.
      press(segment("year"), "Backspace", { ctrlKey: true })
      press(segment("year"), "Unidentified")
      expect(ask(segment("year"), "deleteWordBackward")).toBe(false)
      expect(shown()).toEqual(["6", "15", "202"])

      press(segment("year"), "Unidentified")
      ask(segment("year"), "deleteContentBackward")
      expect(shown()).toEqual(["6", "15", "20"])
    })

    it("change no segment of a time field and move no focus there", async () => {
      await mount({ type: "time", value: "09:30" })

      segment("minute").focus()
      KEYS.forEach((key) => CHORDS.forEach((chord) => press(segment("minute"), key, chord)))
      press(segment("minute"), "Backspace", { ctrlKey: true })
      ask(segment("minute"), "deleteWordBackward")

      expect(document.activeElement).toBe(segment("minute"))
      expect(shown()).toEqual(["9", "30", "AM"])
      expect(el("native").value).toBe("09:30")
    })
  })

  describe("typing (digit accumulation)", () => {
    it("accumulating digits auto-advances when no further digit fits", async () => {
      await mount()

      segment("month").focus()
      type(segment("month"), "1")
      expect(segment("month").textContent).toBe("1") // 1 can extend to 10-12: no advance yet
      expect(document.activeElement).toBe(segment("month"))

      type(segment("month"), "2")
      expect(segment("month").textContent).toBe("12")
      expect(document.activeElement).toBe(segment("day")) // 12x can never fit
    })

    it("typing past the maximum restarts from the last key (3 then 5 is 5, never 35)", async () => {
      await mount()

      segment("month").focus()
      type(segment("month"), "3")
      expect(document.activeElement).toBe(segment("day")) // 3 auto-advanced (30 > 12)

      segment("month").focus()
      type(segment("month"), "5")
      expect(segment("month").textContent).toBe("5")
    })

    it("a completed date commits ISO to the native input and fires both change events", async () => {
      await mount()

      const changes = []

      el("native").addEventListener("change", () => changes.push("native"))
      el("field").addEventListener("poetry:date-field:change", (event) => changes.push(event.detail.value))

      segment("month").focus()
      type(segment("month"), "7")
      type(segment("day"), "13")
      type(segment("year"), "2026")

      expect(el("native").value).toBe("2026-07-13")
      expect(changes).toContain("native")
      expect(changes).toContain("2026-07-13")
    })

    it("Backspace chops a digit, then clears to placeholder", async () => {
      await mount({ value: "2026-07-13" })

      press(segment("year"), "Backspace")
      expect(segment("year").textContent).toBe("202")

      press(segment("year"), "Backspace")
      press(segment("year"), "Backspace")
      press(segment("year"), "Backspace")
      expect(segment("year").hasAttribute("data-placeholder")).toBe(true)
      expect(el("native").value).toBe("") // incomplete: the wire cleared
    })

    it("typing a/p sets the day period", async () => {
      await mount({ type: "time", value: "09:30" })

      expect(segment("dayPeriod").textContent).toBe("AM")

      press(segment("dayPeriod"), "p")
      expect(segment("dayPeriod").textContent).toBe("PM")
      expect(el("native").value).toBe("21:30")

      press(segment("dayPeriod"), "a")
      expect(el("native").value).toBe("09:30")
    })
  })

  describe("commit discipline", () => {
    it("February 31st is held off the wire mid-edit and constrained on blur", async () => {
      await mount({ value: "2020-01-31" })

      press(segment("month"), "ArrowUp") // 1 -> 2 while day is 31

      expect(el("native").value).toBe("2020-01-31") // invalid Feb 31: wire holds

      segment("month").dispatchEvent(new FocusEvent("focusout", { bubbles: true, relatedTarget: null }))

      expect(segment("day").textContent).toBe("29") // 2020 leap year clamp
      expect(el("native").value).toBe("2020-02-29")
    })

    it("readonly fields ignore every edit", async () => {
      await mount({ value: "2026-07-13", extra: "" })
      el("native").readOnly = true

      press(segment("month"), "ArrowUp")
      type(segment("month"), "3")

      expect(segment("month").textContent).toBe("7")
      expect(el("native").value).toBe("2026-07-13")
    })
  })

  describe("native validation routing", () => {
    it("the input's invalid event moves focus to the first empty segment", async () => {
      await mount()

      const event = new Event("invalid", { cancelable: true })

      el("native").dispatchEvent(event)

      expect(event.defaultPrevented).toBe(true)
      expect(document.activeElement).toBe(segment("month"))
    })
  })

  // What a press on the field's label does in a browser: it gives focus
  // to the input the label names (jsdom's label moves none).
  describe("focus given to the native input", () => {
    it.each([
      ["date", "", "month"],
      ["date", "2026-03-09", "month"],
      ["time", "", "hour"],
      ["datetime-local", "", "month"]
    ])("a %s field valued %j hands it to its first segment", async (kind, value, first) => {
      await mount({ type: kind, value })

      el("native").focus()

      expect(document.activeElement).toBe(segment(first))
      expect(document.activeElement).toBe(segments()[0])
      expect(el("native").value).toBe(value)
    })

    it("the first segment is the locale's own", async () => {
      await mount({ locale: "en-CA" })

      el("native").focus()

      expect(document.activeElement).toBe(segment("year"))
    })

    it("a field whose controller has gone keeps focus on its input", async () => {
      await mount()
      el("field").removeAttribute("data-controller")
      await nextFrame()

      el("native").focus()

      expect(document.activeElement).toBe(el("native"))
    })
  })

  describe("labeling", () => {
    it("segments carry the field name with the label appended; only the first is described", async () => {
      document.body.insertAdjacentHTML("afterbegin", `<label for="native" id="lbl">Due date</label>`)
      await mount({ extra: "" })
      el("native").setAttribute("aria-describedby", "hint")
      // rebuild is not required for the describedby assertion: it was read
      // at build; re-mount with the attribute present instead.
      el("host").innerHTML = fieldMarkup({})
      el("host").querySelector("input").setAttribute("aria-describedby", "hint")
      await nextFrame()

      const labels = segments().map((s) => s.getAttribute("aria-label"))

      expect(labels[0]).toContain("month")
      expect(labels.every((label) => label.includes("Due date"))).toBe(true)
      expect(segments()[0].getAttribute("aria-describedby")).toBe("hint")
      expect(segments()[1].hasAttribute("aria-describedby")).toBe(false)
    })

    it("the segment row is named by the field's label, so the segments are read as one group", async () => {
      document.body.insertAdjacentHTML("afterbegin", `<label for="native">Event date</label>`)
      await mount({ type: "time" })

      expect(el("group").getAttribute("aria-label")).toBe("Event date")
    })

    // The form builder's error and an explicit invalid: both reach the
    // native input as aria-invalid; the reader is on a segment, so each
    // segment says it too.
    it("an invalid field's segments each say invalid, and a valid field's say nothing", async () => {
      await mount({ type: "datetime-local", input: `aria-invalid="true"` })

      expect(segments().map((s) => s.getAttribute("aria-invalid"))).toEqual(Array(6).fill("true"))
      expect(document.querySelector('[data-slot="date-field-literal"]').hasAttribute("aria-invalid")).toBe(false)

      await mount({ type: "datetime-local", input: `aria-invalid="false"` })
      expect(segments().some((s) => s.hasAttribute("aria-invalid"))).toBe(false)

      await mount()
      expect(segments().some((s) => s.hasAttribute("aria-invalid"))).toBe(false)
    })
  })

  // A twelve-hour clock's hour is half a time until AM or PM is known, so
  // once the hour has a value an empty AM/PM takes one: typing takes the
  // AM the empty segment shows, and an arrow landing an empty hour on the
  // placeholder takes the placeholder's half of the day with it.
  describe("the day period follows the hour", () => {
    const leave = () =>
      el("group").dispatchEvent(new FocusEvent("focusout", { bubbles: true, relatedTarget: document.body }))

    it("typing 9, 30 into an empty time field and leaving it gives 9:30 AM", async () => {
      await mount({ type: "time" })

      segment("hour").focus()
      type(segment("hour"), "9")
      expect(segment("dayPeriod").textContent).toBe("AM")
      expect(segment("dayPeriod").hasAttribute("data-placeholder")).toBe(false)
      expect(segment("dayPeriod").getAttribute("aria-valuetext")).toBe("AM")

      type(segment("minute"), "30")
      leave()

      expect(el("native").value).toBe("09:30")
      expect(segments().map((s) => s.textContent)).toEqual(["9", "30", "AM"])
    })

    it("a date-time field fills it the same way", async () => {
      await mount({ type: "datetime-local" })

      type(segment("month"), "7")
      type(segment("day"), "13")
      type(segment("year"), "2026")
      type(segment("hour"), "9")
      type(segment("minute"), "30")
      leave()

      expect(el("native").value).toBe("2026-07-13T09:30")
    })

    it("an arrow landing an empty hour on the placeholder keeps the placeholder's half of the day", async () => {
      await mount({ type: "time" }) // placeholder 12:00, noon

      press(segment("hour"), "ArrowUp")
      press(segment("minute"), "ArrowUp")
      leave()

      expect(segments().map((s) => s.textContent)).toEqual(["12", "00", "PM"])
      expect(el("native").value).toBe("12:00")
    })

    it("an AM/PM already chosen is kept when the hour is typed again", async () => {
      await mount({ type: "time", value: "21:30" })

      type(segment("hour"), "8")

      expect(segment("dayPeriod").textContent).toBe("PM")
      expect(el("native").value).toBe("20:30")
    })

    it("a twenty-four-hour field has no day period to fill", async () => {
      await mount({ type: "time", extra: `data-${IDENTIFIER}-hour-cycle-value="h23"` })

      type(segment("hour"), "21")
      type(segment("minute"), "30")

      expect(segments().map((s) => s.getAttribute("data-type"))).toEqual(["hour", "minute"])
      expect(el("native").value).toBe("21:30")
    })
  })

  describe("datetime-local (both runs in one row)", () => {
    it("builds the date segments then the time segments in locale order, from one ISO datetime", async () => {
      await mount({ type: "datetime-local", value: "2026-07-13T13:05" })

      expect(segments().map((s) => s.getAttribute("data-type")))
        .toEqual(["month", "day", "year", "hour", "minute", "dayPeriod"])
      expect(segment("year").textContent).toBe("2026")
      expect(segment("hour").textContent).toBe("1")
      expect(segment("minute").textContent).toBe("05")
      expect(segment("dayPeriod").textContent).toBe("PM")
    })

    it("writes the combined wire value only once both halves are complete", async () => {
      await mount({ type: "datetime-local" })

      type(segment("month"), "7")
      type(segment("day"), "13")
      type(segment("year"), "2026")
      expect(el("native").value).toBe("") // the time half is still empty

      type(segment("hour"), "1")
      type(segment("minute"), "05")
      press(segment("dayPeriod"), "ArrowUp")
      el("group").dispatchEvent(new FocusEvent("focusout", { bubbles: true, relatedTarget: document.body }))
      expect(el("native").value).toBe("2026-07-13T13:05")
    })

    it("carries seconds on the wire when the field declares them", async () => {
      await mount({ type: "datetime-local", value: "2026-07-13T09:30:15",
                    extra: `data-${IDENTIFIER}-seconds-value="true"` })

      expect(segments().map((s) => s.getAttribute("data-type")))
        .toEqual(["month", "day", "year", "hour", "minute", "second", "dayPeriod"])
      expect(segment("second").textContent).toBe("15")
    })

    it("holds the wire on February 31st exactly like a date field", async () => {
      await mount({ type: "datetime-local", value: "2026-02-10T08:00" })

      type(segment("day"), "31")
      el("group").dispatchEvent(new FocusEvent("focusout", { bubbles: true, relatedTarget: document.body }))
      expect(el("native").value).toBe("2026-02-28T08:00") // blur clamps the day into the month
    })

    it("keeps seconds it does not show while a part it shows is changed, until nothing is left in it", async () => {
      await mount({ type: "time", value: "09:30:15" })
      press(segment("hour"), "ArrowUp")
      expect(el("native").value).toBe("10:30:15")

      press(segment("hour"), "Backspace")
      press(segment("hour"), "Backspace")
      expect(el("native").value).toBe("")
      type(segment("hour"), "8")
      expect(el("native").value).toBe("08:30:15")

      for (const name of ["hour", "minute", "dayPeriod"]) {
        press(segment(name), "Backspace")
        press(segment(name), "Backspace")
      }
      type(segment("hour"), "8")
      type(segment("minute"), "05")
      press(segment("dayPeriod"), "ArrowUp")
      expect(el("native").value).toBe("20:05")

      await mount({ type: "datetime-local", value: "2026-07-13T09:30:15" })
      press(segment("day"), "ArrowUp")
      expect(el("native").value).toBe("2026-07-14T09:30:15")

      await mount({ type: "time", value: "09:30:00" })
      press(segment("hour"), "ArrowUp")
      expect(el("native").value).toBe("10:30") // a whole minute has none to keep
    })

    it("reads a time given without its seconds as a whole minute", async () => {
      await mount({ type: "datetime-local", value: "2026-07-13T09:30", extra: `data-${IDENTIFIER}-seconds-value="true"` })

      expect(segment("second").textContent).toBe("00")
    })
  })

  // What a field shows, in its own order, and what it posts.
  describe("a live update", () => {
    const heard = []
    const shown = () => el("group").textContent.replace(/[\u2066\u2069]/g, "").replace(/\u202f/g, " ")
    const says = () => `${shown()} = ${el("native").value}`
    const inForm = (options) => `<form id="form">${fieldMarkup(options)}</form>`
    const morph = (options) => morphChildren(el("host"), inForm(options))
    const hour24 = `data-${IDENTIFIER}-hour-cycle-value="h23"`
    const seconds = `data-${IDENTIFIER}-seconds-value="true"`

    async function start(options = {}) {
      el("host").innerHTML = inForm(options)
      await nextFrame()
      heard.length = 0
      for (const name of ["change", "poetry:date-field:change"]) {
        el("host").addEventListener(name, () => heard.push(name))
      }
    }

    const reset = async () => {
      el("form").reset()
      await new Promise((resolve) => requestAnimationFrame(() => setTimeout(resolve, 0)))
    }

    it("leaves the segments where they are when the server says the same again", async () => {
      await start({ value: "2026-03-09" })
      const before = segments()

      before[1].focus()
      await morph({ value: "2026-03-09" })

      expect(segments()).toEqual(before)
      expect(document.activeElement).toBe(before[1])
      expect(says()).toBe("3/9/2026 = 2026-03-09")
      expect(el("field").hasAttribute("data-enhanced")).toBe(true)
      expect(el("native").getAttribute("aria-hidden")).toBe("true")
      expect(el("native").getAttribute("tabindex")).toBe("-1")
    })

    it("an untouched field follows the server, to another value and to none, and tells no one", async () => {
      await start({ value: "2026-03-09" })
      await morph({ value: "2026-12-25" })
      expect(says()).toBe("12/25/2026 = 2026-12-25")
      expect(segment("month").getAttribute("aria-valuenow")).toBe("12")

      await morph()
      expect(says()).toBe("mm/dd/yyyy = ")
      expect(segment("month").hasAttribute("aria-valuenow")).toBe(false)
      expect(heard).toEqual([])
    })

    it("a person's value stays until the server agrees with it, and a reset gives the server's", async () => {
      await start({ value: "2026-03-09" })
      press(segment("day"), "ArrowUp")
      heard.length = 0

      await morph({ value: "2026-12-25" })
      expect(says()).toBe("3/10/2026 = 2026-03-10")
      expect(el("native").defaultValue).toBe("2026-12-25")

      await morph({ value: "2026-03-10" })
      await morph({ value: "2026-01-02" })
      expect(says()).toBe("1/2/2026 = 2026-01-02")

      press(segment("day"), "ArrowUp")
      heard.length = 0
      await reset()
      expect(says()).toBe("1/2/2026 = 2026-01-02")
      expect(heard).toEqual([])
    })

    it("a value changed back is the server's", async () => {
      await start({ value: "2026-03-09" })
      press(segment("day"), "ArrowUp")
      press(segment("day"), "ArrowDown")
      await morph({ value: "2026-12-25" })

      expect(says()).toBe("12/25/2026 = 2026-12-25")
    })

    it("a half-typed value stays and posts nothing, whatever the server says", async () => {
      await start()
      type(segment("month"), "4")
      await morph({ value: "2026-12-25" })
      expect(says()).toBe("4/dd/yyyy = ")

      type(segment("day"), "5")
      type(segment("year"), "2026")
      expect(says()).toBe("4/5/2026 = 2026-04-05")
      await reset()
      expect(says()).toBe("12/25/2026 = 2026-12-25")
    })

    it("a segment a person is in keeps focus and the digits typed so far", async () => {
      await start({ value: "2026-01-09" })
      segment("month").focus()
      type(segment("month"), "1")
      await morph({ value: "2026-12-25" })
      expect(document.activeElement).toBe(segment("month"))

      type(segment("month"), "1")
      expect(says()).toBe("11/9/2026 = 2026-11-09")
    })

    it("another format draws other segments for the same value, with focus and digits in the same one", async () => {
      await start({ type: "time", value: "09:30" })
      press(segment("dayPeriod"), "ArrowUp")
      segment("minute").focus()
      type(segment("minute"), "4")
      await morph({ type: "time", value: "09:30", extra: hour24 })

      expect(says()).toBe("21:04 = 21:04")
      expect(document.activeElement).toBe(segment("minute"))
      type(segment("minute"), "5")
      expect(says()).toBe("21:45 = 21:45")

      await morph({ type: "time", value: "09:30" })
      expect(says()).toBe("9:45 PM = 21:45")
    })

    it("a zero typed so far is still shown in another format", async () => {
      await start()
      segment("month").focus()
      type(segment("month"), "0")
      await morph({ locale: "de-DE" })
      expect(shown()).toBe("dd.0.yyyy")

      type(segment("month"), "7")
      expect(shown()).toBe("dd.7.yyyy")
    })

    it("seconds the server asks for are none of a whole time, and empty in half of one", async () => {
      await start({ type: "time", value: "09:30" })
      press(segment("minute"), "ArrowUp")
      await morph({ type: "time", value: "09:30", extra: seconds })
      expect(says()).toBe("9:31:00 AM = 09:31:00")

      await start({ type: "time", value: "09:30" })
      press(segment("minute"), "Backspace")
      press(segment("minute"), "Backspace")
      await morph({ type: "time", value: "09:30", extra: seconds })
      expect(says()).toBe("9:--:-- AM = ")
    })

    describe("the server's own text", () => {
      const seconds = `data-${IDENTIFIER}-seconds-value="true"`
      const pass = () => {
        segments()[0].focus()
        document.activeElement.blur()
      }

      it("posts as it was written, and a person who only passes through changes nothing", async () => {
        for (const [options, text] of [
          [{ type: "time", value: "09:30:15" }, "9:30 AM = 09:30:15"],
          [{ type: "time", value: "09:30:00" }, "9:30 AM = 09:30:00"],
          [{ type: "time", value: "09:30:15.250" }, "9:30 AM = 09:30:15.250"],
          [{ type: "time", value: "09:30", extra: seconds }, "9:30:00 AM = 09:30"],
          [{ type: "datetime-local", value: "2026-03-09T09:30:15" }, "3/9/2026, 9:30 AM = 2026-03-09T09:30:15"],
          [{ type: "datetime-local", value: "2026-03-09T09:30", extra: seconds }, "3/9/2026, 9:30:00 AM = 2026-03-09T09:30"]
        ]) {
          await start(options)
          expect(says()).toBe(text)
          pass()
          await morph(options)
          pass()
          expect(says()).toBe(text)
          expect(heard).toEqual([])
        }
      })

      it("is back when a value is changed back, and each change is told", async () => {
        await start({ type: "time", value: "09:30:15" })
        press(segment("minute"), "ArrowUp")
        expect(says()).toBe("9:31 AM = 09:31:15")
        press(segment("minute"), "ArrowDown")
        expect(says()).toBe("9:30 AM = 09:30:15")
        expect(heard).toHaveLength(4)

        await morph({ type: "time", value: "14:05:20" })
        expect(says()).toBe("2:05 PM = 14:05:20")
      })
    })

    it("keeps the parts of a second while another segment is edited, and drops them with the second", async () => {
      const seconds = `data-${IDENTIFIER}-seconds-value="true"`

      await start({ type: "time", value: "09:30:15.250" })
      press(segment("hour"), "ArrowUp")
      expect(says()).toBe("10:30 AM = 10:30:15.250")

      await start({ type: "time", value: "09:30:00.500" })
      press(segment("hour"), "ArrowUp")
      expect(says()).toBe("10:30 AM = 10:30:00.500")

      await start({ type: "datetime-local", value: "2026-03-09T09:30:15.125", extra: seconds })
      press(segment("day"), "ArrowUp")
      expect(says()).toBe("3/10/2026, 9:30:15 AM = 2026-03-10T09:30:15.125")
      press(segment("second"), "ArrowUp")
      expect(says()).toBe("3/10/2026, 9:30:16 AM = 2026-03-10T09:30:16")
    })

    describe("with no id, among others", () => {
      const field = (name, options) => fieldMarkup(options)
        .replace('id="field"', "").replace('id="group"', "").replace('id="native"', "").replace('name="when"', `name="${name}"`)
      const page = (...names) => `<form id="form">${names.map((name) => field(name)).join("")}</form>`
      const read = () => [...el("form").elements].filter((input) => input.name).map((input) =>
        `${input.name} ${input.closest("[data-controller]").querySelector("[data-action]").textContent} = ${input.value}`)
      const part = (name, type) => document.querySelector(`[name=${name}]`).closest("[data-controller]").querySelector(`[data-type=${type}]`)

      it("what is typed goes with its field, half a value too, and the digit after it joins it", async () => {
        el("host").innerHTML = page("a", "b")
        await nextFrame()
        part("a", "month").focus()
        type(part("a", "month"), "1")
        heard.length = 0
        el("host").addEventListener("change", () => heard.push("change"))
        await morphChildren(el("host"), page("b", "a"))

        expect(read()).toEqual(["b mm/dd/yyyy = ", "a 1/dd/yyyy = "])
        expect(document.activeElement).toBe(part("a", "month"))
        expect(heard).toEqual([])

        type(part("a", "month"), "2")
        type(part("a", "day"), "31")
        type(part("a", "year"), "2026")
        await morphChildren(el("host"), page("n", "a", "b"))
        expect(read()).toEqual(["n mm/dd/yyyy = ", "a 12/31/2026 = 2026-12-31", "b mm/dd/yyyy = "])
        expect(document.activeElement).toBe(part("a", "year"))

        await morphChildren(el("host"), page("n", "b"))
        expect(read()).toEqual(["n mm/dd/yyyy = ", "b mm/dd/yyyy = "])
        expect(document.activeElement).toBe(document.body)
      })
    })

    it("a field in the place of another kind of field, or of another name, is the server's", async () => {
      await start({ value: "2026-03-09" })
      press(segment("day"), "ArrowUp")
      await morph({ type: "datetime-local", value: "2026-12-25T09:30" })
      expect(says()).toBe("12/25/2026, 9:30 AM = 2026-12-25T09:30")
      expect(el("native").defaultValue).toBe("2026-12-25T09:30")

      await start({ value: "2026-03-09" })
      press(segment("day"), "ArrowUp")
      await morphChildren(el("host"), inForm({ value: "2026-12-25" }).replace('name="when"', 'name="until"'))
      expect(says()).toBe("12/25/2026 = 2026-12-25")
    })

    it("a disabled and an invalid field say so in every segment, and stop saying it", async () => {
      await start({ value: "2026-03-09", input: 'aria-describedby="hint"' })
      const attributes = () => segments().map((s) => [...s.attributes].map(({ name, value }) => `${name}=${value}`).sort())
      const before = attributes()

      await morph({ value: "2026-03-09", input: 'disabled aria-describedby="error"' })
      expect(segments().map((s) => s.getAttribute("aria-disabled"))).toEqual(["true", "true", "true"])
      expect(segments().some((s) => s.hasAttribute("tabindex") || s.hasAttribute("contenteditable"))).toBe(false)
      expect(segments().map((s) => s.getAttribute("aria-describedby"))).toEqual(["error", null, null])

      await morph({ value: "2026-03-09", input: 'aria-invalid="true"' })
      expect(segments().map((s) => s.getAttribute("aria-invalid"))).toEqual(["true", "true", "true"])
      expect(segments()[0].hasAttribute("aria-describedby")).toBe(false)

      await morph({ value: "2026-03-09", input: 'aria-describedby="hint"' })
      expect(attributes()).toEqual(before)
    })

    it("a value a script wrote to the input is what the segments show after it", async () => {
      await start({ value: "2026-03-09" })
      el("native").value = "2026-05-06"
      await morph({ value: "2026-03-09" })

      expect(says()).toBe("5/6/2026 = 2026-05-06")
    })

    it("a default that is no date counts as none", async () => {
      await start({ value: "2026-02-31" })
      expect(shown()).toBe("mm/dd/yyyy")
      await morph({ value: "2026-12-25" })

      expect(says()).toBe("12/25/2026 = 2026-12-25")
    })

    it("an input the update replaced posts what the segments show", async () => {
      await start({ value: "2026-03-09" })
      press(segment("day"), "ArrowUp")
      const replacing = morph({ value: "2026-12-25" })
      const fresh = el("native").cloneNode()

      // As the morph does with an input of another id.
      fresh.value = fresh.defaultValue
      el("native").replaceWith(fresh)
      await replacing
      expect(says()).toBe("3/10/2026 = 2026-03-10")

      type(segment("day"), "7")
      expect(says()).toBe("3/7/2026 = 2026-03-07")
      fresh.focus()
      expect(document.activeElement).toBe(segment("month"))
    })

    it("a field moved on its page keeps its segments and what is typed in them", async () => {
      await start({ value: "2026-03-09" })
      type(segment("year"), "0")
      const before = segments()

      el("host").append(el("field"))
      await nextFrame()

      expect(segments()).toEqual(before)
      expect(shown()).toBe("3/9/0")
      type(segment("month"), "7")
      expect(segment("month").textContent).toBe("7")
      expect(el("field").hasAttribute("data-enhanced")).toBe(true)
    })

    it("a value written to the input while the field was off the page is shown when it is back", async () => {
      await start({ value: "2026-03-09" })
      const field = el("field")

      field.remove()
      await nextFrame()
      field.querySelector("input").value = "2026-05-06"
      el("host").append(field)
      await nextFrame()

      expect(says()).toBe("5/6/2026 = 2026-05-06")
    })

    it("an element that stops being a date field loses its segments", async () => {
      await start({ value: "2026-03-09" })
      await morphChildren(el("host"), '<form id="form"><div id="field"><span id="group"></span></div></form>')

      expect(segments()).toEqual([])
    })
  })
})
