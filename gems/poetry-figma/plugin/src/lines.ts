// The width a one-line text is given. It keeps Chrome's, unless Figma would wrap it there: Figma breaks a
// line its box cannot hold, a word too ("Custo" over "mer"), so a line whose glyphs Figma draws wider than
// Chrome's (a table's header in tabular figures, a date field's "dd") takes the least width that holds it,
// found to a hundredth between Chrome's and Figma's natural one (Typeset's "Control", 56.36 in Chrome, holds
// from 56.375). The natural width is rounded up to a whole pixel, and given it, Date Field's "dd" pushed
// "/ yyyy" most of a pixel right of Chrome's (Matt's "Least width", 2026-12-11). wraps(width) tells whether
// the text breaks at that width.
export function oneLineWidth(chrome: number, natural: number, wraps: (width: number) => boolean): number {
  if (!wraps(chrome)) return chrome
  let low = chrome
  let high = Math.max(chrome, natural)
  if (wraps(high)) return high
  while (high - low > 0.01) {
    const middle = (low + high) / 2
    if (wraps(middle)) low = middle
    else high = middle
  }
  return Math.ceil(high * 100) / 100
}
