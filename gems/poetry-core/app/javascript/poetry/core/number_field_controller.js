import { Controller } from "@hotwired/stimulus"
import { useAnnounce } from "@poetry/controllers/behaviors/announce"
import { useFormReset } from "@poetry/controllers/behaviors/form_reset"
import { useTimeout } from "@poetry/controllers/behaviors/interval"
import { useMorphChoice } from "@poetry/controllers/behaviors/morph_choice"
import { scopeOf, teardown } from "@poetry/controllers/helpers/scope"
import { describeField, isFocusMoving } from "@poetry/controllers/helpers/typed_text"

const START_AUTO_CHANGE_DELAY = 400
const CHANGE_VALUE_TICK_DELAY = 60
// A stepped value is said once a burst of steps has settled (a held key or
// a held stepper steps every 60ms or faster), never once per step.
const ANNOUNCE_DEBOUNCE = 100

/**
 * NumberField: a formatted
 * visible <input type=text> over a hidden <input type=number> that is the
 * form/validation truth - the spinbutton ARIA pattern is deliberately
 * not used. The controller owns stepping (arrows, steppers with
 * press-and-hold, opt-in wheel), parse/clamp/format, and the two-input
 * sync. Number | null value model: empty is null, never NaN. A textbox's
 * value is not re-read when a key or a stepper changes it, so a stepped
 * value is said through the shared polite live region, and each stepper
 * is named after the field ("Increase Quantity").
 *
 * Deliberate v1 boundaries (documented in the component):
 * no scrub area, Latin-digit parsing only (locale separators and
 * currency/percent symbols ARE handled via Intl.formatToParts), and the
 * server renders the raw number - the display formats on connect.
 *
 * Under a Turbo morph the hidden input alone says whose the value is: the
 * person's while it differs from the one the server rendered last, the
 * server's otherwise, as for any form control. The visible input, which
 * never holds what the server rendered once it is formatted, shows that
 * value; text a person is still typing stays while the value does. The
 * steppers, rendered with their plain names, are named after the field
 * again. A form reset gives the server's last. Neither sends an event.
 */
export default class extends Controller {
  static targets = ["input", "hidden", "increment", "decrement"]

  static values = {
    // The lowest value accepted; typing or stepping below it clamps.
    min: Number,
    // The highest value accepted; typing or stepping above it clamps.
    max: Number,
    // The amount an arrow key or a stepper changes the value by.
    step: { type: Number, default: 1 },
    // The step with Shift held.
    largeStep: { type: Number, default: 10 },
    // The step with Alt held.
    smallStep: { type: Number, default: 0.1 },
    // Whether a typed value snaps to the nearest step.
    snap: Boolean,
    // Whether the mouse wheel changes the value while the input is focused.
    wheel: Boolean,
    // Intl.NumberFormat options the visible value is formatted with (a style, a
    // currency, the digits).
    format: Object,
    // The locale the visible value is formatted in; empty follows the browser.
    locale: String,
    // The steppers' localized names around the field's name, keyed
    // increment and decrement, each holding %{label} ("Increase %{label}").
    stepperLabels: Object
  }

  static events = ["poetry:number-field:change", "poetry:number-field:commit"]

  #value = null
  #holdTimer = null
  #holdInterval = null
  #holdChanged = false
  #pressTicked = false
  #onWheel = null
  #onRelease = null
  #announce = null
  #pendingAnnouncement = null

  /**
   * Adopts the hidden value, paints the formatted display, reflects the
   * boundaries, names the steppers after the field, takes the shared live
   * region, and wires the opt-in wheel plus the window-level release
   * listeners.
   */
  connect() {
    this.#value = this.#fromHidden()
    if (this.#value !== null) this.inputTarget.value = this.#format(this.#value)
    this.#reflect()
    this.#nameSteppers()
    this.#announce = useAnnounce(this)
    if (this.wheelValue) {
      this.#onWheel = (event) => this.#wheel(event)
      this.inputTarget.addEventListener("wheel", this.#onWheel, { passive: false })
    }
    // Releases outside the button (or after a boundary disables it) must
    // still stop the repeat and commit - window-level, like slider drags.
    this.#onRelease = () => this.#endHold()
    window.addEventListener("pointerup", this.#onRelease)
    window.addEventListener("pointercancel", this.#onRelease)

    let shown = null

    useMorphChoice(this, {
      choose: () => {
        shown = { value: this.#value, text: this.inputTarget.value }
        return {}
      },
      settle: () => {
        this.#adopt(shown)
        this.#nameSteppers()
      }
    })
    useFormReset(this, this.hiddenTarget.form, () => this.#adopt())
    // The hidden input posts, and the visible one is typed in.
    scopeOf(this).defer(describeField(this.hiddenTarget, { surface: () => this.inputTarget }))
  }

  /**
   * Unwires the wheel/release listeners, stops any repeat, and releases the
   * live region with any announcement still waiting.
   */
  disconnect() {
    if (this.#onWheel) this.inputTarget.removeEventListener("wheel", this.#onWheel)
    window.removeEventListener("pointerup", this.#onRelease)
    window.removeEventListener("pointercancel", this.#onRelease)
    this.#stopRepeat()
    teardown(this)
    this.#announce = null
    this.#pendingAnnouncement = null
  }

  // --- input events -------------------------------------------------------

  /**
   * The visible input's keydown action: ArrowUp/Down step (Shift = large
   * step, Alt = small), Home/End jump to the bounds, and printable keys
   * pass the character gate.
   *
   * @param {KeyboardEvent} event
   */
  keydown(event) {
    if (this.inputTarget.readOnly) return

    switch (event.key) {
      case "ArrowUp":
      case "ArrowDown":
        event.preventDefault()
        this.#step(event.key === "ArrowUp" ? 1 : -1, event)
        this.#commit()
        return
      case "Home":
        if (!this.hasMinValue) return
        event.preventDefault()
        this.#apply(this.minValue, { display: true, say: true })
        this.#commit()
        return
      case "End":
        if (!this.hasMaxValue) return
        event.preventDefault()
        this.#apply(this.maxValue, { display: true, say: true })
        this.#commit()
        return
      default:
        this.#gate(event)
    }
  }

  /**
   * The input action: text updates freely; the value goes live only
   * while parseable. The display is NEVER rewritten mid-typing
   * (dirty-text authority).
   */
  input() {
    const text = this.inputTarget.value
    if (text.trim() === "") {
      this.#apply(null, { display: false })
      return
    }
    const parsed = this.#parse(text)
    if (parsed !== null) this.#apply(parsed, { display: false })
  }

  /**
   * The blur action - the text commit point: empty clears, unparseable
   * text is left as typed with no commit, parseable text clamps and
   * normalizes to the canonical formatted display (never snapped to
   * step - blur is not a correction gesture).
   */
  blur() {
    // A morph took the focus, and the field goes on.
    if (isFocusMoving()) return

    const text = this.inputTarget.value
    if (text.trim() === "") {
      if (this.#value !== null || text !== "") this.#apply(null, { display: true })
      this.#commit()
      return
    }
    const parsed = this.#parse(text)
    if (parsed === null) return

    this.#apply(this.#clamp(parsed), { display: true })
    this.#commit()
  }

  // --- steppers -----------------------------------------------------------

  /**
   * Each stepper's pointerdown action: steps once, then repeats after the
   * hold delay (mouse focuses the input; touch would pop the software
   * keyboard).
   *
   * @param {PointerEvent} event
   */
  press(event) {
    if (event.button !== 0 || this.inputTarget.readOnly) return

    // Mouse focuses the input (touch would pop the software keyboard).
    if (event.pointerType !== "touch") this.#focusInput()
    this.#pressTicked = true
    this.#holdChanged = false
    const direction = this.#directionFor(event.currentTarget)
    if (!this.#tick(direction, event)) return

    this.#holdTimer = setTimeout(() => {
      this.#holdInterval = setInterval(() => {
        if (!this.#tick(direction, event)) this.#stopRepeat()
      }, CHANGE_VALUE_TICK_DELAY)
    }, START_AUTO_CHANGE_DELAY)
  }

  /**
   * The stepper's click action: quick touch taps synthesize click
   * without a held pointer - step once, but never double-step after a
   * handled pointerdown.
   *
   * @param {MouseEvent} event
   */
  tap(event) {
    if (this.#pressTicked) {
      this.#pressTicked = false
      return
    }
    if (this.inputTarget.readOnly) return

    this.#step(this.#directionFor(event.currentTarget), event)
    this.#commit()
  }

  /** The stepper's pointerleave action: stops the repeat. */
  leave() {
    this.#stopRepeat()
  }

  // --- mechanics ----------------------------------------------------------

  #endHold() {
    this.#stopRepeat()
    if (this.#holdChanged) this.#commit()
    this.#holdChanged = false
  }

  #stopRepeat() {
    clearTimeout(this.#holdTimer)
    clearInterval(this.#holdInterval)
    this.#holdTimer = null
    this.#holdInterval = null
  }

  #tick(direction, event) {
    // Disabled/readonly mid-hold (a server morph can do this): stop the
    // repeat rather than mutating a control the user can no longer reach.
    if (this.inputTarget.disabled || this.inputTarget.readOnly) return false

    const before = this.#value
    this.#step(direction, event)
    const changed = this.#value !== before
    this.#holdChanged ||= changed
    return changed
  }

  // Programmatic focus (the steppers) parks the caret at the end BEFORE
  // focusing: every engine restores the stored selection on focus, and a
  // host's own focus handler can still choose differently. Keyboard and
  // pointer focus keep the browser's native selection (Tab selects the
  // value, a click places the caret).
  #focusInput() {
    const end = this.inputTarget.value.length
    this.inputTarget.setSelectionRange(end, end)
    this.inputTarget.focus()
  }

  #directionFor(button) {
    return this.hasIncrementTarget && button === this.incrementTarget ? 1 : -1
  }

  #step(direction, event) {
    const amount = event.shiftKey ? this.largeStepValue : (event.altKey ? this.smallStepValue : this.stepValue)
    // Stepping starts from the dirty typed text when parseable (what the
    // user sees), else the committed value, else seeds 0 clamped in range
    // (an all-negative range seeds at max - the nearest representable).
    const base = this.#parse(this.inputTarget.value) ?? this.#value
    const candidate = base === null
      ? this.#clamp(0)
      : this.#clamp(this.#maybeSnap(this.#clean(base + direction * amount), direction, event))
    this.#apply(candidate, { display: true, say: true })
  }

  // The dominant axis decides (a precision touchpad emits sub-pixel
  // cross-axis noise): a sideways gesture is page scroll and passes
  // through untouched, except under Shift, which some browsers deliver
  // on the horizontal axis - there the horizontal delta is the intended
  // one. Positive is "down", stepping the value down.
  #wheel(event) {
    if (event.ctrlKey || document.activeElement !== this.inputTarget) return

    const horizontal = Math.abs(event.deltaX) > Math.abs(event.deltaY)
    if (horizontal && !event.shiftKey) return

    const delta = horizontal ? event.deltaX : event.deltaY
    if (delta === 0) return

    event.preventDefault()
    this.#step(delta > 0 ? -1 : 1, event)
    this.#commit()
  }

  // Snap to step multiples from base min (or 0): directional for normal /
  // large steps, nearest for the Alt small step.
  #maybeSnap(value, direction, event) {
    if (!this.snapValue) return value

    const base = this.hasMinValue ? this.minValue : 0
    const steps = (value - base) / this.stepValue
    const snapped = event.altKey
      ? Math.round(steps)
      : (direction > 0 ? Math.floor(steps) : Math.ceil(steps))
    return this.#clean(base + snapped * this.stepValue)
  }

  #clamp(value) {
    let clamped = value
    if (this.hasMinValue) clamped = Math.max(clamped, this.minValue)
    if (this.hasMaxValue) clamped = Math.min(clamped, this.maxValue)
    return clamped
  }

  // Binary float noise cleanup (0.1 + 0.2 -> 0.3), bounded so genuine
  // digits in large values are never rewritten (toPrecision(15) plus an
  // absolute 1e-10 delta cap).
  #clean(value) {
    const cleaned = Number(value.toPrecision(15))
    return Math.abs(cleaned - value) < 1e-10 ? cleaned : value
  }

  #apply(value, { display, say = false }) {
    const changed = value !== this.#value
    this.#value = value
    if (display) this.inputTarget.value = value === null ? "" : this.#format(value)
    this.hiddenTarget.value = value === null ? "" : String(value)
    this.#reflect()
    if (changed) {
      this.dispatch("change", { prefix: "poetry:number-field", detail: { value } })
      if (say) this.#say(value)
    }
  }

  /**
   * Takes the hidden input's value as the field's and shows it, with no
   * event.
   *
   * @param {{value: number | null, text: string}} [shown] - what the
   *   field held and showed: its text is put back while the value is
   *   still that one
   */
  #adopt(shown) {
    this.#value = this.#fromHidden()

    const drawn = this.#value === null ? "" : this.#format(this.#value)
    const text = shown?.value === this.#value ? shown.text : drawn

    if (this.inputTarget.value !== text) this.inputTarget.value = text
    this.#reflect()
  }

  #commit() {
    this.dispatch("commit", { prefix: "poetry:number-field", detail: { value: this.#value } })
  }

  // --- what a reader hears --------------------------------------------------

  /**
   * Says a stepped value politely once the burst has settled: a newer step
   * replaces the one still waiting, so a held key or stepper is said once,
   * at the value it stopped on.
   *
   * @param {number | null} value - the value the step set
   */
  #say(value) {
    if (value === null || !this.#announce) return

    this.#pendingAnnouncement?.()
    this.#pendingAnnouncement = useTimeout(this, () => {
      this.#pendingAnnouncement = null
      this.#announce?.(this.#spoken(value))
    }, ANNOUNCE_DEBOUNCE)
  }

  /**
   * The value as the field shows it, with a true minus sign where the
   * format writes a hyphen-minus: some readers say nothing for a hyphen,
   * so -5 would be heard as 5.
   *
   * @param {number} value
   * @returns {string} the text to say
   */
  #spoken(value) {
    const formatter = this.#formatter()
    if (!formatter) return String(value).replace("-", "−")

    return formatter.formatToParts(value)
      .map((part) => (part.type === "minusSign" ? "−" : part.value))
      .join("")
  }

  /**
   * Names each stepper after its field ("Increase Quantity"): the server's
   * localized templates carry a %{label} the field's name fills. A field
   * with no name, or no templates, keeps the plain names.
   */
  #nameSteppers() {
    const name = this.#fieldName()
    if (!name) return

    const steppers = {
      increment: this.hasIncrementTarget && this.incrementTarget,
      decrement: this.hasDecrementTarget && this.decrementTarget
    }

    for (const [direction, button] of Object.entries(steppers)) {
      const template = this.stepperLabelsValue[direction]

      if (button && typeof template === "string" && template.includes("%{label}")) {
        button.setAttribute("aria-label", template.replace("%{label}", name))
      }
    }
  }

  /**
   * The visible input's name, read in a reader's order: aria-labelledby,
   * then aria-label, then its <label> elements.
   *
   * @returns {string | null} the name, or null when the field has none
   */
  #fieldName() {
    const input = this.inputTarget
    const labelledBy = (input.getAttribute("aria-labelledby") ?? "").split(/\s+/).filter(Boolean)
      .map((id) => document.getElementById(id)?.textContent?.trim() ?? "")
      .filter(Boolean).join(" ")
    if (labelledBy) return labelledBy

    const label = input.getAttribute("aria-label")?.trim()
    if (label) return label

    const escaped = typeof CSS !== "undefined" && CSS.escape ? CSS.escape(input.id) : input.id
    const labels = input.labels ?? (input.id ? document.querySelectorAll(`label[for="${escaped}"]`) : [])

    return Array.from(labels).map((element) => element.textContent.trim()).filter(Boolean).join(" ") || null
  }

  // Boundary + filled reflection: steppers disable at their bound (native
  // disabled + data-disabled, written together); the root mirrors filled.
  #reflect() {
    const filled = this.#value !== null
    this.element.toggleAttribute("data-filled", filled)
    this.#reflectButton(this.hasIncrementTarget && this.incrementTarget,
                        filled && this.hasMaxValue && this.#value >= this.maxValue)
    this.#reflectButton(this.hasDecrementTarget && this.decrementTarget,
                        filled && this.hasMinValue && this.#value <= this.minValue)
  }

  #reflectButton(button, atBoundary) {
    if (!button) return

    const off = atBoundary || this.element.hasAttribute("data-disabled")
    button.disabled = off
    button.toggleAttribute("data-disabled", off)
  }

  // --- parse / format -----------------------------------------------------

  #fromHidden() {
    const raw = this.hiddenTarget.value.trim()
    if (raw === "") return null

    const parsed = Number(raw)
    return Number.isFinite(parsed) ? parsed : null
  }

  #formatter() {
    if (!this.hasFormatValue || Object.keys(this.formatValue).length === 0) return null

    this.cachedFormatter ||= new Intl.NumberFormat(
      this.hasLocaleValue && this.localeValue !== "" ? this.localeValue : undefined,
      this.formatValue
    )
    return this.cachedFormatter
  }

  #format(value) {
    const formatter = this.#formatter()
    return formatter ? formatter.format(value) : String(value)
  }

  // The format's own emitted characters (group/decimal separators,
  // currency/percent symbols) - derived once from formatToParts so parsing
  // and keydown gating accept exactly what formatting produces.
  #formatChars() {
    if (this.cachedFormatChars) return this.cachedFormatChars

    const chars = { group: new Set(), decimal: ".", symbols: new Set(), percent: false }
    const formatter = this.#formatter()
    if (formatter) {
      chars.percent = this.formatValue.style === "percent"
      for (const sample of [-11222333.45, 11222333.45]) {
        for (const part of formatter.formatToParts(sample)) {
          if (part.type === "group") [...part.value].forEach((c) => chars.group.add(c))
          if (part.type === "decimal") chars.decimal = part.value
          if (["currency", "percentSign", "literal", "unit"].includes(part.type)) {
            [...part.value].forEach((c) => chars.symbols.add(c))
          }
        }
      }
    }
    this.cachedFormatChars = chars
    return chars
  }

  #parse(text) {
    const chars = this.#formatChars()
    let cleaned = ""
    for (const c of text.trim()) {
      if (chars.group.has(c) || chars.symbols.has(c)) continue
      cleaned += c === chars.decimal ? "." : c
    }
    cleaned = cleaned.replace(/[−‒–]/g, "-").replace(/\s/g, "")
    if (cleaned === "" || cleaned === "-") return null

    const parsed = Number(cleaned)
    if (!Number.isFinite(parsed)) return null

    return chars.percent ? this.#clean(parsed / 100) : parsed
  }

  // Keydown character gate: digits, the format's own symbols, minus only
  // when the range admits negatives, one decimal separator. Navigation
  // keys, shortcuts, and IME (229) always pass.
  #gate(event) {
    if (event.key.length !== 1 || event.ctrlKey || event.metaKey || event.altKey || event.which === 229) return

    const c = event.key
    const chars = this.#formatChars()
    if (/[0-9]/.test(c) || chars.group.has(c) || chars.symbols.has(c)) return
    if ((c === chars.decimal || c === ".") && !this.inputTarget.value.includes(chars.decimal)) return
    if (c === "-" && (!this.hasMinValue || this.minValue < 0) && !this.inputTarget.value.includes("-")) return

    event.preventDefault()
  }

  /**
   * The hidden input's change action: browser autofill lands there -
   * adopt, clamp, commit.
   */
  hiddenChanged() {
    const adopted = this.#fromHidden()
    this.#apply(adopted === null ? null : this.#clamp(adopted), { display: true })
    this.#commit()
  }
}
