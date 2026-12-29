import { Controller } from "@hotwired/stimulus"
import { useMorphSettle } from "@poetry/controllers/behaviors/morph_settle"
import { enterPresence, exitPresence, measurePresence } from "@poetry/controllers/helpers/presence"
import { ownsAttribute } from "@poetry/controllers/helpers/morph_guard"
import { teardown } from "@poetry/controllers/helpers/scope"
import { markState, setState, stateOf } from "@poetry/controllers/helpers/state"

// Safety net (ms) for clearing the data-transitioning window when
// animationend never arrives - reduced motion or a zero-length animation.
// Comfortably longer than the 0.2s accordion keyframe.
const TRANSITION_FALLBACK_MS = 400

// The component-facing event namespace (the poetry:<component> rule).
const EVENT_PREFIX = "poetry:accordion"

/**
 * The accordion open-set machine: single (optionally collapsible)
 * or multiple. Composes with poetry--core--roving-focus (manageTabindex:
 * false - APG keeps every trigger tabbable) attached separately on the
 * same root. Panels ride the presence helper; the measured
 * --accordion-panel-height var feeds the vendored accordion-down/up
 * keyframes.
 *
 * After a Turbo morph each item says whether it is open - what a person
 * opened or closed stays, the rest is the server's - and its trigger and
 * its panel follow it. A single accordion never ends with two open: a
 * person's stays, and the one the server opened beside it is closed.
 */
export default class extends Controller {
  // The events this controller dispatches (manifest surface;
  // events_declaration.test.js enforces the list stays honest).
  static events = ["poetry:accordion:change"]

  static values = {
    // single keeps one item open at a time; multiple lets any number stay open.
    type: { type: String, default: "single" },
    // In single mode, whether the open item can be closed by its own trigger.
    collapsible: { type: Boolean, default: false }
  }

  // panel -> a clear() that ends its data-transitioning window.
  #transitions = new Map()

  /**
   * Each trigger's click action: toggles its item - single mode closes
   * the others first; single non-collapsible keeps the open item open.
   * The change event reports the open values.
   *
   * @param {MouseEvent} event
   */
  toggle(event) {
    const item = event.currentTarget.closest('[data-slot="accordion-item"]')
    if (!item) return

    if (stateOf(item) === "open") {
      if (this.typeValue === "single" && !this.collapsibleValue) return
      this.#close(item)
    } else {
      if (this.typeValue === "single") this.#openItems().forEach((other) => this.#close(other))
      this.#open(item)
    }
    this.#reflectDisabled()
    this.dispatch("change", { prefix: EVENT_PREFIX, detail: { values: this.#openItems().map((i) => i.dataset.value) } })
  }

  /**
   * Reflects the locked-open trigger (aria-disabled) and adopts
   * data-panel-open onto server-open triggers, now and after a morph.
   */
  connect() {
    this.#reflectDisabled()
    this.#reflectTriggers() // server-open items adopt data-panel-open on connect
    useMorphSettle(this, (heights) => this.#settle(heights), { note: () => this.#movingBy() })
  }

  /**
   * Flushes any in-flight transition window so its timer/listener doesn't
   * outlive the controller (Turbo teardown, or a test between cases).
   */
  disconnect() {
    for (const clear of [...this.#transitions.values()]) clear()
    teardown(this)
  }

  /**
   * Makes every trigger and panel say what its item says once a morph has
   * passed. A panel on its way open or shut goes on, with the height it
   * moves by.
   *
   * @param {Map<Element, string>} heights - the panels on their way
   *   before the morph, each with that height
   */
  #settle(heights) {
    const items = this.#items().filter((item) => this.#owns(item))
    const open = items.filter((item) => stateOf(item) === "open")

    if (this.typeValue === "single" && open.length > 1) {
      const kept = open.find((item) => ownsAttribute(item, "data-open")) ?? open[0]

      for (const item of open) if (item !== kept) markState(item, "closed")
    }

    for (const item of items) {
      const isOpen = stateOf(item) === "open"
      const trigger = this.#triggerOf(item)
      const panel = this.#panelOf(item)

      if (trigger) {
        trigger.setAttribute("aria-expanded", String(isOpen))
        markState(trigger, isOpen ? "panel-open" : "panel-closed")
      }
      if (!panel) continue
      if (this.#transitions.has(panel)) {
        panel.setAttribute("data-transitioning", "")
        if (heights.has(panel)) panel.style.setProperty("--accordion-panel-height", heights.get(panel))
        continue
      }

      markState(panel, isOpen ? "open" : "closed")
      if (panel.hasAttribute("hidden") === isOpen) panel.hidden = !isOpen
    }
    this.#reflectDisabled()
  }

  // Trigger reflection for the server-rendered state (the #open/#close
  // paths carry it during interaction; this seeds it at connect so an
  // already-open item's trigger isn't missing data-panel-open until first
  // toggled).
  #reflectTriggers() {
    this.#items().forEach((item) => {
      const trigger = this.#triggerOf(item)
      if (trigger) setState(trigger, stateOf(item) === "open" ? "panel-open" : "panel-closed")
    })
  }

  #open(item) {
    const panel = this.#panelOf(item)
    const trigger = this.#triggerOf(item)
    setState(item, "open")
    trigger?.setAttribute("aria-expanded", "true")
    if (trigger) setState(trigger, "panel-open") // the trigger wears its panel's state (data-panel-open)
    if (!panel) return
    panel.hidden = false
    measurePresence(panel, { property: "--accordion-panel-height" })
    this.#markTransition(panel)
    enterPresence(panel)
  }

  #close(item) {
    const panel = this.#panelOf(item)
    const trigger = this.#triggerOf(item)
    setState(item, "closed")
    trigger?.setAttribute("aria-expanded", "false")
    if (trigger) setState(trigger, "panel-closed")
    if (!panel) return
    measurePresence(panel, { property: "--accordion-panel-height" })
    this.#markTransition(panel)
    exitPresence(panel, { onRemove: () => { panel.hidden = true } })
  }

  // Single non-collapsible: the open trigger is a no-op - expose that
  // to AT instead of silently ignoring the click (the contract's call).
  #reflectDisabled() {
    const lockOpen = this.typeValue === "single" && !this.collapsibleValue
    this.#items().forEach((item) => {
      const trigger = this.#triggerOf(item)
      if (!trigger) return
      if (lockOpen && stateOf(item) === "open") {
        trigger.setAttribute("aria-disabled", "true")
      } else {
        trigger.removeAttribute("aria-disabled")
      }
    })
  }

  // The resting-keyframe gate (accordion flicker fix): the panel keeps
  // data-open the whole time it's open, so the theme's
  // data-open:animate-accordion-down keyframe would REPLAY every time a
  // display:none -> visible toggle restarts CSS animations (an accordion
  // nested in a Tabs panel is the common case - the expand flickers on every
  // return to the panel). aliases.css stops the keyframe unless
  // data-transitioning is present; this rides it only for the open/close
  // window, cleared on animationend (fallback for reduced-motion / zero-length
  // animations where animationend may not fire).
  #markTransition(panel) {
    this.#transitions.get(panel)?.() // supersede any in-flight window

    panel.setAttribute("data-transitioning", "")

    const clear = () => {
      panel.removeEventListener("animationend", onEnd)
      clearTimeout(timer)
      this.#transitions.delete(panel)
      panel.removeAttribute("data-transitioning")
    }
    const onEnd = (event) => { if (event.target === panel) clear() }
    const timer = setTimeout(clear, TRANSITION_FALLBACK_MS)

    this.#transitions.set(panel, clear)
    panel.addEventListener("animationend", onEnd)
  }

  #items() {
    return [...this.element.querySelectorAll('[data-slot="accordion-item"]')]
  }

  #openItems() {
    return this.#items().filter((item) => stateOf(item) === "open")
  }

  /**
   * The panels on their way open or shut.
   *
   * @returns {Map<Element, string>} each with the height it moves by
   */
  #movingBy() {
    return new Map([...this.#transitions.keys()].map((panel) =>
      [panel, panel.style.getPropertyValue("--accordion-panel-height")]))
  }

  /**
   * Whether an item is this accordion's, and not one's inside a panel.
   *
   * @param {Element} item
   * @returns {boolean}
   */
  #owns(item) {
    return item.closest(`[data-controller~="${this.identifier}"]`) === this.element
  }

  #triggerOf(item) {
    return item.querySelector('[data-slot="accordion-trigger"]')
  }

  #panelOf(item) {
    return item.querySelector('[data-slot="accordion-content"]')
  }
}
