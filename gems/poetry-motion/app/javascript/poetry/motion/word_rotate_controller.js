import { Controller } from "@hotwired/stimulus"
import { teardown, scopeOf } from "@poetry/controllers/helpers/scope"
import { useInterval, useTimeout } from "@poetry/controllers/behaviors/interval"
import { useBeforeCache } from "@poetry/controllers/behaviors/before_cache"
import { useMorphSettle } from "@poetry/controllers/behaviors/morph_settle"
import { presenceMotionMs } from "@poetry/controllers/helpers/presence"
import { prefersReducedMotion } from "@poetry/motion/policy"

/**
 * Word rotate: the words sit stacked in one cell, the first one showing,
 * and the controller moves data-active from word to word; the motion
 * stylesheet slides them. Hover and focus pause it. It stops after its
 * rounds, back on the first word, which is also what a screen reader
 * hears and what teardown, the Turbo cache and reduced motion show.
 *
 * The word leaving carries data-ending-style, Poetry's exit state, from
 * its turn until its longest transition has run (the declared time read
 * once the state is on, so a stylesheet that slows the exit is waited
 * out), and a stylesheet can send it on its own path.
 *
 * The words are read at each turn: one the server adds later, by a
 * stream or a Turbo morph, has its turn where it stands, and when the one
 * showing goes the next takes its place. A morph leaves the word showing
 * as it is, wherever it stands then. Moved about the page, the rotation
 * goes on from its word, and one that has done its rounds stays done.
 */
export default class WordRotateController extends Controller {
  static targets = ["word"]

  static values = {
    // Milliseconds each word shows.
    interval: { type: Number, default: 2500 },
    // How many times it goes through the words; 0 keeps going.
    rounds: { type: Number, default: 1 },
    // false leaves the first word showing.
    animate: { type: Boolean, default: true }
  }

  // The words that turn, in order.
  #words = []
  // The word showing, and where it stands among the words. Both outlive a
  // disconnect: an element that is moved connects again.
  #word = null
  #place = 0
  // The rounds done, and whether they were all of them.
  #round = 0
  #over = false
  // Held by the pointer or the focus on it.
  #paused = false
  // Between connect and disconnect, where the words may turn.
  #turning = false
  // Stops the timer; null when none runs.
  #stop = null
  // The word on its way out, and what ends its exit now.
  #leaving = null
  #settle = () => {}

  /**
   * Starts rotating, or goes on from where it was.
   *
   * @returns {void}
   */
  connect() {
    if (!this.animateValue || prefersReducedMotion()) return

    const scope = scopeOf(this)
    this.#turning = true
    // Teardown and the Turbo cache: the first word, nothing leaving.
    scope.defer(() => {
      this.#turning = false
      this.#stop = null
      this.#rest()
    })
    // A form that comes back to the same page caches it and morphs it: the
    // word is kept for what stays, while the copy holds the first.
    useBeforeCache(this, () => this.#rest())
    useMorphSettle(this, (text) => this.#settled(text), { note: () => this.#word?.textContent })
    this.#paused = false
    for (const type of ["pointerenter", "focusin"]) scope.listen(this.element, type, () => { this.#paused = true })
    for (const type of ["pointerleave", "focusout"]) scope.listen(this.element, type, () => { this.#paused = false })
    this.#follow()
  }

  /**
   * Stops rotating and shows the first word.
   *
   * @returns {void}
   */
  disconnect() {
    teardown(this)
  }

  /**
   * Counts a word the server added among the ones that turn.
   *
   * @returns {void}
   */
  wordTargetConnected() {
    this.#follow()
  }

  /**
   * Goes on without a word the server took away.
   *
   * @returns {void}
   */
  wordTargetDisconnected() {
    this.#follow()
  }

  /**
   * Shows the word that is up among the words there are now, and turns
   * them while there are two or more and rounds to go.
   */
  #follow() {
    if (!this.#turning) return

    const words = this.wordTargets
    this.#words = words
    if (!this.#word || this.#over) this.#word = words[0] ?? null
    else if (!words.includes(this.#word)) this.#turnTo(words[this.#place] ?? words[0] ?? null, { exit: false, round: this.#place >= words.length })
    this.#place = Math.max(0, words.indexOf(this.#word))
    this.#paint()

    if (words.length > 1 && !this.#over) this.#stop ??= useInterval(this, () => this.#tick(), this.intervalValue)
    else this.#halt()
  }

  /** Turns to the next word, unless the rotation is held. */
  #tick() {
    if (this.#paused || prefersReducedMotion()) return

    const next = (this.#place + 1) % this.#words.length
    this.#turnTo(this.#words[next], { round: next === 0 })
  }

  /**
   * Shows another word.
   *
   * @param {HTMLElement|null} word
   * @param {{ round: boolean, exit?: boolean }} options - round: it is back
   *   at the start; exit: false when the word before it is gone
   */
  #turnTo(word, { round, exit = true }) {
    const leaving = exit ? this.#word : null

    this.#settle()
    this.#word = word
    this.#place = Math.max(0, this.#words.indexOf(word))
    this.#leaving = leaving
    this.#paint()
    if (round) {
      this.#round += 1
      this.#over = this.roundsValue > 0 && this.#round >= this.roundsValue
      if (this.#over) this.#halt()
    }
    if (!leaving) return

    const done = () => {
      this.#leaving = null
      this.#settle = () => {}
      leaving.removeAttribute("data-ending-style")
    }
    const cancel = useTimeout(this, done, presenceMotionMs(leaving))
    this.#settle = () => {
      cancel()
      done()
    }
  }

  /**
   * After a morph: the word that was showing shows, by what it says where
   * its element is another word now, and one on its way out goes on leaving.
   *
   * @param {string|undefined} text - what the word showing said before it
   */
  #settled(text) {
    if (this.#word && this.#word.textContent !== text) {
      this.#word = this.wordTargets.find((word) => word.textContent === text) ?? this.#word
    }
    if (this.#leaving === this.#word) this.#settle()
    this.#follow()
  }

  /**
   * Marks the word showing and the one leaving, and no other.
   *
   * @param {HTMLElement|null} [showing]
   */
  #paint(showing = this.#word) {
    for (const word of this.#words) {
      word.toggleAttribute("data-active", word === showing)
      word.toggleAttribute("data-ending-style", word === this.#leaving)
    }
  }

  /** Shows the first word with nothing leaving, and keeps the place. */
  #rest() {
    this.#settle()
    this.#paint(this.#words[0])
  }

  /** Stops the timer. */
  #halt() {
    this.#stop?.()
    this.#stop = null
  }
}
