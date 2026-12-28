import { Controller } from "@hotwired/stimulus"
import { chartAdapter } from "@poetry/charts/adapter_registry"
import { prefersReducedMotion, watchReducedMotion } from "@poetry/charts/motion/reduced"

/**
 * The adapter mount: reads the FROZEN chart-spec v1 the
 * server embedded, hands it to the registered engine adapter, and owns
 * the lifecycle - render on connect, destroy on disconnect (Turbo-safe),
 * themeChanged on dark-mode flips, motionChanged when the page or the
 * system changes its mind about motion. The helpers close the canvas gap:
 * resolveColor turns var(--color-key)/var(--chart-N) into concrete
 * values at paint time (CSS variables cannot reach a canvas), and
 * prefersReducedMotion says whether the engine may animate (no stylesheet
 * can still a canvas).
 *
 * The server renders the mount empty, so a Turbo morph would take away
 * what the engine drew in it: the mount keeps that, and the attributes
 * the engine gave it, and a spec the server changed is drawn anew.
 */
export default class ChartAdapterController extends Controller {
  // The events this controller dispatches (manifest surface;
  // events_declaration.test.js enforces the list stays honest).
  static events = ["poetry--charts--adapter:rendered"]

  static targets = ["mount", "spec"]
  static values = {
    // The registered engine adapter that renders the embedded spec.
    engine: String
  }

  /**
   * Mounts the declared engine: parses the embedded spec, validates the
   * adapter and its type support (console errors, never throws - a
   * chart must not take the page down), renders, and arms the dark-mode
   * and motion observers.
   */
  connect() {
    this.element.addEventListener("turbo:before-morph-element", this.#keepDrawing)
    this.element.addEventListener("turbo:before-morph-attribute", this.#keepAttribute)
    this.element.addEventListener("turbo:morph-element", this.#redraw)
    this.#mount()
  }

  /** Draws the spec the page holds with the engine it names, if it can. */
  #mount() {
    this.engine = this.engineValue

    const adapter = chartAdapter(this.engine)
    if (!adapter) {
      console.error(`poetry-charts: no adapter registered for engine ${JSON.stringify(this.engineValue)} - ` +
        "register one with registerChartAdapter(name, adapter) before charts connect")
      return
    }

    this.adapter = adapter
    this.source = this.specTarget.textContent
    this.spec = JSON.parse(this.source)

    if (adapter.supports && !adapter.supports.includes(this.spec.type)) {
      console.error(`poetry-charts: the ${this.engineValue} adapter does not support ${this.spec.type} charts ` +
        `(supports: ${adapter.supports.join(", ")})`)
      return
    }

    this.instance = adapter.render(this.mountTarget, this.spec, this.#helpers())
    this.#observeTheme()
    this.#observeMotion()
    this.dispatch("rendered", { detail: { engine: this.engineValue, degradations: adapter.degradations ?? [] } })
  }

  /** Lets go of the morph and destroys what is drawn. */
  disconnect() {
    this.element.removeEventListener("turbo:before-morph-element", this.#keepDrawing)
    this.element.removeEventListener("turbo:before-morph-attribute", this.#keepAttribute)
    this.element.removeEventListener("turbo:morph-element", this.#redraw)
    this.#unmount()
  }

  /** Destroys what is drawn and stops the theme and motion observers. */
  #unmount() {
    this.observer?.disconnect()
    this.unwatchMotion?.()
    if (this.instance != null) this.adapter?.destroy(this.instance, this.mountTarget)
    this.instance = null
  }

  /**
   * Keeps what the engine drew: a morph asks about each element it is
   * about to remove, and names no new one for it.
   *
   * @param {CustomEvent} event - turbo:before-morph-element
   */
  #keepDrawing = (event) => {
    if (this.instance == null || event.detail?.newElement || !this.hasMountTarget) return
    if (event.target.parentElement === this.mountTarget) event.preventDefault()
  }

  /**
   * Keeps an attribute of the mount that the server never rendered, which
   * is the engine's; the server's own follow it.
   *
   * @param {CustomEvent} event - turbo:before-morph-attribute
   */
  #keepAttribute = (event) => {
    if (this.instance == null || !this.hasMountTarget || event.target !== this.mountTarget) return
    if (event.detail?.mutationType === "remove") event.preventDefault()
  }

  /**
   * Draws again once a morph has brought another spec or engine.
   *
   * @param {CustomEvent} event - turbo:morph-element, acted on when it is
   *   the frame's own
   */
  #redraw = (event) => {
    if (event.target !== this.element || !this.hasMountTarget || !this.hasSpecTarget) return
    if (this.specTarget.textContent === this.source && this.engineValue === this.engine) return

    this.#unmount()
    this.#mount()
  }

  // Dark-mode flips re-enter the adapter (canvas engines must repaint -
  // resolved colors are frozen pixels, unlike our SVG's live CSS vars).
  #observeTheme() {
    if (typeof this.adapter.themeChanged !== "function") return

    this.observer = new MutationObserver(() => {
      this.instance = this.adapter.themeChanged(this.instance, this.spec, this.#helpers()) ?? this.instance
    })
    this.observer.observe(document.documentElement, { attributes: true, attributeFilter: ["class"] })
  }

  /**
   * Watches the motion setting for an engine that has to be told: it asks
   * the helpers whether it may animate as it renders, and motionChanged,
   * where the adapter has one, is called when the answer changes.
   *
   * @returns {void}
   */
  #observeMotion() {
    if (typeof this.adapter.motionChanged !== "function") return

    this.unwatchMotion = watchReducedMotion(() => {
      this.instance = this.adapter.motionChanged(this.instance, this.spec, this.#helpers()) ?? this.instance
    })
  }

  #helpers() {
    const scope = this.element.closest("[data-chart]") ?? this.element
    return {
      // var(--color-desktop) / var(--chart-1) / #hex -> a concrete color.
      resolveColor: (color) => {
        const match = /^var\((--[\w-]+)\)$/.exec(color ?? "")
        if (!match) return color
        return getComputedStyle(scope).getPropertyValue(match[1]).trim() || color
      },
      // data-motion on <html>, then the system's preference, as of now.
      prefersReducedMotion,
    }
  }
}
