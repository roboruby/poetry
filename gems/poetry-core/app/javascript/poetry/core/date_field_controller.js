import { Controller } from "@hotwired/stimulus"
import { useFormReset } from "@poetry/controllers/behaviors/form_reset"
import { useListen } from "@poetry/controllers/behaviors/listen"
import { morphUnderway, useMorphChoice } from "@poetry/controllers/behaviors/morph_choice"
import { teardown } from "@poetry/controllers/helpers/scope"
import { PLACES } from "@poetry/controllers/helpers/field_rows"
import { describeField, isFocusMoving, isOwnField, typedInto } from "@poetry/controllers/helpers/typed_text"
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

// What a segment a person can edit carries.
const EDITING = {
  tabindex: "0", contenteditable: "true", spellcheck: "false", autocorrect: "off", autocapitalize: "off",
  enterkeyhint: "next"
}

const EDITABLE = {
  date: ["year", "month", "day"],
  time: ["hour", "minute", "second", "dayPeriod"],
  datetime: ["year", "month", "day", "hour", "minute", "second", "dayPeriod"]
}

// input -> what a person had typed in the field it was in: a morph that
// puts a field in another place may carry the input there, by its id, and
// build the rest anew.
const carried = new WeakMap()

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
 *
 * Under a Turbo morph the segments stay, with the focus and the digits
 * typed so far: the server renders their group empty, which says nothing
 * of them. The value is the person's while the segments differ from what
 * the server rendered last, a half-typed one too, which the input that
 * posts cannot hold; otherwise it is the server's. The segments are drawn
 * again only for another locale, clock or kind of input. A form reset
 * gives the server's last. Neither sends an event.
 *
 * The input holds what the server wrote, to the letter, until a segment
 * says something else: seconds the segments do not show, or a whole
 * minute they show as 00, are no change, and a value changed back is the
 * server's again. Seconds they do not show stay while another part is
 * changed, as they do in the browser's own time input, until every
 * segment is empty.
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
  #input = null // the native input the segments answer for
  #unhear = null // stops hearing a morph carry it away, and describing it
  #drawn = "" // the format the segments are drawn in
  #reached = null // what a morph under way found: { kept, posted, served }
  #onSelectionChange = () => this.#collapseSelectionInSegment()

  /**
   * Builds the locale-driven segment row from formatToParts, marks the
   * field enhanced, retires the native input from the tab order (it stays
   * the form value and the constraint-validation carrier), routes
   * native invalid to the first empty segment, and hands focus given to
   * the input on to the first segment. A field moved on its page, which
   * connects again, keeps its segments and what is typed in them.
   */
  connect() {
    if (!this.hasInputTarget || !this.hasGroupTarget) return

    this.#takeInput()
    if (this.#segments.length === 0) {
      this.#showInput()
    } else {
      this.#segments.forEach(({ element, type }) => this.#listenTo(element, type))
      // A morph that moved the field has yet to settle it.
      if (!morphUnderway(this)) {
        this.#adoptWritten()
        this.#show(this.#value)
      }
    }
    this.element.setAttribute("data-enhanced", "")

    // Native required validation fires on the (visually hidden) input;
    // route the browser's focus request to the first empty segment. Heard
    // on the way down, from whichever input a morph leaves here.
    useListen(this, this.element, "invalid", this.#onInvalid, true)
    useListen(this, this.element, "focus", this.#onInputFocus, true)
    useListen(this, document, "selectionchange", this.#onSelectionChange)

    useMorphChoice(this, { choose: (served) => this.#reach(served), settle: () => this.#settleMorph() })
    useListen(this, this.element, "turbo:before-morph-element", (event) => this.#keepSegment(event))
    useFormReset(this, this.inputTarget.form, () => this.#showInput())
  }

  /**
   * Restores the native input's tab order / AT visibility and tears the
   * scope down: the input, document and per-segment listeners.
   */
  disconnect() {
    teardown(this)
    this.element.removeAttribute("data-enhanced")
    if (!this.hasInputTarget) return

    this.inputTarget.removeAttribute("tabindex")
    this.inputTarget.removeAttribute("aria-hidden")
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

  // --- a morph, a move and a reset ---

  /**
   * As a morph reaches the field: whose the value is, before anything
   * here is written.
   *
   * @param {Element} served - the element the server rendered for this one
   * @returns {Record<string, string>} the attributes the root keeps
   */
  #reach(served) {
    const input = served.querySelector(`[data-${this.identifier}-target~="input"]`)

    this.#reached = null
    if (!input || !this.hasGroupTarget) return {}

    // Without its input, which the morph has carried to another place,
    // this is what is left to draw another field in.
    this.#reached = {
      kept: this.hasInputTarget && this.#isKept(input), posted: this.#input.value, served: input.getAttribute("value")
    }
    return { "data-enhanced": "" }
  }

  /**
   * As a morph reaches the input after carrying it out of this field:
   * what is typed here goes with it.
   *
   * @param {CustomEvent} event - turbo:before-morph-element
   */
  #carry(event) {
    const served = event.detail?.newElement

    if (!served || this.element.contains(this.#input)) return
    if (this.#isKept(served)) carried.set(this.#input, this.#value)
  }

  /**
   * Whether the value stays the person's under the input the server
   * renders now. One of another name or kind is another field's.
   *
   * @param {HTMLInputElement} served
   * @returns {boolean}
   */
  #isKept(served) {
    this.#adoptWritten()

    const pattern = ({ name }) => name.replace(PLACES, "[]")

    return pattern(served) === pattern(this.#input) && served.type === this.#input.type &&
      isOwnField(this.#input, served) && this.#isChanged()
  }

  /**
   * Whether the segments differ from what the server rendered last, or a
   * digit is typed that another may follow.
   *
   * @returns {boolean}
   */
  #isChanged() {
    return this.#entered !== "" || this.#differs(this.#read(this.#value.hourCycle, this.#served()))
  }

  /**
   * What the server rendered last, as the browser reads it: nothing for a
   * day that is not.
   *
   * @returns {string}
   */
  #served() {
    const input = this.#input.cloneNode()

    input.value = input.defaultValue
    return input.value
  }

  /**
   * Whether a segment would show something else for another value.
   *
   * @param {IncompleteDate} value
   * @returns {boolean}
   */
  #differs(value) {
    return this.#segments.some(({ type }) => this.#value[type] !== value[type])
  }

  /** Shows a value a script wrote to the input while the segments showed another. */
  #adoptWritten() {
    if (this.#impossible || this.#input.value === this.#posted()) return

    const written = this.#read(this.#value.hourCycle)

    if (!this.#differs(written)) return

    this.#entered = ""
    this.#value = written
    this.#segments.forEach(({ element, type }) => this.#renderSegment(element, type))
  }

  /**
   * Keeps what the controller drew in the group, which the server renders
   * empty: a morph would remove it.
   *
   * @param {CustomEvent} event - turbo:before-morph-element, with no new
   *   element for one the morph is about to remove
   */
  #keepSegment(event) {
    if (!this.#reached || event.detail?.newElement || !this.hasGroupTarget) return
    if (event.target.parentElement === this.groupTarget) event.preventDefault()
  }

  /** Once the morph has passed: the value decided, in all it is made of. */
  #settleMorph() {
    const reached = this.#reached

    this.#reached = null
    if (!reached || !this.hasInputTarget || !this.hasGroupTarget) return

    this.#takeInput()
    // The default is the server's whoever the value belongs to.
    if (this.#input.getAttribute("value") !== reached.served) this.#input.defaultValue = reached.served ?? ""
    if (reached.kept) {
      this.#show(this.#value)
      this.#post(reached.posted)
    } else {
      if (!typedInto(this.#input) && this.#input.value !== this.#input.defaultValue) {
        this.#input.value = this.#input.defaultValue
      }
      this.#showInput()
    }
  }

  /**
   * Has the input hold what the segments show, with no event.
   *
   * @param {string} held - what it held, which a day its month does not
   *   have leaves there
   */
  #post(held) {
    // What it held may be of another format, and is the person's own.
    const posts = this.#impossible ? held : this.#posted(this.#served())

    if (this.#input.value !== posts) this.#input.value = posts
  }

  /**
   * Shows the input's value in place of what was typed here: what it
   * brought from the field a morph took it out of, or what was typed in
   * its field before a morph made it that one, else what it holds.
   */
  #showInput() {
    const brought = carried.get(this.#input) ?? typedInto(this.#input)

    carried.delete(this.#input)
    this.#entered = ""
    this.#show(brought ?? this.#read(this.#resolvedHourCycle()))
    if (brought) this.#post(this.#input.value)
  }

  /**
   * Shows a value in the segments, with no event: in the ones there
   * while the format is the one they were drawn in, else in new ones,
   * where the focus and the digits typed so far go on.
   *
   * @param {IncompleteDate} value
   */
  #show(value) {
    const { hourCycle } = value
    const shown = value.inHourCycle(this.#resolvedHourCycle())
    const changed = this.#differs(shown)

    // Seconds the field did not ask for until now: a whole time has none.
    if (this.secondsValue && this.#segments.length > 0 && !this.#segments.some(({ type }) => type === "second") &&
        shown.isComplete(["hour", "minute"])) shown.second ??= 0

    this.#value = shown
    if (hourCycle !== shown.hourCycle || this.#format() !== this.#drawn ||
        this.#segments.some(({ element }) => element.parentElement !== this.groupTarget)) {
      this.#redraw()
      return
    }

    this.#segments.forEach(({ element, type }) => {
      this.#reflectInput(element, type)
      if (changed) this.#renderSegment(element, type)
    })
    this.#labelSegments()
  }

  /** Draws the segments anew, and goes on in the one that had focus. */
  #redraw() {
    const focused = this.#focused()

    this.#buildSegments(focused?.type)
    if (focused) this.#goOn(focused)
  }

  /**
   * The segment a person is in, with the digits typed so far.
   *
   * @returns {{type: string, entered: string} | undefined}
   */
  #focused() {
    const segment = this.#segments.find(({ element }) => element === document.activeElement)

    return segment && { type: segment.type, entered: this.#entered }
  }

  /**
   * Goes on in a segment, where the next digit joins the ones typed.
   *
   * @param {{type: string, entered: string}} focused - as #focused gave it
   */
  #goOn({ type, entered }) {
    const element = this.#segments.find((segment) => segment.type === type)?.element

    if (element && element !== document.activeElement) element.focus({ preventScroll: true })
    this.#entered = entered
    if (element && entered !== "" && this.#value[type] === null) element.textContent = entered
  }

  /**
   * What the segments are drawn from, as one text: another one asks for
   * other segments, or other words in them.
   *
   * @returns {string}
   */
  #format() {
    return JSON.stringify([
      this.#kind, this.#locale(), this.#resolvedHourCycle(), this.secondsValue, this.labelsValue, this.placeholdersValue
    ])
  }

  /**
   * Answers for the field's native input, and takes it out of the tab
   * order (the segments are the surface). It STAYS the form value and the
   * constraint-validation carrier.
   */
  #takeInput() {
    this.#unhear?.()
    this.#input = this.inputTarget

    const deafen = useListen(this, this.#input, "turbo:before-morph-element", (event) => this.#carry(event))
    const forget = describeField(this.#input, {
      typed: () => this.#typed(), focused: () => this.#focused(), resume: (focused) => this.#goOn(focused)
    })

    this.#unhear = () => { deafen(); forget() }
    this.#input.setAttribute("tabindex", "-1")
    this.#input.setAttribute("aria-hidden", "true")
  }

  /**
   * What a person typed, which the input cannot hold while it is half a
   * value.
   *
   * @returns {IncompleteDate | undefined} nothing while it is the server's
   */
  #typed() {
    this.#adoptWritten()
    return this.#isChanged() ? this.#value : undefined
  }

  // --- build ---

  // The native input's type is the contract: date, time, or (datetime-local)
  // both runs in one row, joined by the locale's own separator.
  get #kind() {
    const type = this.#input.type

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

  /**
   * Draws a segment for each part of the locale's format, in place of
   * what the group holds.
   *
   * @param {string} [focused] - the type of the segment to give focus to,
   *   before the one that has it goes: focus never leaves the group, which
   *   would settle what is typed
   */
  #buildSegments(focused) {
    const formatter = new Intl.DateTimeFormat(this.#locale(), this.#formatterOptions())
    // A SINGLE-DIGIT probe (March 3rd, 9:45:05): each part's rendered
    // length IS the locale's digit style - "3" under en-US, "03" under
    // en-CA - so the display padding below can mirror it. A two-digit
    // probe would read every locale as 2-digit.
    const parts = formatter.formatToParts(new Date(2020, 2, 3, 9, 45, 5))
    const editable = EDITABLE[this.#kind]
    const fragment = document.createDocumentFragment()
    const previous = [...this.groupTarget.childNodes]

    this.#segments = []
    this.#segmentDigits = {}
    this.#drawn = this.#format()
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

    this.groupTarget.append(fragment)
    this.#segments.find(({ type }) => type === focused)?.element.focus()
    previous.forEach((node) => node.remove())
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

    span.setAttribute("data-slot", "date-field-segment")
    span.setAttribute("data-type", type)

    // iOS VoiceOver cannot focus spinbuttons - segments fall back to
    // role=textbox there, with the aria-value* surface stripped.
    if (isApplePlatform() && navigator.maxTouchPoints > 0) span.setAttribute("role", "textbox")
    else span.setAttribute("role", "spinbutton")

    this.#reflectInput(span, type)

    if (type !== "dayPeriod") {
      // The bidi algorithm treats placeholder text and digits differently;
      // without the embed, segments shift while deleting in RTL.
      span.style.unicodeBidi = "embed"
      span.style.direction = "ltr"
    }

    span.style.caretColor = "transparent"
    this.#listenTo(span, type)

    return span
  }

  /**
   * Hears what a person does in a segment, until the next disconnect.
   *
   * @param {Element} span
   * @param {string} type - the segment's part
   */
  #listenTo(span, type) {
    useListen(this, span, "keydown", (event) => this.#onKeydown(event, span, type))
    useListen(this, span, "beforeinput", (event) => this.#onBeforeinput(event, span, type))
    useListen(this, span, "input", (event) => this.#onInput(event, span, type))
    useListen(this, span, "focus", () => { this.#entered = "" })
  }

  /**
   * Makes a segment as invalid and as editable as the native input is.
   *
   * @param {Element} span
   * @param {string} type - the segment's part
   */
  #reflectInput(span, type) {
    const { disabled } = this.inputTarget
    const say = (name, value) => {
      if (value === null) span.removeAttribute(name)
      else span.setAttribute(name, value)
    }

    // The reader is on a segment, so an invalid field says so on each one.
    // The native input carries the field's aria-invalid (an error the form
    // builder found or an explicit invalid:, never on a disabled field).
    say("aria-invalid", this.inputTarget.getAttribute("aria-invalid") === "true" ? "true" : null)
    say("aria-disabled", disabled ? "true" : null)

    for (const [name, value] of Object.entries(EDITING)) say(name, disabled ? null : value)
    if (type !== "dayPeriod") say("inputmode", disabled ? null : "numeric")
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
      const description = index === 0 && this.inputTarget.getAttribute("aria-describedby")

      if (description) element.setAttribute("aria-describedby", description)
      else element.removeAttribute("aria-describedby")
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

  /**
   * A value the input could hold, segment by segment.
   *
   * @param {"h11" | "h12" | "h23" | "h24"} hourCycle - the cycle to hold it in
   * @param {string} [raw] - as ISO; the input's own when not given
   * @returns {IncompleteDate} empty for a text that names none
   */
  #read(hourCycle, raw = this.#input.value) {
    const value = new IncompleteDate(hourCycle)

    if (this.#kind === "date") value.setFromISODate(raw)
    else if (this.#kind === "time") value.setFromISOTime(raw)
    else value.setFromISODateTime(raw)

    // The browser writes a whole minute without its seconds.
    if (this.secondsValue && value.minute !== null) value.second ??= 0

    return value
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
    // A morph that takes the focus is no one leaving.
    if (this.groupTarget.contains(event.relatedTarget) || isFocusMoving()) return

    this.#entered = ""
    this.#value.constrain(EDITABLE[this.#kind])
    this.#segments.forEach(({ element, type }) => this.#renderSegment(element, type))
    this.#commitIfComplete()
  }

  #commitIfComplete() {
    if (this.#impossible) return // Feb 31 mid-edit: hold the wire

    this.#syncInput()
  }

  /** @returns {boolean} whether the day is one its month does not have */
  get #impossible() {
    return this.#kind !== "time" && this.#value.isComplete(["year", "month", "day"]) && !this.#value.isValidDate()
  }

  /**
   * The segments' value as the input takes it.
   *
   * @returns {string | null} null while one is empty
   */
  #iso() {
    if (this.#kind === "date") return this.#value.toISODate()

    // Seconds the segments do not show stay, as a native input's do.
    const seconds = this.secondsValue || this.#value.second > 0 || this.#value.fraction !== ""

    return this.#kind === "time" ? this.#value.toISOTime(seconds) : this.#value.toISODateTime(seconds)
  }

  /**
   * What the input posts for the segments as they are: the text it holds,
   * or the server's, while they show just that, since they may show less
   * than it says; else their own.
   *
   * @param {string} [held] - the text it holds
   * @returns {string} empty while a segment is
   */
  #posted(held = this.#input.value) {
    const same = [held, this.#served()].find((text) => !this.#differs(this.#read(this.#value.hourCycle, text)))

    return same ?? this.#iso() ?? ""
  }

  #syncInput() {
    // A field with nothing left in it has no seconds either.
    if (this.#segments.every(({ type }) => this.#value[type] === null)) this.#value.clear("second")

    const next = this.#posted()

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
  #onInputFocus = (event) => {
    if (event.target === this.inputTarget) this.#segments[0]?.element.focus()
  }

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
