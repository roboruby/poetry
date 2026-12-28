import { Controller } from "@hotwired/stimulus"
import { useListen } from "@poetry/controllers/behaviors/listen"
import { teardown } from "@poetry/controllers/helpers/scope"

/**
 * The DatePicker glue: the thin coordinator between a Popover and
 * the Calendar it wraps. The Calendar owns selection + the form value (its
 * name: hidden input); this controller only reacts to the calendar's change
 * event to (a) write the human-formatted date into the trigger label and
 * (b) close the popover so the pick feels complete. Everything hard is
 * already done by poetry--core--calendar and poetry--core--popover. After a
 * Turbo morph or a form reset the calendar says which pick it kept or took
 * back, and the label, or the text of the input variant, is written again
 * from it; the popover stays as it is.
 */
export default class DatePickerController extends Controller {
  static targets = ["label", "input"]
  static values = {
    // The trigger text while no date is chosen.
    placeholder: { type: String, default: "Pick a date" },
    // single picks one date; range picks a start and an end.
    mode: { type: String, default: "single" },
    // The locale the chosen date is formatted in.
    locale: { type: String, default: "en-US" }
  }

  // Whether the typed text named the calendar's date as a morph reached
  // the picker; text that does not yet is a person's, still being typed.
  #committed = true

  /** Hears a morph reach the picker and the calendar settle after it. */
  connect() {
    useListen(this, this.element, "turbo:before-morph-element", (event) => {
      if (event.target !== this.element || !this.hasInputTarget) return

      this.#committed = this.#typedDate() === (this.#calendar()?.selectedValue ?? "")
    })
    useListen(this, this.element, "poetry:calendar:restore", (event) => this.#restore(event.detail))
  }

  /** Unwires both listeners. */
  disconnect() {
    teardown(this)
  }

  /**
   * The calendar-change action on the wrapper: writes the formatted date
   * into the trigger label (and input, when present) and closes the
   * popover so the pick feels complete. Range mode: the label joins the
   * pair, a start-only pick shows one date, and the popover closes only
   * once the range COMPLETES - never mid-range.
   *
   * @param {CustomEvent} event - detail carries value (single) or
   *   start/end (range) as ISO strings
   */
  picked(event) {
    if (this.modeValue === "range") {
      const { start, end } = event.detail ?? {}
      this.#label([start, end])
      if (start && end) this.#closePopover()
      return
    }

    const iso = event.detail?.value

    this.#label([iso])
    if (this.hasInputTarget && iso) this.inputTarget.value = this.#format(iso)
    if (iso) this.#closePopover()
  }

  // --- the input variant (typed entry beside the calendar) ---

  /**
   * The input's change action: a parseable date re-selects and re-months
   * the calendar through its reactive values (the DOM is the store), and
   * the calendar's own render refreshes the hidden ISO form value.
   * Unparseable text changes nothing.
   */
  inputChanged() {
    if (!this.hasInputTarget) return

    const iso = this.#typedDate()
    const calendar = this.#calendar()

    if (!iso || !calendar) return

    calendar.monthValue = iso.slice(0, 7)
    calendar.selectedValue = iso
  }

  /**
   * The input's keydown action: ArrowDown opens the calendar.
   *
   * @param {KeyboardEvent} event
   */
  inputKeydown(event) {
    if (event.key !== "ArrowDown") return

    event.preventDefault()
    this.#popover()?.open()
  }

  /**
   * The trigger's keydown action: Alt with ArrowDown opens the calendar,
   * as it opens a select and a browser's own date picker. A bare arrow on
   * the button, and any other chord, is left to the page.
   *
   * @param {KeyboardEvent} event
   */
  triggerKeydown(event) {
    if (event.key !== "ArrowDown" || !event.altKey) return

    event.preventDefault()
    this.#popover()?.open()
  }

  #calendar() {
    const root = this.element.querySelector('[data-controller~="poetry--core--calendar"]')

    return root && this.application.getControllerForElementAndIdentifier(root, "poetry--core--calendar")
  }

  #popover() {
    const root = this.element.querySelector('[data-controller~="poetry--core--popover"]')

    return root && this.application.getControllerForElementAndIdentifier(root, "poetry--core--popover")
  }

  /**
   * The date the input's text names, or an empty text for none.
   *
   * @returns {string} as YYYY-MM-DD
   */
  #typedDate() {
    const parsed = new Date(this.inputTarget.value)

    if (Number.isNaN(parsed.getTime())) return ""

    const pad = (n) => String(n).padStart(2, "0")

    return `${parsed.getFullYear()}-${pad(parsed.getMonth() + 1)}-${pad(parsed.getDate())}`
  }

  /**
   * Writes the picked dates into the trigger label, or the placeholder
   * when there are none.
   *
   * @param {string[]} days - as ISO, "" for none
   */
  #label(days) {
    if (!this.hasLabelTarget) return

    const picked = days.filter(Boolean)

    this.labelTarget.textContent = picked.length > 0
      ? picked.map((iso) => this.#format(iso)).join(" – ")
      : this.placeholderValue
  }

  /**
   * The calendar's pick after a morph or a form reset. The server's own
   * markup already words a pick it rendered. The input's text is the
   * morph guard's and the browser's to keep or put back; text that named
   * a date the calendar no longer holds goes back to the server's.
   *
   * @param {{value?: string, start?: string, end?: string, kept: boolean}} detail
   */
  #restore({ value, start, end, kept }) {
    if (kept) this.#label(this.modeValue === "range" ? [start, end] : [value])
    else if (this.hasInputTarget && this.#committed) this.inputTarget.value = this.inputTarget.defaultValue
  }

  #format(iso) {
    // Parse as UTC noon so the local-timezone render never rolls the day.
    // Range labels use SHORT month names (the server formats %b for the
    // same reason: two long-month dates outgrow the trigger).
    const date = new Date(`${iso}T12:00:00Z`)
    return date.toLocaleDateString(this.localeValue, {
      year: "numeric", month: this.modeValue === "range" ? "short" : "long",
      day: "numeric", timeZone: "UTC"
    })
  }

  #closePopover() {
    this.#popover()?.close("item-press")
  }
}
