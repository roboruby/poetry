import { Controller } from "@hotwired/stimulus"
import { Turbo } from "@hotwired/turbo-rails"
import { useMorphSettle } from "@poetry/controllers/behaviors/morph_settle"
import { teardown } from "@poetry/controllers/helpers/scope"

// The Reference group's markup, fetched once and kept for the pages later
// visits render (a page is a new element, so it lives beside the
// controllers), with the request still out.
let kept = null
let pending = null

// Fetches the Reference group once per address.
const fetchReference = (url) => {
  if (kept?.url === url) return Promise.resolve(kept.html)

  pending ??= fetch(url, { headers: { Accept: "text/html" }, credentials: "same-origin" })
    .then((response) => (response.ok ? response.text() : null))
    .then((html) => {
      if (html) kept = { url, html }
      return html
    })
    .catch(() => null)
    .finally(() => { pending = null })
  return pending
}

// The palette engine dispatches poetry:command:select and does nothing
// further - the host owns the consequence (the Command contract). Here
// every item's value is a page path: selecting navigates.
//
// The Reference group (a deep link to every heading on the site) is not in
// the page: it loads once the page has loaded and the browser is idle, or
// as soon as the palette is reached (hovered, focused, opened), and moves
// into the palette's list, where the palette's Command drives its items.
// The server renders the list without it, so a live update that reaches the
// palette takes it out, and it is put back.
export default class extends Controller {
  static values = { referenceUrl: String }

  connect() {
    useMorphSettle(this, (had) => { if (had) this.load() }, { note: () => this.placed })
    if (!this.referenceUrlValue) return

    const idle = () => {
      if (!this.element.isConnected) return
      const later = window.requestIdleCallback ?? ((callback) => setTimeout(callback, 200))
      later(() => this.load(), { timeout: 3000 })
    }
    if (document.readyState === "complete") idle()
    else window.addEventListener("load", idle, { once: true })
  }

  disconnect() {
    teardown(this)
  }

  go(event) {
    const path = event.detail.value
    if (!path?.startsWith("/")) return

    Turbo.visit(path)
  }

  async load() {
    if (!this.referenceUrlValue || this.placed) return

    const html = await fetchReference(this.referenceUrlValue)
    if (html && this.element.isConnected && !this.placed) this.place(html)
  }

  get placed() {
    return Boolean(this.element.querySelector("[data-docs-search-reference]"))
  }

  // Moves the fetched group, after a separator like the palette's own,
  // into the end of the palette's list.
  place(html) {
    const list = this.element.querySelector('[data-slot="command-list"]')
    if (!list) return

    const fragment = document.createRange().createContextualFragment(html)
    const groups = [...fragment.querySelectorAll('[data-slot="command-group"]')]
    if (groups.length === 0) return

    const separator = list.querySelector('[data-slot="command-separator"]')?.cloneNode(true)
    if (separator) {
      separator.setAttribute("data-docs-search-reference", "")
      list.append(separator)
    }
    groups.forEach((group) => {
      group.setAttribute("data-docs-search-reference", "")
      list.append(group)
    })
  }
}
