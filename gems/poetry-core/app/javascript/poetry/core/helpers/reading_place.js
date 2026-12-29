// Where a reader of a transcript is, through a page that comes back: a
// scroll container always opens at its top, and only the page's own
// scroll is the browser's to restore.
//
// - Back and forward: Turbo renders a clone it kept of the page. The place
//   goes with the clone, in the mark the scroller leaves on it.
// - A refresh that replaces the page: read from the page being left, and
//   used while the message the reader was at is still there. What came
//   below it since is new to them (helpers/unseen_messages.js).
// - A reload by the browser, or a return from another site: a page has
//   nothing of its own to keep it in, so the last page left says it in
//   the tab's session storage, message ids and pixels alone.
//
// Any other visit, and the preview Turbo shows during one, opens where
// the transcript is asked to. A morph replaces nothing and needs none of
// this.

/**
 * @typedef {Object} ReadingPlace
 * @property {boolean} [end] - the end, wherever that is now
 * @property {string} [id] - the first message in sight
 * @property {number} [top] - how far under the viewport's top it is
 * @property {string} [last] - the last message that was not new to them
 */

/**
 * The opening-position hold: hides a viewport until it is where it opens.
 *
 * @type {string}
 */
export const HOLD_ATTRIBUTE = "data-pending-scroll"

// What a held scroller, or one with a place, wears into Turbo's cached
// clone; a render of the clone turns it into the hold. Nothing styles it.
const MARK_ATTRIBUTE = "data-pending-scroll-restore"
const STORED = "poetry:message-scroller"
const SCROLLERS = '[data-controller~="poetry--core--message-scroller"]'
const LIST = '[data-poetry--core--message-scroller-target="content"]'
const VIEWPORT = '[data-poetry--core--message-scroller-target="viewport"]'

// The scrollers on the page, with what each says of its reader's place.
const readers = new Map()
// A root about to be on the page -> the place it opens at.
const places = new WeakMap()
let refreshing = false
// Whether this is still the page the browser loaded.
let loaded = true
let stored

/**
 * Has a scroller answer for its reader's place while it is on the page.
 *
 * @param {HTMLElement} root
 * @param {() => ReadingPlace | null} read
 * @returns {() => void} takes it off again
 */
export function answerForPlace(root, read) {
  readers.set(root, read)

  return () => { if (readers.get(root) === read) readers.delete(root) }
}

/**
 * The place a scroller's reader had before the page came back.
 *
 * @param {HTMLElement} root
 * @returns {ReadingPlace | null}
 */
export function placeBefore(root) {
  return places.get(root) ?? (loaded ? storedPlaces()[nameOf(root)] : null) ?? null
}

/**
 * What tells a scroller from the others on every render of its page.
 *
 * @param {HTMLElement} root
 * @returns {string} its id, or its list's; empty with neither
 */
function nameOf(root) {
  return root.id || root.querySelector(LIST)?.id || ""
}

/**
 * Marks a scroller for the clone Turbo is about to take. The live page is
 * never held here: Turbo also caches a page it stays on (a #fragment
 * typed into the address bar), and nothing would release it.
 *
 * @param {HTMLElement} root
 * @param {HTMLElement} viewport
 * @param {boolean} held - whether it opens anywhere but at the start
 */
export function markForReturn(root, viewport, held) {
  const place = readers.get(root)?.() ?? null

  for (const element of [root, viewport]) {
    if (held || place) element.setAttribute(MARK_ATTRIBUTE, "")
    else element.removeAttribute(MARK_ATTRIBUTE)
  }
  if (place) root.setAttribute(MARK_ATTRIBUTE, JSON.stringify(place))
}

/**
 * What the last page left said of its places, when the browser has loaded
 * that page again.
 *
 * @returns {Object<string, ReadingPlace>} by the scrollers' names
 */
function storedPlaces() {
  if (stored) return stored

  stored = {}
  try {
    const said = JSON.parse(window.sessionStorage.getItem(STORED) ?? "null")
    const how = performance.getEntriesByType?.("navigation")[0]?.type

    if (said?.page === pageNow() && ["reload", "back_forward"].includes(how)) stored = said.places
  } catch {
    // A page may be refused its storage: it opens where it is asked to.
  }
  return stored
}

const pageNow = () => window.location.pathname + window.location.search

/** Says the places of the page being left. */
function storePlaces() {
  const said = [...readers].map(([root, read]) => [nameOf(root), read()]).filter(([name, place]) => name && place)

  try {
    if (said.length > 0) window.sessionStorage.setItem(STORED, JSON.stringify({ page: pageNow(), places: Object.fromEntries(said) }))
    else window.sessionStorage.removeItem(STORED)
  } catch {
    // Refused, or full.
  }
}

/**
 * Gives the scrollers of a page about to be rendered their places, and
 * holds them while the page is still out of sight.
 *
 * @param {HTMLElement} body
 * @param {boolean} replaces - whether it replaces the page
 */
function bringPlaces(body, replaces) {
  const preview = document.documentElement.hasAttribute("data-turbo-preview")

  for (const element of body.querySelectorAll(`[${MARK_ATTRIBUTE}]`)) {
    const place = element.getAttribute(MARK_ATTRIBUTE)

    element.removeAttribute(MARK_ATTRIBUTE)
    element.setAttribute(HOLD_ATTRIBUTE, "")
    if (place && !preview) places.set(element, JSON.parse(place))
  }
  if (!refreshing || !replaces) return

  const left = new Map([...readers].map(([root, read]) => [nameOf(root), read]))

  for (const root of body.querySelectorAll(SCROLLERS)) {
    const name = nameOf(root)
    const place = name && left.get(name)?.()

    if (!place || (!place.end && !hasMessage(root, place.id))) continue
    places.set(root, place)
    for (const element of [root, root.querySelector(VIEWPORT)]) element?.setAttribute(HOLD_ATTRIBUTE, "")
  }
}

const hasMessage = (root, id) => [...root.querySelectorAll("[data-message-id]")].some((row) => row.dataset.messageId === id)

// Heard for once, at the document, since the page being left may hold no
// scroller.
if (typeof document !== "undefined") {
  document.addEventListener("turbo:visit", ({ detail }) => {
    refreshing = detail?.action === "replace" && new URL(detail.url, window.location.href).pathname === window.location.pathname
  })
  document.addEventListener("turbo:before-render", ({ detail }) => {
    if (!detail?.newBody) return

    bringPlaces(detail.newBody, detail.renderMethod !== "morph")
    loaded = false
  })
  window.addEventListener("pagehide", storePlaces)
}
