import { Controller } from "@hotwired/stimulus"
import { useMorphSettle } from "@poetry/controllers/behaviors/morph_settle"
import { teardown } from "@poetry/controllers/helpers/scope"
import { announce } from "@poetry/controllers/helpers/announce"

const EVENT_PREFIX = "poetry:clipboard-text"
const COPIED_MS = 1500

/**
 * ClipboardText, adapted from an MIT-licensed source (source and license
 * in THIRD_PARTY_NOTICES.md): a read-only value with one
 * copy affordance. navigator.clipboard is the primary path; the
 * execCommand fallback SAVES AND RESTORES the user's own selection and
 * focus (copying a field must never eat a selection made elsewhere on the
 * page). Success stamps data-copied on
 * the root for a beat (CSS swaps the copy/check glyphs off it), announces
 * through the live-region singleton, and dispatches the copied event.
 */
export default class ClipboardTextController extends Controller {
  // The events this controller dispatches (manifest surface;
  // events_declaration.test.js enforces the list stays honest).
  static events = ["poetry:clipboard-text:copied"]

  // input: a field whose value is the text. source: any element whose
  // textContent is the text (CodeBlock's rendered code - CSS-counter line
  // numbers live in ::before and are excluded by construction).
  static targets = ["input", "source"]

  static values = {
    // Copy override: the full value when the display truncates.
    // Empty means "copy what the input/source shows".
    text: String,
    // The announcement, localized server-side.
    message: String
  }

  /** Keeps the copied beat through a Turbo morph. */
  connect() {
    useMorphSettle(this, () => this.element.toggleAttribute("data-copied", Boolean(this.#timer)))
  }

  /** Clears the copied-beat timer and unwires the morph listener. */
  disconnect() {
    this.#rest()
    teardown(this)
  }

  /**
   * The copy action: writes the text (navigator.clipboard first, then the
   * selection-preserving execCommand fallback), stamps data-copied for a
   * beat, announces, and dispatches the copied event with the text in the
   * detail. A failed write changes nothing.
   *
   * @returns {Promise<void>}
   */
  async copy() {
    const text = this.#text
    if (!(await this.#write(text))) return

    this.element.toggleAttribute("data-copied", true)
    clearTimeout(this.#timer)
    this.#timer = setTimeout(() => this.#rest(), COPIED_MS)

    if (this.messageValue !== "") announce(this.messageValue)
    this.dispatch("copied", { prefix: EVENT_PREFIX, detail: { text } })
  }

  /** Ends the copied beat. */
  #rest() {
    clearTimeout(this.#timer)
    this.#timer = null
    this.element.removeAttribute("data-copied")
  }

  #timer

  get #text() {
    if (this.textValue !== "") return this.textValue
    if (this.hasSourceTarget) return this.sourceTarget.textContent

    return this.inputTarget.value
  }

  async #write(text) {
    try {
      await navigator.clipboard.writeText(text)
      return true
    } catch {
      return this.#execCommandFallback(text)
    }
  }

  // Legacy path: an offscreen textarea receives the value and the
  // selection, execCommand copies the LIVE selection - so the user's own
  // selection is cloned first and restored after, and focus goes back
  // where it was.
  #execCommandFallback(text) {
    const selection = document.getSelection()
    const savedRanges = []
    for (let index = 0; index < selection.rangeCount; index += 1) {
      savedRanges.push(selection.getRangeAt(index).cloneRange())
    }
    const savedFocus = document.activeElement

    const textarea = document.createElement("textarea")
    textarea.value = text
    textarea.setAttribute("readonly", "")
    textarea.setAttribute("aria-hidden", "true")
    textarea.style.position = "fixed"
    textarea.style.opacity = "0"
    this.element.appendChild(textarea)
    textarea.select()

    let copied
    try {
      copied = document.execCommand("copy")
    } catch {
      copied = false
    }

    textarea.remove()
    selection.removeAllRanges()
    for (const range of savedRanges) selection.addRange(range)
    if (savedFocus && savedFocus.isConnected) savedFocus.focus()

    return copied
  }
}
