import { Controller } from "@hotwired/stimulus"

// Docs demo harness - NOT part of poetry. The promise-toast lifecycle:
// append the loading toast, then REPLACE it in place with the settled
// one (same id) - exactly what turbo_stream.poetry_toast + a job's
// turbo_stream.replace do in a real app; a 2s timer stands in for the
// job.
export default class extends Controller {
  static targets = ["toaster", "loading", "settled"]

  /**
   * Settles a loading toast that came with its toaster and has no timer: on
   * a page Turbo kept in its cache, or after a page refresh, which puts the
   * toaster it kept (data-turbo-permanent) under a new controller.
   * @param {HTMLElement} toaster
   * @returns {void}
   */
  toasterTargetConnected(toaster) {
    if (!this.timer && toaster.querySelector("#promise-toast[data-variant=loading]")) this.#settle()
  }

  disconnect() {
    if (this.timer) clearTimeout(this.timer)
    this.timer = null
  }

  create() {
    const existing = this.toasterTarget.querySelector("#promise-toast")
    if (existing) existing.remove()

    this.toasterTarget.append(this.loadingTarget.content.cloneNode(true))
    this.#settle()
  }

  /**
   * Turns the loading toast into the settled one, two seconds on.
   * @returns {void}
   */
  #settle() {
    if (this.timer) clearTimeout(this.timer)
    this.timer = setTimeout(() => {
      const loading = this.toasterTarget.querySelector("#promise-toast")
      if (loading) loading.replaceWith(this.settledTarget.content.cloneNode(true))
      this.timer = null
    }, 2000)
  }
}
