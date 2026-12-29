import { Controller } from "@hotwired/stimulus"
import { useMorphSettle } from "@poetry/controllers/behaviors/morph_settle"
import { teardown } from "@poetry/controllers/helpers/scope"

/**
 * Scroll-spy: marks the
 * nav link whose section is currently active while the page scrolls - the
 * docs-TOC pattern. Put the controller on the nav; every link target's
 * href="#id" names its section:
 *
 *   <nav data-controller="poetry--core--scroll-spy">
 *     <a href="#usage" data-poetry--core--scroll-spy-target="link">Usage</a>
 *
 * The active section is the LAST one whose top sits above the offset line
 * (a closest-heading reduce); its link gains data-active and a
 * poetry--core--scroll-spy:changed event carries the id. rAF-coalesced
 * passive scroll + resize listeners. The links and their sections are
 * looked up at each turn, so one a stream adds later counts from the next
 * scroll on; call refresh() to have it at once.
 */
export default class extends Controller {
  static targets = ["link"]
  static values = {
    // Viewport y (px) a section must cross to count as active.
    offset: { type: Number, default: 96 }
  }

  static events = ["poetry--core--scroll-spy:changed"]

  #onScroll = null
  #frame = null
  #activeId = null

  /** Marks the active link and wires the rAF-coalesced passive scroll/resize listeners. */
  connect() {
    this.refresh()
    this.#onScroll = () => {
      if (this.#frame !== null) return

      this.#frame = requestAnimationFrame(() => {
        this.#frame = null
        this.#update()
      })
    }
    window.addEventListener("scroll", this.#onScroll, { passive: true })
    window.addEventListener("resize", this.#onScroll, { passive: true })
    useMorphSettle(this, () => {
      this.refresh()
      this.#mark()
    })
  }

  /** Unwires the listeners and cancels any pending frame. */
  disconnect() {
    teardown(this)
    window.removeEventListener("scroll", this.#onScroll)
    window.removeEventListener("resize", this.#onScroll)
    this.#onScroll = null
    if (this.#frame !== null) cancelAnimationFrame(this.#frame)
    this.#frame = null
  }

  /** Counts a link the server added, and marks it if its section is the active one. */
  linkTargetConnected() {
    if (this.#onScroll === null) return

    this.refresh()
    this.#mark()
  }

  /**
   * Finds the active section again, at once (content changed, Turbo
   * morph, tab switch).
   */
  refresh() {
    this.#update()
  }

  /**
   * The links whose hash names a section on the page, each with it.
   *
   * @returns {Array<{link: Element, section: Element}>}
   */
  #sections() {
    return this.linkTargets
      .map((link) => {
        const hash = link.getAttribute("href") || ""
        const id = hash.startsWith("#") ? hash.slice(1) : null
        return id ? { link, section: document.getElementById(id) } : null
      })
      .filter((entry) => entry && entry.section)
  }

  /** Marks the active section's link, and no other. */
  #mark() {
    const active = this.#sections().filter((entry) => entry.section.id === this.#activeId).at(-1)

    this.linkTargets.forEach((link) => link.toggleAttribute("data-active", link === active?.link))
  }

  #update() {
    let active = null
    for (const entry of this.#sections()) {
      if (entry.section.getBoundingClientRect().top <= this.offsetValue) active = entry
    }

    const id = active ? active.section.id : null
    if (id === this.#activeId) return

    this.#activeId = id
    this.#mark()
    this.dispatch("changed", { detail: { id } })
  }
}
