import { Controller } from "@hotwired/stimulus"
import { useListen } from "@poetry/controllers/behaviors/listen"
import { useMorphSettle } from "@poetry/controllers/behaviors/morph_settle"
import { teardown } from "@poetry/controllers/helpers/scope"

// Docs demo harness - NOT part of poetry. Replays a scripted
// conversation into a MessageScroller the way a real app's Turbo
// Streams would: every turn's markup is server-rendered ERB kept in
// <template> rows; Send moves the next pair in, and the assistant reply
// then streams by UPDATING its row's text (the scroller's
// stream-by-morphing posture - never append-per-token). The scroller
// itself does the rest: anchoring, follow-bottom, the jump button. The
// conversation is the page's alone, so a live update leaves its rows, and
// a page Turbo kept in its cache goes on from the last one.
export default class extends Controller {
  static targets = ["empty", "chat", "turn", "send", "queue"]

  connect() {
    this.streaming = false
    this.content = this.element.querySelector("[data-slot=message-scroller-content]")
    this.content.removeAttribute("aria-busy")
    this.index = this.turnTargets.filter((turn) => this.#sent(turn, this.content).length > 0).length
    this.chatTarget.hidden = this.index === 0
    this.emptyTarget.hidden = this.index > 0
    // A reply cut short as the page was left is read whole.
    for (const slot of this.content.querySelectorAll("[data-demo-text]")) slot.textContent = slot.dataset.demoText
    const served = this.content.cloneNode(true)
    for (const turn of this.turnTargets) this.#sent(turn, served).forEach((row) => row.remove())
    this.pristine = served.innerHTML
    useListen(this, this.content, "turbo:before-morph-element", (event) => event.preventDefault())
    useMorphSettle(this, () => this.#syncQueue())
    this.#syncQueue()
  }

  disconnect() {
    this.#stopStream()
    teardown(this)
  }

  send() {
    if (this.streaming) return
    const template = this.turnTargets[this.index]
    if (!template) return

    this.index += 1
    this.emptyTarget.hidden = true
    this.chatTarget.hidden = false

    const turn = template.content.cloneNode(true)
    const rows = [...turn.children]
    this.#append(rows)
    const streamed = rows.find((row) => row.querySelector("[data-demo-text]"))
    if (streamed) this.#stream(streamed)
    this.#syncQueue()
  }

  reset() {
    this.#stopStream()
    this.index = 0
    this.content.innerHTML = this.pristine
    this.chatTarget.hidden = true
    this.emptyTarget.hidden = false
    this.#syncQueue()
  }

  /**
   * A turn's rows that stand in the conversation.
   * @param {HTMLTemplateElement} turn
   * @param {Element} content where to look for them
   * @returns {Element[]}
   */
  #sent(turn, content) {
    return [...turn.content.children].map((row) => content.querySelector(`[data-message-id="${row.dataset.messageId}"]`)).filter(Boolean)
  }

  #append(rows) {
    const spacer = this.content.querySelector("[data-slot=message-scroller-spacer]")
    rows.forEach((row) => this.content.insertBefore(row, spacer))
  }

  #stream(row) {
    const slot = row.querySelector("[data-demo-text]")
    const words = slot.dataset.demoText.split(" ")
    let shown = 0
    this.streaming = true
    this.content.setAttribute("aria-busy", "true")
    if (this.hasSendTarget) this.sendTarget.disabled = true
    this.timer = setInterval(() => {
      shown += 1
      slot.textContent = words.slice(0, shown).join(" ")
      if (shown >= words.length) this.#stopStream()
    }, 45)
  }

  #stopStream() {
    if (this.timer) clearInterval(this.timer)
    this.timer = null
    this.streaming = false
    this.content?.removeAttribute("aria-busy")
    this.#syncQueue()
  }

  #syncQueue() {
    if (!this.hasQueueTarget) return
    const next = this.turnTargets[this.index]
    if (next) {
      this.queueTarget.textContent = next.dataset.demoPreview
      this.queueTarget.classList.remove("text-muted-foreground")
    } else {
      this.queueTarget.textContent = "No messages queued. Reset the conversation."
      this.queueTarget.classList.add("text-muted-foreground")
    }
    if (this.hasSendTarget) this.sendTarget.disabled = this.streaming || !next
  }
}
