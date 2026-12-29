import { Controller } from "@hotwired/stimulus"
import { useFormReset } from "@poetry/controllers/behaviors/form_reset"
import { morphUnderway, useMorphChoice } from "@poetry/controllers/behaviors/morph_choice"
import { directionOf } from "@poetry/controllers/helpers/direction"
import { isChoiceMoving } from "@poetry/controllers/helpers/moved_choice"
import { teardown } from "@poetry/controllers/helpers/scope"
import { typedInto } from "@poetry/controllers/helpers/typed_text"

const LARGE_STEP_MULTIPLIER = 10

/**
 * The Slider machine - the only form control with real math. Three concerns,
 * nothing else:
 *
 * 1. THE VALUE MATH (the pure core, unit-tested exhaustively): snap to the
 *    step grid with decimal-precision rounding (a 0.1 grid lands on
 *    0.3, never 0.30000000000000004), clamp to
 *    [min, max], and clamp against neighbor thumbs +- the min gap
 *    (minStepsBetweenThumbs * step) so range thumbs can never cross.
 *
 * 2. TWO INPUT PATHS feeding it: the APG keyboard map per thumb (arrows
 *    +-step, Shift+Arrow / PageUp / PageDown +-step*10, Home/End to the
 *    thumb's EFFECTIVE min/max) with the orientation x RTL x inverted
 *    resolution - horizontal RTL swaps Left/Right only, inverted flips the
 *    whole axis, both compose (rtl + inverted = ltr math); and pointer
 *    capture on the root - pointerdown jumps the NEAREST thumb (ties to
 *    the later index, so stacked thumbs stay separable), the track
 *    box is read ONCE at pointerdown (no per-frame layout), pointermove
 *    projects the value ABSOLUTELY from the pointer position (overshoot
 *    past a neighbor clamps, never swaps), pointerup or pointercancel commits.
 *
 * 3. THE DOM PROJECTION: aria-valuemin/max/now per role=slider thumb - the
 *    range bounds are DYNAMIC (neighbor-clamped, rewritten on every
 *    neighbor move: APG multithumb), the --slider-start/--slider-end
 *    geometry vars consumed by the calc() rules, and one hidden native
 *    input per thumb. poetry:slider:change fires per mutation; commit
 *    (pointerup / each keydown) syncs the
 *    hidden inputs + dispatches native input/change so Rails listeners get
 *    one event per gesture, not per frame. Each thumb's aria-valuetext is
 *    rewritten with its value from the valueText format; with no format
 *    (none given, or a server-side formatter that cannot travel) the
 *    server's words stay while the thumb stands where they were written
 *    for, and once it moves the thumb says its bare number. The readout
 *    (the output target) carries the same words, a range as low-high
 *    with an en dash.
 *
 * A thumb kept inside the track (thumbAlignment edge) has its centre
 * travel the track less one thumb, so the pointer is read over that span:
 * the thumb stays under the pointer at the ends as in the middle.
 *
 * Under a Turbo morph the thumbs are one choice: the person's while it
 * differs from the one the server rendered last, the server's otherwise,
 * and a form reset gives the server's last. A hidden input has no
 * default to compare with, so the served Value holds the server's while
 * another stands in its place. Neither sends an event.
 */
export default class SliderController extends Controller {
  // The events this controller dispatches (manifest surface;
  // events_declaration.test.js enforces the list stays honest).
  static events = ["poetry:slider:change", "poetry:slider:commit"]

  static values = {
    // The lowest value of the track.
    min: { type: Number, default: 0 },
    // The highest value of the track.
    max: { type: Number, default: 100 },
    // The amount an arrow key changes a thumb by.
    step: { type: Number, default: 1 },
    // The thumb values, one per thumb, in order.
    value: { type: Array, default: [] },
    // What the server rendered last, while the value is a person's; written
    // by the controller, never by the server.
    served: Array,
    // The least number of steps two thumbs keep between them.
    minStepsBetweenThumbs: { type: Number, default: 0 },
    // horizontal runs the track left to right; vertical runs it bottom to top.
    orientation: { type: String, default: "horizontal" },
    // Whether the track runs in the opposite direction.
    inverted: { type: Boolean, default: false },
    // center seats a thumb's centre on its value; edge keeps the thumb inside
    // the track, its centre travelling the track less one thumb.
    thumbAlignment: { type: String, default: "center" },
    // The words a thumb's value is put in, %{value} standing for the number
    // (aria-valuetext and the readout); empty keeps the server's words only
    // while the thumb stands where they were written for.
    valueText: { type: String, default: "" }
  }

  static targets = ["track", "range", "thumb", "input", "output"]

  #values = []
  #connected = false
  #dragIndex = null
  #trackRect = null
  #thumbSize = 0
  #gestureChanged = false
  #serverTexts = null

  /**
   * Adopts the value (the Value, else the server-rendered aria-valuenow),
   * keeps the server's words for each thumb, projects, and primes the
   * hidden inputs silently.
   */
  connect() {
    this.#values = this.valueValue.length > 0
      ? this.valueValue.map(Number)
      : this.#serverValues()
    this.#serverTexts ??= this.#writtenTexts()
    if (this.#takeBrought()) this.#values = this.valueValue.map(Number)

    this.#project()
    this.#syncInputs({ dispatch: false })
    this.#connected = true

    useMorphChoice(this, { choose: (served) => this.#chosenAfter(served), settle: () => this.#settle() })
    useFormReset(this, this.element.closest("form"), () => {
      if (!this.hasServedValue) return

      this.valueValue = this.servedValue
      this.element.removeAttribute(this.#attribute("served"))
      this.#restore()
    })
  }

  /** Ends any in-flight gesture without committing and unwires the listeners. */
  disconnect() {
    this.#connected = false
    this.#endGesture({ commit: false })
    teardown(this)
  }

  /**
   * Stimulus value callback - controllable state: a host (outlet / Turbo
   * Stream) may own the value.
   *
   * @param {number[]} value
   * @param {number[]} previous
   */
  valueValueChanged(value, previous) {
    if (!this.#connected || this.#same(value) || morphUnderway(this)) return

    this.#hold(previous)
    this.#restore()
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
   * Holds the server's value the first time another takes its place.
   *
   * @param {number[]} served
   */
  #hold(served) {
    if (!this.hasServedValue) this.servedValue = served
  }

  /**
   * The value and served attributes the root ends a morph with. The
   * person's thumbs stay while they differ from the server's last and
   * the new render has as many.
   *
   * @param {Element} served - the slider the server renders now
   * @returns {Record<string, string | null>}
   */
  #chosenAfter(served) {
    const said = this.#saidBy(served)
    const last = this.hasServedValue ? this.servedValue : this.valueValue
    // What a person set is brought to the slider that is theirs.
    const kept = !isChoiceMoving(this.element) && !this.#same(last) && said.length === this.#values.length

    return {
      [this.#attribute("value")]: JSON.stringify(kept ? this.#values : said),
      [this.#attribute("served")]: kept ? JSON.stringify(said) : null
    }
  }

  /**
   * Takes the thumbs a morph has brought from the element that was this
   * slider before, beside the server's.
   *
   * @returns {boolean} false when nothing was brought, or as many thumbs
   *   are no longer there
   */
  #takeBrought() {
    const brought = typedInto(this.element)
    const said = this.valueValue.length > 0 ? this.valueValue : this.#serverValues()

    if (brought?.length !== said.length) return false

    this.servedValue = said
    this.valueValue = brought.map((value) => Math.min(Math.max(value, this.minValue), this.maxValue))
    return true
  }

  /**
   * The values a rendered slider says: its Value, else its thumbs'.
   *
   * @param {Element} served
   * @returns {number[]}
   */
  #saidBy(served) {
    const given = JSON.parse(served.getAttribute(this.#attribute("value")) ?? "[]")
    const thumbs = served.querySelectorAll(`[data-${this.identifier}-target~="thumb"]`)

    return given.length > 0 ? given.map(Number) : this.#readThumbs([...thumbs])
  }

  /**
   * The words on the thumbs are the server's again once a morph has
   * passed. A person's value is held to the bounds it may have moved.
   */
  #settle() {
    this.#serverTexts = this.#writtenTexts()
    if (!this.#takeBrought() && this.hasServedValue) {
      this.valueValue = this.valueValue.map((value) => Math.min(Math.max(value, this.minValue), this.maxValue))
    }
    this.#restore()
  }

  /** Draws the Value and gives it to the inputs, with no event. */
  #restore() {
    this.#values = this.valueValue.map(Number)
    this.#project()
    // A drag under way gives the inputs its value, with their events, as
    // it ends.
    if (this.#dragIndex === null) this.#syncInputs({ dispatch: false })
  }

  // --- the keyboard path (action: keydown->...#keydown on each thumb) ---

  /**
   * Each thumb's keydown action: the APG map (arrows step, Shift/Page =
   * large step, Home/End to the thumb's EFFECTIVE bounds) under the
   * orientation x RTL x inverted resolution; every keyboard change
   * commits.
   *
   * @param {KeyboardEvent} event
   */
  keydown(event) {
    if (this.#disabled()) return

    const index = this.thumbTargets.indexOf(event.currentTarget)

    if (index === -1) return

    const candidate = this.#candidateFor(event, index)

    if (candidate === null) return

    event.preventDefault() // handled keys must not scroll the page

    const changed = this.#update(index, candidate)

    if (changed) this.#commit() // keyboard commits per keydown, contractual
  }

  // The APG map with the orientation x RTL x inverted resolution.
  #candidateFor(event, index) {
    switch (event.key) {
      case "Home":
        return this.#lowerBound(index)
      case "End":
        return this.#upperBound(index)
      case "ArrowRight":
      case "ArrowLeft":
      case "ArrowUp":
      case "ArrowDown":
      case "PageUp":
      case "PageDown": {
        let sign = (event.key === "ArrowRight" || event.key === "ArrowUp" || event.key === "PageUp") ? 1 : -1

        // Horizontal RTL swaps ONLY the Left/Right pair.
        const horizontalPair = event.key === "ArrowRight" || event.key === "ArrowLeft"

        if (horizontalPair && this.orientationValue === "horizontal" && directionOf(this.element) === "rtl") {
          sign = -sign
        }

        // inverted flips the whole axis (increment keys decrement);
        // composed with the RTL swap above, rtl + inverted cancels.
        if (this.invertedValue) sign = -sign

        const page = event.key === "PageUp" || event.key === "PageDown"
        const multiplier = (page || event.shiftKey) ? LARGE_STEP_MULTIPLIER : 1

        return this.#values[index] + sign * this.stepValue * multiplier
      }
      default:
        return null
    }
  }

  // --- the pointer path (action: pointerdown->...#pointerdown on the root) ---

  /**
   * The root's pointerdown action: jumps the NEAREST thumb to the pointer
   * (ties to the later index), reads the track box once, and starts the
   * window-level drag; pointerup or pointercancel commits.
   *
   * @param {PointerEvent} event
   */
  pointerdown(event) {
    if (this.#disabled() || this.thumbTargets.length === 0) return

    // The track box (and, for edge alignment, the thumb's size) is read
    // ONCE per gesture - no per-frame layout.
    this.#trackRect = this.trackTarget.getBoundingClientRect()
    this.#thumbSize = this.#measureThumb()

    const candidate = this.#valueAtPointer(event)
    const index = this.#nearestThumb(candidate)

    this.#dragIndex = index
    this.#gestureChanged = false
    this.element.setAttribute("data-dragging", "")
    this.thumbTargets[index].setAttribute("data-dragging", "")
    this.thumbTargets[index].focus() // drags announce on the focused thumb

    if (typeof this.element.setPointerCapture === "function" && event.pointerId !== undefined) {
      // NotFoundError when the pointer is already gone (fast-tap touch race:
      // pointerup can beat the pointerdown action) - capture is an
      // enhancement, the window listeners below carry the drag without it.
      try { this.element.setPointerCapture(event.pointerId) } catch { /* stale pointerId */ }
    }

    window.addEventListener("pointermove", this.#onPointermove)
    window.addEventListener("pointerup", this.#onPointerup)
    window.addEventListener("pointercancel", this.#onPointerup)

    event.preventDefault()

    if (this.#update(index, candidate)) this.#gestureChanged = true
  }

  #onPointermove = (event) => {
    if (this.#dragIndex === null) return

    // Absolute projection each frame (no delta accumulation): overshooting
    // a neighbor clamps at the gap and never swaps thumbs.
    if (this.#update(this.#dragIndex, this.#valueAtPointer(event))) this.#gestureChanged = true
  }

  // A cancelled pointer (an OS gesture, a lost touch) ends the drag the
  // same way a release does: without it the window listeners outlive the
  // gesture and the thumb follows the next pointer anywhere on the page.
  #onPointerup = () => {
    this.#endGesture({ commit: true })
  }

  #endGesture({ commit }) {
    window.removeEventListener("pointermove", this.#onPointermove)
    window.removeEventListener("pointerup", this.#onPointerup)
    window.removeEventListener("pointercancel", this.#onPointerup)

    if (this.#dragIndex === null) return

    this.element.removeAttribute("data-dragging")
    this.thumbTargets[this.#dragIndex]?.removeAttribute("data-dragging")

    const changed = this.#gestureChanged

    this.#dragIndex = null
    this.#trackRect = null
    this.#gestureChanged = false

    if (commit && changed) this.#commit()
  }

  // Value at the pointer position: axis + direction + inversion aware. A
  // thumb kept inside the track travels the track less one thumb, so the
  // pointer is read over that span, half a thumb in from either end.
  #valueAtPointer(event) {
    const rect = this.#trackRect ?? this.trackTarget.getBoundingClientRect()
    const inset = this.#thumbSize / 2
    let ratio

    if (this.orientationValue === "vertical") {
      // Vertical grows BOTTOM-up (APG); direction-neutral.
      const span = rect.height - 2 * inset
      ratio = span > 0 ? (rect.bottom - inset - event.clientY) / span : 0
    } else {
      const span = rect.width - 2 * inset
      ratio = span > 0 ? (event.clientX - rect.left - inset) / span : 0
      if (directionOf(this.element) === "rtl") ratio = 1 - ratio
    }

    if (this.invertedValue) ratio = 1 - ratio

    ratio = Math.min(Math.max(ratio, 0), 1)

    return this.minValue + ratio * (this.maxValue - this.minValue)
  }

  // Nearest thumb; ties resolve to the LATER index (contractual - two
  // thumbs stacked at min can both be picked up).
  #nearestThumb(value) {
    let nearest = 0

    for (let index = 1; index < this.#values.length; index++) {
      if (Math.abs(this.#values[index] - value) <= Math.abs(this.#values[nearest] - value)) nearest = index
    }

    return nearest
  }

  // --- the programmatic controllable-state surface ---

  /**
   * The programmatic controllable-state surface: must keep the thumb
   * count; changes commit.
   *
   * @param {number | number[]} value
   */
  setValue(value) {
    const values = (Array.isArray(value) ? value : [value]).map(Number)

    if (values.length !== this.#values.length) {
      console.warn("poetry--core--slider: setValue must keep the thumb count")
      return
    }

    let changed = false

    for (let index = 0; index < values.length; index++) {
      if (this.#update(index, values[index])) changed = true
    }

    if (changed) this.#commit()
  }

  // --- the pure math core ---

  // snap -> clamp [min, max] -> clamp against neighbors +- the min gap.
  #update(index, candidate) {
    const next = this.#clampToBounds(index, this.#snap(candidate))

    if (next === this.#values[index]) return false

    this.#values[index] = next
    this.#project()
    this.dispatch("change", { prefix: "poetry:slider", detail: { value: [...this.#values], index } })

    return true
  }

  // Snap to the step grid anchored at min, with decimal-precision
  // rounding: count the step's decimals, round to
  // that precision - floating-point accumulation never reaches the DOM.
  #snap(value) {
    const steps = Math.round((value - this.minValue) / this.stepValue)

    return this.#round(this.minValue + steps * this.stepValue)
  }

  #round(value) {
    return Number(value.toFixed(this.#precision()))
  }

  #precision() {
    return Math.max(this.#decimals(this.stepValue), this.#decimals(this.minValue))
  }

  #decimals(value) {
    const text = String(value)
    const point = text.indexOf(".")

    return point === -1 ? 0 : text.length - point - 1
  }

  #clampToBounds(index, value) {
    return Math.min(Math.max(value, this.#lowerBound(index)), this.#upperBound(index))
  }

  // The thumb's EFFECTIVE bounds (APG multithumb: the high thumb's min is
  // the low thumb's value + the gap).
  #lowerBound(index) {
    if (index === 0) return this.minValue

    return this.#round(this.#values[index - 1] + this.#gap())
  }

  #upperBound(index) {
    if (index === this.#values.length - 1) return this.maxValue

    return this.#round(this.#values[index + 1] - this.#gap())
  }

  #gap() {
    return this.minStepsBetweenThumbsValue * this.stepValue
  }

  // --- the DOM projection ---

  // aria-value* per thumb (range bounds neighbor-clamped, rewritten on
  // EVERY move - the cross-thumb rewrite AT depends on), the words each
  // thumb says and the readout, + the geometry vars.
  #project() {
    this.thumbTargets.forEach((thumb, index) => {
      if (index >= this.#values.length) return

      thumb.setAttribute("aria-valuemin", String(this.#lowerBound(index)))
      thumb.setAttribute("aria-valuemax", String(this.#upperBound(index)))
      thumb.setAttribute("aria-valuenow", String(this.#values[index]))

      const text = this.#textFor(index)

      if (text === null) thumb.removeAttribute("aria-valuetext")
      else thumb.setAttribute("aria-valuetext", text)
    })

    if (this.hasOutputTarget) this.outputTarget.textContent = this.#readout()

    const start = this.#values.length > 1 ? this.#percent(this.#values[0]) : 0
    const end = this.#percent(this.#values[this.#values.length - 1])

    this.element.style.setProperty("--slider-start", `${start}%`)
    this.element.style.setProperty("--slider-end", `${end}%`)

    // Middle thumbs (N-thumb sliders) position via their own anchor var.
    const anchors = this.element.querySelectorAll('[data-slot="slider-anchor"]')
    this.#values.forEach((value, index) => {
      if (index === 0 || index === this.#values.length - 1) return

      anchors[index]?.style.setProperty("--slider-mid", `${this.#percent(value)}%`)
    })
  }

  #percent(value) {
    const span = this.maxValue - this.minValue

    return span > 0 ? ((value - this.minValue) / span) * 100 : 0
  }

  /**
   * The words a thumb's value is put in: the format with the number where
   * %{value} stands; with no format, the server's words while the thumb
   * still stands where they were written for; otherwise null, and the
   * thumb says its bare number.
   *
   * @param {number} index - the thumb's index
   * @returns {string | null}
   */
  #textFor(index) {
    const value = this.#values[index]

    if (this.valueTextValue) return this.valueTextValue.split("%{value}").join(String(value))

    const written = this.#serverTexts[index]

    return written && written.value === value ? written.text : null
  }

  /**
   * The readout's text: each thumb's words (or its number), two joined by
   * an en dash as a range reads, more by commas.
   *
   * @returns {string}
   */
  #readout() {
    const texts = this.#values.map((value, index) => this.#textFor(index) ?? String(value))

    return texts.length === 2 ? texts.join("–") : texts.join(", ")
  }

  /**
   * The words the server wrote on each thumb and the value they were
   * written for (null where it wrote none).
   *
   * @returns {Array<{value: number, text: string} | null>}
   */
  #writtenTexts() {
    return this.thumbTargets.map((thumb) => {
      const text = thumb.getAttribute("aria-valuetext")
      const value = Number(thumb.getAttribute("aria-valuenow"))

      return text === null || Number.isNaN(value) ? null : { value, text }
    })
  }

  /**
   * The thumb's size along the track for a thumb kept inside it (edge
   * alignment), else 0: a centred thumb's centre travels the whole track.
   *
   * @returns {number}
   */
  #measureThumb() {
    if (this.thumbAlignmentValue !== "edge" || this.thumbTargets.length === 0) return 0

    const box = this.thumbTargets[0].getBoundingClientRect()

    return this.orientationValue === "vertical" ? box.height : box.width
  }

  // Commit (once per gesture / per keydown): hidden inputs sync + native
  // input/change dispatch + the commit event; the Value mirrors for the
  // controllable-state surface.
  #commit() {
    this.#syncInputs({ dispatch: true })
    this.#hold(this.valueValue)
    this.valueValue = [...this.#values] // #same() guards the changed callback
    this.dispatch("commit", { prefix: "poetry:slider", detail: { value: [...this.#values] } })
  }

  #syncInputs({ dispatch }) {
    this.inputTargets.forEach((input, index) => {
      if (index >= this.#values.length) return

      const next = String(this.#values[index])

      if (input.value === next) return

      input.value = next

      if (dispatch) {
        input.dispatchEvent(new Event("input", { bubbles: true }))
        input.dispatchEvent(new Event("change", { bubbles: true }))
      }
    })
  }

  // Server-rendered fallback: thumbs carry aria-valuenow; else one thumb at min.
  #serverValues() {
    return this.#readThumbs(this.thumbTargets)
  }

  /**
   * The values these thumbs say, or one thumb at the lowest when none says any.
   * @param {Element[]} thumbs the thumbs, in order
   * @returns {number[]} their values
   */
  #readThumbs(thumbs) {
    const values = thumbs
      .map((thumb) => Number(thumb.getAttribute("aria-valuenow")))
      .filter((value) => !Number.isNaN(value))

    return values.length > 0 ? values : [this.minValue]
  }

  #same(values) {
    return values.length === this.#values.length &&
      values.every((value, index) => Number(value) === this.#values[index])
  }

  #disabled() {
    return this.element.hasAttribute("data-disabled")
  }
}
