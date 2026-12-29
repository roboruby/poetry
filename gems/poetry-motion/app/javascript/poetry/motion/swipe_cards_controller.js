import { Controller } from "@hotwired/stimulus"
import { useListen } from "@poetry/controllers/behaviors/listen"
import { useMorphSettle, useMorphStyle } from "@poetry/controllers/behaviors/morph_settle"
import { releaseAttributes } from "@poetry/controllers/helpers/morph_guard"
import { teardown, scopeOf } from "@poetry/controllers/helpers/scope"
import { useDrag } from "@poetry/motion/behaviors/drag"
import { useAnimate } from "@poetry/motion/behaviors/animate"
import { prefersReducedMotion } from "@poetry/motion/policy"

/**
 * Swipe cards: a stack whose top card drags sideways. Past the threshold
 * it flies off that way, is hidden, and the stack dispatches
 * poetry--motion--swipe-cards:swipe with { direction, card, index } so the
 * host can record the choice; short of it, the card springs back. The
 * arrow keys on the focused stack and the swipeLeft and swipeRight actions
 * do the same without a pointer. When the last card goes, the stack is
 * marked data-empty and dispatches :empty. Reduced motion still drags and
 * dismisses, without the flight. A card the server adds later, by a
 * stream or a Turbo morph, swipes as the others do, and the card on top
 * stays on top, wherever in the stack the new one stands. Under a morph a
 * card swiped away stays away for as long as the server renders that card.
 */
export default class SwipeCardsController extends Controller {
  static targets = ["card"]

  static events = ["poetry--motion--swipe-cards:swipe", "poetry--motion--swipe-cards:empty"]

  static values = {
    // Pixels of drag that commit a swipe.
    threshold: { type: Number, default: 100 }
  }

  // Each card swiped away, and whether it is hidden yet or still in flight.
  #gone = new Map()
  // The name of each swiped card whose element a morph gave to another.
  #strayed = new Map()
  // Each card's own scope: its drag, undone when the card goes.
  #scopes = new Map()
  // The card on top.
  #current = null

  /**
   * Marks the top card and listens for the arrow keys.
   *
   * @returns {void}
   */
  connect() {
    this.#mark()
    useListen(this, this.element, "turbo:before-morph-element", (event) => this.#morphReaches(event))
    useMorphSettle(this, (name) => this.#settle(name), { note: () => nameOf(this.#current) })
    scopeOf(this).listen(this.element, "keydown", (event) => {
      if (event.key === "ArrowLeft") this.swipeLeft()
      else if (event.key === "ArrowRight") this.swipeRight()
      else return
      event.preventDefault()
    })
  }

  /**
   * Stops listening; the cards keep what was swiped.
   *
   * @returns {void}
   */
  disconnect() {
    teardown(this)
  }

  /**
   * Makes a card swipeable: one of the page's own, or one that came later.
   *
   * @param {HTMLElement} card
   * @returns {void}
   */
  cardTargetConnected(card) {
    const scope = { element: card }

    this.#scopes.set(card, scope)
    useMorphStyle(scope, card, ["--swipe-rotate"])
    useDrag(scope, card, {
      axis: "x",
      onMove: ({ x }) => card.style.setProperty("--swipe-rotate", `${x / 20}deg`),
      onEnd: ({ x }) => {
        if (Math.abs(x) < this.thresholdValue) {
          card.style.removeProperty("--swipe-rotate")
          return false
        }
        this.#dismiss(card, x > 0 ? "right" : "left", x)
        return true
      }
    })
    this.#reflect()
  }

  /**
   * Lets go of a card that left; the next one is on top if it was.
   *
   * @param {HTMLElement} card
   * @returns {void}
   */
  cardTargetDisconnected(card) {
    teardown(this.#scopes.get(card))
    this.#scopes.delete(card)
    if (this.element.contains(card)) return

    this.#gone.delete(card)
    this.#reflect()
  }

  /**
   * Swipes the top card to the left.
   *
   * @returns {void}
   */
  swipeLeft() {
    const card = this.#top()
    if (card) this.#dismiss(card, "left", 0)
  }

  /**
   * Swipes the top card to the right.
   *
   * @returns {void}
   */
  swipeRight() {
    const card = this.#top()
    if (card) this.#dismiss(card, "right", 0)
  }

  /**
   * The card on top: the one that was, until it is dismissed; then the
   * first one left.
   *
   * @returns {HTMLElement|undefined}
   */
  #top() {
    const left = this.cardTargets.filter((card) => !card.hidden && !card.hasAttribute("data-dismissed"))
    return left.includes(this.#current) ? this.#current : left[0]
  }

  // Flies the card off, hides it, and tells the host.
  async #dismiss(card, direction, from) {
    if (card.hasAttribute("data-dismissed")) return
    card.setAttribute("data-dismissed", direction)
    this.#gone.set(card, { direction, hidden: false })
    const index = this.cardTargets.indexOf(card)
    this.dispatch("swipe", { detail: { direction, card, index } })
    if (!prefersReducedMotion()) {
      const away = direction === "right" ? 1 : -1
      await useAnimate(this, card, {
        translate: [`${from}px 0px`, `${away * 120}% 0px`], opacity: [1, 0]
      }, { duration: "normal" }).finished
    }
    card.hidden = true
    if (this.#gone.has(card)) this.#gone.set(card, { direction, hidden: true })
    for (const name of ["--swipe-rotate", "--motion-drag-x", "--motion-drag-y", "translate"]) card.style.removeProperty(name)
    this.#mark()
    if (!this.#top()) {
      this.element.setAttribute("data-empty", "")
      this.dispatch("empty")
    }
  }

  /**
   * Lets go of a swiped card whose element a morph is making another
   * card: one under another id, or under none and with other text.
   *
   * @param {CustomEvent} event - turbo:before-morph-element
   */
  #morphReaches(event) {
    const card = event.target
    const next = event.detail?.newElement
    if (!next || !this.#gone.has(card) || nameOf(card) === nameOf(next)) return

    this.#strayed.set(nameOf(card), this.#gone.get(card))
    this.#gone.delete(card)
    releaseAttributes(card, ["hidden"])
  }

  /**
   * After a morph: the cards swiped away are away, wherever they stand
   * now, the top one is marked, and the stack is empty or it is not.
   * Nobody swiped, so nothing is told.
   *
   * @param {string|null} name - the name of the card on top before it
   */
  #settle(name) {
    const named = (wanted) => this.cardTargets.find((card) => !this.#gone.has(card) && nameOf(card) === wanted)

    for (const [swiped, state] of this.#strayed) {
      const card = named(swiped)
      if (card) this.#gone.set(card, state)
    }
    this.#strayed.clear()
    for (const [card, { direction, hidden }] of this.#gone) {
      if (!this.element.contains(card)) {
        this.#gone.delete(card)
        continue
      }
      card.setAttribute("data-dismissed", direction)
      if (hidden) card.hidden = true
    }
    if (nameOf(this.#current) !== name) this.#current = named(name) ?? this.#current
    this.#reflect()
  }

  /** Marks the top card, and says whether the stack is empty. */
  #reflect() {
    this.#mark()
    this.element.toggleAttribute("data-empty", !this.#current)
  }

  /** Marks the card on top, the one that takes the pointer. */
  #mark() {
    this.#current = this.#top() ?? null
    for (const card of this.cardTargets) card.toggleAttribute("data-top", card === this.#current)
  }
}

/**
 * What tells a card from the others: its id, or what it says.
 *
 * @param {Element|null} card
 * @returns {string|null}
 */
function nameOf(card) {
  return card && (card.id ? `#${card.id}` : card.textContent.trim())
}
