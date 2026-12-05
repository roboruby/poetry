// A count for the ids this helper hands out, so two chips never share one.
let sequence = 0

/**
 * Names each button of a chip after the chip. A chip's actions are
 * rendered once, in a template, where there is no chip to speak of, so
 * each says only what it does: "Remove", "Retry". In a row of chips that
 * is the same word on every button. Given the chip's title, each button
 * is named by its own label and the title together ("Remove Q3
 * plan.pdf"), through aria-labelledby, which takes both from the page
 * and so needs no words of its own in any language.
 *
 * @param {Element} chip - the chip cloned from its template, its title already written
 */
export function nameChipActions(chip) {
  const title = chip.querySelector("[data-slot=attachment-title]")

  if (!title) return

  sequence += 1
  title.id ||= `poetry-chip-${sequence}-title`

  chip.querySelectorAll("button").forEach((button, index) => {
    button.id ||= `poetry-chip-${sequence}-action-${index}`
    button.setAttribute("aria-labelledby", `${button.id} ${title.id}`)
  })
}
