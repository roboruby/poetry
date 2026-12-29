// The messages of a transcript that came below its reader and have not
// been in sight since.

const idsOf = (rows) => rows.map((row) => row.dataset.messageId).filter(Boolean)

/**
 * Which messages of a transcript are new to its reader. A message is new
 * when it comes after the ones there were, and until any of it has been in
 * the viewport. One put before the others is history and is not.
 */
export class UnseenMessages {
  #ids = []
  #unseen = new Set()
  #started = false
  #after

  /**
   * @param {string} [after] - the last message the reader knew of, on a
   *   page that comes back
   */
  constructor(after) {
    this.#after = after
  }

  /** @returns {number} */
  get count() {
    return this.#unseen.size
  }

  /** @returns {string | undefined} the last message that is not new */
  get last() {
    return this.#ids.findLast((id) => !this.#unseen.has(id))
  }

  /**
   * Takes the rows there are now.
   *
   * @param {HTMLElement[]} rows
   */
  read(rows) {
    const ids = idsOf(rows)
    const known = new Set(this.#started ? this.#ids : [this.#after])
    const last = ids.findLastIndex((id) => known.has(id))
    const here = new Set(ids)

    for (const id of this.#unseen) if (!here.has(id)) this.#unseen.delete(id)
    if (last >= 0) for (const id of ids.slice(last + 1)) this.#unseen.add(id)
    this.#ids = ids
    this.#started = true
  }

  /**
   * Lets go of the ones that are in sight, or were passed.
   *
   * @param {HTMLElement[]} rows
   * @param {HTMLElement} viewport
   */
  look(rows, viewport) {
    if (this.#unseen.size === 0) return

    const bottom = viewport.getBoundingClientRect().bottom

    for (const row of rows) {
      if (this.#unseen.has(row.dataset.messageId) && row.getBoundingClientRect().top < bottom) this.#unseen.delete(row.dataset.messageId)
    }
  }

  /** The reader is at the end, or on their way there. */
  clear() {
    this.#unseen.clear()
  }
}
