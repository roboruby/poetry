import { Controller } from "@hotwired/stimulus"
import { useFormReset } from "@poetry/controllers/behaviors/form_reset"
import { morphUnderway, useMorphChoice } from "@poetry/controllers/behaviors/morph_choice"
import { directionOf } from "@poetry/controllers/helpers/direction"
import { isChoiceMoving } from "@poetry/controllers/helpers/moved_choice"
import { teardown } from "@poetry/controllers/helpers/scope"
import { typedInto } from "@poetry/controllers/helpers/typed_text"

const DAY_SELECTOR = '[data-slot="calendar-day"]'
const MS_PER_DAY = 86400000
// A month is six week rows of seven day buttons, whatever it needs.
const WEEKS_PER_MONTH = 6
const DAYS_PER_MONTH = 42

// The component-facing event namespace (the poetry:<component> rule).
const EVENT_PREFIX = "poetry:calendar"

/**
 * The Calendar engine, decided OWN-THE-ENGINE: no date-picker library
 * (a heavy JS dep). The month grid is SERVER-RENDERED (Ruby Date math) so a
 * no-JS page shows a valid calendar; this controller adds month navigation
 * (regenerating the 42-cell grid from plain Date math - reusing the day
 * button DOM, no innerHTML churn), single-date selection (writing the
 * hidden input + the data-selected/aria vocabulary), and roving arrow-key
 * focus over the days. Selection is a real form value; the DatePicker
 * composes this inside a Popover.
 *
 * Range mode: mode="range" swaps the click path for a
 * transcription of an MIT-licensed range-selection algorithm (source and
 * license in THIRD_PARTY_NOTICES.md) and the reflection
 * for the range vocabulary (data-range-start/middle/end - dictionary
 * classes that shipped inert until range mode). The form value is TWO
 * hidden inputs (name[start]/name[end] - the wire shape is poetry's).
 * The transcribed semantics hold exactly: an incomplete
 * start-only pick renders as a plain selected single day; the range
 * vocabulary appears only once the range completes.
 *
 * Dropdown caption (caption_layout: :dropdown), the invisible-select overlay
 * pattern: each [data-calendar-unit=month|year] wrapper holds a visible
 * text label (calendar-dropdown-value) with the real select stretched
 * invisibly over it - #jump reads the selects, #render reflects
 * navigation back into both select values AND label text (no caption
 * target in that mode). Week numbers: one role=rowheader per week; each
 * row's Thursday decides the ISO number (matches Ruby Date#cweek under
 * any week_start).
 *
 * What it keeps true as the month changes: each day's accessible name (its
 * full date with the weekday, from the server's strftime format and
 * localized names), the grid's name (the month shown), the arrows'
 * aria-disabled (a turn that can reach no day between min and max is
 * refused), the rows the month needs (fixedWeeks false hides the others)
 * and the neighbouring months' days disabled (outsideDays "disabled").
 * Today is the browser's local date unless the server gave one. In range
 * mode the selection target (the grid's aria-describedby) says the chosen
 * range as it changes.
 *
 * Several months: the server renders one grid target per month, each with
 * its own caption target, 42 day targets and six week rows, in order. The
 * month value is the FIRST month shown and the others follow it, so the
 * count is read from the grid targets and never stored. A day two months
 * show (the fill of one, a day of the other) is two buttons with one date:
 * selection, the range and today mark both, and focus and the tab stop go
 * to the one in the day's own month. The previous arrow is refused by the
 * first month's edge and the next by the last month's; arrow keys cross
 * between the months shown with no turn, and a key that leaves them turns
 * as the arrow that way would - one month, or the months shown under
 * pagedNavigation, where the months stay between min and max.
 *
 * Unavailable days: the unavailable value lists the days that cannot be
 * picked - a weekday number, a day, or two days and every day between
 * them. Such a day is a second state beside disabled: its button wears
 * data-unavailable and aria-disabled and is never natively disabled for
 * it, so focus, the arrow keys and the tab stop treat it as any day, and
 * only a pick is refused. Every month change stamps the days again from
 * the list, and a list written from outside redraws. In range mode,
 * while contiguous is true, a pick that would make a range holding an
 * unavailable day starts a new range at the picked day; contiguous false
 * lets the range run across, and the days inside keep the range's marks.
 *
 * Under a Turbo morph the pick is the person's while it differs from the
 * one the server rendered last, and the months they turned to stay with
 * it; otherwise both are the server's. A form reset gives the server's
 * last. A hidden input has no default to compare with, so the served
 * value holds the server's pick while another stands in its place.
 * Neither is a pick, so neither sends the change event: the restore event
 * tells whatever draws the pick (the DatePicker) to draw it again.
 */
export default class CalendarController extends Controller {
  // The events this controller dispatches (manifest surface;
  // events_declaration.test.js enforces the list stays honest).
  static events = ["poetry:calendar:change", "poetry:calendar:restore"]

  static targets = ["grid", "caption", "input", "startInput", "endInput", "day", "previousButton", "nextButton",
                    "selection"]
  static values = {
    // The displayed month as YYYY-MM; navigation moves it, and a selection outside
    // it follows.
    month: String, // the visible month, "YYYY-MM"
    selected: String, // the chosen date, "YYYY-MM-DD" (or "")
    mode: { type: String, default: "single" }, // "single" | "range"
    rangeStart: String, // "YYYY-MM-DD" (or "")
    rangeEnd: String,
    // The server's last pick while another stands in its place, a range as
    // "start/end"; written by the controller, never by the server.
    served: String,
    // The first day of the week, 0 for Sunday through 6 for Saturday.
    weekStart: { type: Number, default: 0 }, // 0 = Sunday
    min: String,
    // The latest selectable date as ISO; later days are disabled.
    max: String,
    // The server's today as ISO, only when the page pinned one; empty, today
    // is the browser's local date.
    today: String,
    // Six week rows in every month (true), or only the rows the month needs.
    fixedWeeks: { type: Boolean, default: true },
    // "selectable" keeps the neighbouring months' days live; "disabled"
    // disables them.
    outsideDays: { type: String, default: "selectable" },
    // With several months: an arrow turns by the months shown (true) or by
    // one month (false).
    pagedNavigation: { type: Boolean, default: false },
    // The days that cannot be picked, from the server: a number is a
    // weekday (0 for Sunday), "YYYY-MM-DD" a day, and "from/to" two days
    // and every day between them (a side left empty has no bound).
    unavailable: { type: Array, default: [] },
    // Range mode: a range may not hold an unavailable day (true), or may
    // run across one (false).
    contiguous: { type: Boolean, default: true },
    // The localized month names, handed down by the SERVER (Ruby I18n) so
    // the JS caption needs no Intl - correct under app locale AND in the
    // Intl-less dommy engine. English is the fallback.
    monthNames: {
      type: Array,
      default: ["January", "February", "March", "April", "May", "June",
                "July", "August", "September", "October", "November", "December"]
    },
    // The localized day names, Sunday first, from the server like the month
    // names.
    dayNames: {
      type: Array,
      default: ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
    },
    // A day's accessible name as strftime (the server's locale format): %A,
    // %B, %d, %-d, %e, %m, %-m, %Y and %% are read, anything else is kept.
    dayLabelFormat: { type: String, default: "%A, %B %-d, %Y" },
    // Range mode's description of a complete range, {start} and {end} the
    // two days' names (the server's locale text).
    rangeDescription: { type: String, default: "Selected range: {start} to {end}" }
  }

  #today = null
  #booted = false
  // The pick last drawn: another one is a change to it.
  #drawn = ""

  /**
   * Syncs the selected/today vocabulary over the server-rendered grid
   * (today moves to the browser's local date when the server gave none
   * and its own date differs).
   */
  connect() {
    // The server rendered the initial month correctly; just sync the
    // selected/today vocabulary in case selected was set programmatically.
    this.#drawn = this.#pick()

    const brought = this.#takeBrought()

    if (brought) this.#render()
    else this.#reflectSelection()
    this.#booted = true
    if (brought) this.#restored({ kept: true })

    let before = null

    useMorphChoice(this, {
      choose: (served) => {
        before = `${this.monthValue} ${this.#pick()}`
        return this.#chosenAfter(served)
      },
      settle: () => {
        this.#takeBrought()
        // The morph wrote the days of the month the server renders.
        if (this.hasServedValue || before !== `${this.monthValue} ${this.#pick()}`) this.#render()
        else this.#reflectSelection()
        this.#restored({ kept: this.hasServedValue })
      }
    })
    useFormReset(this, this.element.closest("form"), () => this.#reset())
  }

  /** Unwires the morph and form-reset listeners. */
  disconnect() {
    teardown(this)
  }

  /** The previous-month button's click action: refused while it is aria-disabled. */
  previousMonth() {
    this.#turn(-1)
  }

  /** The next-month button's click action: refused while it is aria-disabled. */
  nextMonth() {
    this.#turn(1)
  }

  /**
   * Turns the months shown - by one, or by as many as show under
   * pagedNavigation - unless no day between min and max lies that way.
   *
   * @param {number} by -1 for the previous month, 1 for the next
   */
  #turn(by) {
    if (!this.#canTurn(by)) return

    const months = this.#months()
    const step = this.pagedNavigationValue ? months.length : 1

    this.#goTo(this.#held(this.#shiftMonth(months[0], by * step), by))
  }

  /**
   * Whether a day can be picked before (by -1) or after (by 1) the months
   * shown: the previous arrow has nowhere to go once min falls in or after
   * the first month, the next once max falls in or before the last.
   *
   * @param {number} by -1 or 1
   * @returns {boolean}
   */
  #canTurn(by) {
    const months = this.#months()

    return this.#reaches(by < 0 ? months[0] : months[months.length - 1], by)
  }

  /**
   * Whether a day between min and max lies before (by -1) or after (by 1)
   * a month.
   *
   * @param {string} month the month as YYYY-MM
   * @param {number} by -1 or 1
   * @returns {boolean}
   */
  #reaches(month, by) {
    const [year, number] = month.split("-").map(Number)

    if (by < 0) return !(this.minValue && this.#iso(new Date(Date.UTC(year, number - 1, 1))) <= this.minValue)

    return !(this.maxValue && this.#iso(new Date(Date.UTC(year, number, 0))) >= this.maxValue)
  }

  /**
   * The months shown, as YYYY-MM: the month value and the ones after it,
   * one for each grid the server rendered.
   *
   * @returns {string[]}
   */
  #months() {
    const count = Math.max(this.gridTargets.length, 1)

    return Array.from({ length: count }, (_, index) => this.#shiftMonth(this.monthValue, index))
  }

  /**
   * A first month to show after a move, kept where the months shown stay
   * between min and max: going on, the last month is never past the month
   * of max; going back, the first is never before the month of min.
   *
   * @param {string} month the first month the move asks for, as YYYY-MM
   * @param {number} by -1 for a move back, 1 for a move on
   * @returns {string}
   */
  #held(month, by) {
    if (by < 0) return this.minValue && month < this.minValue.slice(0, 7) ? this.minValue.slice(0, 7) : month

    const latest = this.maxValue && this.#shiftMonth(this.maxValue.slice(0, 7), 1 - this.#months().length)

    return latest && month > latest ? latest : month
  }

  /**
   * The dropdown caption's change action (the month/year select
   * wrappers): navigates to the selects' month.
   */
  jump() {
    const read = (unit) => this.element.querySelector(`[data-calendar-unit="${unit}"] select`)?.value
    const month = read("month")
    const year = read("year")

    if (!month || !year) return

    this.#goTo(`${year}-${String(month).padStart(2, "0")}`)
  }

  /**
   * Each day button's click action: single mode writes the selection;
   * range mode runs the addToRange transcription. The change event
   * carries value (single) or start/end (range) as ISO strings. A
   * disabled day and an unavailable one take no pick and send no event.
   *
   * @param {MouseEvent} event
   */
  select(event) {
    const button = event.target.closest(DAY_SELECTOR)
    if (!button || button.disabled || this.#unavailable(button.dataset.date)) return

    if (this.modeValue === "range") {
      this.#addToRange(button.dataset.date)
      this.#hold()
      this.#reflectSelection()
      this.dispatch("change", { prefix: EVENT_PREFIX, detail: { start: this.rangeStartValue, end: this.rangeEndValue } })
      return
    }

    this.selectedValue = button.dataset.date
    this.#hold()
    this.#reflectSelection()
    this.dispatch("change", { prefix: EVENT_PREFIX, detail: { value: this.selectedValue } })
  }

  // A pick in range mode: the range the transcribed algorithm makes of it,
  // unless that range would hold an unavailable day while contiguous is
  // true - then a new range starts at the picked day.
  #addToRange(clicked) {
    let [start, end] = this.#rangeAfter(clicked)

    if (this.contiguousValue && end && this.#holdsUnavailable(start, end)) [start, end] = [clicked, ""]
    this.rangeStartValue = start
    this.rangeEndValue = end
  }

  /**
   * The transcribed range-selection algorithm (ISO strings compare
   * lexicographically, so < and > are date order).
   *
   * @param {string} clicked the picked day as ISO
   * @returns {string[]} the range's start and end as ISO, "" for none
   */
  #rangeAfter(clicked) {
    const start = this.rangeStartValue
    const end = this.rangeEndValue

    if (!start) return [clicked, ""]
    if (!end) {
      if (clicked === start) return [start, clicked] // re-click completes the single-day range
      return clicked < start ? [clicked, start] : [start, clicked]
    }
    // A complete range:
    if (clicked === start && clicked === end) return ["", ""] // re-click the single-day range clears it
    if (clicked === start) return [start, clicked] // collapse onto the start
    if (clicked === end) return [clicked, ""] // restart from the end
    if (clicked < start) return [clicked, end] // extend backward
    return [start, clicked] // move the end
  }

  /**
   * Whether a day is in the unavailable list.
   *
   * @param {string} iso the day as ISO
   * @returns {boolean}
   */
  #unavailable(iso) {
    if (this.unavailableValue.length === 0) return false

    const weekday = this.#parse(iso).getUTCDay()

    return this.unavailableValue.some((entry) => {
      if (typeof entry === "number") return entry === weekday

      const [from, to] = entry.split("/")

      if (to === undefined) return entry === iso
      return (from === "" || iso >= from) && (to === "" || iso <= to)
    })
  }

  /**
   * Whether a span of days holds an unavailable one, its two ends included.
   *
   * @param {string} start the first day as ISO
   * @param {string} end the last day as ISO
   * @returns {boolean}
   */
  #holdsUnavailable(start, end) {
    if (this.unavailableValue.length === 0) return false

    for (let day = this.#parse(start); this.#iso(day) <= end; day = this.#addDays(day, 1)) {
      if (this.#unavailable(this.#iso(day))) return true
    }
    return false
  }

  /**
   * The grid's keydown action: arrows move focus by day/week, each to the
   * day on its side (under dir="rtl" the next day is to the left),
   * PageUp/Down to the same day a month away, Home/End to the week edges.
   *
   * @param {KeyboardEvent} event
   * @returns {void} early exits hand a helper's (undefined) result back
   */
  keydown(event) {
    const current = event.target.closest(DAY_SELECTOR)
    if (!current) return

    const right = directionOf(this.element) === "rtl" ? -1 : 1
    const delta = {
      ArrowLeft: -right, ArrowRight: right, ArrowUp: -7, ArrowDown: 7,
      Home: "week-start", End: "week-end"
    }[event.key]

    const date = this.#parse(current.dataset.date)

    if (event.key === "PageUp") { event.preventDefault(); return this.#page(current, -1) }
    if (event.key === "PageDown") { event.preventDefault(); return this.#page(current, 1) }
    if (delta === undefined) return

    event.preventDefault()

    let target
    if (delta === "week-start") target = this.#addDays(date, -this.#weekdayIndex(date))
    else if (delta === "week-end") target = this.#addDays(date, 6 - this.#weekdayIndex(date))
    else target = this.#addDays(date, delta)

    this.#focusDate(target)
  }

  /**
   * PageUp/PageDown: moves focus to the same day a month from the focused
   * button's month (the month's last day when it is shorter), kept between
   * min and max - so focus never stays on a button a turn disabled. Refused
   * when no day in reach lies in that month; with several months that is
   * not the arrows' test, which reads the edges of the months shown.
   *
   * @param {HTMLButtonElement} button the focused day button
   * @param {number} by -1 or 1
   */
  #page(button, by) {
    const date = this.#parse(button.dataset.date)
    const from = this.#months()[Math.floor(this.dayTargets.indexOf(button) / DAYS_PER_MONTH)]

    if (!this.#reaches(from, by)) return

    const [year, month] = this.#shiftMonth(from, by).split("-").map(Number)
    const last = new Date(Date.UTC(year, month, 0)).getUTCDate()
    let iso = this.#iso(new Date(Date.UTC(year, month - 1, Math.min(date.getUTCDate(), last))))

    if (this.minValue && iso < this.minValue) iso = this.minValue
    if (this.maxValue && iso > this.maxValue) iso = this.maxValue
    this.#focusDate(this.#parse(iso))
  }

  // Move focus to a date, turning to its month first when no month shown
  // is that month. A disabled (out-of-range) target is a WALL, not a landing
  // spot: min/max is contiguous, so navigation simply refuses - focus() on a
  // disabled button is a silent no-op, and stamping it as the roving stop
  // would leave the grid with no working Tab entry. The other disabled days,
  // a neighbouring month's under outsideDays "disabled", are never landed
  // on: focus goes to the day's button in its OWN month, never to the copy
  // that fills a neighbour's first or last week.
  #focusDate(date) {
    const iso = this.#iso(date)

    if (this.#outOfRange(iso)) return

    const month = this.#monthOf(date)
    const months = this.#months()

    if (!months.includes(month)) {
      this.monthValue = this.#turnedTo(month, months)
      this.#render()
    }
    const button = this.#ownDay(iso)
    button?.focus()
    this.#rovingStop(button)
  }

  /**
   * The first month to show so a month outside the months shown comes into
   * them, as a press on the arrow that way would bring it: by one month it
   * arrives first going back and last going on; by the months shown, under
   * pagedNavigation, last going back and first going on, held between min
   * and max.
   *
   * @param {string} month the month to bring in, as YYYY-MM
   * @param {string[]} months the months shown
   * @returns {string}
   */
  #turnedTo(month, months) {
    const by = month < months[0] ? -1 : 1
    const leads = this.pagedNavigationValue ? by > 0 : by < 0

    return this.#held(leads ? month : this.#shiftMonth(month, 1 - months.length), by)
  }

  /**
   * The button of a day in its own month: with several months a day at
   * the seam is also the fill of a neighbour's first or last week, and
   * for the first days of a month that fill comes earlier in the page.
   *
   * @param {string} iso the day as ISO
   * @returns {HTMLButtonElement|undefined}
   */
  #ownDay(iso) {
    return this.dayTargets.find((day) => day.dataset.date === iso && !day.hasAttribute("data-outside"))
  }

  #goTo(month) {
    this.monthValue = month
    this.#render()
  }

  /**
   * Stimulus value callback. The DOM is the store (the anchor-point
   * precedent): external writes to selected/month - the DatePicker input
   * variant syncs typed dates this way - re-render on change. The booted
   * gate skips the init echo (the server's own paint - Stimulus fires
   * initial value callbacks BEFORE connect, and a connect-era render
   * would restamp data-today with the client clock over the server's
   * pinned one). Internal writes re-render once more; the in-place cell
   * diff makes that free.
   */
  selectedValueChanged() {
    if (!this.#booted || morphUnderway(this)) return

    this.#hold()
    this.#render()
  }

  /** Stimulus value callback: re-renders on external month writes (see above). */
  monthValueChanged() {
    if (this.#booted && !morphUnderway(this)) this.#render()
  }

  /**
   * Stimulus value callback: a list of unavailable days written from
   * outside (a host that learns more days, or whose rule depends on the
   * first pick) stamps the days shown again.
   */
  unavailableValueChanged() {
    if (this.#booted) this.#render()
  }

  // --- a live update and a form reset ---

  /**
   * The root's attribute that carries one of the controller's values.
   *
   * @param {string} value - its name, dashed
   * @returns {string}
   */
  #attribute(value) {
    return `data-${this.identifier}-${value}-value`
  }

  /**
   * The pick as one text: the day, or a range's two ends.
   *
   * @returns {string}
   */
  #pick() {
    return this.modeValue === "range" ? `${this.rangeStartValue}/${this.rangeEndValue}` : this.selectedValue
  }

  /** Holds the server's pick the first time another takes its place. */
  #hold() {
    const pick = this.#pick()

    if (pick === this.#drawn) return
    if (!this.hasServedValue) this.servedValue = this.#drawn

    this.#drawn = pick
  }

  /**
   * The attributes the root ends a morph with: the person's pick and the
   * months they are on while the pick differs from the server's last,
   * else the server's.
   *
   * @param {Element} served - the calendar the server renders now
   * @returns {Record<string, string | null>}
   */
  #chosenAfter(served) {
    // What a person picked is brought to the calendar that is theirs.
    const kept = !isChoiceMoving(this.element) && this.hasServedValue && this.servedValue !== this.#pick()

    if (!kept) return { [this.#attribute("served")]: null }

    const said = (value) => served.getAttribute(this.#attribute(value)) ?? ""
    const names = this.modeValue === "range" ? ["month", "range-start", "range-end"] : ["month", "selected"]

    return {
      ...Object.fromEntries(names.map((name) => [this.#attribute(name), this.element.getAttribute(this.#attribute(name))])),
      [this.#attribute("served")]:
        this.modeValue === "range" ? `${said("range-start")}/${said("range-end")}` : said("selected")
    }
  }

  /**
   * Takes the pick a morph has brought from the element that was this
   * calendar before, with its month, beside the server's.
   *
   * @returns {boolean} false when nothing was brought
   */
  #takeBrought() {
    const brought = typedInto(this.element)

    if (!brought) return false

    this.servedValue = this.#pick()
    for (const [name, value] of Object.entries(brought)) if (value !== null) this.element.setAttribute(name, value)
    return true
  }

  /** Goes back to the server's pick, and to its month, with no event for a pick. */
  #reset() {
    if (!this.hasServedValue) return

    const [start, end = ""] = this.servedValue.split("/")

    if (this.modeValue === "range") [this.rangeStartValue, this.rangeEndValue] = [start, end]
    else this.selectedValue = start
    if (start) this.monthValue = start.slice(0, 7)
    this.element.removeAttribute(this.#attribute("served"))
    this.#render()
    this.#restored({ kept: true })
  }

  /**
   * Tells what draws the pick elsewhere to draw it again.
   *
   * @param {{kept: boolean}} detail - whether the pick on the page is not
   *   the one the server's own markup around it was rendered with
   */
  #restored({ kept }) {
    this.#drawn = this.#pick()
    this.dispatch("restore", {
      prefix: EVENT_PREFIX,
      detail: this.modeValue === "range"
        ? { start: this.rangeStartValue, end: this.rangeEndValue, kept }
        : { value: this.selectedValue, kept }
    })
  }

  // Rewrite the day buttons of every month shown IN PLACE (42 cells each,
  // stable layout) - date/label/name/outside/today/disabled/selected. Reuses
  // the existing button DOM; only cells that changed are touched.
  #render() {
    this.#months().forEach((month, index) => this.#renderMonth(month, index))
    this.#reflectNavigation()
    this.#reflectDropdowns()
    this.#reflectSelection()
    this.#rovingStop()
  }

  /**
   * Re-dates one month in place: its 42 day buttons, its caption, its
   * grid's name, its rows and its week numbers. Month N owns the Nth grid
   * and caption targets and the Nth run of 42 day targets.
   *
   * @param {string} month the month as YYYY-MM
   * @param {number} index its place among the months shown, from 0
   */
  #renderMonth(month, index) {
    const cells = this.#buildMonth(month)

    this.dayTargets.slice(index * DAYS_PER_MONTH, (index + 1) * DAYS_PER_MONTH).forEach((button, at) => {
      const cell = cells[at]
      const iso = this.#iso(cell.date)

      button.dataset.date = iso
      button.querySelector("[data-slot=calendar-day-label]").textContent = String(cell.date.getUTCDate())
      button.setAttribute("aria-label", this.#dayLabel(cell.date))
      this.#toggle(button, "data-outside", cell.outside)
      this.#disable(button, this.#outOfRange(iso) || (cell.outside && this.outsideDaysValue === "disabled"))
      this.#reflectUnavailable(button, iso)
    })

    const caption = this.#captionText(month)
    const captionTarget = this.captionTargets[index]
    const gridTarget = this.gridTargets[index]

    if (captionTarget) captionTarget.textContent = caption
    if (gridTarget) gridTarget.setAttribute("aria-label", caption)
    this.#reflectRows(cells, index)
    this.#reflectWeekNumbers(cells, index)
  }

  /**
   * Disables a day button natively and for assistive technology alike (the
   * server writes both), or enables it.
   *
   * @param {HTMLButtonElement} button
   * @param {boolean} disabled
   */
  #disable(button, disabled) {
    button.disabled = disabled
    if (disabled) button.setAttribute("aria-disabled", "true")
    else button.removeAttribute("aria-disabled")
  }

  /**
   * Marks a day button unavailable or not: data-unavailable, and
   * aria-disabled on a day the disable above left in reach (it clears the
   * attribute there, so this runs after it). The button is never natively
   * disabled for being unavailable: focus still lands on it.
   *
   * @param {HTMLButtonElement} button
   * @param {string} iso the button's day as ISO
   */
  #reflectUnavailable(button, iso) {
    const unavailable = this.#unavailable(iso)

    this.#toggle(button, "data-unavailable", unavailable)
    if (unavailable) button.setAttribute("aria-disabled", "true")
  }

  /**
   * With fixedWeeks false, hides the week rows a month does not reach (an
   * in-month day is never in a hidden row, so focus never lands there).
   *
   * @param {Array<{date: Date, outside: boolean}>} cells the month's 42 cells
   * @param {number} index the month's place among the months shown, from 0
   */
  #reflectRows(cells, index) {
    if (this.fixedWeeksValue) return

    const weeks = this.#runOf('[data-slot="calendar-week"]', index)

    weeks.forEach((week, row) => {
      const needed = row === 0 || !cells[row * 7].outside
      week.hidden = !needed
    })
  }

  /** Marks each arrow aria-disabled while its turn can reach no day. */
  #reflectNavigation() {
    const pairs = [[this.hasPreviousButtonTarget && this.previousButtonTarget, -1],
                   [this.hasNextButtonTarget && this.nextButtonTarget, 1]]

    for (const [button, by] of pairs) {
      if (!button) continue
      if (this.#canTurn(by)) button.removeAttribute("aria-disabled")
      else button.setAttribute("aria-disabled", "true")
    }
  }

  // The dropdown caption follows navigation (prev/next must move the
  // selects too, not just the grid). The visible label span mirrors the
  // select (the overlay pattern: the select is invisible on top).
  #reflectDropdowns() {
    const [year, month] = this.monthValue.split("-").map(Number)

    for (const wrapper of this.element.querySelectorAll("[data-calendar-unit]")) {
      const monthly = wrapper.dataset.calendarUnit === "month"
      const select = wrapper.querySelector("select")
      const label = wrapper.querySelector("[data-slot=\"calendar-dropdown-value\"]")

      if (select) select.value = String(monthly ? month : year)
      if (label) label.textContent = monthly ? this.monthNamesValue[month - 1] : String(year)
    }
  }

  // One rowheader per week; the row's Thursday decides the ISO number
  // (mirrors Ruby's Date#cweek, stable under any week_start).
  #reflectWeekNumbers(cells, index) {
    const numbers = this.#runOf('[role="rowheader"][data-slot="calendar-week-number"]', index)

    numbers.forEach((cell, row) => {
      const thursday = cells.slice(row * 7, row * 7 + 7).find((c) => c.date.getUTCDay() === 4)

      cell.textContent = String(this.#isoWeek(thursday.date))
    })
  }

  /**
   * One month's run of the elements every month has six of (its week rows,
   * its week numbers), in the order the server rendered them.
   *
   * @param {string} selector what each of the six matches
   * @param {number} index the month's place among the months shown, from 0
   * @returns {Element[]}
   */
  #runOf(selector, index) {
    return [...this.element.querySelectorAll(selector)].slice(index * WEEKS_PER_MONTH, (index + 1) * WEEKS_PER_MONTH)
  }

  #isoWeek(thursday) {
    const yearStart = Date.UTC(thursday.getUTCFullYear(), 0, 1)
    const dayOfYear = (thursday.getTime() - yearStart) / MS_PER_DAY + 1

    return Math.ceil(dayOfYear / 7)
  }

  #reflectSelection() {
    if (this.modeValue === "range") {
      this.#reflectRange()
      return
    }
    for (const button of this.dayTargets) {
      const selected = button.dataset.date === this.selectedValue && this.selectedValue !== ""

      this.#toggle(button, "data-selected", selected)
      // aria-selected belongs on the role=gridcell parent, not the button
      // (the ARIA grid contract; a plain button can't carry aria-selected).
      button.closest('[role="gridcell"]')?.setAttribute("aria-selected", selected ? "true" : "false")
      this.#reflectToday(button)
    }
    if (this.hasInputTarget) this.inputTarget.value = this.selectedValue ?? ""
  }

  // The range vocabulary: the span wears range-start /
  // range-middle / range-end only once COMPLETE; a start-only pick is a
  // plain selected single day. Survives month nav because it re-derives
  // from every visible button's date (a span may extend offscreen).
  #reflectRange() {
    const start = this.rangeStartValue || ""
    const end = this.rangeEndValue || ""
    const complete = start !== "" && end !== ""

    for (const button of this.dayTargets) {
      const iso = button.dataset.date
      const inSpan = complete ? iso >= start && iso <= end : start !== "" && iso === start

      this.#toggle(button, "data-selected", !complete && start !== "" && iso === start)
      this.#toggle(button, "data-range-start", complete && iso === start)
      this.#toggle(button, "data-range-end", complete && iso === end)
      this.#toggle(button, "data-range-middle", complete && iso > start && iso < end)
      button.closest('[role="gridcell"]')?.setAttribute("aria-selected", inSpan ? "true" : "false")
      this.#reflectToday(button)
    }
    if (this.hasStartInputTarget) this.startInputTarget.value = start
    if (this.hasEndInputTarget) this.endInputTarget.value = end
    if (this.hasSelectionTarget) this.selectionTarget.textContent = complete ? this.#rangeText(start, end) : ""
  }

  /**
   * The description of a complete range, its ends named as the days are.
   *
   * @param {string} start the first day as ISO
   * @param {string} end the last day as ISO
   * @returns {string} for example "Selected range: Friday, June 5, 2026 to Thursday, June 18, 2026"
   */
  #rangeText(start, end) {
    return this.rangeDescriptionValue
      .replace("{start}", () => this.#dayLabel(this.#parse(start)))
      .replace("{end}", () => this.#dayLabel(this.#parse(end)))
  }

  // Today wears data-today and aria-current=date together.
  #reflectToday(button) {
    const today = button.dataset.date === this.#todayIso()

    this.#toggle(button, "data-today", today)
    if (today) button.setAttribute("aria-current", "date")
    else button.removeAttribute("aria-current")
  }

  // Exactly one day is the tab stop (the roving contract): the day given
  // (the one focus moved to), else the focused day, else the selected day,
  // else today, else the first enabled day - never a disabled day, and the
  // selected day and today only in the month shown (as the server picks).
  #rovingStop(preferred) {
    const enabled = (day) => (day && !day.disabled ? day : null)
    const shown = (iso) => enabled(this.dayTargets.find((d) => d.dataset.date === iso && !d.hasAttribute("data-outside")))
    const anchor = this.modeValue === "range" ? this.rangeStartValue : this.selectedValue
    const stop = enabled(preferred)
      || enabled(this.dayTargets.find((d) => d === document.activeElement))
      || (anchor && shown(anchor))
      || shown(this.#todayIso())
      || this.dayTargets.find((d) => !d.disabled && !d.hasAttribute("data-outside"))
      || this.dayTargets.find((d) => !d.disabled)

    for (const day of this.dayTargets) day.setAttribute("tabindex", day === stop ? "0" : "-1")
  }

  // --- date math (UTC, so DST never shifts a day) --------------------------

  #buildMonth(shown) {
    const [year, month] = shown.split("-").map(Number)
    const first = new Date(Date.UTC(year, month - 1, 1))
    const lead = (first.getUTCDay() - this.weekStartValue + 7) % 7
    const start = this.#addDays(first, -lead)

    return Array.from({ length: 42 }, (_, index) => {
      const date = this.#addDays(start, index)
      return { date, outside: date.getUTCMonth() !== month - 1 }
    })
  }

  #captionText(shown) {
    const [year, month] = shown.split("-").map(Number)
    return `${this.monthNamesValue[month - 1]} ${year}`
  }

  /**
   * A day's accessible name from the server's format and names - the
   * directives the server's day_label reads, so both write the same name.
   *
   * @param {Date} date a UTC-midnight date
   * @returns {string} for example "Friday, June 12, 2026"
   */
  #dayLabel(date) {
    const day = date.getUTCDate()
    const month = date.getUTCMonth() + 1
    const values = {
      "%A": this.dayNamesValue[date.getUTCDay()], "%B": this.monthNamesValue[month - 1],
      "%d": String(day).padStart(2, "0"), "%-d": String(day), "%e": String(day).padStart(2, " "),
      "%m": String(month).padStart(2, "0"), "%-m": String(month), "%Y": String(date.getUTCFullYear()), "%%": "%"
    }

    return this.dayLabelFormatValue.replace(/%-?[A-Za-z%]/g, (directive) => values[directive] ?? directive)
  }

  #shiftMonth(from, by) {
    const [year, month] = from.split("-").map(Number)
    const date = new Date(Date.UTC(year, month - 1 + by, 1))
    return this.#monthOf(date)
  }

  #outOfRange(iso) {
    if (this.minValue && iso < this.minValue) return true
    if (this.maxValue && iso > this.maxValue) return true
    return false
  }

  #addDays(date, days) {
    return new Date(date.getTime() + days * MS_PER_DAY)
  }

  #weekdayIndex(date) {
    return (date.getUTCDay() - this.weekStartValue + 7) % 7
  }

  #parse(iso) {
    const [year, month, day] = iso.split("-").map(Number)
    return new Date(Date.UTC(year, month - 1, day))
  }

  #iso(date) {
    return date.toISOString().slice(0, 10)
  }

  #monthOf(date) {
    return this.#iso(date).slice(0, 7)
  }

  // The server's today when the page gave one, else the browser's LOCAL
  // date (the grid's own math is UTC so DST never shifts a day, but today
  // is the day on the person's wall calendar, never the UTC one).
  #todayIso() {
    if (this.todayValue) return this.todayValue

    if (this.#today === null) {
      const now = new Date()
      const pad = (number) => String(number).padStart(2, "0")
      this.#today = `${now.getFullYear()}-${pad(now.getMonth() + 1)}-${pad(now.getDate())}`
    }
    return this.#today
  }

  #toggle(element, attribute, on) {
    if (on) element.setAttribute(attribute, "")
    else element.removeAttribute(attribute)
  }
}
