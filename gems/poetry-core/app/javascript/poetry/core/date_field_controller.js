import { Controller } from "@hotwired/stimulus"
import { useListen } from "@poetry/controllers/behaviors/listen"
import { teardown } from "@poetry/controllers/helpers/scope"
import {
  IncompleteDate, PAGE_STEP, resolveHourCycle
} from "@poetry/controllers/helpers/incomplete_date"

const EVENT_PREFIX = "poetry:date-field"

// iPadOS 13+ reports as Mac; maxTouchPoints tells them apart.
const isApplePlatform = () => /iP(hone|ad|od)/.test(navigator.userAgent) ||
  (/Mac/.test(navigator.userAgent) && navigator.maxTouchPoints > 1)

// The keys that erase. Held with Alt, Ctrl or Meta, each comes back from
// the browser as a request to delete a word or a line.
const ERASE_KEYS = new Set(["Backspace", "Delete"])

const EDITABLE = {
  date: ["year", "month", "day"],
  time: ["hour", "minute", "second", "dayPeriod"],
  datetime: ["year", "month", "day", "hour", "minute", "second", "dayPeriod"]
}

/**
 * The segmented date/time editor. The component renders a real native
 * <input type=date|time> that IS the form value (no JS = native pickers;
 * its ISO value format is exactly the wire contract), plus an empty group.
 * This controller builds per-segment role=spinbutton spans from
 * Intl.DateTimeFormat.formatToParts - so the LOCALE decides segment order
 * and literals - and syncs segments -> native input eagerly whenever the
 * value is complete and valid, constraining on blur (February 31st is
 * representable mid-edit; commit clamps).
 *
 * Hour is stored in the locale's hour cycle with a separate dayPeriod
 * segment; the cycle itself is INFERRED by formatting (two Intl bugs make
 * resolvedOptions() untrustworthy - helpers/incomplete_date.js).
 *
 * Latin-digit typing only (the NumberField documented divergence); the
 * DISPLAY uses Intl.NumberFormat, so locales that render non-latin digits
 * still see their own numerals.
 *
 * A chord is the platform's, never a segment's: with Alt, Ctrl or Meta
 * held, no key steps a segment, moves to another, advances or erases. The
 * key is left to the browser, unprevented, since the chord belongs to the
 * platform and to assistive technology (Alt with ArrowDown opens a picker,
 * Alt with ArrowLeft goes back a page, Ctrl or Meta with Enter is a page's
 * own shortcut). The keydown still bubbles, so a wrapper can open a
 * calendar on it. A chord's Backspace or Delete comes back from the
 * browser as a request to delete a word or a line, and that request is
 * refused: a segment holds a value, not text. Shift is no chord.
 */
export default class DateFieldController extends Controller {
  // The events this controller dispatches (manifest surface;
  // events_declaration.test.js enforces the list stays honest).
  static events = ["poetry:date-field:change"]

  static targets = ["input", "group"]
  static values = {
    // The BCP 47 locale the segments format in; empty follows the document
    // language.
    locale: { type: String, default: "" },
    // The clock convention, h12 or h23; empty follows the locale.
    hourCycle: { type: String, default: "" }, // optional pin: h11|h12|h23|h24
    seconds: { type: Boolean, default: false },
    // The ISO value the segments open on before the field has one.
    placeholder: { type: String, default: "" }, // ISO seed for arrow fills
    labels: { type: Object, default: {} }, // segment-name fallbacks (i18n)
    placeholders: { type: Object, default: {} } // segment placeholder text (i18n)
  }

  #value = null // IncompleteDate
  #segments = [] // [{ element, type }]
  #segmentDigits = {} // per-type display width, measured from the locale
  #entered = "" // digit accumulator for the focused segment
  #chordErase = false // the last key down was Backspace or Delete in a chord
  #compositionSnapshot = null
  #dayPeriodNames = null // { am, pm }
  #onSelectionChange = () => this.#collapseSelectionInSegment()

  /**
   * Builds the locale-driven segment row from formatToParts, marks the
   * field enhanced, retires the native input from the tab order (it stays
   * the form value and the constraint-validation carrier), routes
   * native invalid to the first empty segment, and hands focus given to
   * the input on to the first segment.
   */
  connect() {
    if (!this.hasInputTarget || !this.hasGroupTarget) return

    this.#value = new IncompleteDate(this.#resolvedHourCycle())
    this.#readInput()
    this.#buildSegments()
    this.element.setAttribute("data-enhanced", "")
    // The native input leaves the tab order (segments are the surface)
    // but STAYS the form value and the constraint-validation carrier.
    this.inputTarget.setAttribute("tabindex", "-1")
    this.inputTarget.setAttribute("aria-hidden", "true")

    // Native required validation fires on the (visually hidden) input;
    // route the browser's focus request to the first empty segment.
    useListen(this, this.inputTarget, "invalid", this.#onInvalid)
    useListen(this, this.inputTarget, "focus", this.#onInputFocus)
    useListen(this, document, "selectionchange", this.#onSelectionChange)
  }

  /**
   * Restores the native input's tab order / AT visibility and tears the
   * scope down: the input, document and per-segment listeners.
   */
  disconnect() {
    teardown(this)
    this.element.removeAttribute("data-enhanced")
    this.inputTarget?.removeAttribute("tabindex")
    this.inputTarget?.removeAttribute("aria-hidden")
    this.#segments = []
    this.#segmentDigits = {}
  }

  /**
   * The group's click action: clicking blank space lands on the earliest
   * unfilled segment (the focusLast heuristic, simplified - segments
   * themselves stop propagation by matching first).
   *
   * @param {MouseEvent} event
   */
  focusGap(event) {
    if (event.target !== this.groupTarget) return

    const target = this.#segments.find(({ element }) => element.hasAttribute("data-placeholder")) ??
      this.#segments[0]

    target?.element.focus()
  }

  // --- build ---

  // The native input's type is the contract: date, time, or (datetime-local)
  // both runs in one row, joined by the locale's own separator.
  get #kind() {
    const type = this.inputTarget.type

    if (type === "time") return "time"
    if (type === "datetime-local") return "datetime"

    return "date"
  }

  #resolvedHourCycle() {
    return resolveHourCycle(this.#locale(), this.hourCycleValue || null)
  }

  #locale() {
    return this.localeValue || document.documentElement.lang || undefined
  }

  #formatterOptions() {
    const date = { year: "numeric", month: "numeric", day: "numeric" }

    if (this.#kind === "date") return date

    const options = { hour: "numeric", minute: "2-digit", hourCycle: this.#value.hourCycle }

    if (this.secondsValue) options.second = "2-digit"

    return this.#kind === "datetime" ? { ...date, ...options } : options
  }

  #buildSegments() {
    const formatter = new Intl.DateTimeFormat(this.#locale(), this.#formatterOptions())
    // A SINGLE-DIGIT probe (March 3rd, 9:45:05): each part's rendered
    // length IS the locale's digit style - "3" under en-US, "03" under
    // en-CA - so the display padding below can mirror it. A two-digit
    // probe would read every locale as 2-digit.
    const parts = formatter.formatToParts(new Date(2020, 2, 3, 9, 45, 5))
    const editable = EDITABLE[this.#kind]
    const fragment = document.createDocumentFragment()

    this.#resolveDayPeriodNames()

    // RTL correctness: the time run is wrapped in LRI/PDI isolates so
    // minute:hour never renders reversed (harmless in LTR).
    if (this.#kind !== "date") fragment.appendChild(this.#literal("⁦"))

    for (const part of parts) {
      const type = part.type === "dayperiod" ? "dayPeriod" : part.type

      if (editable.includes(type)) {
        const segment = this.#createSegment(type)

        // The locale's own width for the padded types (year stays
        // unpadded - "y" numeric everywhere real years are 4 digits).
        if (type === "month" || type === "day" || type === "hour") {
          this.#segmentDigits[type] = part.value.length
        }

        this.#segments.push({ element: segment, type })
        fragment.appendChild(segment)
      } else {
        fragment.appendChild(this.#literal(part.value))
      }
    }

    if (this.#kind !== "date") fragment.appendChild(this.#literal("⁩"))

    this.groupTarget.replaceChildren(fragment)
    this.#labelSegments()
    this.#segments.forEach(({ element, type }) => this.#renderSegment(element, type))
  }

  #literal(text) {
    const span = document.createElement("span")

    span.setAttribute("aria-hidden", "true")
    span.setAttribute("data-slot", "date-field-literal")
    span.textContent = text
    return span
  }

  #createSegment(type) {
    const span = document.createElement("span")
    const disabled = this.inputTarget.disabled

    span.setAttribute("data-slot", "date-field-segment")
    span.setAttribute("data-type", type)

    // iOS VoiceOver cannot focus spinbuttons - segments fall back to
    // role=textbox there, with the aria-value* surface stripped.
    if (isApplePlatform() && navigator.maxTouchPoints > 0) span.setAttribute("role", "textbox")
    else span.setAttribute("role", "spinbutton")

    // The reader is on a segment, so an invalid field says so on each one.
    // The native input carries the field's aria-invalid (an error the form
    // builder found or an explicit invalid:, never on a disabled field).
    if (this.inputTarget.getAttribute("aria-invalid") === "true") span.setAttribute("aria-invalid", "true")

    if (disabled) {
      span.setAttribute("aria-disabled", "true")
    } else {
      span.setAttribute("tabindex", "0")
      span.setAttribute("contenteditable", "true")
      span.setAttribute("spellcheck", "false")
      span.setAttribute("autocorrect", "off")
      span.setAttribute("autocapitalize", "off")
      span.setAttribute("enterkeyhint", "next")

      if (type !== "dayPeriod") span.setAttribute("inputmode", "numeric")
    }

    if (type !== "dayPeriod") {
      // The bidi algorithm treats placeholder text and digits differently;
      // without the embed, segments shift while deleting in RTL.
      span.style.unicodeBidi = "embed"
      span.style.direction = "ltr"
    }

    span.style.caretColor = "transparent"

    useListen(this, span, "keydown", (event) => this.#onKeydown(event, span, type))
    useListen(this, span, "beforeinput", (event) => this.#onBeforeinput(event, span, type))
    useListen(this, span, "input", (event) => this.#onInput(event, span, type))
    useListen(this, span, "focus", () => { this.#entered = "" })

    return span
  }

  // Segment names come from Intl.DisplayNames where available, the i18n
  // fallback table otherwise - with the FIELD's label appended, because
  // iOS VoiceOver does not announce group labels.
  #labelSegments() {
    let names = null

    try {
      names = new Intl.DisplayNames(this.#locale(), { type: "dateTimeField" })
    } catch { /* fallback table below */ }

    const fieldLabel = this.#fieldLabelText()

    this.#segments.forEach(({ element, type }, index) => {
      const key = type === "dayPeriod" ? "dayPeriod" : type
      let name = this.labelsValue[key] || key

      if (names && type !== "dayPeriod") {
        try { name = names.of(type) ?? name } catch { /* keep fallback */ }
      }

      element.setAttribute("aria-label", fieldLabel ? `${name}, ${fieldLabel}` : name)

      // Only the FIRST segment carries the description - anything more
      // re-announces on every arrow press.
      if (index === 0 && this.inputTarget.getAttribute("aria-describedby")) {
        element.setAttribute("aria-describedby", this.inputTarget.getAttribute("aria-describedby"))
      }
    })

    if (fieldLabel) this.groupTarget.setAttribute("aria-label", fieldLabel)
  }

  #fieldLabelText() {
    const id = this.inputTarget.id

    if (!id) return null

    const escaped = typeof CSS !== "undefined" && CSS.escape ? CSS.escape(id) : id

    return document.querySelector(`label[for="${escaped}"]`)?.textContent?.trim() ||
      this.inputTarget.getAttribute("aria-label") || null
  }

  #resolveDayPeriodNames() {
    if (this.#kind === "date" || !this.#value.twelveHour) return

    const formatter = new Intl.DateTimeFormat(this.#locale(), { hour: "numeric", hourCycle: this.#value.hourCycle })
    const nameAt = (hour) =>
      formatter.formatToParts(new Date(2020, 0, 1, hour)).find((part) => part.type === "dayPeriod")?.value

    this.#dayPeriodNames = { am: nameAt(9) ?? "AM", pm: nameAt(21) ?? "PM" }
  }

  // --- input reflection ---

  #readInput() {
    const raw = this.inputTarget.value

    if (this.#kind === "date") this.#value.setFromISODate(raw)
    else if (this.#kind === "time") this.#value.setFromISOTime(raw)
    else this.#value.setFromISODateTime(raw)
  }

  #placeholderFor(type) {
    const seed = new IncompleteDate(this.#value.hourCycle)
    const iso = this.placeholderValue

    const [datePart, timePart] = this.#kind === "datetime" ? String(iso ?? "").split("T") : [iso, iso]

    if (this.#kind !== "time" && !seed.setFromISODate(datePart)) { seed.year = 2020; seed.month = 1; seed.day = 1 }
    if (this.#kind !== "date" && !seed.setFromISOTime(timePart)) {
      seed.setFromH23(12)
      seed.minute = 0
      seed.second = 0
    }

    return seed[type] ?? seed.limits(type).min
  }

  #renderSegment(element, type) {
    const value = this.#value[type]
    const filled = value !== null

    element.toggleAttribute("data-placeholder", !filled)

    if (type === "dayPeriod") {
      element.textContent = filled
        ? (value === 0 ? this.#dayPeriodNames.am : this.#dayPeriodNames.pm)
        : (this.placeholdersValue.dayPeriod || this.#dayPeriodNames?.am || "AM")
    } else if (filled) {
      element.textContent = this.#displayNumber(type, value)
    } else {
      element.textContent = this.placeholdersValue[type] || "––"
    }

    if (element.getAttribute("role") !== "spinbutton") return

    const { min, max } = this.#value.limits(type)

    element.setAttribute("aria-valuemin", String(min))
    element.setAttribute("aria-valuemax", String(max))

    if (filled) {
      element.setAttribute("aria-valuenow", String(value))
      element.setAttribute("aria-valuetext", this.#valueText(type, value))
    } else {
      element.removeAttribute("aria-valuenow")
      element.setAttribute("aria-valuetext", this.labelsValue.empty || "Empty")
    }
  }

  #displayNumber(type, value) {
    const digits = this.#segmentDigits[type] ?? (type === "minute" || type === "second" ? 2 : 1)

    return new Intl.NumberFormat(this.#locale(), {
      minimumIntegerDigits: digits, useGrouping: false
    }).format(value)
  }

  // Month announces "3 - March" (the screen-reader enrichment); the day
  // period announces its name, never its 0/1.
  #valueText(type, value) {
    if (type === "dayPeriod") return value === 0 ? this.#dayPeriodNames.am : this.#dayPeriodNames.pm

    if (type === "month") {
      const name = new Intl.DateTimeFormat(this.#locale(), { month: "long" })
        .format(new Date(2020, value - 1, 1))

      return `${value} – ${name}`
    }

    return this.#displayNumber(type, value)
  }

  // --- keyboard ---

  #onKeydown(event, element, type) {
    const chord = event.altKey || event.ctrlKey || event.metaKey

    // Remembered for the editing request that follows the key (#onBeforeinput).
    this.#chordErase = chord && ERASE_KEYS.has(event.key)
    if (event.isComposing || this.inputTarget.readOnly) return
    // A chord is the platform's: no step, no move, no advance and no erase.
    if (chord) return

    switch (event.key) {
      case "ArrowUp": this.#step(event, element, type, 1); break
      case "ArrowDown": this.#step(event, element, type, -1); break
      case "PageUp": this.#step(event, element, type, PAGE_STEP[type] ?? 1, { round: true }); break
      case "PageDown": this.#step(event, element, type, -(PAGE_STEP[type] ?? 1), { round: true }); break
      case "Home": this.#jump(event, element, type, "min"); break
      case "End": this.#jump(event, element, type, "max"); break
      case "ArrowLeft": event.preventDefault(); this.#moveGeometric(element, -1); break
      case "ArrowRight": event.preventDefault(); this.#moveGeometric(element, 1); break
      case "Backspace":
      case "Delete": event.preventDefault(); this.#erase(element, type); break
      case "Enter": event.preventDefault(); this.#advanceFrom(element); break
      default: this.#maybeDayPeriodKey(event, element, type)
    }
  }

  #step(event, element, type, amount, options = {}) {
    event.preventDefault()
    this.#entered = ""
    this.#value.cycle(type, amount, this.#placeholderFor(type), options)
    if (type === "hour") this.#fillDayPeriod(this.#placeholderFor("dayPeriod"))
    this.#renderSegment(element, type)
    this.#commitIfComplete()
  }

  #jump(event, element, type, edge) {
    event.preventDefault()
    this.#entered = ""
    this.#value.set(type, this.#value.limits(type)[edge])
    if (type === "hour") this.#fillDayPeriod(this.#placeholderFor("dayPeriod"))
    this.#renderSegment(element, type)
    this.#commitIfComplete()
  }

  /**
   * A twelve-hour hour is half a time until AM or PM is known: once the
   * hour holds a value, an empty AM/PM takes `period`, so typing 9, 30 and
   * leaving the field gives 9:30 AM rather than no value. A typed hour
   * passes the AM the empty segment shows; a stepping key passes the
   * placeholder's half, so an arrow landing an empty hour on the
   * placeholder lands on the placeholder time. A chosen AM/PM is never
   * replaced.
   *
   * @param {number} period - 0 for AM, 1 for PM
   */
  #fillDayPeriod(period) {
    if (!this.#value.twelveHour || this.#value.hour === null || this.#value.dayPeriod !== null) return

    this.#value.set("dayPeriod", period)

    const dayPeriod = this.#segments.find(({ type }) => type === "dayPeriod")

    if (dayPeriod) this.#renderSegment(dayPeriod.element, "dayPeriod")
  }

  #erase(element, type) {
    if (this.#value[type] === null) {
      this.#moveGeometric(element, -1)
      return
    }

    const chopped = this.#entered.length > 1
      ? this.#entered.slice(0, -1)
      : String(this.#value[type]).slice(0, -1)

    this.#entered = chopped

    if (chopped === "" || Number(chopped) === 0 || type === "dayPeriod") {
      this.#value.clear(type)
      this.#entered = ""
    } else {
      this.#value.set(type, Number(chopped))
    }

    this.#renderSegment(element, type)
    this.#syncInput() // an erase can make the value incomplete - clear the wire
  }

  #maybeDayPeriodKey(event, element, type) {
    if (type !== "dayPeriod" || !this.#dayPeriodNames) return
    if (event.key.length !== 1 || event.metaKey || event.ctrlKey || event.altKey) return

    const typed = event.key.toLowerCase()
    const { am, pm } = this.#dayPeriodNames

    if (am.toLowerCase().startsWith(typed)) this.#value.set("dayPeriod", 0)
    else if (pm.toLowerCase().startsWith(typed)) this.#value.set("dayPeriod", 1)
    else return

    event.preventDefault()
    this.#renderSegment(element, "dayPeriod")
    this.#commitIfComplete()
    this.#advanceFrom(element)
  }

  // --- text input (beforeinput is the interception point: mobile numeric
  // keyboards, swipe input, and per-segment paste all arrive here) ---

  #onBeforeinput(event, element, type) {
    if (this.inputTarget.readOnly) { event.preventDefault(); return }

    // insertCompositionText cannot be canceled - snapshot, restore on
    // input, then route the composed data (Android IME otherwise leaves
    // real text inside the segment and breaks the DOM).
    if (event.inputType === "insertCompositionText") {
      this.#compositionSnapshot = element.textContent
      return
    }

    event.preventDefault()

    if (event.inputType.startsWith("delete")) {
      // What a chord's Backspace or Delete asks for (a word, a line) is
      // refused; a request that follows no such key (a phone's keyboard,
      // which sends no chord) erases as it always did.
      if (!this.#chordErase) this.#erase(element, type)
      return
    }

    this.#routeText(event.data, element, type)
  }

  #onInput(event, element, type) {
    if (this.#compositionSnapshot === null) return

    element.textContent = this.#compositionSnapshot
    this.#compositionSnapshot = null
    this.#routeText(event.data, element, type)
  }

  #routeText(text, element, type) {
    if (!text) return

    for (const char of text) {
      if (type === "dayPeriod") {
        this.#maybeDayPeriodKey(
          new KeyboardEvent("keydown", { key: char, cancelable: true }), element, type
        )
      } else if (/\d/.test(char)) {
        this.#applyDigit(char, element, type)
      }
    }
  }

  #applyDigit(digit, element, type) {
    const { min, max } = this.#value.limits(type)
    let candidate = this.#entered + digit

    // Typing past the maximum restarts from the last key:
    // "3" then "5" in a month is 3, then 5 - never 35.
    if (Number(candidate) > max) candidate = digit

    this.#entered = candidate
    const number = Number(candidate)

    if (number >= min) this.#value.set(type, number)
    else this.#value.clear(type)

    if (type === "hour") this.#fillDayPeriod(0)
    this.#renderSegment(element, type)

    // A pending sub-minimum entry ("0" in a month) shows what was typed.
    if (number < min) element.textContent = candidate

    this.#commitIfComplete()

    // Auto-advance once no further digit can fit.
    if (Number(candidate + "0") > max || candidate.length >= String(max).length) {
      this.#advanceFrom(element)
    }
  }

  // --- segment navigation (GEOMETRIC, not DOM order: numeric runs are
  // LTR-embedded inside an RTL line, so arrows follow visual order) ---

  #moveGeometric(element, direction) {
    this.#entered = ""

    const ordered = this.#segments
      .map(({ element: seg }) => seg)
      .filter((seg) => seg.hasAttribute("tabindex"))
      .sort((a, b) => a.getBoundingClientRect().left - b.getBoundingClientRect().left)
    const index = ordered.indexOf(element)
    const next = ordered[index + direction]

    next?.focus()
  }

  #advanceFrom(element) {
    this.#entered = ""
    this.#moveGeometric(element, 1)
  }

  // --- commit ---

  /**
   * The group's focusout action: leaving the whole group constrains
   * (Feb 31 -> Feb 29) and commits.
   *
   * @param {FocusEvent} event
   */
  settle(event) {
    if (this.groupTarget.contains(event.relatedTarget)) return

    this.#entered = ""
    this.#value.constrain(EDITABLE[this.#kind])
    this.#segments.forEach(({ element, type }) => this.#renderSegment(element, type))
    this.#commitIfComplete()
  }

  #commitIfComplete() {
    if (this.#kind !== "time" && this.#value.isComplete(["year", "month", "day"]) &&
        !this.#value.isValidDate()) return // Feb 31 mid-edit: hold the wire

    this.#syncInput()
  }

  #syncInput() {
    const iso = this.#kind === "date"
      ? this.#value.toISODate()
      : this.#kind === "time"
        ? this.#value.toISOTime(this.secondsValue)
        : this.#value.toISODateTime(this.secondsValue)
    const next = iso ?? ""

    if (this.inputTarget.value === next) return

    this.inputTarget.value = next
    this.inputTarget.dispatchEvent(new Event("change", { bubbles: true }))
    this.dispatch("change", { prefix: EVENT_PREFIX, detail: { value: next } })
  }

  #onInvalid = (event) => {
    event.preventDefault()
    const target = this.#segments.find(({ element }) => element.hasAttribute("data-placeholder")) ??
      this.#segments[0]

    target?.element.focus()
  }

  // The field's label names the native input, so a press on the label
  // gives focus to it, as a script or a link to its id does: out of
  // sight and hidden from assistive technology, where typing edits
  // nothing. The first segment takes it, as the first part of a native
  // date input would.
  #onInputFocus = () => this.#segments[0]?.element.focus()

  // Android Chrome composition breaks if a selection RANGE lives inside a
  // segment - collapse any selection that lands in one.
  #collapseSelectionInSegment() {
    const selection = document.getSelection?.()

    if (!selection || selection.isCollapsed || selection.rangeCount === 0) return

    const anchor = selection.anchorNode
    const inSegment = anchor && this.#segments.some(({ element }) => element.contains(anchor))

    if (inSegment) selection.collapseToStart()
  }
}
