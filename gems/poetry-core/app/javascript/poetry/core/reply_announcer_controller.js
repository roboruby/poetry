import { Controller } from "@hotwired/stimulus"
import { announce } from "@poetry/controllers/helpers/announce"

// The mark on a row that is still being written, and a row that carries
// it with the silence that goes with it. The two together are what this
// controller reads: the Markdown inside a row carries the mark alone.
const MARK = "data-streaming"
const WRITING = `[${MARK}][aria-live="off"]`

/**
 * What a transcript says about a reply that is still being written. It
 * sits on the transcript's log, whose rows a screen reader hears as they
 * are added. A reply that streams is the same row drawn again and again
 * with more of its text, and left to the log each drawing would be heard:
 * the opening words over and over, or the first word of every paragraph.
 *
 * So a row being written is rendered silent (aria-live="off") and
 * marked (data-streaming, the mark this controller reads), and three
 * things are said in its place. The mark is not aria-busy on purpose: a
 * reply that is stopped can be left as its last drawing, and a stale
 * aria-busy can hide a row's text from a screen reader for good, where
 * a stale mark of Poetry's own hides nothing.
 *
 * When a row starts being written, the replying value is said once in
 * the shared live region, so the silence that follows has a reason.
 *
 * When the server replaces the row with a finished one, a new element
 * with neither mark, the log itself says it, once and whole, as it says
 * any row added to it. This controller says nothing then.
 *
 * When the row is finished in place (a morph takes the marks off the
 * same element), nothing was added and the log is silent, so the row's
 * text is said in the shared live region. The row is kept out of the
 * log's hearing for that moment, since the same morph may add the last
 * paragraph as a new element, which the log would say as a fragment.
 *
 * Rows already being written when the page opens say nothing: a live
 * region speaks of changes, never of what was there.
 *
 * A row here is whatever element carries the two attributes: the
 * transcript's own row (poetry_message_scroller_item's streaming:), or
 * an element inside one, for a page that draws only that element again.
 */
export default class ReplyAnnouncerController extends Controller {
  static values = {
    // What is said when a reply starts being written. Empty, nothing is.
    replying: String
  }

  #writing = new Set()
  #observer = null

  /** Notes the rows already being written, and starts watching the log. */
  connect() {
    for (const row of this.element.querySelectorAll(WRITING)) this.#writing.add(this.#key(row))

    if (typeof MutationObserver === "undefined") return

    this.#observer = new MutationObserver((records) => this.#changed(records))
    this.#observer.observe(this.element, {
      childList: true, subtree: true, attributes: true, attributeFilter: ["aria-live"], attributeOldValue: true
    })
  }

  /** Stops watching. */
  disconnect() {
    this.#observer?.disconnect()
    this.#observer = null
    this.#writing.clear()
  }

  /**
   * Reads one batch of changes: rows added to the log being written,
   * and rows whose silence changed where they stand. A row that is no
   * longer there being written is forgotten, which is how a finished
   * row that replaced it is left to the log.
   *
   * @param {MutationRecord[]} records - the changes, in the order they happened
   */
  #changed(records) {
    for (const record of records) {
      if (record.type === "attributes") {
        const row = record.target

        if (row === this.element) continue

        if (row.matches(WRITING)) this.#started(row)
        else if (record.oldValue === "off" && !row.hasAttribute(MARK)) this.#finished(row)
      } else {
        for (const node of record.addedNodes) {
          if (node.nodeType !== Node.ELEMENT_NODE) continue

          if (node.matches(WRITING)) this.#started(node)
          for (const row of node.querySelectorAll(WRITING)) this.#started(row)
        }
      }
    }

    const present = new Set(Array.from(this.element.querySelectorAll(WRITING), (row) => this.#key(row)))

    for (const key of this.#writing) if (!present.has(key)) this.#writing.delete(key)
  }

  /**
   * A row is being written: said once for the reply, however many times
   * the row is drawn.
   *
   * @param {Element} row - the row carrying the mark
   */
  #started(row) {
    const key = this.#key(row)

    if (this.#writing.has(key)) return

    this.#writing.add(key)
    if (this.replyingValue) announce(this.replyingValue)
  }

  /**
   * A row was finished where it stands: its text is said, and the row is
   * kept silent to the log for what the same change may have added. Only
   * a row known to have been written is spoken for, so the silence this
   * leaves on it can be taken off later without a second reading.
   *
   * @param {Element} row - the row the mark left
   */
  #finished(row) {
    if (!this.#writing.delete(this.#key(row))) return

    row.setAttribute("aria-live", "off")

    const text = this.#words(row)

    if (text) announce(text)
  }

  /**
   * A row's text as it reads: what the browser renders, where it can say
   * (paragraphs apart, hidden parts left out), and otherwise each piece
   * of text with a space between, closed up before punctuation.
   *
   * @param {Element} row - the finished row
   * @returns {string} the text on one line
   */
  #words(row) {
    const rendered = typeof row.innerText === "string" ? row.innerText.replace(/\s+/g, " ").trim() : ""

    if (rendered) return rendered

    const walker = document.createTreeWalker(row, NodeFilter.SHOW_TEXT)
    const pieces = []

    while (walker.nextNode()) pieces.push(walker.currentNode.data)

    return pieces.join(" ").replace(/\s+/g, " ").replace(/\s+([.,;:!?])/g, "$1").trim()
  }

  /**
   * What makes a row the same row across drawings: its message id, else
   * its DOM id.
   *
   * @param {Element} row - a row of the log
   * @returns {string} the row's key
   */
  #key(row) {
    return row.getAttribute("data-message-id") || row.id
  }
}
