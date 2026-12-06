// A popup listbox's name, taken from the field's label. The combobox
// patterns name the listbox as the combobox itself is named, never by the
// combobox's text, which is its value or a placeholder. A control named
// by aria-label or aria-labelledby passes that name to its listbox from
// the server; a control named by a label[for] is the case this helper
// serves, since the server does not know the label's id.

/**
 * Points a listbox's aria-labelledby at the label elements naming its
 * combobox control and drops any aria-label the server gave it. A label
 * with no id takes one derived from the control's ("<id>-label", then
 * "<id>-label-1" and on), never one another element already holds. Does
 * nothing for a control without an id, for one named by aria-label or
 * aria-labelledby, or for one with no label.
 *
 * @param {HTMLElement | null | undefined} control the role=combobox element
 * @param {HTMLElement | null | undefined} listbox its role=listbox popup
 * @returns {boolean} whether the listbox was named
 */
export function nameListboxByLabels(control, listbox) {
  if (!control?.id || !listbox) return false
  if (control.hasAttribute("aria-labelledby") || control.hasAttribute("aria-label")) return false

  const ids = labelElementsFor(control).map((label, index) => {
    if (label.id) return label.id

    const id = index === 0 ? `${control.id}-label` : `${control.id}-label-${index}`

    if (document.getElementById(id)) return null

    label.id = id

    return id
  }).filter(Boolean)

  if (ids.length === 0) return false

  listbox.setAttribute("aria-labelledby", ids.join(" "))
  listbox.removeAttribute("aria-label")

  return true
}

/**
 * The label elements naming a control: its own labels list where the
 * platform fills one, else the label[for] elements pointing at it.
 *
 * @param {HTMLElement} control
 * @returns {HTMLLabelElement[]}
 */
function labelElementsFor(control) {
  if (control.labels?.length) return Array.from(control.labels)

  return Array.from(document.querySelectorAll("label"))
    .filter((label) => label.getAttribute("for") === control.id)
}
