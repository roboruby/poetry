import { Controller } from "@hotwired/stimulus"
import { useBeforeCache } from "@poetry/controllers/behaviors/before_cache"
import { useListen } from "@poetry/controllers/behaviors/listen"
import { useScrollLock } from "@poetry/controllers/behaviors/scroll_lock"
import { setState } from "@poetry/controllers/helpers/state"
import { isImeKeydown } from "@poetry/controllers/helpers/escape"
import { matchesHotkey } from "@poetry/controllers/helpers/hotkey"
import { claimAttributes } from "@poetry/controllers/helpers/morph_guard"
import { teardown } from "@poetry/controllers/helpers/scope"
import { exitPresence, flushPendingExits } from "@poetry/controllers/helpers/presence"

// What opening writes on the <dialog>. The server's markup never carries
// it (a dialog is rendered closed), so an open made on the server's word
// claims it from the morph guard: the next morph would otherwise take the
// open attribute off a dialog that is still modal.
const OPENED_STATE = ["open", "data-open", "data-closed"]

/**
 * The native-dialog primitive: borrow the PLATFORM overlay -
 * showModal() gives the focus trap, Esc handling, top-layer stacking, and
 * focus return for free; this controller adds what the platform doesn't:
 * the data-open/data-closed pair for CSS variants, backdrop-click
 * dismissal, a body scroll-lock, and the presence-hold close - exit flips
 * the pair to data-closed and HOLDS the dialog through its CSS exit
 * animation before the native close() (synchronous when no exit animation
 * applies, so reduced-motion and unthemed hosts close instantly). Escape
 * takes that same way out on a page no one has touched yet, where the
 * browser would close the dialog at once (#firstEscape).
 * Consumed by Dialog (and AlertDialog / CommandDialog / Sheet).
 *
 * The serverOpen value is the server's word, and only the server writes
 * it: a dialog rendered with it true opens when it arrives on the page,
 * and a server render that changes it opens or closes the dialog. What a
 * person does is never written back, so a dialog they closed stays closed
 * under a render that still says open - nothing changed. It is not named
 * open because it is not the dialog's state: the other controllers keep a
 * value of that name true to the screen, and this one would read false on
 * a dialog a click opened. The state is the open attribute and the
 * data-open/data-closed pair on the <dialog>.
 */
export default class extends Controller {
  static targets = ["dialog"]
  static values = {
    // Set false for AlertDialog-style confirmations: backdrop clicks stop dismissing.
    dismissible: { type: Boolean, default: true },
    // OPT-IN global shortcut ("meta+k") toggling the dialog - the
    // command-palette ⌘K affordance, shipped here because every
    // consumer would otherwise write the same ten lines. "meta" matches metaKey OR
    // ctrlKey (⌘K on mac, ^K elsewhere - the command-palette convention).
    hotkey: { type: String, default: "" },
    // Whether the server rendered the dialog open. Read when the dialog
    // arrives and when a server render changes it; never written here, so
    // it is not the dialog's state (that is the <dialog>'s open attribute).
    serverOpen: { type: Boolean, default: false }
  }

  #scrollLock = null
  // True once this element's arrival has been answered: a dialog moved in
  // the DOM connects again and must not reopen what a person closed.
  #arrived = false
  // True between the end of connect() and disconnect(): Stimulus calls a
  // value's callback before every connect, when the scroll lock is not
  // yet there, and that call is not a change the server made.
  #booted = false

  /**
   * Heals a restored zombie snapshot, subscribes the before-cache close
   * and the close on the dialog's own successful form submission, arms
   * the opt-in global hotkey, answers the Escape a browser would not
   * leave to the dialog, and opens a dialog the server rendered open.
   */
  connect() {
    this.#scrollLock = useScrollLock(this)
    this.#healRestoredSnapshot()
    // Close before Turbo snapshots: an open dialog serialized into the
    // cache restores as a de-modalized zombie over a frozen scroll lock.
    // The close is animated now, so the exit it starts must settle in
    // this same tick - flush regardless of listener order (the presence
    // module's own before-cache flush may already have run).
    useBeforeCache(this, () => {
      if (this.hasDialogTarget && this.dialogTarget.open) {
        this.close()
        flushPendingExits()
      }
    })

    // A form inside the dialog that submits successfully closes it. The
    // redirect back is a morph refresh under turbo-refresh-method=morph,
    // and the morph guard keeps an open dialog open (the client opened
    // it); a failed submission re-renders inside it, so it stays.
    useListen(this, this.element, "turbo:submit-end", (event) => {
      if (!event.detail?.success || !this.hasDialogTarget || !this.dialogTarget.contains(event.target)) return
      this.close()
    })

    if (this.hotkeyValue !== "") {
      // defaultPrevented gate: two dialogs bound to the same descriptor
      // degrade to first-registered-wins instead of both toggling open.
      useListen(this, window, "keydown", (event) => {
        if (event.defaultPrevented || !this.#matchesHotkey(event)) return

        event.preventDefault()
        this.toggle()
      })
    }

    useListen(this, window, "keydown", this.#firstEscape)

    this.#openOnArrival()
    this.#booted = true
  }

  /**
   * Tears the scope down: the scroll lock balanced, the hotkey and
   * before-cache subscriptions gone. Subclasses that override this call
   * super.
   */
  disconnect() {
    this.#booted = false
    teardown(this)
  }

  /**
   * Stimulus value callback - a server render changed the serverOpen value on
   * a connected dialog (a morph, a Turbo Stream that replaces the
   * attribute): true opens it, false closes it. Each goes through the
   * same open() and close() a click reaches, a subclass's included.
   *
   * @param {boolean} value
   */
  serverOpenValueChanged(value) {
    if (!this.#booted || !this.hasDialogTarget) return

    if (value && !this.dialogTarget.open) this.#openForServer()
    else if (!value && this.dialogTarget.open) this.close()
  }

  /**
   * Opens on the server's word and claims what that wrote. The callback
   * that brings the word runs inside the morph's own window, where the
   * guard takes every write for the morph's.
   */
  #openForServer() {
    this.open()
    claimAttributes(this.dialogTarget, OPENED_STATE)
  }

  /**
   * Opens a dialog the server rendered open, once, when its element
   * first connects. Not while Turbo shows a cached preview of the page:
   * the fresh page follows at once and opens it, and opening both would
   * run the entrance twice.
   */
  #openOnArrival() {
    if (this.#arrived) return

    this.#arrived = true
    if (!this.serverOpenValue || !this.hasDialogTarget || this.dialogTarget.open) return
    if (document.documentElement.hasAttribute("data-turbo-preview")) return

    this.#openForServer()
  }

  // A dialog restored from a PRE-FIX cached snapshot: the open attribute
  // survived serialization but :modal did not, and the body's inline
  // scroll-lock styles came back with no refcount behind them. Normalize
  // to closed and clear the orphaned lock styles directly (the refcounted
  // helper is at zero on a fresh page and must not be decremented).
  #healRestoredSnapshot() {
    if (!this.hasDialogTarget) return

    const dialog = this.dialogTarget

    if (!dialog.open) return
    // A genuinely modal dialog only reconnects mid-flight when its subtree
    // is MOVED while open (the sidebar DOM-move class) - leave those alone.
    // Engines without :modal support treat open-at-connect as the zombie
    // it almost certainly is.
    if (this.#isModal(dialog)) return

    dialog.close()
    setState(dialog, "closed")
    document.body.style.overflow = ""
    document.body.style.paddingRight = ""
    document.documentElement.style.scrollbarGutter = ""
  }

  // Escape on a page no one has touched. A browser tells a dialog of an
  // Escape by its cancel event, which close() refuses so the exit can
  // run; but until a person has pressed something on the page (Escape
  // does not count) it lets no script refuse it, so a page cannot trap
  // them, and closes the dialog at once. A dialog the server opened is
  // left that way. The key itself can still be taken: it is, and the
  // dialog is sent the cancel it would have had, one that can be
  // refused. Heard at the window, once whatever is nearer had its turn.
  #firstEscape = (event) => {
    if (event.key !== "Escape" || event.defaultPrevented || isImeKeydown(event)) return
    if (navigator.userActivation?.hasBeenActive !== false || !this.hasDialogTarget) return

    const dialog = this.dialogTarget
    if (event.target.closest?.("dialog") !== dialog || !this.#isModal(dialog)) return

    event.preventDefault()
    if (dialog.dispatchEvent(new Event("cancel", { cancelable: true }))) dialog.close()
  }

  // Engines without :modal support (happy-dom) say no dialog is modal.
  #isModal(dialog) {
    try {
      return dialog.matches(":modal")
    } catch {
      return false
    }
  }

  /** The toggle action (and the hotkey's landing): open <-> close. */
  toggle() {
    if (this.dialogTarget.open) this.close()
    else this.open()
  }

  /**
   * Opens modally: showModal() (the platform trap, top-layer and focus
   * return), the pair flip, and the body scroll lock. Returns the
   * resulting state (what an agent tool reports back).
   *
   * @returns {{ open: boolean, changed: boolean }}
   */
  open() {
    if (this.dialogTarget.open) return { open: true, changed: false }

    this.dialogTarget.showModal()
    setState(this.dialogTarget, "open")
    this.lockScroll()

    return { open: true, changed: true }
  }

  /**
   * Closes with the presence hold: flips the pair to data-closed and
   * holds the dialog through its CSS exit animation before the native
   * close() and the unlock (synchronous when no exit animation applies).
   * The native cancel event (Esc) routes through here so state stays in
   * sync.
   *
   * @param {Event} [event] - the native cancel event, when Esc drove it
   * @returns {{ open: boolean, changed: boolean }} the resulting state (what an agent tool reports back)
   */
  close(event) {
    if (event?.type === "cancel") event.preventDefault() // route Esc through close() so state stays in sync
    if (this.#closing || !this.dialogTarget.open) return { open: false, changed: false }

    this.#closing = true
    exitPresence(this.dialogTarget, {
      onRemove: () => {
        this.#closing = false
        this.dialogTarget.close()
        this.unlockScroll()
      }
    })

    return { open: false, changed: true }
  }

  /**
   * The click action discriminating backdrop presses: a backdrop click
   * targets the <dialog> element itself AND lands outside its bounding
   * rect (the backdrop is rendered by the dialog). The target check alone
   * is not enough: clicks on the dialog's own padding / grid gaps also
   * target the element (found in a live browser pass - they were
   * incorrectly dismissing).
   *
   * @param {MouseEvent} event
   */
  backdropClose(event) {
    if (!this.dismissibleValue) return
    if (event.target !== this.dialogTarget) return

    const rect = this.dialogTarget.getBoundingClientRect()
    const inside = rect.top <= event.clientY && event.clientY <= rect.bottom &&
      rect.left <= event.clientX && event.clientX <= rect.right
    if (!inside) this.close()
  }

  // The descriptor grammar lives in helpers/hotkey.js (shared with the
  // generic hotkey controller).
  #matchesHotkey(event) {
    return matchesHotkey(event, this.hotkeyValue)
  }

  /**
   * Takes the shared refcounted body scroll lock (scrollbar-width
   * compensated) - subclasses (sheet/drawer/sidebar) inherit these entry
   * points unchanged; the per-instance behavior keeps double-unlocks
   * (disconnect after close) balanced.
   */
  lockScroll() {
    this.#scrollLock?.lock()
  }

  /** Balances {@link lockScroll}; safe when already unlocked. */
  unlockScroll() {
    this.#scrollLock?.unlock()
  }
  #closing = false
}
