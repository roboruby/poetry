// A choice through a morph: a tick, a radio button, a select, a range, a
// slider and a day picked in a calendar stay with the field they were made
// in, as typed text does (helpers/typed_text, which says when a morph sets
// out and arrives).
//
// A choice is never kept on the element it was made on: a morph may turn
// that element into another field, or an option into another option. What
// a person chose is read before the morph writes anything, the server's
// lands everywhere, and the person's is then written, with no event, to
// the field that is theirs now, by the value it names.
//
// WHICH FIELD. What the markup says of it: its name, its kind, the action
// of its form, the nearest id around it and, for a checkbox, its value.
// The only one of these on both pages is the same field. Where several say
// the same, or the name is one of a list (rows[][done], rows[0][done]),
// the words of its row tell it apart: the text around it, up to the next
// field that says the same, with where its links go and what its hidden
// inputs post. Rows with the same words are told apart by nothing: a
// choice stays at its place among them while the server renders as many,
// and is let go otherwise, never put in a field it may not have been made
// in.
//
// A control with an id of its own is paired by it, and the morph guard
// answers for it; so does it for one the morph does not reach.
import { actionOf, givenId, idAround } from "@poetry/controllers/helpers/field_identity"

// The parts of a name that count places, or say it is one of a list.
const PLACES = /\[\d*\]/g
// The kinds that post a list, or are told by a value, under one name[].
const LISTS = new Set(["tick", "selects", "slider"])
const SLIDER_ROOT = '[data-controller~="poetry--core--slider"]'
const CALENDAR_ROOT = '[data-controller~="poetry--core--calendar"]'
const PICKED = ["month", "selected", "range-start", "range-end", "served"]
  .map((name) => `data-poetry--core--calendar-${name}-value`)
const MODE = "data-poetry--core--calendar-mode-value"
const CHOICES = `select, input[type="checkbox"], input[type="radio"], input[type="range"], input[type="color"], ${SLIDER_ROOT}, ${CALENDAR_ROOT}`

// What a page's script writes in the text of a row, or a person does.
const DRAWN = 'option, textarea, output, script, style, template, [aria-live], [data-slot$="-value"], [data-slot="combobox-chips"], ' +
  '[data-slot="calendar"], [data-slot="date-field-segment"], [data-poetry--core--date-picker-target="label"]'

// The choices of the page as the morph under way found them, by control.
let setOff = null
// control or root -> what a morph has brought it, until they have settled.
const brought = new Map()

/**
 * The option a select that takes one shows as the server rendered it: the
 * last one rendered selected, or the first that is not disabled.
 *
 * @param {HTMLSelectElement} select
 * @returns {HTMLOptionElement | undefined}
 */
export function servedOption(select) {
  const options = [...select.options]

  return options.filter((option) => option.defaultSelected).at(-1) ??
    (select.size > 1 ? undefined : options.find((option) => !option.matches(":disabled")))
}

/**
 * Whether a morph under way takes the server's choice for a control or a
 * root, whoever changed it: the person's is written once it has passed.
 *
 * @param {Element} element - a control, or the root of a slider or a calendar
 * @returns {boolean}
 */
export function isChoiceMoving(element) {
  const choice = setOff?.choices.get(element)

  if (!choice) return false

  choice.reached = true
  return choice.made !== undefined
}

/**
 * What a person had chosen in the field a control is now, when a morph has
 * brought it. A controller asks typedInto (helpers/typed_text), which has
 * the morph arrive first.
 *
 * @param {Element | null | undefined} element - a control, or the root of
 *   a slider or a calendar
 * @returns {any} undefined when nothing was brought
 */
export function broughtTo(element) {
  return brought.get(element)
}

// What each kind of choice is: made reads what a person chose, undefined
// while it is the server's; served what the server rendered; write puts a
// choice in a field, false when the field does not offer it.
const KINDS = {
  tick: {
    made: ([input], description) => {
      if (description?.typed) return description.typed()
      return input.checked === input.defaultChecked ? undefined : input.checked
    },
    served: ([input]) => input.defaultChecked,
    write: ([input], made) => { input.checked = made === true || made === "checked" }
  },
  radio: {
    made: (inputs) => {
      if (inputs.every((input) => input.checked === input.defaultChecked)) return undefined
      return inputs.find((input) => input.checked)?.value ?? null
    },
    served: (inputs) => inputs.map((input) => input.defaultChecked && input.value),
    write: (inputs, made) => {
      if (made !== null && !inputs.some((input) => input.value === made)) return false
      for (const input of inputs) input.checked = input.value === made
    }
  },
  select: {
    made: ([select], description) => {
      const shown = select.options[select.selectedIndex]

      if (shown === servedOption(select)) return undefined
      return { value: shown?.value ?? null, loaded: description?.loaded?.() ?? [] }
    },
    served: ([select]) => servedOption(select)?.value,
    write: ([select], { value, loaded }) => {
      offerLoaded(select, loaded)

      const index = [...select.options].findIndex((option) => option.value === value)

      if (index < 0 && value !== null) return false
      select.selectedIndex = index
    }
  },
  selects: {
    // Each option is a choice of its own.
    made: ([select], description) => {
      const changed = [...select.options].filter((option) => option.selected !== option.defaultSelected)

      if (changed.length === 0) return undefined
      return {
        changed: new Map(changed.map((option) => [option.value, option.selected])),
        order: description?.typed?.(), loaded: description?.loaded?.() ?? []
      }
    },
    served: ([select]) => [...select.options].filter((option) => option.defaultSelected).map((option) => option.value),
    write: ([select], { changed, loaded }) => {
      offerLoaded(select, loaded)
      for (const option of select.options) option.selected = changed.get(option.value) ?? option.selected
    }
  },
  range: {
    made: ([input]) => (input.value === asServed(input) ? undefined : input.value),
    served: ([input]) => input.defaultValue,
    write: ([input], made) => { input.value = made }
  },
  // These two hold the server's choice on their root while a person's
  // stands there, and their controllers write what is brought.
  slider: {
    made: ([root]) => {
      const served = root.getAttribute("data-poetry--core--slider-served-value")
      const value = root.getAttribute("data-poetry--core--slider-value-value")

      return served === null || served === value ? undefined : JSON.parse(value)
    },
    served: ([root]) => root.getAttribute("data-poetry--core--slider-served-value") ??
      root.getAttribute("data-poetry--core--slider-value-value"),
    write: () => {}
  },
  calendar: {
    made: ([root]) => {
      const served = root.getAttribute(PICKED.at(-1))

      if (served === null || served === pickOn(root)) return undefined
      return Object.fromEntries(PICKED.slice(0, -1).map((name) => [name, root.getAttribute(name)]))
    },
    served: ([root]) => root.getAttribute(PICKED.at(-1)) ?? pickOn(root),
    write: () => {}
  }
}

/**
 * The value a range shows as the server rendered it, held to its bounds.
 *
 * @param {HTMLInputElement} input
 * @returns {string}
 */
function asServed(input) {
  const copy = input.cloneNode()

  copy.value = input.defaultValue
  return copy.value
}

/**
 * What a calendar's root says is picked, as its controller words it: the
 * day, or a range's two ends.
 *
 * @param {Element} root
 * @returns {string}
 */
function pickOn(root) {
  const [day, start, end] = PICKED.slice(1, -1).map((name) => root.getAttribute(name) ?? "")

  return root.getAttribute(MODE) === "range" ? `${start}/${end}` : day
}

/**
 * Lists options a person picked from a list loaded as one types, which a
 * render never lists.
 *
 * @param {HTMLSelectElement} select
 * @param {HTMLOptionElement[]} loaded
 */
function offerLoaded(select, loaded) {
  for (const option of loaded) {
    if (![...select.options].some(({ value }) => value === option.value)) select.append(option.cloneNode(true))
  }
}

/**
 * The kind of choice an element makes.
 *
 * @param {Element} element
 * @returns {string} a key of KINDS
 */
function choiceKind(element) {
  if (element.matches(SLIDER_ROOT)) return "slider"
  if (element.matches(CALENDAR_ROOT)) return "calendar"
  if (element instanceof HTMLSelectElement) return element.multiple ? "selects" : "select"
  return { checkbox: "tick", radio: "radio" }[element.type] ?? "range"
}

/**
 * The choices on a page, told by what the markup says of them.
 *
 * @param {Document} doc
 * @returns {Object[]} each with its key, its controls, its name and its kind
 */
function choicesOn(doc) {
  const found = []
  const groups = new Map()

  for (const element of doc.querySelectorAll(CHOICES)) {
    const kind = choiceKind(element)
    const drawn = kind === "slider" || kind === "calendar"
    // The input a drawn one posts through says its name.
    const control = drawn ? element.querySelector('input[type="hidden"][name]') : element
    const name = control?.name

    // One with no name is told by its words alone; a component's own part
    // that has none is no field.
    if (!control || (!name && (drawn || kind === "radio" || control.hasAttribute("data-slot")))) continue

    if (kind === "radio") {
      const held = groups.get(control.form ?? doc) ?? new Map()
      const group = held.get(name)

      groups.set(control.form ?? doc, held)
      if (group) {
        group.controls.push(control)
        continue
      }
      held.set(name, { kind, name, control, controls: [control] })
      found.push(held.get(name))
    } else {
      found.push({ kind, name, control, controls: [element] })
    }
  }
  return found.filter(identify)
}

/**
 * Gives a choice its key, and says whether it is followed: a control with
 * an id is paired by it, but the options of a select have none.
 *
 * @param {Object} choice
 * @returns {boolean}
 */
function identify(choice) {
  const { control, controls, kind, name } = choice
  const id = controls.map(givenId).find(Boolean)

  if (id) {
    if (!kind.startsWith("select") || /-native$/.test(control.dataset.slot)) return false
    choice.key = JSON.stringify([kind, id])
    choice.unique = true
    return true
  }

  choice.unique = name !== "" && (LISTS.has(kind) ? name.replace(/\[\]$/, "") : name).search(PLACES) < 0
  choice.start = controls.length === 1 ? controls[0].parentElement : aroundAll(controls)
  choice.key = JSON.stringify([
    idAround(choice.start), actionOf(control), kind, name.replace(PLACES, "[]"), kind === "tick" ? control.value : ""
  ])
  return true
}

/**
 * The nearest element around every control.
 *
 * @param {Element[]} controls
 * @returns {Element | null}
 */
function aroundAll([first, ...rest]) {
  let around = first.parentElement

  while (around && !rest.every((control) => around.contains(control))) around = around.parentElement
  return around
}

/**
 * The choices by their key.
 *
 * @param {Object[]} choices
 * @returns {Map<string, Object[]>}
 */
function alikeByKey(choices) {
  const byKey = new Map()

  for (const choice of choices) {
    choice.alike = byKey.get(choice.key) ?? []
    choice.alike.push(choice)
    byKey.set(choice.key, choice.alike)
  }
  return byKey
}

/**
 * How many of the choices that say the same each element around them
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
 * The words around a choice, from its parent up to its row: the largest
 * part of the page that holds no other field that says the same. A form,
 * and an element with an id, hold rows and are none.
 *
 * @param {Object} choice - one with no id
 * @returns {string[]} a text for each element on the way
 */
function wordsAround(choice) {
  if (choice.words) return choice.words

  const holding = holdersOf(choice.alike)
  const words = []

  for (let around = choice.start; around; around = around.parentElement) {
    if (around.matches("form, body, turbo-frame") || givenId(around)) break
    if (holding.get(around) > 1) break
    words.push(wordsIn(around, choice))
  }
  return (choice.words = words)
}

/**
 * What a part of the page says, but for what is drawn in it since.
 *
 * @param {Element} part
 * @param {Object} choice - whose own inputs say nothing
 * @returns {string}
 */
function wordsIn(part, choice) {
  const words = []
  const read = (node) => {
    if (node.nodeType === Node.TEXT_NODE) {
      words.push(node.data)
      return
    }
    if (node.nodeType !== Node.ELEMENT_NODE || node.matches(DRAWN)) return
    if (node.matches("a[href]")) words.push(node.getAttribute("href"))
    if (node.matches('input[type="hidden"]') && isRowsOwn(node, choice)) words.push(node.getAttribute("value") ?? "")
    node.childNodes.forEach(read)
  }

  read(part)
  return words.join(" ").replace(/\s+/g, " ").trim()
}

/**
 * Whether a hidden input is the row's, as a record's id is, and not what a
 * control in it posts.
 *
 * @param {HTMLInputElement} input
 * @param {Object} choice
 * @returns {boolean}
 */
function isRowsOwn(input, choice) {
  return input.name !== choice.name && !input.closest(`${SLIDER_ROOT}, ${CALENDAR_ROOT}`) &&
    !input.parentElement.querySelector(`:scope > input[type="checkbox"][name="${CSS.escape(input.name)}"]`)
}

/**
 * Whether two choices have the same words around them, as far up as both
 * have a row.
 *
 * @param {Object} choice
 * @param {Object} other
 * @returns {string | false} the words, which may be none
 */
function sharedWords(choice, other) {
  const [mine, theirs] = [wordsAround(choice), wordsAround(other)]
  const depth = Math.min(mine.length, theirs.length)

  if (depth === 0) return mine.length === theirs.length && ""
  return mine[depth - 1] === theirs[depth - 1] && mine[depth - 1]
}

/**
 * The field that is a choice's own on the page a morph has made.
 *
 * @param {Object} choice - as it was before the morph
 * @param {Object[]} alike - what says the same now
 * @returns {Object | undefined} undefined when it is gone, or cannot be
 *   told from another
 */
function placeOf(choice, alike) {
  if (choice.gone) return undefined
  if (choice.unique && choice.alike.length === 1 && alike.length === 1) return alike[0]
  if (!choice.start) return undefined

  const says = (other) => sharedWords(choice, other)
  const before = choice.alike.filter((other) => says(other) !== false)
  const after = alike.filter((other) => says(other) !== false)

  if (before.length === 1 && after.length === 1 && says(after[0]) !== "") return after[0]

  // Nothing tells these apart but their place.
  const same = (other) => other.name === choice.name && String(other.served) === String(choice.served)
  const places = before.filter(same)
  const now = after.filter(same)

  if (choice.alike.length !== alike.length || places.length !== now.length) return undefined
  return now[places.indexOf(choice)]
}

/**
 * The parts of a choice that take the focus, in their order: the controls
 * themselves, or what a component draws for them.
 *
 * @param {Object} choice
 * @returns {Element[]}
 */
function stopsOf(choice) {
  const { kind, control, controls } = choice

  if (kind === "calendar") return []
  if (kind === "slider") return [...controls[0].querySelectorAll('[role="slider"]')]
  if (!control.matches('[aria-hidden="true"]')) return controls
  if (kind === "tick") {
    return [...control.ownerDocument.querySelectorAll(`[data-poetry--core--checked-input-id-value="${CSS.escape(control.id)}"]`)]
  }
  if (kind === "radio") return [...control.closest('[role="radiogroup"]')?.querySelectorAll('[role="radio"]') ?? []]
  return [...control.parentElement.querySelectorAll('[data-slot$="-trigger"], [data-slot="combobox-chips"] input')]
}

/**
 * Reads the choices of a page as a morph sets out.
 *
 * @param {Document} doc
 * @param {(control: Element) => Object | undefined} describe - what a
 *   controller said of a control (describeField)
 */
export function setOutChoices(doc, describe) {
  const found = choicesOn(doc)
  const choices = new Map()
  const active = doc.activeElement
  let focus = null

  alikeByKey(found)
  for (const choice of found) {
    const { made, served } = KINDS[choice.kind]

    choice.made = made(choice.controls, describe(choice.control))
    choice.served = served(choice.controls)
    for (const control of choice.controls) choices.set(control, choice)

    const stop = active === doc.body ? -1 : stopsOf(choice).indexOf(active)
    if (stop >= 0) focus = { choice, stop, active }
  }
  // The words are the page's before the morph, and are asked for after it.
  for (const choice of found) {
    const followed = choice.made !== undefined || focus?.choice === choice
    if (followed && choice.start) choice.alike.forEach(wordsAround)
  }
  setOff = { choices, found, focus }
}

/**
 * Lets go of the choices in a part of the page that is another's now.
 *
 * @param {Element} part
 */
export function letGoOfChoices(part) {
  for (const choice of setOff?.found ?? []) {
    if (part.contains(choice.control)) choice.gone = true
  }
}

/**
 * Once the morph has passed: writes each choice a person made to the field
 * that is theirs now.
 *
 * @param {Document} doc
 * @returns {{clear?: () => void, focus: {place: Element | null, focused: Object, active: Element} | null}}
 *   clear forgets what was brought, once the controllers have settled;
 *   focus is where a focus the morph took from its choice goes on
 */
export function arriveChoices(doc) {
  if (!setOff) return { focus: null }

  const { found, focus } = setOff
  const passed = (choice) => choice.reached || choice.controls.some((control) => !control.isConnected)
  const moved = found.filter((choice) => choice.made !== undefined && passed(choice))
  const refocus = focus && (passed(focus.choice) || !focus.active.isConnected)

  setOff = null
  if (moved.length === 0 && !refocus) return { focus: null }

  const now = choicesOn(doc)
  const byKey = alikeByKey(now)

  for (const choice of now) choice.served = KINDS[choice.kind].served(choice.controls)

  for (const choice of moved) {
    const place = placeOf(choice, byKey.get(choice.key) ?? [])

    if (!place || KINDS[choice.kind].write(place.controls, choice.made) === false) continue
    for (const control of place.controls) brought.set(control, choice.made)
  }

  return { clear: () => brought.clear(), focus: refocus ? focusAfter(focus, now, byKey) : null }
}

/**
 * Where the focus that was in a choice goes on.
 *
 * @param {{choice: Object, stop: number, active: Element}} focus
 * @param {Object[]} now - the choices on the page
 * @param {Map<string, Object[]>} byKey - the same by their key
 * @returns {{place: Element | null, focused: Object, active: Element} | null}
 *   null when it is where it belongs
 */
function focusAfter({ choice, stop, active }, now, byKey) {
  const place = placeOf(choice, byKey.get(choice.key) ?? [])
  const at = place ? stopsOf(place)[stop] ?? null : null

  if (at === active) return null
  // One still there that nothing tells from the others keeps the focus.
  if (!at && now.some((other) => other.key === choice.key && other.controls.includes(active))) return null
  return { place: at, focused: {}, active }
}
