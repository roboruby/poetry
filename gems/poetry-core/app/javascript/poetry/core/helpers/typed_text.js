// Typed text through a morph: it stays with the field it was typed in.
// A morph pairs the elements of two pages by id, and by their place
// where they have none, so a field given no id could be morphed into
// another field, with what a person had typed in it, whenever a render
// added, took away or moved one.
//
// What the markup says of such a field tells it from the others: its
// name, its kind, the action of its form and the nearest id around it. A
// field that is the only one of these on both pages is the same field
// wherever it stands: its text, and the focus, go to it, with no event.
//
// Fields that say the same (rows[][note] in every row) cannot be told
// apart, and a number in a name (rows[0][note]) counts places. The text
// typed in one stays where it is while there are as many of them as
// before and the server says of that place what it said of it, and is
// let go otherwise: never in a field it may not have been typed in.
//
// A field with an id of its own is left to the morph, which pairs it by
// that. An id Poetry made up for the render is none, nor is one lent for
// the morph. Installed once per document by registerPoetryControllers;
// the morph guard asks isOwnField, and helpers/morph_panels, which
// arranges the page before a morph, has the fields read before it does.

// What a component with no id: and no key: gives its parts.
const MADE_UP = /-[0-9a-f]{16}(?:-|$)/
/**
 * How an id begins that an element with none is lent for one morph.
 *
 * @type {string}
 */
export const LENT_ID_PREFIX = "poetry-morph-"
const COUNTED = /\[\d+\]/

// The inputs a person types in. The ones of a line of text are one kind:
// a password shown is a text input until it is hidden again.
const LINES = new Set(["text", "search", "tel", "url", "email", "password"])
const PARTS = new Set(["number", "date", "time", "datetime-local", "month", "week"])

// input -> what its controller says of it (describeField).
const described = new WeakMap()
// document -> true once installed.
const installed = new WeakSet()
// The morph under way: the fields it found, and the pages it brings.
let inPassage = null
// input -> what was typed in it, on another element until this morph.
const arrived = new Map()
let movingFocus = false

/**
 * What a controller knows of the field its native input posts for, which
 * the input alone cannot say.
 *
 * @typedef {Object} FieldDescription
 * @property {() => any} [typed] - what a person typed, in the
 *   controller's own terms, undefined when they typed nothing; without it
 *   the input's value against its default says so
 * @property {() => Element} [surface] - the control that takes the focus
 *   and the typing in place of the input
 * @property {() => any} [focused] - where in the field the focus is,
 *   undefined when it is elsewhere
 * @property {(focused: any) => void} [resume] - puts the focus there
 */

/**
 * Describes the field an input posts for, until the returned function
 * is called.
 *
 * @param {HTMLInputElement | HTMLTextAreaElement} input
 * @param {FieldDescription} description
 * @returns {() => void}
 */
export function describeField(input, description) {
  described.set(input, description)

  return () => { if (described.get(input) === description) described.delete(input) }
}

/**
 * What was typed in the field an input is now, when a morph has brought
 * it from another element: what its description said, or true. Known
 * while the controllers settle the morph, when the input's value already
 * holds the text.
 *
 * @param {Element} input
 * @returns {any} undefined when nothing was brought
 */
export function typedInto(input) {
  if (inPassage) arrive(document)

  return arrived.get(input)
}

/**
 * Whether a morph is what takes the focus from an element: it removes
 * the one that has it, or the focus goes on in another that is the same
 * field. No one left the field.
 *
 * @returns {boolean}
 */
export function isFocusMoving() {
  return movingFocus || inPassage !== null
}

/**
 * Whether a morph turns a control into the same field, so that what a
 * person typed in it may stay.
 *
 * @param {Element} control - the element the morph has reached
 * @param {Element} served - the element the server rendered for it
 * @returns {boolean} true for one that is no typed field, or has an id
 */
export function isOwnField(control, served) {
  const field = inPassage?.fields.get(control)

  if (!field) return true

  field.own ??= isSame(field, control, served)
  return field.own
}

/**
 * Whether the server's element is the field a control was before the
 * morph.
 *
 * @param {Object} field - as fieldOf gave it before the morph
 * @param {Element} control
 * @param {Element} served
 * @returns {boolean}
 */
function isSame(field, control, served) {
  if (field.kind !== typedKindOf(served) || field.name !== served.name || field.action !== actionOf(served)) return false

  const now = servedCount(served)

  if (field.alone && now <= 1 && !field.counted) return true
  return field.alike === now && control.defaultValue === served.defaultValue
}

/**
 * How many fields of a render say the same as this one.
 *
 * @param {Element} served
 * @returns {number}
 */
function servedCount(served) {
  const page = topOf(served)
  const around = inPassage.pages.get(page) ?? null
  let counts = inPassage.counts.get(page)

  if (!counts) {
    counts = new Map()
    for (const control of controlsIn(page)) {
      const key = fieldOf(control, around)?.key
      if (key) counts.set(key, (counts.get(key) ?? 0) + 1)
    }
    inPassage.counts.set(page, counts)
  }
  return counts.get(fieldOf(served, around)?.key) ?? 1
}

/**
 * @param {ParentNode} root
 * @returns {NodeListOf<Element>} what a person might type in there
 */
const controlsIn = (root) => root.querySelectorAll("input, textarea")

/**
 * @param {Node} node
 * @returns {Node} the page, or the part of one, that holds it
 */
function topOf(node) {
  while (node.parentNode) node = node.parentNode
  return node
}

/**
 * @param {Element} control
 * @returns {string | null} null for one a person does not type in
 */
function typedKindOf(control) {
  if (control instanceof HTMLTextAreaElement) return "textarea"
  if (!(control instanceof HTMLInputElement)) return null
  if (LINES.has(control.type)) return "line"
  return PARTS.has(control.type) ? control.type : null
}

// A form's own properties can be hidden by a field of that name.
const actionOf = (control) => control.form?.getAttribute("action") ?? null

/**
 * The id a page gives an element, if it was not made up for the render or
 * lent for the morph.
 *
 * @param {Element} element
 * @returns {string | null}
 */
function givenId(element) {
  const id = element.getAttribute("id")

  if (id?.startsWith(LENT_ID_PREFIX)) return null
  return id && !(element.hasAttribute("data-slot") && MADE_UP.test(id)) ? id : null
}

/**
 * The nearest id around a node.
 *
 * @param {Element | null} element - its parent
 * @param {string | null} beyond - the answer when there is none
 * @returns {string | null}
 */
function idAround(element, beyond) {
  for (let near = element?.closest("[id]"); near; near = near.parentElement?.closest("[id]")) {
    const id = givenId(near)
    if (id) return id
  }
  return beyond
}

/**
 * What the markup says of a field a person types in.
 *
 * @param {Element} control
 * @param {string | null} [beyond] - the nearest id around a part of a page
 * @returns {{key: string, kind: string, name: string, action: string | null, counted: boolean} | null}
 *   null for one with no name, or with an id a morph pairs it by
 */
function fieldOf(control, beyond = null) {
  const kind = typedKindOf(control)
  const { name } = control

  if (!kind || !name || givenId(control)) return null

  const action = actionOf(control)
  const key = JSON.stringify([idAround(control.parentElement, beyond), action, kind, name])

  return { key, kind, name, action, counted: COUNTED.test(name) }
}

/**
 * The fields of a page by what the markup says of them.
 *
 * @param {Document} doc
 * @returns {Map<string, Element[]>}
 */
function fieldsByKey(doc) {
  const found = new Map()

  for (const control of controlsIn(doc)) {
    const field = fieldOf(control)
    if (!field) continue
    if (found.has(field.key)) found.get(field.key).push(control)
    else found.set(field.key, [control])
  }
  return found
}

/**
 * Where the focus is in a field.
 *
 * @param {Element} control
 * @returns {any} undefined when it is elsewhere
 */
function focusIn(control) {
  const description = described.get(control)

  if (description?.focused) return description.focused()

  const surface = description?.surface?.() ?? control

  if (surface !== surface.ownerDocument.activeElement) return undefined
  return { start: surface.selectionStart, end: surface.selectionEnd }
}

/**
 * Reads the page as a morph sets out, before it writes anything. Read
 * once for each morph, by whoever asks first.
 *
 * @param {Document} [doc=document]
 */
export function setOut(doc = document) {
  if (inPassage) return

  const fields = new Map()

  for (const controls of fieldsByKey(doc).values()) {
    for (const control of controls) {
      const description = described.get(control)
      const dirty = control.value !== control.defaultValue || undefined

      fields.set(control, {
        ...fieldOf(control), alone: controls.length === 1, alike: controls.length,
        text: control.value, typed: description?.typed ? description.typed() : dirty,
        focused: focusIn(control), active: doc.activeElement
      })
    }
  }
  inPassage = { fields, pages: new Map(), counts: new Map() }
  queueMicrotask(() => arrive(doc))
}

/**
 * Lets go of what was typed in a part of the page that closes before the
 * morph under way because the server's is another: the fields may say the
 * same, and are of something else. The focus is the closing part's to
 * give back.
 *
 * @param {Element} part
 */
export function letGoOfTyped(part) {
  for (const control of controlsIn(part)) {
    const field = inPassage?.fields.get(control)

    if (field) Object.assign(field, { own: false, alone: false, focused: undefined })
  }
}

/**
 * Once the morph has passed, and before a controller settles or connects:
 * gives each text to the element that is its field now. The page's morph
 * says when it is done, and a stream's returns; a frame's is done by the
 * next microtask, or by the time a controller asks what was typed.
 *
 * @param {Document} doc
 */
function arrive(doc) {
  if (!inPassage) return

  const { fields } = inPassage
  // A field that stays, but whose control the focus was in is another
  // element now, has lost it, and maybe the text with it.
  const stays = (control, field) => field.own !== false && control.isConnected
  const emptied = (field) => field.focused !== undefined && !field.active.isConnected
  const moved = [...fields].filter(([control, field]) =>
    (field.typed !== undefined || field.focused !== undefined) && (!stays(control, field) || emptied(field)))

  inPassage = null
  if (moved.length === 0) return

  const found = fieldsByKey(doc)
  let focus = null

  for (const [control, field] of moved) {
    const same = field.alone && !field.counted ? found.get(field.key) ?? [] : []
    const other = same.length === 1 && same[0] !== control ? same[0] : null
    const place = stays(control, field) ? control : other

    if (place && field.typed !== undefined) {
      if (place.value !== field.text) place.value = field.text
      arrived.set(place, field.typed)
    }
    // One that is still its own field, told from the others by nothing,
    // loses its text and keeps the focus.
    const letGo = field.own === false && control.isConnected && fieldOf(control)?.key === field.key
    if (field.focused !== undefined && !letGo) focus = { place, ...field }
  }

  // After the controllers have settled, which they do in the microtasks
  // queued while the morph ran.
  queueMicrotask(() => {
    arrived.clear()
    if (focus) moveFocus(doc, focus)
  })
}

/**
 * Goes on in the element that is the field now. With none on the page the
 * focus leaves the element, which is another field.
 *
 * @param {Document} doc
 * @param {{place: Element | null, focused: any, active: Element}} focus
 */
function moveFocus(doc, { place, focused, active }) {
  // Something else has taken it since.
  if (doc.activeElement !== active && doc.activeElement !== doc.body) return

  movingFocus = true
  try {
    if (!place) {
      if (doc.activeElement === active) active.blur()
      return
    }

    const description = described.get(place)

    if (description?.resume) {
      description.resume(focused)
      return
    }

    const surface = description?.surface?.() ?? place

    surface.focus({ preventScroll: true })
    // A number input has no selection to put back.
    if (focused.start !== null && focused.start !== undefined) surface.setSelectionRange(focused.start, focused.end)
  } finally {
    movingFocus = false
  }
}

/**
 * Hears every morph of a document, once.
 *
 * @param {Document} [doc=document]
 * @returns {boolean} true when this call installed it
 */
export function installTypedText(doc = document) {
  if (installed.has(doc)) return false

  installed.add(doc)
  // On the way down: before the morph guard and the controllers ask.
  doc.addEventListener("turbo:before-morph-element", ({ target, detail }) => {
    setOut(doc)

    // A part of a page does not say what is around it.
    const page = detail?.newElement && topOf(detail.newElement)
    if (!page) return
    if (!inPassage.pages.has(page)) inPassage.pages.set(page, idAround(target.parentElement, null))
    // Asked before anything is written, and answered once.
    isOwnField(target, detail.newElement)
  }, true)
  doc.addEventListener("turbo:morph", () => arrive(doc), true)
  // The children of a frame or of a stream's target are morphed without
  // it, and a new one is put in with no event.
  doc.addEventListener("turbo:before-frame-morph", () => setOut(doc), true)
  doc.addEventListener("turbo:before-stream-render", ({ detail, target }) => {
    const render = detail?.render

    if (!render || target.getAttribute("method") !== "morph") return
    detail.render = (stream) => {
      setOut(doc)
      try {
        return render(stream)
      } finally {
        arrive(doc)
      }
    }
  })
  return true
}
