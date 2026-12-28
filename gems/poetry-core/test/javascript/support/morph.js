// A morph as Turbo runs one, for a test with no Turbo in it: the same
// events, asked in the same order, with the same writes between them. The
// order is the point. An element's attributes are written first, each
// after its turbo:before-morph-attribute; only then is the live value of
// a form control compared and asked about, when the attribute that is its
// default has already changed. Children are paired by their place, one of
// another kind there is replaced, and the count becomes the server's: what
// moves is the browser gates' to prove.

const ask = (element, attributeName, mutationType) =>
  element.dispatchEvent(new CustomEvent("turbo:before-morph-attribute", {
    bubbles: true, cancelable: true, detail: { attributeName, mutationType }
  }))

function syncAttributes(current, served) {
  for (const { name, value } of [...served.attributes]) {
    if (ask(current, name, "update") && current.getAttribute(name) !== value) current.setAttribute(name, value)
  }
  for (const { name } of [...current.attributes].reverse()) {
    if (!served.hasAttribute(name) && ask(current, name, "remove")) current.removeAttribute(name)
  }
}

function syncLive(current, served, name) {
  const wanted = served[name]
  if (wanted === current[name]) return

  const written = ask(current, name, "update")
  if (written) current[name] = wanted
  if (wanted && written) current.setAttribute(name, "")
  if (!wanted && ask(current, name, "remove")) current.removeAttribute(name)
}

function syncControl(current, served) {
  if (current instanceof HTMLInputElement) {
    const [live, wanted] = [current.value, served.value]

    syncLive(current, served, "checked")
    syncLive(current, served, "disabled")
    if (!served.hasAttribute("value")) {
      if (!ask(current, "value", "remove")) return
      current.value = ""
      current.removeAttribute("value")
    } else if (live !== wanted && ask(current, "value", "update")) {
      current.setAttribute("value", wanted)
      current.value = wanted
    }
  } else if (current instanceof HTMLOptionElement) {
    syncLive(current, served, "selected")
  } else if (current instanceof HTMLTextAreaElement) {
    if (ask(current, "value", "update") && current.value !== served.value) current.value = served.value
  }
}

// Turbo asks about a node it is about to remove as it does about one it
// morphs, with no new element; refused, the node stays.
function removeChild(child) {
  const detail = { currentElement: child, newElement: undefined }

  if (child.dispatchEvent(new CustomEvent("turbo:before-morph-element", { bubbles: true, cancelable: true, detail }))) child.remove()
}

function syncChildren(current, served) {
  const wanted = [...served.children]

  ;[...current.children].forEach((child, index) => {
    if (!wanted[index]) removeChild(child)
    else if (child.tagName !== wanted[index].tagName) child.replaceWith(wanted[index])
    else morphElement(child, wanted[index])
  })
  current.append(...wanted.slice(current.children.length))
}

function morphElement(current, served) {
  const detail = { currentElement: current, newElement: served }

  if (!current.dispatchEvent(new CustomEvent("turbo:before-morph-element", { bubbles: true, cancelable: true, detail }))) return

  syncAttributes(current, served)
  syncControl(current, served)
  if (current.children.length === 0) {
    if (current.textContent !== served.textContent) current.textContent = served.textContent
  } else {
    syncChildren(current, served)
  }
  current.dispatchEvent(new CustomEvent("turbo:morph-element", { bubbles: true, detail }))
}

/**
 * Morphs an element's children to the ones in `html`, then waits until
 * what a morph leaves for after itself has run.
 *
 * @param {Element} element
 * @param {string} html - the same tree, as the server renders it now
 * @returns {Promise<void>}
 */
export async function morphChildren(element, html) {
  const template = document.createElement("template")

  template.innerHTML = html
  ;[...element.children].forEach((child, index) => morphElement(child, template.content.children[index]))
  await new Promise((resolve) => setTimeout(resolve, 0))
}
