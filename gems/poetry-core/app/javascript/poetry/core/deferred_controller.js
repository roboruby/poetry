import { Controller } from "@hotwired/stimulus"
import { useBeforeCache } from "@poetry/controllers/behaviors/before_cache"
import { useListen } from "@poetry/controllers/behaviors/listen"
import { teardown } from "@poetry/controllers/helpers/scope"

/**
 * Error isolation for deferred turbo-frames. Turbo owns the
 * loading physics (loading="lazy" fetches on visibility, "eager" after
 * paint) but leaves failure INVISIBLE: a missing frame logs "Content
 * missing" or - Turbo 8 - promotes the error response to a full-page
 * visit, and a network error leaves the placeholder spinning forever.
 * This controller makes failure a state: data-error reflected on the
 * frame (a bespoke boolean, deliberately not the shared open/closed
 * vocabulary), the placeholder hidden, and the slotted <template> error
 * content stamped so the region shows a real, retryable message.
 *
 * THE BOOT CONTRACT: the frame renders with NO src - the URL rides
 * srcValue and connect() arms it. A visible lazy frame with src in
 * markup can complete its fetch before the controllers module graph
 * finishes loading (caught live: a local 404 beat Stimulus and Turbo 8
 * navigated the whole page to the error response); with src armed at
 * connect, no fetch - and so no failure - can predate the instance.
 *
 * retry() prefers Turbo's FrameElement#reload(); environments without
 * the Turbo runtime (jsdom, dommy) fall back to re-setting src, the same
 * signal Turbo reacts to.
 *
 * UNDER A MORPH: the server renders the frame as it was before it loaded
 * (the placeholder, no src), so a morphing refresh would put the
 * placeholder back over what the frame loaded and the frame would fetch
 * it all again - the region blanks, and whatever the reader did inside it
 * is new elements. The controller cancels the morph of its own frame and
 * reloads the frame by morphing once the morph is over (#keep). A frame
 * that has loaded nothing yet is morphed like any element, which takes
 * away the src connect() set: it is armed again afterwards (#rearm), or
 * it would never load.
 */
export default class DeferredController extends Controller {
  static targets = ["placeholder", "error"]
  static values = {
    // The URL the frame loads; written onto the element when it carries none.
    src: String
  }

  /**
   * Wires the three failure listeners, subscribes the before-cache reset,
   * and arms src LAST (the boot contract above: no fetch can predate the
   * instance).
   */
  connect() {
    // Three failure paths, one state. turbo:before-fetch-response is the
    // load-bearing one: for 4xx/5xx frame responses Turbo 8 fires NO
    // frame-missing - it promotes the error response straight to a
    // full-page visit (caught live: the docs page navigated to a bare
    // 404). Cancelling the response event here stops that promotion cold.
    // frame-missing still covers 2xx-without-a-matching-frame, and
    // fetch-request-error covers the network layer.
    useListen(this, this.element, "turbo:before-fetch-response", this.#onResponse)
    useListen(this, this.element, "turbo:frame-missing", this.#failed)
    useListen(this, this.element, "turbo:fetch-request-error", this.#failed)

    // Reset before Turbo snapshots: a stamped error message serialized
    // into the cache restores as a permanent failure - the placeholder
    // posture retries the (transient) fetch on the restoration visit.
    useBeforeCache(this, () => this.#reset())

    // A morph of the page, or of a frame this one sits in, reaches the
    // frame as these events on the frame itself: before it, and after it
    // when it went through.
    useListen(this, this.element, "turbo:before-morph-element", (event) => this.#keep(event))
    useListen(this, this.element, "turbo:morph-element", (event) => this.#rearm(event))

    if (!this.element.getAttribute("src")) this.element.setAttribute("src", this.srcValue)
  }

  /** Tears the scope down: the listeners and the before-cache subscription. */
  disconnect() {
    teardown(this)
  }

  /**
   * The retry action: back to the placeholder posture, then reload -
   * Turbo's FrameElement#reload when the runtime is present, else the
   * re-set-src fallback (the same signal Turbo reacts to).
   */
  retry() {
    this.#reset()

    if (typeof this.element.reload === "function") {
      this.element.reload()
    } else {
      const src = this.element.getAttribute("src") || this.srcValue
      this.element.removeAttribute("src")
      this.element.setAttribute("src", src)
    }
  }

  /**
   * Keeps what the frame loaded through a morph. When the new render
   * still has this frame, with the same source, the morph of the frame is
   * cancelled - its content, its src and its complete mark stay as they
   * are - and the frame is reloaded by morphing on a zero timer, after
   * the morph, so what the server changed inside still arrives.
   *
   * Left to the morph: a frame the new render no longer has (it goes), a
   * frame that has loaded nothing or shows its error (it follows the
   * server), a frame whose source changed (it starts over), and every
   * element inside the frame (the event bubbles up from them).
   *
   * Turbo's own refresh="morph" is deliberately not rendered on the
   * frame: with it, Turbo keeps a frame the new render no longer has.
   *
   * The timer is a plain one, not the scope's. A morph that moves the
   * frame (or anything around it) takes the element out of the document
   * and puts it back, Stimulus answers with a disconnect and a connect
   * before a zero timer runs, and a timer that lived for one connect
   * would be cancelled by the first: the content would stay and never be
   * refreshed. The frame being in the document is what the reload asks.
   *
   * @param {CustomEvent} event - turbo:before-morph-element
   */
  #keep(event) {
    if (event.target !== this.element) return

    const next = event.detail?.newElement
    if (!next || !this.#loaded || this.#sourceOf(next) !== this.srcValue) return

    event.preventDefault()
    setTimeout(() => this.#refresh(), 0)
  }

  /**
   * Arms the frame again after a morph went through it. The server
   * renders no src, so the morph takes away the one connect() set, and a
   * frame that had not loaded yet would never load. A frame that showed
   * its error goes back to the placeholder first: the morph removed the
   * stamped card with everything else the server did not render.
   *
   * @param {CustomEvent} event - turbo:morph-element
   */
  #rearm(event) {
    if (event.target !== this.element) return

    if (this.#stamped) this.#reset()
    if (!this.element.getAttribute("src")) this.element.setAttribute("src", this.srcValue)
  }

  /**
   * Reloads the frame by morphing. Turbo reads refresh="morph" as the
   * reload starts and not again, so the attribute is on the frame for
   * that call alone.
   */
  #refresh() {
    if (!this.element.isConnected || typeof this.element.reload !== "function") return

    this.element.setAttribute("refresh", "morph")
    this.element.reload()
    this.element.removeAttribute("refresh")
  }

  /**
   * Whether the frame holds content it loaded: Turbo marks a loaded frame
   * complete, and a failed one shows the error card.
   *
   * @returns {boolean}
   */
  get #loaded() {
    return this.element.hasAttribute("complete") && !this.element.hasAttribute("data-error")
  }

  /**
   * The source a rendered frame names: the controller's src value, read
   * from the element the server sent.
   *
   * @param {Element} frame - the frame in the new render
   * @returns {string|null}
   */
  #sourceOf(frame) {
    return frame.getAttribute(`data-${this.identifier}-src-value`)
  }

  #onResponse = (event) => {
    if (event.detail?.fetchResponse?.succeeded !== false) return

    event.preventDefault()
    this.#failed(event)
  }

  #failed = (event) => {
    // Keep Turbo from acting on the failure itself (frame-missing default
    // = promote the response to a page visit) - the error template below
    // is the user-visible state.
    if (event.type === "turbo:frame-missing") event.preventDefault()

    this.element.setAttribute("data-error", "")
    if (this.hasPlaceholderTarget) this.placeholderTarget.hidden = true
    if (this.hasErrorTarget && !this.#stamped) {
      this.#stamped = this.errorTarget.content.firstElementChild?.cloneNode(true)
      if (this.#stamped) this.element.appendChild(this.#stamped)
    }
  }

  // Back to the placeholder posture (shared by retry and the
  // before-cache teardown).
  #reset() {
    this.#stamped?.remove()
    this.#stamped = null
    this.element.removeAttribute("data-error")
    if (this.hasPlaceholderTarget) this.placeholderTarget.hidden = false
  }

  #stamped = null
}
