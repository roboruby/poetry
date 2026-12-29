import { Controller } from "@hotwired/stimulus"
import { useAnnounce } from "@poetry/controllers/behaviors/announce"
import { loadDirectUpload, useDirectUpload, useDirectUploadEvents } from "@poetry/controllers/behaviors/direct_upload"
import { REJECTIONS, sameFile } from "@poetry/controllers/behaviors/file_drop"
import { useListen } from "@poetry/controllers/behaviors/listen"
import { useMorphSettle } from "@poetry/controllers/behaviors/morph_settle"
import { nameChipActions } from "@poetry/controllers/helpers/chip_actions"
import { formatFileSize } from "@poetry/controllers/helpers/file_size"
import { teardown } from "@poetry/controllers/helpers/scope"

const EVENT_PREFIX = "poetry:file-input"
const DROP_IDENTIFIER = "poetry--core--file-drop"

// The queue's states as the Attachment chip spells them.
const CHIP_STATE = Object.freeze({ queued: "idle", uploading: "uploading", done: "done", error: "error" })

// The English fallbacks of the line that counts the refused files listed;
// a component passes its translations as data-one and data-other on the
// rejections list, with a %{count} token.
const NOT_ADDED = Object.freeze({ one: "1 file was not added", other: "%{count} files were not added" })

/**
 * The FileInput dropzone's reflection: the component renders a <label>
 * wrapping a visually-hidden native <input type=file>, so click-to-browse
 * and keyboard access are the PLATFORM's, and the file-drop controller
 * beside this one takes drops, pastes and picker selections through the
 * accept, size and count checks. This controller shows the result: one
 * Attachment chip per file, cloned from the server's template, with the
 * rejections, the populated state and the clear affordance; and it runs
 * the uploads the component asked for. With upload "immediate" every
 * file goes to Active Storage as it lands, with progress, cancel, retry
 * and remove, and the form posts the signed ids the queue leaves as
 * hidden inputs; with "on_submit" Rails uploads at submit time and the
 * chips follow its events; with "none" the native input posts the bytes.
 *
 * What becomes of a file the intake refuses is the rejections value. With
 * "lines" each files event rewrites the rejections list, one line per
 * refused file (a presentational item: the list is an alert, which is no
 * list), and the file is gone. With "chips" a refused file stays
 * in the list after the accepted ones, as a chip in the error state
 * marked data-rejected with its reasons as the description, until the
 * person removes it or clears the selection; the rejections list holds
 * one line that counts them, and the root says data-rejected while any
 * is listed. A refused file never enters the native input, so it is
 * never posted and never uploaded. When a person removes an accepted
 * file, the files refused for the count alone are offered to the intake
 * again, in the order they arrived, and the first that fits takes the
 * place.
 *
 * A chip removed from the keyboard takes the focused button with it, and
 * a removed element drops focus to the page. So focus is handed on: to
 * the Remove of the chip that now stands where the removed one stood,
 * to the last chip's when the removed one was last, and to the control
 * that adds files when no chip is left. A press of a pointer moves focus
 * nowhere: a hidden focus on the next chip's Remove would let a stray
 * Space or Enter take that file too. The clear button goes with the
 * selection it clears, hidden until there is one again, and a hidden
 * button drops focus to the page the same way: pressed from the keyboard,
 * it hands focus to the control that adds files, and a pointer's press
 * moves it nowhere, as on a chip.
 */
export default class FileInputController extends Controller {
  // The events this controller dispatches (manifest surface;
  // events_declaration.test.js enforces the list stays honest).
  static events = ["poetry:file-input:change", "poetry:file-input:upload"]

  // How the DirectUpload class is found: the host's importmap by default;
  // a host that bundles its own, or a test, assigns a loader of its own.
  static loadDirectUpload = loadDirectUpload

  static targets = ["input", "items", "template", "errors", "clear"]
  static values = {
    // Whether more than one file may be chosen; the file-drop controller enforces it.
    multiple: { type: Boolean, default: false },
    // none, on_submit (Rails uploads at submit) or immediate (the queue uploads as files land).
    upload: { type: String, default: "none" },
    // The field name the hidden signed-id inputs carry in immediate mode.
    name: { type: String, default: "" },
    // The direct uploads endpoint, in immediate mode.
    url: { type: String, default: "" },
    // Whether image files show a thumbnail in their chip.
    preview: { type: Boolean, default: false },
    // The upload messages: unavailable, failed and busy, with a {name} token.
    messages: { type: Object, default: {} },
    // What becomes of a refused file: lines names it in the rejections list and lets it go;
    // chips keeps it listed as a chip in the error state until the person removes it.
    rejections: { type: String, default: "lines" }
  }

  #rows = new Map()
  #uploads = null
  #announce = null

  /** Wires the upload mode and reflects the input's current selection. */
  connect() {
    this.#announce = useAnnounce(this)
    if (this.uploadValue === "immediate") {
      // The hidden inputs carry the field name once a file is stored; the
      // native input posts nothing itself. Without JavaScript it keeps the
      // name and posts the bytes, the multipart fallback.
      this.inputTarget.removeAttribute("name")
      this.#uploads = useDirectUpload(this, {
        url: this.urlValue,
        input: this.inputTarget,
        name: this.nameValue,
        messages: this.messagesValue,
        load: this.constructor.loadDirectUpload,
        onChange: (entry) => this.#upload(entry),
        onBlocked: (message) => this.#announce(message, "assertive")
      })
    } else if (this.uploadValue === "on_submit") {
      useDirectUploadEvents(this, this.inputTarget, {
        messages: this.messagesValue,
        onChange: (entry) => this.#upload(entry)
      })
    }
    this.#reflect()
    useMorphSettle(this, () => this.#settle())
    useListen(this, this.element, "turbo:before-morph-element", (event) => this.#keepErrors(event))
  }

  /** Unbinds the queue and the listeners; the chips' object URLs are released. */
  disconnect() {
    teardown(this)
    for (const row of this.#rows.values()) this.#release(row)
    this.#rows.clear()
    this.#uploads = null
  }

  /**
   * The file-drop controller's files action (drop, paste, picker and a
   * removal land here): reflects the selection as chips, shows the
   * rejections, starts the uploads in immediate mode and reports the
   * file names; with rejections "chips" the report also names the
   * refused files listed, as rejected.
   *
   * @param {CustomEvent} event - detail holds accepted, rejected, source and files
   */
  files(event) {
    this.#reflect()
    if (this.#keeps) this.#refuse(event.detail?.rejected ?? [], event.detail?.source)
    else this.#reject(event.detail?.rejected ?? [])
    const accepted = event.detail?.accepted ?? []

    if (this.#uploads && accepted.length > 0) {
      for (const entry of this.#uploads.enqueue(accepted)) {
        const row = this.#rows.get(entry.file)

        if (row) row.entry = entry
      }
    }
    this.#report()
  }

  /**
   * A chip's remove action: the upload is cancelled or its signed id
   * dropped, and the file leaves the selection through the file-drop
   * controller, which reports back into files; then the files refused
   * for the count alone, if any are listed, are offered to the intake
   * again. A refused file's chip was never in the selection: it leaves
   * the list, and the change is reported. Pressed from the keyboard, the
   * button is gone with its chip, and focus is handed on.
   *
   * @param {MouseEvent} event
   */
  remove(event) {
    event.preventDefault()
    event.stopPropagation()
    const row = this.#rowOf(event.currentTarget)

    if (!row) return
    // Read while the chip still stands in the list.
    const place = this.#holdsFocus(row.element, event) ? this.#chips().indexOf(row.element) : -1

    if (row.errors) {
      this.#forget(row)
      this.#count()
      this.#report()
    } else {
      this.#leave(row)
      this.#offer()
    }
    if (place >= 0) this.#handFocusOn(place)
  }

  /**
   * The chips' container's turbo:before-morph-element action: the chips
   * are the client's, built from the files the input holds, and the
   * server renders the container empty. A morph that reached it would
   * take them away while the input kept its files, so the container is
   * left as it is.
   *
   * @param {CustomEvent} event - cancelled when the container itself is about to be morphed
   */
  keep(event) {
    if (event.target === event.currentTarget) event.preventDefault()
  }

  /**
   * A host's discard action, for files that have been delivered (a
   * composer's sent event, once the server accepts the message): the
   * files in the event's detail leave the selection, their signed ids
   * with them, and a file added since stays. Without a list the whole
   * selection goes. The event is left alone, so other listeners hear it.
   *
   * @param {CustomEvent} [event] - detail.files names the delivered files
   */
  discard(event) {
    const files = event?.detail?.files ?? this.#files()

    for (const file of files) {
      const row = this.#rows.get(file)

      if (row) this.#leave(row)
    }
  }

  /**
   * A chip's retry action: a failed upload goes back into the queue.
   *
   * @param {MouseEvent} event
   */
  retry(event) {
    event.preventDefault()
    event.stopPropagation()
    const row = this.#rowOf(event.currentTarget)

    if (row?.entry) this.#uploads?.retry(row.entry.id)
  }

  /**
   * The clear button's click action: cancels every upload, empties the
   * input and dispatches a real change, which the file-drop controller
   * hears as a cleared selection. The refused files listed go too.
   * Pressed from the keyboard, the button is hidden with the selection it
   * cleared, and focus is handed to the control that adds files; a control
   * that stays on the page keeps it.
   *
   * @param {MouseEvent} event
   */
  clear(event) {
    // Without this, a clear button inside the label also re-opens the
    // file picker.
    event.preventDefault()
    event.stopPropagation()
    const control = event.currentTarget
    // Read while the button still shows.
    const held = this.#holdsFocus(control, event)

    this.#uploads?.cancelAll()
    this.inputTarget.value = ""
    this.inputTarget.dispatchEvent(new Event("change", { bubbles: true }))
    this.#reflect()
    this.#reject([])
    if (held && control.closest("[hidden]")) this.#focusIntake()
  }

  /**
   * Takes one file out: its upload is cancelled or its signed id dropped,
   * and it leaves the selection through the file-drop controller, which
   * reports back into files.
   *
   * @param {{ file: File, entry: Object | null }} row
   */
  #leave(row) {
    if (row.entry) this.#uploads?.remove(row.entry.id)
    const drop = this.#drop

    if (drop) drop.removeFile(row.file)
    else this.#forget(row)
  }

  /**
   * Whether a press takes the keyboard's focus with what it removes: the
   * press came from no pointer (Enter or Space on a button is a click
   * that counts no press) and focus is inside what is about to go, a chip
   * or the clear button. A pointer's press is left out even where the
   * browser focuses the button it lands on.
   *
   * @param {Element} element - what the press removes or hides
   * @param {Event} event - the press
   * @returns {boolean}
   */
  #holdsFocus(element, event) {
    return event.detail === 0 && element.contains(document.activeElement)
  }

  /**
   * The chips as the list shows them, the selection's first and the
   * refused files' after.
   *
   * @returns {Element[]}
   */
  #chips() {
    return Array.from(this.itemsTarget.querySelectorAll("[data-slot=attachment]"))
  }

  /**
   * Hands on the focus a removed chip held: to the Remove of the chip
   * that now stands in its place, to the last chip's when it was last,
   * and to the control that adds files when none is left. Focus that is
   * no longer on the page (the chip stayed, or a host moved it) is left
   * where it is.
   *
   * @param {number} place - where the removed chip stood in the list
   */
  #handFocusOn(place) {
    const active = document.activeElement

    if (active && active !== document.body && active.isConnected) return

    const chips = this.#chips()
    const heir = chips[Math.min(place, chips.length - 1)]?.querySelector("[data-upload-action=remove]")

    if (heir) heir.focus()
    else this.#focusIntake()
  }

  /**
   * Puts focus on the control that adds files: the native input where it
   * can take focus (a dropzone's, hidden from sight alone), else the
   * first trigger wired to the file-drop controller's open action that
   * can (a composer's paperclip, a Browse button beside a zone).
   */
  #focusIntake() {
    const triggers = this.element.querySelectorAll(`[data-action*="${DROP_IDENTIFIER}#open"]`)

    for (const control of [this.inputTarget, ...triggers]) {
      if (control.disabled || control.closest("[hidden]")) continue
      control.focus()
      if (document.activeElement === control) return
    }
  }

  /**
   * The input's current selection.
   *
   * @returns {File[]}
   */
  #files() {
    return Array.from(this.inputTarget.files ?? [])
  }

  /**
   * The file-drop controller beside this one, when it is connected.
   *
   * @returns {Object | null}
   */
  get #drop() {
    return this.application.getControllerForElementAndIdentifier(this.element, DROP_IDENTIFIER) ?? null
  }

  /**
   * Whether a refused file stays listed as a chip.
   *
   * @returns {boolean}
   */
  get #keeps() {
    return this.rejectionsValue === "chips"
  }

  /**
   * The refused files' chips, in the order the files arrived.
   *
   * @returns {Object[]}
   */
  #refused() {
    return [...this.#rows.values()].filter((row) => row.errors)
  }

  /**
   * Reports the selection to the host: the names of the files the input
   * holds, and with rejections "chips" the names of the refused files
   * listed.
   */
  #report() {
    const detail = { names: this.#files().map((file) => file.name) }

    if (this.#keeps) detail.rejected = this.#refused().map((row) => row.file.name)
    this.dispatch("change", { prefix: EVENT_PREFIX, detail })
  }

  /**
   * Says again what a Turbo morph took: the input keeps its files, and
   * one whose files upload by themselves posts nothing under the name.
   */
  #settle() {
    if (this.#uploads) this.inputTarget.removeAttribute("name")
    this.#reflect()
    if (this.#keeps) this.#count()
  }

  /**
   * Leaves the words about refused files as they are through a morph: the
   * server renders the list empty, and an alert left showing nothing
   * would say so.
   *
   * @param {CustomEvent} event - turbo:before-morph-element
   */
  #keepErrors(event) {
    if (!this.hasErrorsTarget || event.target !== this.errorsTarget || !event.detail?.newElement) return
    if (!this.errorsTarget.hidden) event.preventDefault()
  }

  /**
   * Keeps one chip per file in the selection: new files get a chip, gone
   * files lose theirs, and a file refused earlier that the input now
   * holds trades its refused chip for a plain one; data-populated on the
   * root is the styling hook for the empty/filled swap. A refused file's
   * chip is not the selection's and stays.
   */
  #reflect() {
    const files = this.#files()

    for (const row of [...this.#rows.values()]) {
      if (!row.errors && !files.includes(row.file)) this.#forget(row)
    }
    for (const file of files) {
      for (const row of this.#refused()) {
        if (sameFile(row.file, file)) this.#forget(row)
      }
      if (!this.#rows.has(file)) this.#add(file)
    }
    this.element.toggleAttribute("data-populated", files.length > 0)
    if (this.hasClearTarget) this.clearTarget.hidden = files.length === 0
  }

  /**
   * One chip, cloned from the server's template and filled (textContent,
   * never innerHTML: names are user input). A file the selection holds
   * lands after the selection's other chips and ahead of the refused
   * files' chips; a refused file lands last.
   *
   * @param {File} file
   * @param {Array<{ code: string, message: string }> | null} [errors] - why the file was refused, when it was
   * @returns {Object | null} the chip's row, or null without a template to clone
   */
  #add(file, errors = null) {
    if (!this.hasTemplateTarget || !this.hasItemsTarget) return null

    const element = this.templateTarget.content.firstElementChild?.cloneNode(true)

    if (!element) return null

    const row = { file, element, entry: null, url: null, errors }
    const waiting = errors ? null : this.#refused()[0]
    const title = element.querySelector("[data-slot=attachment-title]")
    const description = element.querySelector("[data-slot=attachment-description]")

    if (title) title.textContent = file.name
    // Remove and Retry are named after their file, not by the verb alone.
    nameChipActions(element)
    if (description) description.textContent = formatFileSize(file.size)
    element.setAttribute("data-upload-state", this.#uploads ? "idle" : "done")
    this.#thumbnail(row)
    if (waiting) waiting.element.before(element)
    else this.itemsTarget.append(element)
    this.#rows.set(file, row)

    return row
  }

  /**
   * An image file's thumbnail in the chip's media slot, from an object
   * URL released when the chip goes.
   *
   * @param {{ file: File, element: Element, url: string | null }} row
   */
  #thumbnail(row) {
    if (!this.previewValue || !row.file.type.startsWith("image/")) return
    if (typeof URL.createObjectURL !== "function") return

    const media = row.element.querySelector("[data-slot=attachment-media]")

    if (!media) return

    row.url = URL.createObjectURL(row.file)
    media.setAttribute("data-variant", "image")
    media.textContent = ""
    const image = document.createElement("img")

    image.src = row.url
    image.alt = ""
    media.append(image)
  }

  /**
   * Drops a chip: its upload if any, its object URL, its element.
   *
   * @param {{ file: File, element: Element, entry: Object | null, url: string | null }} row
   */
  #forget(row) {
    if (row.entry && this.#uploads) this.#uploads.remove(row.entry.id)
    this.#release(row)
    row.element.remove()
    this.#rows.delete(row.file)
  }

  /**
   * Releases a chip's object URL.
   *
   * @param {{ url: string | null }} row
   */
  #release(row) {
    if (row.url && typeof URL.revokeObjectURL === "function") URL.revokeObjectURL(row.url)
    row.url = null
  }

  /**
   * The chip a button inside it belongs to.
   *
   * @param {Element} button
   * @returns {Object | null}
   */
  #rowOf(button) {
    const element = button?.closest("[data-slot=attachment]")

    if (!element) return null
    for (const row of this.#rows.values()) {
      if (row.element === element) return row
    }

    return null
  }

  /**
   * An upload's change, drawn on its chip: the state, the progress bar,
   * the failure text and the retry affordance; reported to the host.
   *
   * @param {Object} entry - the queue's entry
   */
  #upload(entry) {
    const row = this.#rows.get(entry.file)

    if (!row) return
    if (entry.state === "cancelled" || entry.state === "removed") {
      row.entry = null
      return
    }
    row.entry = entry
    row.element.setAttribute("data-upload-state", CHIP_STATE[entry.state] ?? "done")
    const description = row.element.querySelector("[data-slot=attachment-description]")

    if (description) description.textContent = entry.state === "error" ? entry.error : formatFileSize(entry.file.size)
    const bar = row.element.querySelector("[data-slot=attachment-progress]")

    if (bar) {
      bar.hidden = entry.state !== "uploading"
      bar.setAttribute("aria-valuenow", String(entry.progress))
      const indicator = bar.querySelector("[data-slot=progress-indicator]")
      const readout = bar.querySelector("[data-slot=progress-value]")

      if (indicator) indicator.style.width = `${entry.progress}%`
      if (readout) readout.textContent = `${entry.progress}%`
    }
    const retry = row.element.querySelector("[data-upload-action=retry]")

    if (retry) retry.hidden = entry.state !== "error"
    this.dispatch("upload", {
      prefix: EVENT_PREFIX,
      detail: { state: entry.state, file: entry.file, blob: entry.blob, error: entry.error, progress: entry.progress }
    })
  }

  /**
   * Keeps the refused files listed (rejections "chips"): each one gets a
   * chip in the error state at the end of the list, marked data-rejected,
   * with its reasons as the description; a file refused again keeps its
   * one chip and takes the new reasons. An emptied selection takes the
   * refused files with it. Then the count is drawn.
   *
   * @param {Array<{ file: File, errors: Array<{ code: string, message: string }> }>} rejections
   * @param {string} [source] - how the selection changed, as the file-drop controller reports it
   */
  #refuse(rejections, source) {
    if (source === "clear") {
      for (const row of this.#refused()) this.#forget(row)
    }
    for (const { file, errors } of rejections) {
      const row = this.#refused().find((listed) => sameFile(listed.file, file)) ?? this.#add(file, errors)

      if (!row) continue
      row.errors = errors
      row.element.setAttribute("data-upload-state", CHIP_STATE.error)
      row.element.toggleAttribute("data-rejected", true)
      const description = row.element.querySelector("[data-slot=attachment-description]")

      if (description) description.textContent = errors.map((error) => error.message).join(", ")
    }
    this.#count()
  }

  /**
   * Draws how many refused files are listed (rejections "chips"):
   * data-rejected on the root, the clear affordance, and one line in the
   * rejections list (role=alert, so a screen reader hears it), written
   * only when its words change, so a count that stands is not said again.
   * The list is an alert and no list to a screen reader, so the line is
   * presentational: an item of no list would be a broken one.
   * It runs after every reflection, whose own answer for the clear
   * affordance knows the selection alone.
   */
  #count() {
    const count = this.#refused().length

    this.element.toggleAttribute("data-rejected", count > 0)
    if (this.hasClearTarget) this.clearTarget.hidden = count === 0 && this.#files().length === 0
    if (!this.hasErrorsTarget) return

    const { one, other } = this.errorsTarget.dataset
    const template = count === 1 ? one || NOT_ADDED.one : other || NOT_ADDED.other
    const words = count === 0 ? "" : template.replace("%{count}", String(count))

    if (this.errorsTarget.textContent !== words) {
      this.errorsTarget.textContent = ""
      if (count > 0) {
        const line = document.createElement("li")

        line.setAttribute("data-slot", "file-input-error")
        line.setAttribute("role", "presentation")
        line.textContent = words
        this.errorsTarget.append(line)
      }
    }
    this.errorsTarget.hidden = count === 0
  }

  /**
   * Offers the files refused for the count alone to the intake again, in
   * the order they arrived, after a person has removed a file: the first
   * that fits joins the selection, and the files action hears which. It
   * follows a removal only, never a cleared selection: a zone that takes
   * one file replaces its selection with what it is offered.
   */
  #offer() {
    const waiting = this.#refused().filter((row) => row.errors.every((error) => error.code === REJECTIONS.count))

    if (waiting.length > 0) this.#drop?.addFiles(waiting.map((row) => row.file))
  }

  /**
   * Fills the rejections list (role=alert, so a screen reader hears it
   * fill), one line per file naming every reason; hidden when empty. The
   * list is an alert and no list to a screen reader, so each line is
   * presentational, as the count line is: an item of no list would be a
   * broken one, and the words are heard the same.
   *
   * @param {Array<{ file: File, errors: Array<{ message: string }> }>} rejections
   */
  #reject(rejections) {
    if (!this.hasErrorsTarget) return

    this.errorsTarget.textContent = ""
    for (const { file, errors } of rejections) {
      const item = document.createElement("li")

      item.setAttribute("data-slot", "file-input-error")
      item.setAttribute("role", "presentation")
      item.textContent = errors.map((error) => error.message).join(" ") || file.name
      this.errorsTarget.append(item)
    }
    this.errorsTarget.hidden = rejections.length === 0
  }
}
