import { beforeEach, describe, expect, it, vi } from "vitest"
import { Application } from "@hotwired/stimulus"
import { registerPoetryControllers } from "@poetry/controllers"

// poetry--core--calendar JS-unit: the own-the-engine month grid. What this
// file proves: selection writes the hidden input + the data-selected/aria
// vocabulary, month nav regenerates the 42 cells in place (labels, outside,
// disabled, caption), arrow keys move focus by day/week crossing month
// boundaries, min/max disable, and the roving tab-stop. The server renders
// the initial month, so a fixed 42-cell June-2026 grid is the fixture.

const nextFrame = () => new Promise((resolve) => setTimeout(resolve, 0))
const el = (id) => document.getElementById(id)

// June 2026: the 1st is a Monday, so with weekStart=0 (Sunday) the grid
// leads with 5 outside days (May 31 is Sunday... actually May 31 2026 is a
// Sunday). 42 cells from May 31 to Jul 11.
const START = Date.UTC(2026, 4, 31) // May 31 2026 (Sunday)
const isoOf = (index) => new Date(START + index * 86400000).toISOString().slice(0, 10)

const dayButton = (index) => {
  const iso = isoOf(index)
  const outside = !iso.startsWith("2026-06")
  // The role=gridcell wrapper carries aria-selected (the real markup shape).
  return `<div role="gridcell" aria-selected="false">
            <button type="button" data-slot="calendar-day" data-poetry--core--calendar-target="day"
                    data-date="${iso}" ${outside ? "data-outside" : ""} tabindex="-1"
                    data-action="click->poetry--core--calendar#select">
              <span data-slot="calendar-day-label">${new Date(iso + "T00:00:00Z").getUTCDate()}</span>
            </button>
          </div>`
}

const markup = ({ selected = "", min = "", max = "", extra = "" } = {}) => `
  <div id="cal" data-controller="poetry--core--calendar"
       data-poetry--core--calendar-month-value="2026-06"
       data-poetry--core--calendar-selected-value="${selected}"
       data-poetry--core--calendar-min-value="${min}"
       data-poetry--core--calendar-max-value="${max}" ${extra}>
    <div data-poetry--core--calendar-target="caption">June 2026</div>
    <button id="prev" type="button" data-poetry--core--calendar-target="previousButton"
            data-action="click->poetry--core--calendar#previousMonth">‹</button>
    <button id="next" type="button" data-poetry--core--calendar-target="nextButton"
            data-action="click->poetry--core--calendar#nextMonth">›</button>
    <input type="hidden" id="input" data-poetry--core--calendar-target="input" value="${selected}">
    <div data-poetry--core--calendar-target="grid" data-action="keydown->poetry--core--calendar#keydown">
      ${Array.from({ length: 42 }, (_, i) => dayButton(i)).join("")}
    </div>
  </div>`

const dayFor = (iso) => [...document.querySelectorAll('[data-slot="calendar-day"]')].find((d) => d.dataset.date === iso)

async function mount(options) {
  document.body.innerHTML = markup(options)
  const application = Application.start()
  registerPoetryControllers(application)
  await nextFrame()
  return application
}

describe("poetry--core--calendar", () => {
  let application

  beforeEach(() => {
    // Pin "today" so the today marker is deterministic.
    vi.setSystemTime(new Date("2026-06-15T12:00:00Z"))
    return async () => {
      application?.stop()
      document.body.replaceChildren()
      vi.useRealTimers()
      await nextFrame()
    }
  })

  it("clicking a day selects it: hidden input + vocabulary + change event", async () => {
    application = await mount()
    let detail = null
    el("cal").addEventListener("poetry:calendar:change", (event) => { detail = event.detail })

    dayFor("2026-06-20").click()

    expect(el("input").value).toBe("2026-06-20")
    expect(dayFor("2026-06-20").hasAttribute("data-selected")).toBe(true)
    expect(dayFor("2026-06-20").closest('[role="gridcell"]').getAttribute("aria-selected")).toBe("true")
    expect(detail).toEqual({ value: "2026-06-20" })
  })

  it("only one day is selected at a time", async () => {
    application = await mount({ selected: "2026-06-10" })

    dayFor("2026-06-20").click()

    expect(dayFor("2026-06-10").hasAttribute("data-selected")).toBe(false)
    expect(dayFor("2026-06-20").hasAttribute("data-selected")).toBe(true)
  })

  it("next month regenerates the grid in place: labels, caption, outside", async () => {
    application = await mount()

    el("next").click()

    // July 2026 starts on a Wednesday; the first cell is Jun 28 (outside).
    const first = document.querySelector('[data-slot="calendar-day"]')
    expect(first.dataset.date).toBe("2026-06-28")
    expect(first.hasAttribute("data-outside")).toBe(true)
    expect(el("cal").querySelector("[data-poetry--core--calendar-target=caption]").textContent).toBe("July 2026")
    // A known July day is in-month.
    expect(dayFor("2026-07-04").hasAttribute("data-outside")).toBe(false)
  })

  it("today wears aria-current=date", async () => {
    application = await mount()

    expect(dayFor("2026-06-15").getAttribute("aria-current")).toBe("date")
    expect(dayFor("2026-06-14").hasAttribute("aria-current")).toBe(false)
  })

  it("min/max disable out-of-range days, natively and for assistive technology", async () => {
    application = await mount({ min: "2026-06-10", max: "2026-07-20" })
    // The controller reflects on connect; nav re-applies. Force a render.
    el("next").click()

    expect(dayFor("2026-07-25").disabled).toBe(true)
    expect(dayFor("2026-07-25").getAttribute("aria-disabled")).toBe("true")

    el("prev").click()

    expect(dayFor("2026-06-05").disabled).toBe(true)
    expect(dayFor("2026-06-05").getAttribute("aria-disabled")).toBe("true")
    expect(dayFor("2026-06-15").disabled).toBe(false)
    expect(dayFor("2026-06-15").hasAttribute("aria-disabled")).toBe(false)
    // The July days that were out of reach are June's now, and in reach.
    expect(dayFor("2026-06-25").disabled).toBe(false)
    expect(dayFor("2026-06-25").hasAttribute("aria-disabled")).toBe(false)
  })

  it("names the grid by the month shown, and keeps the name as the month changes", async () => {
    application = await mount()

    el("next").click()
    expect(el("cal").querySelector("[data-poetry--core--calendar-target=grid]").getAttribute("aria-label")).toBe("July 2026")

    el("prev").click()
    el("prev").click()
    expect(el("cal").querySelector("[data-poetry--core--calendar-target=grid]").getAttribute("aria-label")).toBe("May 2026")
  })

  it("names each day with its weekday, and renames the days a month change re-dates", async () => {
    application = await mount()

    el("next").click()

    // The button that read June 18 before the turn reads its new date.
    expect(dayFor("2026-07-16").getAttribute("aria-label")).toBe("Thursday, July 16, 2026")
    expect(dayFor("2026-06-28").getAttribute("aria-label")).toBe("Sunday, June 28, 2026")
    expect(dayFor("2026-08-08").getAttribute("aria-label")).toBe("Saturday, August 8, 2026")
  })

  it("names days in the server's locale format and names, with no Intl", async () => {
    const names = (list) => JSON.stringify(list).replace(/"/g, "&quot;")
    const extra = [
      `data-poetry--core--calendar-day-label-format-value="%A %e %B %Y, %d/%m (%-m) 100%%"`,
      `data-poetry--core--calendar-day-names-value="${names(["dimanche", "lundi", "mardi", "mercredi", "jeudi", "vendredi", "samedi"])}"`,
      `data-poetry--core--calendar-month-names-value="${names(["janvier", "février", "mars", "avril", "mai", "juin", "juillet", "août", "septembre", "octobre", "novembre", "décembre"])}"`
    ].join(" ")
    application = await mount({ extra })

    el("next").click()

    expect(dayFor("2026-07-03").getAttribute("aria-label")).toBe("vendredi  3 juillet 2026, 03/07 (7) 100%")
    expect(el("cal").querySelector("[data-poetry--core--calendar-target=grid]").getAttribute("aria-label")).toBe("juillet 2026")
  })

  it("marks an arrow aria-disabled and refuses it once no day between min and max lies that way", async () => {
    application = await mount({ min: "2026-05-20", max: "2026-07-10" })

    el("next").click()
    expect(el("cal").querySelector("[data-poetry--core--calendar-target=caption]").textContent).toBe("July 2026")
    expect(el("next").getAttribute("aria-disabled")).toBe("true")
    expect(el("prev").hasAttribute("aria-disabled")).toBe(false)

    el("next").click()
    expect(el("cal").querySelector("[data-poetry--core--calendar-target=caption]").textContent).toBe("July 2026")

    el("prev").click()
    el("prev").click()
    expect(el("cal").querySelector("[data-poetry--core--calendar-target=caption]").textContent).toBe("May 2026")
    expect(el("prev").getAttribute("aria-disabled")).toBe("true")
    expect(el("next").hasAttribute("aria-disabled")).toBe(false)

    el("prev").click()
    expect(el("cal").querySelector("[data-poetry--core--calendar-target=caption]").textContent).toBe("May 2026")

    // PageUp at the edge is refused the same way.
    dayFor("2026-05-25").focus()
    dayFor("2026-05-25").dispatchEvent(new KeyboardEvent("keydown", { key: "PageUp", bubbles: true, cancelable: true }))
    expect(el("cal").querySelector("[data-poetry--core--calendar-target=caption]").textContent).toBe("May 2026")
  })

  it("PageUp and PageDown move focus to the same day a month away, kept in reach", async () => {
    application = await mount({ selected: "2026-06-15", max: "2026-07-10" })
    dayFor("2026-06-15").focus()

    dayFor("2026-06-15").dispatchEvent(new KeyboardEvent("keydown", { key: "PageUp", bubbles: true, cancelable: true }))
    expect(document.activeElement.dataset.date).toBe("2026-05-15")
    expect(document.activeElement.getAttribute("tabindex")).toBe("0")

    // May 31 has no June twin: the month's last day takes it.
    for (const key of ["ArrowDown", "ArrowDown", "ArrowRight", "ArrowRight"]) {
      document.activeElement.dispatchEvent(new KeyboardEvent("keydown", { key, bubbles: true, cancelable: true }))
    }
    expect(document.activeElement.dataset.date).toBe("2026-05-31")
    document.activeElement.dispatchEvent(new KeyboardEvent("keydown", { key: "PageDown", bubbles: true, cancelable: true }))
    expect(document.activeElement.dataset.date).toBe("2026-06-30")

    // July 30 is past max: focus stops at max.
    document.activeElement.dispatchEvent(new KeyboardEvent("keydown", { key: "PageDown", bubbles: true, cancelable: true }))
    expect(document.activeElement.dataset.date).toBe("2026-07-10")
    expect(document.activeElement.disabled).toBe(false)
  })

  it("after a turn by the arrows, Tab lands on the chosen day, else today, else the month's first day in reach", async () => {
    application = await mount({ selected: "2026-06-12", min: "2026-07-03" })
    const stop = () => [...document.querySelectorAll('[data-slot="calendar-day"][tabindex="0"]')].map((d) => d.dataset.date)

    el("next").click()
    expect(stop()).toEqual(["2026-07-03"])

    el("next").click()
    expect(stop()).toEqual(["2026-08-01"])
  })

  it("arrow keys move focus by day and week", async () => {
    application = await mount({ selected: "2026-06-15" })
    const start = dayFor("2026-06-15")
    start.focus()

    start.dispatchEvent(new KeyboardEvent("keydown", { key: "ArrowRight", bubbles: true, cancelable: true }))
    expect(document.activeElement).toBe(dayFor("2026-06-16"))

    dayFor("2026-06-16").dispatchEvent(new KeyboardEvent("keydown", { key: "ArrowDown", bubbles: true, cancelable: true }))
    expect(document.activeElement).toBe(dayFor("2026-06-23"))
  })

  it("arrowing across a month boundary re-renders then focuses", async () => {
    application = await mount({ selected: "2026-06-30" })
    const start = dayFor("2026-06-30")
    start.focus()

    start.dispatchEvent(new KeyboardEvent("keydown", { key: "ArrowRight", bubbles: true, cancelable: true }))

    expect(el("cal").querySelector("[data-poetry--core--calendar-target=caption]").textContent).toBe("July 2026")
    expect(document.activeElement.dataset.date).toBe("2026-07-01")
  })

  it("arrowing INTO the disabled min/max edge is a wall: focus, the tab stop, and the month all hold", async () => {
    application = await mount({ selected: "2026-06-11", min: "2026-06-10", max: "2026-06-20" })
    el("next").click() // refused: min and max both fall in June
    el("prev").click()

    // Walk legally onto the edge day first (this hands it the roving stop).
    const start = dayFor("2026-06-11")
    start.focus()
    start.dispatchEvent(new KeyboardEvent("keydown", { key: "ArrowLeft", bubbles: true, cancelable: true }))

    expect(document.activeElement).toBe(dayFor("2026-06-10"))
    expect(dayFor("2026-06-10").getAttribute("tabindex")).toBe("0")

    // ArrowLeft now targets Jun 9 (disabled): navigation refuses - focus
    // stays, and the roving stop is NOT handed to a disabled button (a
    // silent focus() no-op there would leave the grid with no working Tab
    // entry).
    const edge = dayFor("2026-06-10")
    edge.dispatchEvent(new KeyboardEvent("keydown", { key: "ArrowLeft", bubbles: true, cancelable: true }))

    expect(document.activeElement).toBe(dayFor("2026-06-10"))
    expect(dayFor("2026-06-10").getAttribute("tabindex")).toBe("0")
    expect(dayFor("2026-06-09").getAttribute("tabindex")).not.toBe("0")

    // ArrowUp targets Jun 3 (disabled, a week back): same wall.
    edge.dispatchEvent(new KeyboardEvent("keydown", { key: "ArrowUp", bubbles: true, cancelable: true }))

    expect(document.activeElement).toBe(dayFor("2026-06-10"))

    // The month never flipped while refusing.
    expect(el("cal").querySelector("[data-poetry--core--calendar-target=caption]").textContent).toBe("June 2026")
  })

  describe("dropdown caption (caption_layout: :dropdown)", () => {
    // The server-rendered select pair, as the ERB template ships it: the
    // NativeSelect wrappers carry data-calendar-unit + the change action.
    const dropdowns = () => {
      el("cal").querySelector("[data-poetry--core--calendar-target=caption]")?.remove()
      el("cal").insertAdjacentHTML("afterbegin", `
        <div id="caption-dropdowns">
          <span data-calendar-unit="month" data-action="change->poetry--core--calendar#jump">
            <span data-slot="calendar-dropdown-value" id="month-label">June</span>
            <select id="month-select">${Array.from({ length: 12 }, (_, i) => `<option value="${i + 1}">${i + 1}</option>`).join("")}</select>
          </span>
          <span data-calendar-unit="year" data-action="change->poetry--core--calendar#jump">
            <span data-slot="calendar-dropdown-value" id="year-label">2026</span>
            <select id="year-select">${[2025, 2026, 2027].map((y) => `<option value="${y}">${y}</option>`).join("")}</select>
          </span>
        </div>`)
      el("month-select").value = "6"
      el("year-select").value = "2026"
    }

    it("changing the selects jumps the grid to that month", async () => {
      application = await mount()
      dropdowns()
      await nextFrame()

      el("month-select").value = "1"
      el("year-select").value = "2027"
      el("year-select").dispatchEvent(new Event("change", { bubbles: true }))

      expect(dayFor("2027-01-15")).toBeTruthy()
    })

    it("prev/next navigation reflects back into the selects AND their visible labels", async () => {
      application = await mount()
      dropdowns()
      await nextFrame()

      el("next").click()

      expect(el("month-select").value).toBe("7")
      expect(el("year-select").value).toBe("2026")
      expect(el("month-label").textContent).toBe("July")
      expect(el("year-label").textContent).toBe("2026")
    })
  })

  describe("week numbers", () => {
    const weekNumbers = () => {
      // Six rowheaders, as the ERB template ships them (server-rendered
      // with the June 2026 values; the controller rewrites on navigation).
      el("cal").insertAdjacentHTML("beforeend",
        `<div id="weeks">${[23, 24, 25, 26, 27, 28].map((n) => `<div role="rowheader" data-slot="calendar-week-number">${n}</div>`).join("")}</div>`)
    }

    it("navigation rewrites the ISO numbers from each row's Thursday", async () => {
      application = await mount()
      weekNumbers()
      await nextFrame()

      el("next").click() // July 2026: rows lead Jun 28; Thursdays Jul 2..Aug 6

      const numbers = [...document.querySelectorAll('[role="rowheader"][data-slot="calendar-week-number"]')]
        .map((c) => c.textContent)

      expect(numbers).toEqual(["27", "28", "29", "30", "31", "32"])
    })
  })

  describe("today", () => {
    const today = () => [...document.querySelectorAll('[data-slot="calendar-day"][data-today]')].map((d) => d.dataset.date)
    const current = () => [...document.querySelectorAll('[aria-current="date"]')].map((d) => d.dataset.date)
    let zone

    beforeEach(() => {
      zone = process.env.TZ
      return () => {
        if (zone === undefined) delete process.env.TZ
        else process.env.TZ = zone
      }
    })

    it("is the browser's local date, never the UTC one", async () => {
      // 19:52 on December 5 in New York is already December 6 in UTC.
      process.env.TZ = "America/New_York"
      vi.setSystemTime(new Date("2026-12-06T00:52:00Z"))
      expect(new Date().getDate()).toBe(5) // the zone took

      application = await mount()
      const controller = application.getControllerForElementAndIdentifier(el("cal"), "poetry--core--calendar")
      controller.monthValue = "2026-12"
      await nextFrame()

      expect(today()).toEqual(["2026-12-05"])
      expect(current()).toEqual(["2026-12-05"])
    })

    it("moves the server's mark to the local date on connect when the page gave no today", async () => {
      document.body.innerHTML = markup()
      dayFor("2026-06-16").setAttribute("data-today", "")
      dayFor("2026-06-16").setAttribute("aria-current", "date")
      application = Application.start()
      registerPoetryControllers(application)
      await nextFrame()

      expect(today()).toEqual(["2026-06-15"])
      expect(current()).toEqual(["2026-06-15"])
    })

    it("holds the today the page gave, through month changes", async () => {
      application = await mount({ extra: 'data-poetry--core--calendar-today-value="2026-06-10"' })

      expect(today()).toEqual(["2026-06-10"])
      expect(current()).toEqual(["2026-06-10"])

      el("next").click()
      el("prev").click()

      expect(today()).toEqual(["2026-06-10"])
      expect(current()).toEqual(["2026-06-10"])
    })
  })

  describe("fixedWeeks false: only the weeks the month needs", () => {
    const rows = () => {
      const days = [...document.querySelectorAll('[data-slot="calendar-day"]')].map((d) => d.closest('[role="gridcell"]'))
      const grid = el("cal").querySelector("[data-poetry--core--calendar-target=grid]")
      for (let row = 0; row < 6; row++) {
        const week = document.createElement("div")
        week.setAttribute("role", "row")
        week.dataset.slot = "calendar-week"
        week.append(...days.slice(row * 7, row * 7 + 7))
        grid.append(week)
      }
    }
    const shown = () => [...document.querySelectorAll('[data-slot="calendar-week"]')].filter((w) => !w.hidden).length

    it("hides the rows the month does not reach, and shows them again for a longer month", async () => {
      document.body.innerHTML = markup({ extra: 'data-poetry--core--calendar-fixed-weeks-value="false"' })
      rows()
      application = Application.start()
      registerPoetryControllers(application)
      await nextFrame()
      const controller = application.getControllerForElementAndIdentifier(el("cal"), "poetry--core--calendar")

      controller.monthValue = "2026-02" // Sunday the 1st, 28 days: four weeks
      await nextFrame()
      expect(shown()).toBe(4)

      controller.monthValue = "2026-08" // Saturday the 1st, 31 days: six weeks
      await nextFrame()
      expect(shown()).toBe(6)

      el("prev").click() // July: five weeks
      expect(shown()).toBe(5)
      expect(document.querySelectorAll('[data-slot="calendar-week"]')[5].hidden).toBe(true)
    })

    it("leaves all six rows alone by default", async () => {
      document.body.innerHTML = markup()
      rows()
      application = Application.start()
      registerPoetryControllers(application)
      await nextFrame()
      const controller = application.getControllerForElementAndIdentifier(el("cal"), "poetry--core--calendar")

      controller.monthValue = "2026-02"
      await nextFrame()
      expect(shown()).toBe(6)
    })
  })

  describe('outsideDays "disabled"', () => {
    const extra = 'data-poetry--core--calendar-outside-days-value="disabled"'

    it("disables the neighbouring months' days as the month changes, and they take no pick", async () => {
      application = await mount({ extra, selected: "2026-07-02" })

      el("next").click() // July: June 28 to 30 lead, August 1 to 8 trail

      for (const iso of ["2026-06-28", "2026-08-01", "2026-08-08"]) {
        expect(dayFor(iso).disabled).toBe(true)
        expect(dayFor(iso).getAttribute("aria-disabled")).toBe("true")
      }
      expect(dayFor("2026-07-01").disabled).toBe(false)

      dayFor("2026-08-01").click()
      expect(el("input").value).toBe("2026-07-02")
    })

    it("arrowing onto a neighbouring month's day turns to that month, where the day is live", async () => {
      application = await mount({ extra, selected: "2026-07-01" })
      el("next").click()
      dayFor("2026-07-01").focus()

      dayFor("2026-07-01").dispatchEvent(new KeyboardEvent("keydown", { key: "ArrowLeft", bubbles: true, cancelable: true }))

      expect(el("cal").querySelector("[data-poetry--core--calendar-target=caption]").textContent).toBe("June 2026")
      expect(document.activeElement.dataset.date).toBe("2026-06-30")
      expect(document.activeElement.disabled).toBe(false)
      expect(document.activeElement.getAttribute("tabindex")).toBe("0")
    })

    it("never makes a neighbouring month's day the tab stop", async () => {
      application = await mount({ extra, selected: "2026-06-30" })
      // The chosen June 30 is a disabled neighbour in July's grid, and
      // today (June 15) is not in it: the first July day takes Tab.
      el("next").click()

      const stops = [...document.querySelectorAll('[data-slot="calendar-day"][tabindex="0"]')]
      expect(stops.map((d) => d.dataset.date)).toEqual(["2026-07-01"])
    })
  })
})

// -- range mode: the addToRange transcription + the range wire --------------

const rangeMarkup = ({ start = "", end = "", extra = "" } = {}) => `
  <div id="cal" data-controller="poetry--core--calendar"
       data-poetry--core--calendar-month-value="2026-06"
       data-poetry--core--calendar-mode-value="range"
       data-poetry--core--calendar-range-start-value="${start}"
       data-poetry--core--calendar-range-end-value="${end}" ${extra}>
    <div id="selection" data-poetry--core--calendar-target="selection"></div>
    <div data-poetry--core--calendar-target="caption">June 2026</div>
    <button id="prev" type="button" data-action="click->poetry--core--calendar#previousMonth">‹</button>
    <input type="hidden" id="start-input" data-poetry--core--calendar-target="startInput" value="${start}">
    <input type="hidden" id="end-input" data-poetry--core--calendar-target="endInput" value="${end}">
    <div data-poetry--core--calendar-target="grid" data-action="keydown->poetry--core--calendar#keydown">
      ${Array.from({ length: 42 }, (_, i) => dayButton(i)).join("")}
    </div>
  </div>`

async function mountRange(options) {
  document.body.innerHTML = rangeMarkup(options)
  const application = Application.start()
  registerPoetryControllers(application)
  await nextFrame()
  return application
}

describe("poetry--core--calendar range mode", () => {
  let application

  beforeEach(() => async () => {
    application?.stop()
    document.body.replaceChildren()
    await nextFrame()
  })

  const attrsOf = (iso) => {
    const day = dayFor(iso)
    return {
      selected: day.hasAttribute("data-selected"),
      start: day.hasAttribute("data-range-start"),
      middle: day.hasAttribute("data-range-middle"),
      end: day.hasAttribute("data-range-end"),
      aria: day.closest("[role=gridcell]").getAttribute("aria-selected"),
    }
  }

  it("walks the addToRange states: start, complete, extend, restart, clear", async () => {
    application = await mountRange()
    const changes = []
    el("cal").addEventListener("poetry:calendar:change", (e) => changes.push({ ...e.detail }))

    // First click: a start-only pick renders as a plain selected single day.
    dayFor("2026-06-10").click()
    expect(attrsOf("2026-06-10")).toMatchObject({ selected: true, start: false, aria: "true" })
    expect(el("start-input").value).toBe("2026-06-10")
    expect(el("end-input").value).toBe("")
    expect(changes.at(-1)).toEqual({ start: "2026-06-10", end: "" })

    // Second click after: completes - the range vocabulary appears.
    dayFor("2026-06-15").click()
    expect(attrsOf("2026-06-10")).toMatchObject({ selected: false, start: true })
    expect(attrsOf("2026-06-12")).toMatchObject({ middle: true, aria: "true" })
    expect(attrsOf("2026-06-15")).toMatchObject({ end: true })
    expect(el("end-input").value).toBe("2026-06-15")

    // Click past the end: moves the end.
    dayFor("2026-06-20").click()
    expect(attrsOf("2026-06-15")).toMatchObject({ middle: true, end: false })
    expect(attrsOf("2026-06-20")).toMatchObject({ end: true })

    // Click before the start: extends backward.
    dayFor("2026-06-05").click()
    expect(attrsOf("2026-06-05")).toMatchObject({ start: true })
    expect(attrsOf("2026-06-10")).toMatchObject({ middle: true, start: false })

    // Click the end of a complete range: restarts from it.
    dayFor("2026-06-20").click()
    expect(attrsOf("2026-06-20")).toMatchObject({ selected: true, start: false, end: false })
    expect(el("end-input").value).toBe("")
    expect(attrsOf("2026-06-05")).toMatchObject({ start: false, selected: false, aria: "false" })

    // Complete as a single day, then re-click clears everything.
    dayFor("2026-06-20").click()
    expect(attrsOf("2026-06-20")).toMatchObject({ start: true, end: true })
    dayFor("2026-06-20").click()
    expect(attrsOf("2026-06-20")).toMatchObject({ selected: false, start: false, end: false, aria: "false" })
    expect(el("start-input").value).toBe("")
    expect(changes.at(-1)).toEqual({ start: "", end: "" })
  })

  it("describes a complete range for assistive technology, and nothing before it completes", async () => {
    application = await mountRange()

    dayFor("2026-06-15").click()
    expect(el("selection").textContent).toBe("")

    dayFor("2026-06-10").click()
    expect(el("selection").textContent).toBe("Selected range: Wednesday, June 10, 2026 to Monday, June 15, 2026")

    dayFor("2026-06-20").click() // moves the end
    expect(el("selection").textContent).toBe("Selected range: Wednesday, June 10, 2026 to Saturday, June 20, 2026")

    dayFor("2026-06-20").click() // restarts from the end: incomplete again
    expect(el("selection").textContent).toBe("")
  })

  it("says the range in the server's words, which a month change leaves alone", async () => {
    application = await mountRange({
      start: "2026-06-29", end: "2026-07-02",
      extra: 'data-poetry--core--calendar-range-description-value="Intervalo: {start} - {end} ($&)"'
    })

    expect(el("selection").textContent).toBe("Intervalo: Monday, June 29, 2026 - Thursday, July 2, 2026 ($&)")

    el("prev").click()
    expect(el("selection").textContent).toBe("Intervalo: Monday, June 29, 2026 - Thursday, July 2, 2026 ($&)")
  })

  it("describes a range written from outside, as a date range picker's fields write it", async () => {
    application = await mountRange()
    const controller = application.getControllerForElementAndIdentifier(el("cal"), "poetry--core--calendar")

    controller.rangeStartValue = "2026-06-03"
    controller.rangeEndValue = "2026-06-05"
    controller.selectedValue = "2026-06-03/2026-06-05"
    await Promise.resolve()

    expect(el("selection").textContent).toBe("Selected range: Wednesday, June 3, 2026 to Friday, June 5, 2026")
  })

  it("click-before-start swaps into a valid range", async () => {
    application = await mountRange()
    dayFor("2026-06-15").click()
    dayFor("2026-06-10").click()

    expect(attrsOf("2026-06-10")).toMatchObject({ start: true })
    expect(attrsOf("2026-06-15")).toMatchObject({ end: true })
    expect(el("start-input").value).toBe("2026-06-10")
    expect(el("end-input").value).toBe("2026-06-15")
  })

  it("external selected/month writes re-render (the DatePicker input-sync contract: the DOM is the store)", async () => {
    application = await mount({ selected: "2026-06-09" })
    const controller = application.getControllerForElementAndIdentifier(el("cal"), "poetry--core--calendar")

    controller.selectedValue = "2026-06-20"
    await nextFrame()

    expect(dayFor("2026-06-20").closest('[role="gridcell"]').getAttribute("aria-selected")).toBe("true")
    expect(el("input").value).toBe("2026-06-20")

    controller.monthValue = "2026-07"
    await nextFrame()

    expect(el("cal").querySelector("[data-poetry--core--calendar-target=caption]").textContent).toBe("July 2026")
  })

  it("the range vocabulary survives month navigation (offscreen endpoints)", async () => {
    application = await mountRange({ start: "2026-06-20", end: "2026-07-10" })
    await nextFrame()

    // June view: the start wears range-start, later June days are middle.
    expect(attrsOf("2026-06-20")).toMatchObject({ start: true })
    expect(attrsOf("2026-06-25")).toMatchObject({ middle: true })

    // Navigate to July: the end appears, early July days are middle, the
    // start is offscreen but the span still paints.
    el("cal").querySelector("#prev").click() // May
    el("cal").querySelector("#prev") // (noop - just ensure re-render safe)
    application.getControllerForElementAndIdentifier(el("cal"), "poetry--core--calendar").nextMonth() // June
    application.getControllerForElementAndIdentifier(el("cal"), "poetry--core--calendar").nextMonth() // July

    expect(dayFor("2026-07-05").hasAttribute("data-range-middle")).toBe(true)
    expect(dayFor("2026-07-10").hasAttribute("data-range-end")).toBe(true)
  })
})
