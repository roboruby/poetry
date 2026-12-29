// The morph guard: under turbo-refresh-method=morph a Turbo refresh keeps
// the nodes the new page also has and syncs their attributes and form
// values to what the server rendered, which would strip the state a
// controller wrote onto the element (the DOM is the store, state.js): the
// selected tab, the open dialog, the expanded collapsible, the half-typed
// value. Ownership is per element AND attribute, by observation: a
// guarded attribute the client changed since the page was rendered is
// client-owned until the next full render, and the morph leaves exactly
// that attribute alone (its turbo:before-morph-attribute is cancelled).
// Everything the client never touched follows the server, so a change the
// server made on purpose still lands. A form control follows the
// browser's own rule: kept while its value differs from what the server
// rendered (value against defaultValue, checked against defaultChecked,
// selected against defaultSelected), so one changed and changed back, or
// one the server has come to agree with, follows the server again. That
// is asked once, as the morph reaches the control: the morph writes the
// attribute, which is the default, before it asks about the live value,
// and by then an untouched control differs from it too. Radio buttons of
// one name, and the options of a select that takes one, are one choice
// and are kept or not together. What is kept is the live value; the
// default is always the server's last, which a form reset gives back.
// The morph's own writes never count:
// a morph is synchronous within its task, so from its first
// turbo:before-morph-element to a zero timer (which runs after the
// microtasks that deliver the records) the observer ignores what it is
// handed. Installed once per document by registerPoetryControllers; a
// page without Turbo never fires the events, and the observer costs one
// filtered callback per client write. A node the morph replaces (no
// stable id to pair it) loses its state with the node - the guard works
// on what the morph keeps, and what is open is given its place in the
// server's tree beforehand (helpers/morph_panels.js), so that it is kept.
import { installMorphPanels, isHeld, isStaying, noteServedWord, OPEN_WORDS } from "@poetry/controllers/helpers/morph_panels"
import { isChoiceMoving, servedOption } from "@poetry/controllers/helpers/moved_choice"
import { VOCABULARY } from "@poetry/controllers/helpers/state"
import { isOwnField } from "@poetry/controllers/helpers/typed_text"

/**
 * The attributes a morph may not reset once the client wrote them: every
 * attribute the state vocabulary writes, and the mirrors controllers write
 * beside it (the ARIA twin of a selection, a disclosure, a check or a
 * press, the roving tabindex, hidden and its data twin, a dialog's open).
 *
 * @type {readonly string[]}
 */
export const MORPH_GUARDED_ATTRIBUTES = Object.freeze([
  ...new Set(Object.values(VOCABULARY).map((entry) => entry.add).filter(Boolean)),
  "aria-selected", "aria-expanded", "aria-checked", "aria-pressed",
  "tabindex", "hidden", "data-hidden", "open"
])

// element -> the attribute names the client owns; an entry dies with its
// element, which is how a full render releases everything.
const morphOwnership = new WeakMap()
// document -> its observer, so a second install is a no-op.
const morphGuards = new WeakMap()

/**
 * Whether the client owns `name` on `element`: it changed the attribute's
 * value since the page was rendered, outside a morph.
 *
 * @param {Element} element
 * @param {string} name - the attribute name
 * @returns {boolean}
 */
export function ownsAttribute(element, name) {
  const owned = morphOwnership.get(element)
  return !!owned && owned.has(name)
}

/**
 * Marks guarded attributes on `element` as the client's, for a write the
 * observer cannot tell from a morph's own. A controller that answers a
 * change the server made (a value's callback, a connect inside a morph)
 * writes within the morph's window, where every write is taken for the
 * morph's and owns nothing. When the server's markup never carries that
 * state - a native dialog is rendered closed and opened by its
 * controller - the next morph would take it away. The controller claims
 * what it wrote. A name outside the guarded list is ignored: no morph
 * asks about it.
 *
 * @param {Element} element - the element the controller wrote to
 * @param {string[]} names - the attribute names it wrote
 */
export function claimAttributes(element, names) {
  if (!element || !names) return

  let owned = morphOwnership.get(element)
  for (const name of names) {
    if (!MORPH_GUARDED_ATTRIBUTES.includes(name)) continue
    if (!owned) morphOwnership.set(element, (owned = new Set()))
    owned.add(name)
  }
}

/**
 * Gives attributes on `element` back to the server, whoever wrote them
 * last: the counterpart of claimAttributes, for a state the server has
 * taken away for good. A folder that lost its last child has nothing to
 * be open or closed; kept, its aria-expanded would say it has. Called as
 * the morph reaches the element (turbo:before-morph-element), before its
 * attributes are synced, the same morph writes the server's.
 *
 * @param {Element} element - the element the morph has reached
 * @param {string[]} names - the attribute names the server takes back
 */
export function releaseAttributes(element, names) {
  const owned = morphOwnership.get(element)
  if (!owned || !names) return

  for (const name of names) owned.delete(name)
}

/**
 * Whether a form control differs from what the server rendered: the
 * browser's own dirty rule (value against defaultValue, checked against
 * defaultChecked, an option's selected against defaultSelected). A file
 * input has no server value to compare.
 *
 * @param {Element} element
 * @param {string} [name="value"] - the attribute the morph is syncing: `value`, `checked` or `selected`
 * @returns {boolean}
 */
export function isDirtyControl(element, name = "value") {
  if (element instanceof HTMLInputElement) {
    if (element.type === "file") return false
    if (name === "checked" || element.type === "checkbox" || element.type === "radio") {
      return element.checked !== element.defaultChecked
    }
    return element.value !== element.defaultValue
  }
  if (element instanceof HTMLTextAreaElement) return element.value !== element.defaultValue
  if (element instanceof HTMLOptionElement) return element.selected !== element.defaultSelected
  return false
}

// Whether the control's value attribute names a choice, and is never what
// a person changes: that is its checked or its selected.
const isChoice = (element) => element instanceof HTMLOptionElement || isTicked(element)
const isTicked = (element) =>
  element instanceof HTMLInputElement && (element.type === "checkbox" || element.type === "radio")

// What the morph under way does with each control it has reached: true
// keeps the person's value. And the same for the controls of a choice
// already decided that it has yet to reach.
const morphKeeps = new Map()
const morphWillKeep = new Map()

/**
 * The controls that are one choice with `control`: the radio buttons of
 * its name in its form, the options of a select that takes one, or the
 * control alone.
 *
 * @param {Element} control
 * @returns {Element[]}
 */
function choiceOf(control) {
  if (control instanceof HTMLOptionElement) {
    const select = control.closest("select")
    return select && !select.multiple ? [...select.options] : [control]
  }
  if (!(control instanceof HTMLInputElement) || control.type !== "radio" || !control.name) return [control]

  const radios = (control.form ?? control.getRootNode()).querySelectorAll('input[type="radio"]')
  const group = [...radios].filter((radio) => radio.name === control.name && radio.form === control.form)
  // A radio tied to its form from outside it is not under the form.
  return group.includes(control) ? group : [control, ...group]
}

/**
 * Whether a choice differs from the one the server rendered. A select
 * that takes one and has no option rendered selected shows its first
 * option that is not disabled, which is then the server's.
 *
 * @param {Element[]} controls - what choiceOf gave
 * @returns {boolean}
 */
function isChangedChoice(controls) {
  const select = controls[0] instanceof HTMLOptionElement ? controls[0].closest("select") : null
  if (!select || select.multiple) return controls.some((control) => isDirtyControl(control))

  return select.options[select.selectedIndex] !== servedOption(select)
}

/**
 * Makes the server's new default the control's, and leaves the live value
 * the person's.
 *
 * @param {Element} control - a control the morph keeps
 * @param {Element} served - the element the server rendered for it
 */
function takeDefault(control, served) {
  if (control instanceof HTMLOptionElement) {
    const select = control.closest("select")
    const live = select && !select.multiple ? select.selectedIndex : control.selected

    control.defaultSelected = served.defaultSelected
    if (!select || select.multiple) control.selected = live
    else if (select.selectedIndex !== live) select.selectedIndex = live
  } else if (isTicked(control)) {
    // Written as it is, it no longer follows its attribute: a radio the
    // person's pick let go of still would.
    control.checked = control.checked // eslint-disable-line no-self-assign
    control.defaultChecked = served.defaultChecked
  } else if (control instanceof HTMLInputElement) {
    if (served.hasAttribute("value")) control.setAttribute("value", served.getAttribute("value"))
    else control.removeAttribute("value")
  }
  // A textarea's default is its text, which the morph writes as any other.
}

/**
 * Decides, as a morph reaches a form control and before it writes
 * anything there, whether the person's value stays.
 *
 * @param {Element} element - the element the morph has reached
 * @param {Element} [served] - the element the server rendered for it;
 *   none when the morph is about to remove it
 */
function decideControl(element, served) {
  if (isChoiceMoving(element)) {
    // The server's lands, and the person's is written to its own field
    // once the morph has passed (helpers/moved_choice).
    if (element instanceof HTMLSelectElement) for (const option of element.options) morphWillKeep.set(option, false)
    else morphKeeps.set(element, false)
    return
  }
  if (element instanceof HTMLSelectElement) {
    // Before its options are reached: one added to them can move the choice.
    if (element.multiple) return
    const options = [...element.options]
    const keep = options.length > 0 && isChangedChoice(options)
    for (const option of options) morphWillKeep.set(option, keep)
    return
  }
  if (!isChoice(element) && !(element instanceof HTMLInputElement) && !(element instanceof HTMLTextAreaElement)) return

  let keep = morphWillKeep.get(element)
  if (keep === undefined) {
    const choice = choiceOf(element)
    keep = isChangedChoice(choice)
    for (const control of choice) morphWillKeep.set(control, keep)
  }
  morphWillKeep.delete(element)
  // Text typed in another field is no reason to keep this one's.
  if (keep && served && !isOwnField(element, served)) keep = false
  morphKeeps.set(element, keep)
  if (keep && served && served.localName === element.localName && served.type === element.type) {
    takeDefault(element, served)
  }
}

/**
 * Whether a morph must leave `name` on `element` as it is: the value,
 * checked or selected of a form control the person changed, or a guarded
 * attribute the client owns. The value of a checkbox, a radio button or
 * an option is the server's: it says what is chosen, not whether.
 *
 * @param {Element} element - the element being morphed
 * @param {string} name - the attribute the morph would sync
 * @returns {boolean}
 */
export function keepsAttribute(element, name) {
  if (!element || !name) return false
  if (name === "value" || name === "checked" || name === "selected") {
    if (name === "value" && isChoice(element)) return false
    return morphKeeps.get(element) ?? isDirtyControl(element, name)
  }
  return ownsAttribute(element, name)
}

// True from a morph's first turbo:before-morph-element to the zero timer
// that follows it: the writes delivered meanwhile are the morph's own.
let morphInFlight = false

/**
 * Records the client's writes as the observer delivers them. A write that
 * left the value as it was (a controller re-asserting state on connect)
 * is no change and owns nothing; an addition and a removal both are.
 * Nothing is recorded while a morph is in flight.
 *
 * @param {MutationRecord[]} records
 */
function recordMorphOwnership(records) {
  if (morphInFlight) return
  for (const { target, attributeName: name, oldValue } of records) {
    if (!name || oldValue === target.getAttribute(name)) continue
    if (OPEN_WORDS.includes(name)) {
      noteServedWord(target, name, oldValue)
      continue
    }
    let owned = morphOwnership.get(target)
    if (!owned) morphOwnership.set(target, (owned = new Set()))
    owned.add(name)
  }
}

/**
 * Installs the guard on `doc` once: the attribute observer that records
 * the client's writes, the arrangement that keeps what is open in its
 * place, the window that ignores a morph's own writes and
 * decides each form control as the morph reaches it, and the
 * `turbo:before-morph-attribute` listener that keeps what the client
 * owns. Returns false when it is already installed, or when the
 * environment has no MutationObserver.
 *
 * @param {Document} [doc=document]
 * @returns {boolean} true when this call installed it
 */
export function installMorphGuard(doc = document) {
  if (!doc || !doc.documentElement || typeof MutationObserver === "undefined") return false
  if (morphGuards.has(doc)) return false

  const observer = new MutationObserver(recordMorphOwnership)
  observer.observe(doc.documentElement, {
    attributes: true, attributeOldValue: true, subtree: true, attributeFilter: [...MORPH_GUARDED_ATTRIBUTES, ...OPEN_WORDS]
  })
  installMorphPanels(doc)

  doc.addEventListener("turbo:before-morph-element", (event) => {
    if (isStaying(event.target)) event.preventDefault()
    if (!event.defaultPrevented) decideControl(event.target, event.detail?.newElement)
    if (morphInFlight) return
    morphInFlight = true
    setTimeout(() => {
      morphInFlight = false
      morphKeeps.clear()
      morphWillKeep.clear()
    }, 0)
  })
  doc.addEventListener("turbo:morph-element", (event) => morphKeeps.delete(event.target))
  doc.addEventListener("turbo:before-morph-attribute", (event) => {
    const name = event.detail && event.detail.attributeName
    if (isHeld(event.target, name) || keepsAttribute(event.target, name)) event.preventDefault()
  })

  morphGuards.set(doc, observer)
  return true
}
