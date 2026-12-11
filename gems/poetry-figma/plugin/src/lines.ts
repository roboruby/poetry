// The width a one-line text is given. It keeps Chrome's, unless Figma would wrap it there: Figma breaks a
// line its box cannot hold, a word too ("Custo" over "mer"), so a line whose glyphs Figma draws wider than
// Chrome's (a table's header in tabular figures, a time field's dashes) is as wide as Figma draws them.
// heightThere is the text's height at Chrome's width; oneLine, its height on one line.
export function oneLineWidth(chrome: number, natural: number, oneLine: number, heightThere: number): number {
  return heightThere > oneLine + 0.5 ? Math.max(chrome, natural) : chrome
}
