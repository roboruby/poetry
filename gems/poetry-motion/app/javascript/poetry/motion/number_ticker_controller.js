import { Controller } from "@hotwired/stimulus"
import { teardown, scopeOf } from "@poetry/controllers/helpers/scope"
import { useInView } from "@poetry/controllers/behaviors/in_view"
import { loadEngine } from "@poetry/motion/load_engine"
import { prefersReducedMotion, entranceAllowed, spring, track, release } from "@poetry/motion/policy"

/**
 * Number ticker: counts up to a number the server already rendered. The
 * visible digits are aria-hidden; a screen reader reads the final number
 * beside them. The count springs from `from` to `value`, formatted with
 * Intl.NumberFormat, and the server's own text comes back when it lands,
 * at teardown and before Turbo caches the page. When the value changes
 * later, by a Turbo morph or by a script that sets it, the digits spring
 * from the number they show to the new one, keeping their speed when they
 * are still on the way. It counts up once: an element that is moved about
 * the page, by a morph or a script, goes on from the number it showed, and
 * does not start again. Reduced motion, a cache preview and a restore visit
 * show the final number at once.
 */
export default class NumberTickerController extends Controller {
  static targets = ["display", "reader"]

  static values = {
    // The final number, already rendered by the server.
    value: Number,
    // Where the count starts.
    from: { type: Number, default: 0 },
    // The locale for Intl.NumberFormat; the page's when blank.
    locale: String,
    // Intl.NumberFormat options, as the server formatted the final number.
    format: Object,
    // The spring the count follows: a token, or "stiffness damping mass".
    spring: { type: String, default: "gentle" },
    // When the count starts: "load" or "in_view".
    trigger: { type: String, default: "in_view" },
    // Milliseconds to wait before counting.
    delay: { type: Number, default: 0 },
    // false renders the final number with no count.
    animate: { type: Boolean, default: true }
  }

  // The number shown when the element left the page, and its speed: an
  // element that is moved connects again. Null until the count has begun.
  #left = null

  /**
   * Starts the effect for this connect, or goes on with it.
   *
   * @returns {void}
   */
  connect() {
    if (!this.hasDisplayTarget) return

    this.final = this.displayTarget.textContent
    this.shown = this.valueValue
    this.speed = 0
    this.run = 0
    this.waiting = false
    this.ready = true
    scopeOf(this).defer(() => {
      this.ready = false
      if (!this.waiting) this.#left = { shown: this.shown, speed: this.speed }
      this.#land()
    })
    if (!this.animateValue || prefersReducedMotion() || !entranceAllowed()) return

    if (this.#left) {
      Object.assign(this, this.#left)
      if (this.shown === this.valueValue && this.speed === 0) return

      this.displayTarget.textContent = this.#formatter().format(this.shown)
      this.#count()
      return
    }

    this.waiting = true
    const start = () => {
      this.waiting = false
      this.shown = this.fromValue
      this.#count(this.delayValue)
    }
    if (this.triggerValue === "load") start()
    else useInView(this, this.element, (inView) => { if (inView) start() }, { once: true })
  }

  /**
   * Undoes everything this connect started, leaving the finished state.
   *
   * @returns {void}
   */
  disconnect() {
    teardown(this)
  }

  /**
   * Springs the digits from the number they show to the new value. The
   * first call comes before every connect and is not a change; one that
   * comes while the count waits to be seen only changes where it will end.
   *
   * @returns {void}
   */
  valueValueChanged() {
    if (!this.ready) return

    this.#retitle()
    if (this.waiting || !this.animateValue || prefersReducedMotion()) return this.#land()

    // A morph has already written the new number: the one it springs from
    // stands until the engine is here.
    if (this.hasDisplayTarget) this.displayTarget.textContent = this.#formatter().format(this.shown)
    this.#count()
  }

  /**
   * The finished text for the value now. A morph has already written the
   * server's own into the screen reader's copy; a change made on the page
   * has not, so it is formatted here and the copy follows it.
   *
   * @returns {void}
   */
  #retitle() {
    const reader = this.hasReaderTarget ? this.readerTarget : null
    const served = reader && reader.textContent !== this.final
    this.final = served ? reader.textContent : this.#formatter().format(this.valueValue)
    if (reader && !served) reader.textContent = this.final
  }

  /**
   * Ends any count and shows the finished text.
   *
   * @returns {void}
   */
  #land() {
    this.run += 1
    if (this.animation) release(this.animation)
    this.animation = null
    this.speed = 0
    this.shown = this.valueValue
    if (this.hasDisplayTarget) this.displayTarget.textContent = this.final
  }

  /**
   * The number format the digits count in: a whole number counts in whole
   * numbers unless the format says otherwise.
   *
   * @returns {Intl.NumberFormat}
   */
  #formatter() {
    const digits = Number.isInteger(this.valueValue) ? { maximumFractionDigits: 0 } : {}
    return new Intl.NumberFormat(this.localeValue || undefined, { ...digits, ...this.formatValue })
  }

  /**
   * Springs the visible digits from the number they show to the value, at
   * the speed they are moving.
   *
   * @param {number} [delay] milliseconds to wait first
   * @returns {Promise<void>}
   */
  async #count(delay = 0) {
    if (this.shown === this.valueValue && this.speed === 0) return this.#land()

    const run = ++this.run
    let engine
    try {
      engine = await loadEngine()
    } catch (error) {
      console.warn("poetry--motion--number-ticker: the engine did not load, so the number shows without counting", error)
      if (run === this.run) this.#land()
      return
    }
    if (run !== this.run) return

    const previous = this.animation
    const formatter = this.#formatter()
    let last = performance.now()
    const animation = track(engine.animate(this.shown, this.valueValue, {
      ...spring(this.springValue),
      velocity: this.speed,
      delay: delay / 1000,
      onUpdate: (latest) => {
        const now = performance.now()
        if (now > last) this.speed = ((latest - this.shown) * 1000) / (now - last)
        last = now
        this.shown = latest
        this.displayTarget.textContent = formatter.format(latest)
      }
    }), { finish: () => { if (run === this.run) this.#land() } })
    this.animation = animation
    previous?.stop()
  }
}
