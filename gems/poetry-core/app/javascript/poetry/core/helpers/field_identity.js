// What the markup says of a field that is given no id: what is around it
// and where it posts. Asked by helpers/typed_text and helpers/moved_choice,
// which follow a field through a morph.

// What a component with no id: and no key: gives its parts, some of which
// name no slot.
const MADE_UP = /-[0-9a-f]{16}(?:-|$)/

/**
 * How an id begins that an element with none is lent for one morph.
 *
 * @type {string}
 */
export const LENT_ID = "poetry-morph-"

/**
 * The id a page gives an element, if it was not made up for the render or
 * lent for the morph.
 *
 * @param {Element} element
 * @returns {string | null}
 */
export function givenId(element) {
  const id = element.getAttribute("id")

  if (id?.startsWith(LENT_ID)) return null
  if (!id) return null
  return MADE_UP.test(id) && (id.startsWith("poetry-") || element.hasAttribute("data-slot")) ? null : id
}

/**
 * The nearest id around a node.
 *
 * @param {Element | null} element - its parent
 * @param {string | null} [beyond] - the answer when there is none
 * @returns {string | null}
 */
export function idAround(element, beyond = null) {
  for (let near = element?.closest("[id]"); near; near = near.parentElement?.closest("[id]")) {
    const id = givenId(near)
    if (id) return id
  }
  return beyond
}

/**
 * Where a control posts, by its form's markup: a form's own properties
 * can be hidden by a field of that name.
 *
 * @param {Element} control - a form control
 * @returns {string | null} null outside a form, or in one that says nothing
 */
export function actionOf(control) {
  return control.form?.getAttribute("action") ?? null
}
