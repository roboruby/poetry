import { Controller } from "@hotwired/stimulus"
import { useMorphSettle } from "@poetry/controllers/behaviors/morph_settle"
import { teardown } from "@poetry/controllers/helpers/scope"

// The gallery indexes' filter. Each card carries the words it answers to
// in data-words, lowercased by the server (its name, address,
// description and the headings on its page); a query hides every card
// that does not hold each of its words, then every heading left with no
// card, and says how many cards show. An empty query shows them all.
// A live update (a Turbo morph) keeps what was typed and brings the
// server's count and cards, so the filter is applied again after one.
export default class extends Controller {
  static targets = ["card", "group", "count", "empty"]

  // What the index counts, for the line beside the field ("12 of 94 components").
  static values = { noun: String }

  /**
   * Filters again once a live update is over.
   * @returns {void}
   */
  connect() {
    useMorphSettle(this, () => this.filter())
  }

  /**
   * Lets go of what connect listens to.
   * @returns {void}
   */
  disconnect() {
    teardown(this)
  }

  /**
   * The field's input action, which clearing the field fires too.
   * @returns {void}
   */
  filter() {
    const words = this.element.querySelector("input").value.toLowerCase().split(/\s+/).filter(Boolean)
    let shown = 0
    for (const card of this.cardTargets) {
      const text = card.dataset.words || ""
      const match = words.every((word) => text.includes(word))
      card.hidden = !match
      if (match) shown += 1
    }
    for (const group of this.groupTargets) {
      group.hidden = !this.cardTargets.some((card) => !card.hidden && group.contains(card))
    }
    const total = this.cardTargets.length
    this.emptyTarget.hidden = shown > 0
    this.countTarget.textContent = shown === total ? `${total} ${this.nounValue}` : `${shown} of ${total} ${this.nounValue}`
  }
}
