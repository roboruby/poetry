import { beforeEach, describe, expect, it, vi } from "vitest"
import { Application } from "@hotwired/stimulus"
import { registerPoetryControllers } from "@poetry/controllers"
import { morphChildren } from "./support/morph"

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

  it("under dir=rtl an arrow goes to the day on its side: the next is to the left", async () => {
    application = await mount()
    const press = (date, key) => {
      dayFor(date).focus()
      dayFor(date).dispatchEvent(new KeyboardEvent("keydown", { key, bubbles: true, cancelable: true }))
      return document.activeElement.dataset.date
    }
    el("cal").setAttribute("dir", "rtl")

    expect(press("2026-06-15", "ArrowLeft")).toBe("2026-06-16")
    expect(press("2026-06-15", "ArrowRight")).toBe("2026-06-14")
    expect(press("2026-06-15", "ArrowDown")).toBe("2026-06-22")
    expect(press("2026-06-17", "Home")).toBe("2026-06-14")

    el("cal").setAttribute("dir", "ltr")
    expect(press("2026-06-15", "ArrowLeft")).toBe("2026-06-14")
    expect(press("2026-06-15", "ArrowRight")).toBe("2026-06-16")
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

// -- several months: one grid per month, the month value the first of them ---

const MONTH_NAMES = ["January", "February", "March", "April", "May", "June",
                     "July", "August", "September", "October", "November", "December"]

// One month as the server renders it among several: its header (the
// previous arrow in the first month only, the next in the last only), its
// caption and its grid of six week rows. The day that takes Tab wears
// tabindex="0" in its own month, as the server writes it.
const monthSection = (month, index, count, { weekNumbers, stop }) => {
  const [year, number] = month.split("-").map(Number)
  const first = Date.UTC(year, number - 1, 1)
  const start = first - new Date(first).getUTCDay() * 86400000
  const day = (offset) => {
    const iso = new Date(start + offset * 86400000).toISOString().slice(0, 10)
    const outside = !iso.startsWith(month)
    return `<div role="gridcell" aria-selected="false">
              <button type="button" data-slot="calendar-day" data-poetry--core--calendar-target="day"
                      data-date="${iso}" ${outside ? "data-outside" : ""} tabindex="${iso === stop && !outside ? "0" : "-1"}"
                      data-action="click->poetry--core--calendar#select">
                <span data-slot="calendar-day-label">${Number(iso.slice(8))}</span>
              </button>
            </div>`
  }
  const week = (row) => `<div role="row" data-slot="calendar-week">
      ${weekNumbers ? '<div role="rowheader" data-slot="calendar-week-number"></div>' : ""}
      ${Array.from({ length: 7 }, (_, column) => day(row * 7 + column)).join("")}
    </div>`
  const previous = `<button class="previous" type="button" data-poetry--core--calendar-target="previousButton"
                            data-action="click->poetry--core--calendar#previousMonth">‹</button>`
  const next = `<button class="next" type="button" data-poetry--core--calendar-target="nextButton"
                        data-action="click->poetry--core--calendar#nextMonth">›</button>`

  return `<div data-slot="calendar-month">
      <div data-slot="calendar-nav">
        ${index === 0 ? previous : ""}
        <div data-poetry--core--calendar-target="caption">${MONTH_NAMES[number - 1]} ${year}</div>
        ${index === count - 1 ? next : ""}
      </div>
      <div role="grid" data-slot="calendar-grid" data-poetry--core--calendar-target="grid"
           data-action="keydown->poetry--core--calendar#keydown" aria-label="${MONTH_NAMES[number - 1]} ${year}">
        ${Array.from({ length: 6 }, (_, row) => week(row)).join("")}
      </div>
    </div>`
}

const monthsMarkup = ({ count = 2, selected = "", min = "", max = "", extra = "", weekNumbers = false, stop = "2026-06-15" } = {}) => {
  const months = Array.from({ length: count }, (_, index) => `2026-${String(6 + index).padStart(2, "0")}`)

  return `
  <div id="cal" data-controller="poetry--core--calendar"
       data-poetry--core--calendar-month-value="2026-06"
       data-poetry--core--calendar-selected-value="${selected}"
       data-poetry--core--calendar-today-value="2026-06-15"
       data-poetry--core--calendar-min-value="${min}"
       data-poetry--core--calendar-max-value="${max}" ${extra}>
    <div data-slot="calendar-months">
      ${months.map((month, index) => monthSection(month, index, count, { weekNumbers, stop })).join("")}
    </div>
    <div id="selection" data-poetry--core--calendar-target="selection"></div>
    <input type="hidden" id="input" data-poetry--core--calendar-target="input" value="${selected}">
    <input type="hidden" id="start-input" data-poetry--core--calendar-target="startInput" value="">
    <input type="hidden" id="end-input" data-poetry--core--calendar-target="endInput" value="">
  </div>`
}

describe("poetry--core--calendar with several months", () => {
  const PAGED = 'data-poetry--core--calendar-paged-navigation-value="true"'
  const RANGE = 'data-poetry--core--calendar-mode-value="range"'
  let application
  // What Stimulus caught: a refused move that threw would otherwise read
  // as a move that changed nothing.
  let errors

  // A second mount in one test stops the first application before it, or
  // both would answer every click.
  async function mountMonths(options) {
    application?.stop()
    document.body.replaceChildren()
    await nextFrame()
    document.body.innerHTML = monthsMarkup(options)
    application = Application.start()
    errors = []
    application.handleError = (error) => errors.push(error)
    registerPoetryControllers(application)
    await nextFrame()
  }

  beforeEach(() => async () => {
    application?.stop()
    document.body.replaceChildren()
    await nextFrame()
  })

  const grids = () => [...document.querySelectorAll('[data-slot="calendar-grid"]')]
  const captions = () => [...document.querySelectorAll("[data-poetry--core--calendar-target=caption]")].map((c) => c.textContent)
  const names = () => grids().map((grid) => grid.getAttribute("aria-label"))
  // A day's button in its own month, and every button that shows the day.
  const own = (iso) => document.querySelector(`[data-slot="calendar-day"][data-date="${iso}"]:not([data-outside])`)
  const copies = (iso) => [...document.querySelectorAll(`[data-slot="calendar-day"][data-date="${iso}"]`)]
  const fill = (iso) => document.querySelector(`[data-slot="calendar-day"][data-date="${iso}"][data-outside]`)
  // Which month's grid holds a button, from 0.
  const monthOf = (button) => grids().indexOf(button.closest('[data-slot="calendar-grid"]'))
  // Every day that takes Tab: its date, and whether it is the fill of a neighbour.
  const stops = () => [...document.querySelectorAll('[data-slot="calendar-day"][tabindex="0"]')]
    .map((day) => [day.dataset.date, day.hasAttribute("data-outside")])
  const press = (key) => document.activeElement.dispatchEvent(new KeyboardEvent("keydown", { key, bubbles: true, cancelable: true }))
  // Where focus is: the day, and which month's grid holds its button.
  const focused = () => [document.activeElement.dataset.date, monthOf(document.activeElement)]
  const previous = () => document.querySelector(".previous")
  const next = () => document.querySelector(".next")

  it("an arrow turns one month: every month is re-dated, each caption and grid takes its own month's name", async () => {
    await mountMonths()

    next().click()

    expect(captions()).toEqual(["July 2026", "August 2026"])
    expect(names()).toEqual(["July 2026", "August 2026"])
    expect(el("cal").getAttribute("data-poetry--core--calendar-month-value")).toBe("2026-07")
    // August 2026 starts on a Saturday: its grid leads with July 26.
    const august = [...grids()[1].querySelectorAll('[data-slot="calendar-day"]')]
    expect(august).toHaveLength(42)
    expect([august[0].dataset.date, august[0].hasAttribute("data-outside")]).toEqual(["2026-07-26", true])
    expect([august[6].dataset.date, august[6].hasAttribute("data-outside")]).toEqual(["2026-08-01", false])
    expect(august[6].getAttribute("aria-label")).toBe("Saturday, August 1, 2026")
    expect(grids()[0].querySelector('[data-slot="calendar-day"]').dataset.date).toBe("2026-06-28")

    previous().click()
    previous().click()

    expect(captions()).toEqual(["May 2026", "June 2026"])
    expect(names()).toEqual(["May 2026", "June 2026"])
    expect(errors).toEqual([])
  })

  it("under pagedNavigation an arrow turns by the months shown", async () => {
    await mountMonths({ extra: PAGED })

    next().click()
    expect(captions()).toEqual(["August 2026", "September 2026"])

    previous().click()
    previous().click()
    expect(captions()).toEqual(["April 2026", "May 2026"])

    await mountMonths({ count: 3, extra: PAGED })
    next().click()
    expect(captions()).toEqual(["September 2026", "October 2026", "November 2026"])
  })

  it("a paged turn stops where the last month holds max, and where the first holds min", async () => {
    await mountMonths({ extra: PAGED, min: "2026-05-20", max: "2026-08-10" })

    next().click()
    expect(captions()).toEqual(["July 2026", "August 2026"])
    expect(next().getAttribute("aria-disabled")).toBe("true")
    expect(previous().hasAttribute("aria-disabled")).toBe(false)

    next().click()
    expect(captions()).toEqual(["July 2026", "August 2026"])

    previous().click()
    expect(captions()).toEqual(["May 2026", "June 2026"])
    expect(previous().getAttribute("aria-disabled")).toBe("true")
    expect(next().hasAttribute("aria-disabled")).toBe(false)

    previous().click()
    expect(captions()).toEqual(["May 2026", "June 2026"])
    expect(errors).toEqual([])

    // From June and July, two months back would be April and May: before min.
    await mountMonths({ extra: PAGED, min: "2026-05-20" })
    previous().click()
    expect(captions()).toEqual(["May 2026", "June 2026"])
    expect(previous().getAttribute("aria-disabled")).toBe("true")
  })

  it("a paged turn with room to spare is not held", async () => {
    await mountMonths({ extra: PAGED, min: "2026-01-10", max: "2026-12-10" })

    next().click()
    expect(captions()).toEqual(["August 2026", "September 2026"])
    expect(next().hasAttribute("aria-disabled")).toBe(false)

    next().click()
    next().click()
    expect(captions()).toEqual(["November 2026", "December 2026"])
    expect(next().getAttribute("aria-disabled")).toBe("true")
  })

  it("the previous arrow is refused by the first month's edge and the next by the last month's", async () => {
    await mountMonths({ min: "2026-05-20", max: "2026-07-20" })

    // max falls in July, the last month shown: nothing lies further on.
    next().click()
    expect(captions()).toEqual(["June 2026", "July 2026"])

    previous().click()
    expect(captions()).toEqual(["May 2026", "June 2026"])
    expect(previous().getAttribute("aria-disabled")).toBe("true")
    expect(next().hasAttribute("aria-disabled")).toBe(false)

    previous().click()
    expect(captions()).toEqual(["May 2026", "June 2026"])

    next().click()
    expect(captions()).toEqual(["June 2026", "July 2026"])
    expect(next().getAttribute("aria-disabled")).toBe("true")
    expect(previous().hasAttribute("aria-disabled")).toBe(false)
    expect(errors).toEqual([])
  })

  it("arrow keys cross from one month shown to the next with no turn, onto the day's button in its own month", async () => {
    await mountMonths()
    own("2026-06-30").focus()

    // June 30 is also the third day of July's grid, just before July 1 there.
    press("ArrowRight")
    expect(focused()).toEqual(["2026-07-01", 1])
    expect(document.activeElement.hasAttribute("data-outside")).toBe(false)
    expect(stops()).toEqual([["2026-07-01", false]])

    // July 1 is also in June's last week; focus stays in July's grid until it leaves July.
    press("ArrowLeft")
    expect(focused()).toEqual(["2026-06-30", 0])
    expect(stops()).toEqual([["2026-06-30", false]])

    press("ArrowDown")
    expect(focused()).toEqual(["2026-07-07", 1])

    press("ArrowUp")
    press("ArrowUp")
    expect(focused()).toEqual(["2026-06-23", 0])
    expect(stops()).toEqual([["2026-06-23", false]])
    expect(captions()).toEqual(["June 2026", "July 2026"])
    expect(errors).toEqual([])
  })

  it("a key that leaves the months shown turns one month: the month arrives first going back, last going on", async () => {
    await mountMonths()

    own("2026-06-01").focus()
    press("ArrowLeft")
    expect(captions()).toEqual(["May 2026", "June 2026"])
    expect(focused()).toEqual(["2026-05-31", 0])
    expect(stops()).toEqual([["2026-05-31", false]])

    own("2026-06-30").focus()
    press("ArrowRight")
    expect(captions()).toEqual(["June 2026", "July 2026"])
    expect(focused()).toEqual(["2026-07-01", 1])
    expect(stops()).toEqual([["2026-07-01", false]])
    expect(errors).toEqual([])
  })

  it("under pagedNavigation a key that leaves the months shown turns them all: last going back, first going on", async () => {
    await mountMonths({ extra: PAGED })

    own("2026-07-31").focus()
    press("ArrowRight")
    expect(captions()).toEqual(["August 2026", "September 2026"])
    expect(focused()).toEqual(["2026-08-01", 0])

    press("ArrowLeft")
    expect(captions()).toEqual(["June 2026", "July 2026"])
    expect(focused()).toEqual(["2026-07-31", 1])
    expect(stops()).toEqual([["2026-07-31", false]])
    expect(errors).toEqual([])
  })

  it("a paged turn by key keeps the months between min and max", async () => {
    await mountMonths({ extra: PAGED, min: "2026-05-10", max: "2026-08-20" })

    own("2026-07-31").focus()
    press("ArrowRight")
    // August and September would pass max: July and August show, August last.
    expect(captions()).toEqual(["July 2026", "August 2026"])
    expect(focused()).toEqual(["2026-08-01", 1])

    await mountMonths({ extra: PAGED, min: "2026-05-10", max: "2026-08-20" })
    own("2026-06-01").focus()
    press("ArrowLeft")
    // April and May would pass min: May and June show, May first.
    expect(captions()).toEqual(["May 2026", "June 2026"])
    expect(focused()).toEqual(["2026-05-31", 0])
    expect(stops()).toEqual([["2026-05-31", false]])
    expect(errors).toEqual([])
  })

  it("under pagedNavigation a key between two months shown turns nothing", async () => {
    await mountMonths({ extra: PAGED })

    own("2026-06-30").focus()
    press("ArrowRight")
    expect(captions()).toEqual(["June 2026", "July 2026"])
    expect(focused()).toEqual(["2026-07-01", 1])

    press("PageUp")
    expect(captions()).toEqual(["June 2026", "July 2026"])
    expect(focused()).toEqual(["2026-06-01", 0])
    expect(errors).toEqual([])
  })

  it("PageDown moves into the next month shown though the next arrow is refused, and stops where no day is in reach", async () => {
    await mountMonths({ min: "2026-06-10", max: "2026-07-20" })
    own("2026-06-15").focus()

    press("PageDown")
    expect(focused()).toEqual(["2026-07-15", 1])
    expect(captions()).toEqual(["June 2026", "July 2026"])
    expect(stops()).toEqual([["2026-07-15", false]])

    // Nothing in August is in reach.
    press("PageDown")
    expect(focused()).toEqual(["2026-07-15", 1])

    press("PageUp")
    expect(focused()).toEqual(["2026-06-15", 0])

    // Nothing in May is in reach.
    press("PageUp")
    expect(focused()).toEqual(["2026-06-15", 0])
    expect(captions()).toEqual(["June 2026", "July 2026"])

    // July 25 is past max: focus stops at max.
    own("2026-06-25").focus()
    press("PageDown")
    expect(focused()).toEqual(["2026-07-20", 1])
    expect(errors).toEqual([])
  })

  it("PageDown from the last month shown turns as the next arrow would", async () => {
    await mountMonths()
    own("2026-07-15").focus()
    press("PageDown")
    expect(captions()).toEqual(["July 2026", "August 2026"])
    expect(focused()).toEqual(["2026-08-15", 1])

    await mountMonths({ extra: PAGED })
    own("2026-07-15").focus()
    press("PageDown")
    expect(captions()).toEqual(["August 2026", "September 2026"])
    expect(focused()).toEqual(["2026-08-15", 0])
  })

  it("Page keys count from the month whose grid holds the focused button", async () => {
    await mountMonths()

    // July 2 as the fill of June's last week: a month on from June.
    fill("2026-07-02").focus()
    expect(monthOf(document.activeElement)).toBe(0)
    press("PageDown")
    expect(focused()).toEqual(["2026-07-02", 1])
    expect(captions()).toEqual(["June 2026", "July 2026"])
  })

  it("exactly one day takes Tab after a turn, in its own month: the chosen day, else today, else the first day", async () => {
    await mountMonths({ selected: "2026-07-01", stop: "2026-07-01" })
    expect(stops()).toEqual([["2026-07-01", false]])

    next().click()
    expect(stops()).toEqual([["2026-07-01", false]])
    expect(monthOf(own("2026-07-01"))).toBe(0)

    previous().click()
    // July 1 fills June's last week too, earlier in the page: the stop is July's own.
    expect(stops()).toEqual([["2026-07-01", false]])
    expect(monthOf(document.querySelector('[data-slot="calendar-day"][tabindex="0"]'))).toBe(1)

    previous().click()
    previous().click()
    // April and May: the chosen day is not shown and today is June 15.
    expect(stops()).toEqual([["2026-04-01", false]])

    next().click()
    expect(stops()).toEqual([["2026-06-15", false]])
  })

  it("a pick marks every button that shows the day, and writes the form value once", async () => {
    await mountMonths()
    const changes = []
    el("cal").addEventListener("poetry:calendar:change", (event) => changes.push(event.detail))

    own("2026-07-01").click()

    expect(copies("2026-07-01")).toHaveLength(2)
    expect(copies("2026-07-01").map((day) => day.hasAttribute("data-selected"))).toEqual([true, true])
    expect(copies("2026-07-01").map((day) => day.closest('[role="gridcell"]').getAttribute("aria-selected"))).toEqual(["true", "true"])
    expect(el("input").value).toBe("2026-07-01")
    expect(changes).toEqual([{ value: "2026-07-01" }])

    // The fill of a neighbour is a live button for the same day.
    fill("2026-06-29").click()
    expect(copies("2026-06-29").map((day) => day.hasAttribute("data-selected"))).toEqual([true, true])
    expect(document.querySelectorAll("[data-selected]")).toHaveLength(2)
    expect(el("input").value).toBe("2026-06-29")
  })

  it("a range starts in one month shown and ends in the next, by pointer", async () => {
    await mountMonths({ extra: RANGE })

    own("2026-06-24").click()
    own("2026-07-08").click()

    expect([el("start-input").value, el("end-input").value]).toEqual(["2026-06-24", "2026-07-08"])
    expect(own("2026-06-24").hasAttribute("data-range-start")).toBe(true)
    expect(copies("2026-07-08").map((day) => day.hasAttribute("data-range-end"))).toEqual([true, true])
    // The days both months show are in the range in both.
    for (const iso of ["2026-06-28", "2026-06-30", "2026-07-01", "2026-07-07"]) {
      expect(copies(iso).map((day) => day.hasAttribute("data-range-middle"))).toEqual([true, true])
      expect(copies(iso).map((day) => day.closest('[role="gridcell"]').getAttribute("aria-selected"))).toEqual(["true", "true"])
    }
    expect(own("2026-07-09").hasAttribute("data-range-middle")).toBe(false)
    expect(el("selection").textContent).toBe("Selected range: Wednesday, June 24, 2026 to Wednesday, July 8, 2026")
  })

  it("a range starts in one month shown and ends in the next, by keyboard", async () => {
    await mountMonths({ extra: RANGE })

    // A button's Enter and Space are its click.
    own("2026-06-24").focus()
    document.activeElement.click()
    press("ArrowDown")
    press("ArrowDown")
    expect(focused()).toEqual(["2026-07-08", 1])
    document.activeElement.click()

    expect([el("start-input").value, el("end-input").value]).toEqual(["2026-06-24", "2026-07-08"])
    expect(own("2026-06-24").hasAttribute("data-range-start")).toBe(true)
    expect(own("2026-07-08").hasAttribute("data-range-end")).toBe(true)
    expect(own("2026-07-01").hasAttribute("data-range-middle")).toBe(true)
    expect(captions()).toEqual(["June 2026", "July 2026"])
    expect(errors).toEqual([])
  })

  it("with fixedWeeks false each month shows the weeks it needs", async () => {
    await mountMonths({ extra: 'data-poetry--core--calendar-fixed-weeks-value="false"' })
    const controller = application.getControllerForElementAndIdentifier(el("cal"), "poetry--core--calendar")
    const shown = () => grids().map((grid) => [...grid.querySelectorAll('[data-slot="calendar-week"]')].filter((week) => !week.hidden).length)

    // February 2026: Sunday the 1st, 28 days. March: Sunday the 1st, 31 days.
    controller.monthValue = "2026-02"
    await nextFrame()
    expect(shown()).toEqual([4, 5])

    // July: five weeks. August: Saturday the 1st, six.
    controller.monthValue = "2026-07"
    await nextFrame()
    expect(shown()).toEqual([5, 6])
  })

  it("each month's week numbers follow its own rows", async () => {
    await mountMonths({ weekNumbers: true })
    const numbers = () => grids().map((grid) => [...grid.querySelectorAll('[role="rowheader"]')].map((cell) => cell.textContent))

    next().click()

    expect(numbers()).toEqual([["27", "28", "29", "30", "31", "32"], ["31", "32", "33", "34", "35", "36"]])
  })

  it("a month written from outside is the first month, and every month follows it", async () => {
    await mountMonths({ count: 3 })
    const controller = application.getControllerForElementAndIdentifier(el("cal"), "poetry--core--calendar")

    controller.monthValue = "2026-11"
    await nextFrame()

    expect(captions()).toEqual(["November 2026", "December 2026", "January 2027"])
    expect(names()).toEqual(["November 2026", "December 2026", "January 2027"])
    expect(own("2027-01-31")).toBeTruthy()
  })

  it('under outsideDays "disabled" a key lands on the live button of a day both months show', async () => {
    await mountMonths({ extra: 'data-poetry--core--calendar-outside-days-value="disabled"' })
    next().click()
    previous().click()

    expect(fill("2026-07-01").disabled).toBe(true)
    expect(fill("2026-06-30").disabled).toBe(true)
    own("2026-06-30").focus()
    press("ArrowRight")

    expect(focused()).toEqual(["2026-07-01", 1])
    expect(document.activeElement.disabled).toBe(false)
    expect(stops()).toEqual([["2026-07-01", false]])
  })
})

// -- unavailable days: a second state beside disabled -------------------------

describe("poetry--core--calendar with unavailable days", () => {
  // The weekends, one day, and a run of days.
  const LIST = [6, 0, "2026-06-18", "2026-06-23/2026-06-25"]
  const value = (list) => `data-poetry--core--calendar-unavailable-value='${JSON.stringify(list)}'`
  const RANGE = 'data-poetry--core--calendar-mode-value="range"'
  const ACROSS = 'data-poetry--core--calendar-contiguous-value="false"'
  let application
  // What Stimulus caught: a refused pick that threw would otherwise read
  // as a pick that changed nothing.
  let errors

  async function start(html) {
    application?.stop()
    document.body.replaceChildren()
    await nextFrame()
    document.body.innerHTML = html
    application = Application.start()
    errors = []
    application.handleError = (error) => errors.push(error)
    registerPoetryControllers(application)
    await nextFrame()
  }

  beforeEach(() => {
    vi.setSystemTime(new Date("2026-06-15T12:00:00Z"))
    return async () => {
      application?.stop()
      document.body.replaceChildren()
      vi.useRealTimers()
      await nextFrame()
    }
  })

  const controller = () => application.getControllerForElementAndIdentifier(el("cal"), "poetry--core--calendar")
  const press = (key) => document.activeElement.dispatchEvent(new KeyboardEvent("keydown", { key, bubbles: true, cancelable: true }))
  // What a day's button says: unavailable, announced so, natively disabled.
  const said = (iso) => {
    const day = dayFor(iso)
    return [day.hasAttribute("data-unavailable"), day.getAttribute("aria-disabled"), day.disabled]
  }
  // Every unavailable day shown, by its day of the month.
  const marked = () => [...document.querySelectorAll('[data-slot="calendar-day"][data-unavailable]')].map((day) => day.dataset.date)
  // The server stamps the days it renders; these fixtures leave that to a
  // turn there and back.
  const redraw = () => { el("next").click(); el("prev").click() }

  it("a calendar given no list marks no day and takes every pick", async () => {
    await start(markup())
    redraw()

    expect(marked()).toEqual([])
    dayFor("2026-06-20").click()
    expect(el("input").value).toBe("2026-06-20")
    expect(document.querySelectorAll("[aria-disabled]")).toHaveLength(0)
  })

  it("a pick on an unavailable day is refused: no selection, no form value, no event", async () => {
    await start(markup({ selected: "2026-06-10", extra: value(LIST) }))
    const changes = []
    el("cal").addEventListener("poetry:calendar:change", (event) => changes.push(event.detail))

    for (const iso of ["2026-06-13", "2026-06-14", "2026-06-18", "2026-06-23", "2026-06-24", "2026-06-25"]) dayFor(iso).click()

    expect(el("input").value).toBe("2026-06-10")
    expect(dayFor("2026-06-10").hasAttribute("data-selected")).toBe(true)
    expect(document.querySelectorAll("[data-selected]")).toHaveLength(1)
    expect(changes).toEqual([])
    expect(errors).toEqual([])

    // The days beside them take a pick.
    dayFor("2026-06-22").click()
    dayFor("2026-06-26").click()
    expect(changes).toEqual([{ value: "2026-06-22" }, { value: "2026-06-26" }])
  })

  it("the arrow keys land on an unavailable day, it takes the tab stop, and Enter there picks nothing", async () => {
    await start(markup({ selected: "2026-06-17", extra: value(LIST) }))
    redraw()
    dayFor("2026-06-17").focus()

    press("ArrowRight")
    expect(document.activeElement).toBe(dayFor("2026-06-18"))
    expect(said("2026-06-18")).toEqual([true, "true", false])
    expect(dayFor("2026-06-18").getAttribute("tabindex")).toBe("0")
    expect(document.querySelectorAll('[data-slot="calendar-day"][tabindex="0"]')).toHaveLength(1)

    // A button's Enter and Space are its click.
    document.activeElement.click()
    expect(el("input").value).toBe("2026-06-17")

    press("ArrowRight")
    expect(document.activeElement).toBe(dayFor("2026-06-19"))
    press("ArrowDown")
    expect(document.activeElement).toBe(dayFor("2026-06-26"))
    press("ArrowLeft")
    expect(document.activeElement).toBe(dayFor("2026-06-25"))
    press("Home")
    expect(document.activeElement).toBe(dayFor("2026-06-21"))
    expect(errors).toEqual([])
  })

  it("a month change stamps the new month's days, and unstamps the buttons that left the list", async () => {
    await start(markup({ extra: value(LIST) }))

    el("next").click()

    // July 2026 as shown: June 28 to August 8. Its Saturdays and Sundays, and no other day.
    expect(marked()).toEqual(["2026-06-28", "2026-07-04", "2026-07-05", "2026-07-11", "2026-07-12", "2026-07-18",
                              "2026-07-19", "2026-07-25", "2026-07-26", "2026-08-01", "2026-08-02", "2026-08-08"])
    expect(said("2026-07-04")).toEqual([true, "true", false])
    expect(said("2026-07-06")).toEqual([false, null, false])

    el("prev").click()

    expect(marked()).toEqual(["2026-05-31", "2026-06-06", "2026-06-07", "2026-06-13", "2026-06-14", "2026-06-18",
                              "2026-06-20", "2026-06-21", "2026-06-23", "2026-06-24", "2026-06-25", "2026-06-27",
                              "2026-06-28", "2026-07-04", "2026-07-05", "2026-07-11"])
    expect(document.querySelectorAll('[data-slot="calendar-day"][aria-disabled]')).toHaveLength(16)
    expect(document.querySelectorAll('[data-slot="calendar-day"]:disabled')).toHaveLength(0)
  })

  it("reads a weekday, a day, and two days with every day between them, open on either side", async () => {
    const shown = async (list) => {
      await start(markup({ extra: value(list) }))
      redraw()
      return marked()
    }

    expect(await shown([3])).toEqual(["2026-06-03", "2026-06-10", "2026-06-17", "2026-06-24", "2026-07-01", "2026-07-08"])
    expect(await shown(["2026-06-09"])).toEqual(["2026-06-09"])
    expect(await shown(["2026-06-09/2026-06-11"])).toEqual(["2026-06-09", "2026-06-10", "2026-06-11"])
    expect(await shown(["2026-07-09/"])).toEqual(["2026-07-09", "2026-07-10", "2026-07-11"])
    expect(await shown(["/2026-06-02"])).toEqual(["2026-05-31", "2026-06-01", "2026-06-02"])
    expect(await shown([])).toEqual([])
  })

  it("an unavailable day out of reach is disabled as any day out of reach, and says both", async () => {
    await start(markup({ min: "2026-06-10", extra: value(LIST) }))
    redraw()

    // Saturday June 6 is before min; Saturday June 13 is in reach.
    expect(said("2026-06-06")).toEqual([true, "true", true])
    expect(said("2026-06-13")).toEqual([true, "true", false])
    expect(said("2026-06-05")).toEqual([false, "true", true])
  })

  it("a list written from outside stamps the days shown again", async () => {
    await start(markup({ extra: value(["2026-06-09"]) }))
    redraw()
    expect(marked()).toEqual(["2026-06-09"])

    controller().unavailableValue = ["2026-06-16", "2026-06-17"]
    await nextFrame()

    expect(marked()).toEqual(["2026-06-16", "2026-06-17"])
    expect(said("2026-06-09")).toEqual([false, null, false])
    dayFor("2026-06-09").click()
    dayFor("2026-06-16").click()
    expect(el("input").value).toBe("2026-06-09")
  })

  it("a list in the page at connect draws nothing again: today stays where the server marked it", async () => {
    document.body.innerHTML = markup({ extra: value(LIST) })
    dayFor("2026-06-16").setAttribute("data-today", "")
    dayFor("2026-06-16").setAttribute("data-stamp", "server")
    dayFor("2026-06-16").setAttribute("aria-label", "as the server named it")
    application = Application.start()
    registerPoetryControllers(application)
    await nextFrame()

    // A render would rename the day; the connect only moves today's mark.
    expect(dayFor("2026-06-16").getAttribute("aria-label")).toBe("as the server named it")
    expect(marked()).toEqual([])
  })

  it("a day both months show is stamped in both", async () => {
    await start(monthsMarkup({ extra: value(["2026-07-01", 0]) }))
    document.querySelector(".next").click()
    document.querySelector(".previous").click()

    const copies = [...document.querySelectorAll('[data-slot="calendar-day"][data-date="2026-07-01"]')]
    expect(copies.map((day) => [day.hasAttribute("data-outside"), day.hasAttribute("data-unavailable"), day.getAttribute("aria-disabled")]))
      .toEqual([[true, true, "true"], [false, true, "true"]])
    // Sunday June 28: June's own, and the first day July's grid shows.
    expect(document.querySelectorAll('[data-date="2026-06-28"][data-unavailable]')).toHaveLength(2)
  })

  describe("in range mode", () => {
    const pair = () => [el("start-input").value, el("end-input").value]
    const marks = (iso) => {
      const day = dayFor(iso)
      return [day.hasAttribute("data-range-start"), day.hasAttribute("data-range-middle"), day.hasAttribute("data-range-end"),
              day.hasAttribute("data-selected"), day.closest('[role="gridcell"]').getAttribute("aria-selected")]
    }

    it("a pick that would run a range across an unavailable day starts a new range there", async () => {
      await start(rangeMarkup({ extra: value(LIST) }))
      const changes = []
      el("cal").addEventListener("poetry:calendar:change", (event) => changes.push({ ...event.detail }))

      // Friday the 12th, then Monday the 15th: the weekend lies between.
      dayFor("2026-06-12").click()
      dayFor("2026-06-15").click()
      expect(pair()).toEqual(["2026-06-15", ""])
      expect(marks("2026-06-15")).toEqual([false, false, false, true, "true"])
      expect(marks("2026-06-12")).toEqual([false, false, false, false, "false"])
      expect(changes.at(-1)).toEqual({ start: "2026-06-15", end: "" })

      // Monday to Wednesday holds none.
      dayFor("2026-06-17").click()
      expect(pair()).toEqual(["2026-06-15", "2026-06-17"])

      // Moving the end past Thursday the 18th would hold it.
      dayFor("2026-06-19").click()
      expect(pair()).toEqual(["2026-06-19", ""])

      // A pick before the start, the other way across the 18th.
      dayFor("2026-06-16").click()
      expect(pair()).toEqual(["2026-06-16", ""])
      dayFor("2026-06-17").click()
      expect(pair()).toEqual(["2026-06-16", "2026-06-17"])

      // Extending a complete range backward across the weekend.
      dayFor("2026-06-12").click()
      expect(pair()).toEqual(["2026-06-12", ""])
      expect(changes.at(-1)).toEqual({ start: "2026-06-12", end: "" })
      expect(errors).toEqual([])
    })

    it("a pick on an unavailable day changes no range", async () => {
      await start(rangeMarkup({ start: "2026-06-15", extra: value(LIST) }))
      const changes = []
      el("cal").addEventListener("poetry:calendar:change", (event) => changes.push(event.detail))

      dayFor("2026-06-18").click()
      dayFor("2026-06-20").click()

      expect(pair()).toEqual(["2026-06-15", ""])
      expect(changes).toEqual([])
      expect(errors).toEqual([])
    })

    it("a range the server gave that starts on an unavailable day gives way to the next pick", async () => {
      await start(rangeMarkup({ start: "2026-06-18", extra: value(LIST) }))

      dayFor("2026-06-19").click()

      expect(pair()).toEqual(["2026-06-19", ""])

      // A pick before it would make the unavailable day the range's end.
      await start(rangeMarkup({ start: "2026-06-18", extra: value(LIST) }))

      dayFor("2026-06-17").click()

      expect(pair()).toEqual(["2026-06-17", ""])
    })

    it("with contiguous false a range runs across, and the unavailable days inside keep the range's marks", async () => {
      await start(rangeMarkup({ extra: `${value(LIST)} ${ACROSS}` }))

      dayFor("2026-06-12").click()
      dayFor("2026-06-15").click()

      expect(pair()).toEqual(["2026-06-12", "2026-06-15"])
      expect(marks("2026-06-12")).toEqual([true, false, false, false, "true"])
      expect(marks("2026-06-13")).toEqual([false, true, false, false, "true"])
      expect(marks("2026-06-14")).toEqual([false, true, false, false, "true"])
      expect(marks("2026-06-15")).toEqual([false, false, true, false, "true"])
      expect(el("selection").textContent).toBe("Selected range: Friday, June 12, 2026 to Monday, June 15, 2026")

      // Still no pick on the days themselves.
      dayFor("2026-06-20").click()
      expect(pair()).toEqual(["2026-06-12", "2026-06-15"])

      el("prev").click()
      application.getControllerForElementAndIdentifier(el("cal"), "poetry--core--calendar").nextMonth()
      expect([dayFor("2026-06-13").hasAttribute("data-unavailable"), ...marks("2026-06-13")])
        .toEqual([true, false, true, false, false, "true"])
      expect(errors).toEqual([])
    })

    it("a range with no unavailable day in it is the range it always was", async () => {
      await start(rangeMarkup({ extra: value(["2026-06-30"]) }))

      dayFor("2026-06-10").click()
      dayFor("2026-06-20").click()
      expect(pair()).toEqual(["2026-06-10", "2026-06-20"])
      dayFor("2026-06-05").click()
      expect(pair()).toEqual(["2026-06-05", "2026-06-20"])
      dayFor("2026-06-20").click()
      expect(pair()).toEqual(["2026-06-20", ""])
      dayFor("2026-06-20").click()
      expect(pair()).toEqual(["2026-06-20", "2026-06-20"])
      dayFor("2026-06-20").click()
      expect(pair()).toEqual(["", ""])
    })
  })
})

// The hidden input has no default to compare with, so the calendar holds
// the server's pick itself while another stands in its place.
describe("poetry--core--calendar under a morph and a form reset", () => {
  let application
  let heard

  const inForm = (html) => `<form id="form">${html}</form>`
  const start = async (html) => {
    document.body.innerHTML = `<div id="host">${inForm(html)}</div>`
    application = Application.start()
    registerPoetryControllers(application)
    await nextFrame()
    heard = []
    el("cal").addEventListener("poetry:calendar:change", () => heard.push("change"))
    el("cal").addEventListener("poetry:calendar:restore", (event) => heard.push(event.detail))
  }
  const morph = (html) => morphChildren(el("host"), inForm(html))
  const reset = async () => {
    el("form").reset()
    await new Promise((resolve) => requestAnimationFrame(resolve))
  }
  const marked = () => [...document.querySelectorAll("[data-date][data-selected]")].map((day) => day.dataset.date)
  const aria = () => [...document.querySelectorAll("[aria-selected=true] [data-date]")].map((day) => day.dataset.date)
  const caption = () => document.querySelector("[data-poetry--core--calendar-target=caption]").textContent

  beforeEach(() => async () => {
    application?.stop()
    document.body.replaceChildren()
    await nextFrame()
  })

  it("keeps the person's day whatever the server renders, and a reset gives the server's last", async () => {
    await start(markup({ selected: "2026-06-10" }))
    dayFor("2026-06-20").click()
    heard = []

    for (const served of ["2026-06-10", "2026-06-25"]) {
      await morph(markup({ selected: served }))
      expect([el("input").value, marked(), aria()]).toEqual(["2026-06-20", ["2026-06-20"], ["2026-06-20"]])
      expect(heard).toEqual([{ value: "2026-06-20", kept: true }])
      heard = []
    }
    await reset()
    expect([el("input").value, marked(), aria()]).toEqual(["2026-06-25", ["2026-06-25"], ["2026-06-25"]])
    expect(heard).toEqual([{ value: "2026-06-25", kept: true }])
  })

  it("follows the server when untouched, picked back, or agreed with", async () => {
    await start(markup({ selected: "2026-06-10" }))
    await morph(markup({ selected: "2026-06-25" }))
    expect([el("input").value, marked()]).toEqual(["2026-06-25", ["2026-06-25"]])
    expect(heard).toEqual([{ value: "2026-06-25", kept: false }])

    dayFor("2026-06-20").click()
    dayFor("2026-06-25").click()
    await morph(markup({ selected: "2026-06-10" }))
    expect([el("input").value, marked()]).toEqual(["2026-06-10", ["2026-06-10"]])

    dayFor("2026-06-20").click()
    await morph(markup({ selected: "2026-06-20" }))
    await morph(markup({ selected: "2026-06-05" }))
    expect([el("input").value, marked()]).toEqual(["2026-06-05", ["2026-06-05"]])
  })

  it("stays on the month the person turned to with their pick", async () => {
    await start(markup({ selected: "2026-06-10" }))
    el("next").click()
    dayFor("2026-07-15").click()
    await morph(markup({ selected: "2026-06-10" }))
    expect([caption(), el("input").value, marked()]).toEqual(["July 2026", "2026-07-15", ["2026-07-15"]])

    await reset()
    expect([caption(), el("input").value, marked()]).toEqual(["June 2026", "2026-06-10", ["2026-06-10"]])
  })

  it("keeps a pick made with none before it, and a reset takes it away", async () => {
    await start(markup())
    dayFor("2026-06-20").click()
    await morph(markup())
    expect([el("input").value, marked()]).toEqual(["2026-06-20", ["2026-06-20"]])
    await reset()
    expect([el("input").value, marked()]).toEqual(["", []])
  })

  it("keeps a day a host wrote", async () => {
    await start(markup({ selected: "2026-06-10" }))
    el("cal").setAttribute("data-poetry--core--calendar-selected-value", "2026-06-20")
    await nextFrame()
    await morph(markup({ selected: "2026-06-10" }))
    expect([el("input").value, marked()]).toEqual(["2026-06-20", ["2026-06-20"]])
  })

  it("keeps a range whole, a half-made one too", async () => {
    const ends = () => [el("start-input").value, el("end-input").value]
    await start(rangeMarkup({ start: "2026-06-05", end: "2026-06-10" }))
    dayFor("2026-06-15").click()
    await morph(rangeMarkup({ start: "2026-06-05", end: "2026-06-10" }))
    expect(ends()).toEqual(["2026-06-05", "2026-06-15"])
    await morph(rangeMarkup({ start: "2026-06-20", end: "2026-06-25" }))
    expect(ends()).toEqual(["2026-06-05", "2026-06-15"])
    expect(aria()).toHaveLength(11)

    await reset()
    expect(ends()).toEqual(["2026-06-20", "2026-06-25"])
    expect(aria()).toHaveLength(6)
  })
})
