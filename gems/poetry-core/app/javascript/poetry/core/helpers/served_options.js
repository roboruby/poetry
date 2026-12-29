// What a hidden native select says of a choice through a Turbo morph, for
// the controls drawn over one (Select and Combobox): the options the
// server rendered selected are its defaults, and an option whose state
// differs from its default is the person's.

/**
 * The values the server rendered selected, in the options' order.
 *
 * @param {HTMLSelectElement | null} native
 * @returns {string[]}
 */
export function servedValues(native) {
  return [...(native?.options ?? [])].filter((option) => option.defaultSelected).map((option) => option.value)
}

/**
 * The value a select that takes one ends a morph with: the person's when
 * it differs from the one the server rendered last and the new render
 * still offers it, else the new render's.
 *
 * @param {HTMLSelectElement | null} native - the select on the page, not yet morphed
 * @param {HTMLSelectElement | null} served - the one the server renders now
 * @param {string} said - the value the new render says
 * @returns {string}
 */
export function valueAfterMorph(native, served, said) {
  if (!native || native.value === (servedValues(native).at(-1) ?? "")) return said

  return offers(served, native.value) ? native.value : said
}

/**
 * The list a select that takes several ends a morph with. Each value is
 * its own choice, as each option is to the morph guard: one the person
 * added or took out stays so, and the rest are the new render's. The
 * person's order leads; an untouched list is the new render's as it is.
 *
 * @param {HTMLSelectElement | null} native - the select on the page, not yet morphed
 * @param {HTMLSelectElement | null} served - the one the server renders now
 * @param {string[]} live - the list on the page, in its order
 * @param {string[]} said - the list the new render says, in its order
 * @returns {string[]}
 */
export function valuesAfterMorph(native, served, live, said) {
  const changed = new Set([...(native?.options ?? [])]
    .filter((option) => option.selected !== option.defaultSelected && offers(served, option.value))
    .map((option) => option.value))

  if (changed.size === 0) return said

  return [
    ...live.filter((value) => changed.has(value) || said.includes(value)),
    ...said.filter((value) => !changed.has(value) && !live.includes(value))
  ]
}

/**
 * The list a select that takes several holds once a morph has brought a
 * person's options to it: in the order they left them, then the new
 * render's.
 *
 * @param {string[]} selected - the values its options now say
 * @param {string[]} order - the person's list as it was
 * @param {string[]} said - the list the new render says, in its order
 * @returns {string[]}
 */
export function valuesInOrder(selected, order, said) {
  return [...new Set([...order, ...said, ...selected])].filter((value) => selected.includes(value))
}

/**
 * Puts the options a person picked, and the new render does not list,
 * into that render, unselected: for a list loaded as one types, whose
 * page never lists what was loaded. Called before the morph has reached
 * the select, which then keeps each as an option the server offers.
 *
 * @param {HTMLSelectElement | null} native - the select on the page, not yet morphed
 * @param {HTMLSelectElement | null} served - the one the server renders now
 */
export function carryPicked(native, served) {
  for (const option of native?.options ?? []) {
    if (option.selected && !option.defaultSelected && !offers(served, option.value)) served?.append(option.cloneNode(true))
  }
}

/**
 * Whether a select has an option of this value.
 *
 * @param {HTMLSelectElement | null} select
 * @param {string} value
 * @returns {boolean}
 */
const offers = (select, value) => [...(select?.options ?? [])].some((option) => option.value === value)
