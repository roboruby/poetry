// What tells the fields of a page apart that say the same of themselves,
// as rows[][note] does in every row: the words of the row each is in. The
// text around a field, up to the next one that says the same, with where
// its links go and what its hidden inputs post. Asked by
// helpers/typed_text and helpers/moved_choice, which follow a field
// through a morph.
//
// A field here is an object with its key (what the markup says of it), its
// control, its name, the element its row is looked for from (start) and
// the fields of its page with the same key (alike).
import { givenId } from "@poetry/controllers/helpers/field_identity"

/**
 * The parts of a name that count places, or say it is one of a list.
 *
 * @type {RegExp}
 */
export const PLACES = /\[\d*\]/g

/**
 * The root of a slider.
 *
 * @type {string}
 */
export const SLIDER_ROOT = '[data-controller~="poetry--core--slider"]'

/**
 * The root of a calendar.
 *
 * @type {string}
 */
export const CALENDAR_ROOT = '[data-controller~="poetry--core--calendar"]'

// What a page's script writes in the text of a row, or a person does.
const DRAWN = 'option, textarea, output, script, style, template, [aria-live], [data-slot$="-value"], [data-slot="combobox-chips"], ' +
  '[data-slot="calendar"], [data-slot="date-field-segment"], [data-slot="date-field-literal"], [data-slot="input-otp-slot"], ' +
  '[data-poetry--core--date-picker-target="label"]'

/**
 * The fields by their key.
 *
 * @param {Object[]} fields
 * @returns {Map<string, Object[]>}
 */
export function alikeByKey(fields) {
  const byKey = new Map()

  for (const field of fields) {
    field.alike = byKey.get(field.key) ?? []
    field.alike.push(field)
    byKey.set(field.key, field.alike)
  }
  return byKey
}

/**
 * How many of the fields that say the same each element around them
 * holds. Counted once for them all, since each is asked where its row
 * ends.
 *
 * @param {Object[]} alike
 * @returns {Map<Element, number>}
 */
function holdersOf(alike) {
  if (alike.holders) return alike.holders

  const holders = new Map()

  for (const { control } of alike) {
    for (let around = control.parentElement; around; around = around.parentElement) {
      holders.set(around, (holders.get(around) ?? 0) + 1)
    }
  }
  return (alike.holders = holders)
}

/**
 * The words around a field, from its parent up to its row: the largest
 * part of the page that holds no other field that says the same. A form,
 * and an element with an id, hold rows and are none.
 *
 * @param {Object} field - one with no id
 * @returns {string[]} a text for each element on the way
 */
export function wordsAround(field) {
  if (field.words) return field.words

  const holding = holdersOf(field.alike)
  const words = []
  const signs = []

  for (let around = field.start; around; around = around.parentElement) {
    if (around.matches("form, body, turbo-frame") || givenId(around)) break
    if (holding.get(around) > 1) break
    const said = wordsIn(around, field)

    words.push(said.words)
    signs.push(said.signs)
  }
  field.signs = signs
  return (field.words = words)
}

/**
 * What a part of the page says, but for what is drawn in it since.
 *
 * @param {Element} part
 * @param {Object} field - whose own inputs say nothing
 * @returns {{words: string, signs: string}} signs is what a row is known
 *   by where its text changes: where its links go, and what its hidden
 *   inputs post
 */
function wordsIn(part, field) {
  const words = []
  const signs = []
  const sign = (text) => { words.push(text); signs.push(text) }
  const read = (node) => {
    if (node.nodeType === Node.TEXT_NODE) {
      words.push(node.data)
      return
    }
    if (node.nodeType !== Node.ELEMENT_NODE || node.matches(DRAWN)) return
    if (node.matches("a[href]")) sign(node.getAttribute("href"))
    if (node.matches('input[type="hidden"]') && isRowsOwn(node, field)) sign(node.getAttribute("value") ?? "")
    node.childNodes.forEach(read)
  }

  read(part)
  return { words: words.join(" ").replace(/\s+/g, " ").trim(), signs: signs.join(" ") }
}

/**
 * Whether a hidden input is the row's, as a record's id is, and not what a
 * control in it posts, nor the token of a form in it: each render makes
 * another.
 *
 * @param {HTMLInputElement} input
 * @param {Object} field
 * @returns {boolean}
 */
function isRowsOwn(input, field) {
  return input.name !== field.name && !isToken(input) && !input.closest(`${SLIDER_ROOT}, ${CALENDAR_ROOT}`) &&
    !input.parentElement.querySelector(`:scope > input[type="checkbox"][name="${CSS.escape(input.name)}"]`)
}

/**
 * Whether a hidden input posts a form's authenticity token.
 *
 * @param {HTMLInputElement} input
 * @returns {boolean}
 */
function isToken(input) {
  return input.name === (document.head.querySelector('meta[name="csrf-param"]')?.content || "authenticity_token")
}

/**
 * Whether two fields have the same words around them, as far up as both
 * have a row.
 *
 * @param {Object} field
 * @param {Object} other
 * @returns {string | false} the words, which may be none
 */
export function sharedWords(field, other) {
  const [mine, theirs] = [wordsAround(field), wordsAround(other)]
  const depth = Math.min(mine.length, theirs.length)

  if (depth === 0) return mine.length === theirs.length && ""
  return mine[depth - 1] === theirs[depth - 1] && mine[depth - 1]
}

/**
 * The field a person typed in, on the page a morph has made or brings.
 *
 * The row with its words is its row. Where several rows have them, or none
 * has any, its place among those tells it, while there are as many and the
 * server says of that place what it said. So does its place where the
 * words of its row have changed, unless they are another row's, or its
 * links or hidden inputs say it is another.
 *
 * @param {Object} field - as it was before the morph, with what the
 *   server said of it (served), whether its name counts places (counted)
 *   and whether anything in it may be lost (followed)
 * @param {Object[]} now - what says the same on the page now
 * @returns {Object | undefined} undefined when it is gone, or cannot be
 *   told from another
 */
export function homeOf(field, now) {
  if (field.gone) return undefined

  const alone = !field.counted && field.alike.length === 1 && now.length === 1

  if (alone && field.name.search(PLACES) < 0) return now[0]

  const hasWords = field.followed ? (other) => Boolean(sharedWords(field, other)) : () => false
  const [mine, theirs] = [field.alike.filter(hasWords), now.filter(hasWords)]

  if (mine.length === 1 && theirs.length === 1) return theirs[0]
  if (theirs.length > 0) return placeAmong(field, mine, theirs)
  if (alone) return now[0]

  const place = placeAmong(field, withName(field.alike, field.name), withName(now, field.name))

  if (!place || !field.followed) return place
  return hasSigns(field, place) && !field.alike.some((other) => sharedWords(other, place)) ? place : undefined
}

/**
 * The fields with a name, of the ones that say the same. Sorted out once
 * for them all, since each is asked.
 *
 * @param {Object[]} alike
 * @param {string} name
 * @returns {Object[]}
 */
function withName(alike, name) {
  if (!alike.named) {
    alike.named = new Map()
    for (const field of alike) {
      if (!alike.named.has(field.name)) alike.named.set(field.name, [])
      alike.named.get(field.name).push(field)
    }
  }
  return alike.named.get(name) ?? []
}

/**
 * The field at the same place among as many, of which the server says the
 * same.
 *
 * @param {Object} field
 * @param {Object[]} before
 * @param {Object[]} after
 * @returns {Object | undefined}
 */
function placeAmong(field, before, after) {
  const place = after[before.indexOf(field)]

  return before.length === after.length && place?.served === field.served ? place : undefined
}

/**
 * Whether the links and the hidden inputs of two rows are the same.
 *
 * @param {Object} field
 * @param {Object} other
 * @returns {boolean}
 */
function hasSigns(field, other) {
  const depth = Math.min(wordsAround(field).length, wordsAround(other).length)

  return depth === 0 || field.signs[depth - 1] === other.signs[depth - 1]
}
