// The file name a variant's picture has on both sides: the plugin's
// export and Chrome's render (script/spike/matrix.rb writes the same).
export function pngName(componentId: string, key: string): string {
  const id = componentId.split("/").pop() as string
  return `${id}--${key.split(", ").join("--").split("=").join("-")}.png`
}

// A style name's CSS weight, its italic word aside ("Medium Italic" is 500, "Italic" 400). A name that is
// no weight has none.
const WEIGHTS: Record<string, number> = {
  thin: 100, hairline: 100, extralight: 200, ultralight: 200, light: 300, regular: 400, normal: 400, book: 400,
  medium: 500, semibold: 600, demibold: 600, bold: 700, extrabold: 800, ultrabold: 800, black: 900, heavy: 900
}

// The style of a family a CSS weight is drawn in, matched as CSS matches one the family lacks: from 400 to
// 500, heavier up to 500, then lighter, then heavier; below 400, lighter first; above 500, heavier first.
// Menlo has Regular and Bold alone, so Questionnaire's 500 is drawn Regular, as nearly as Chrome draws it.
// An italic is matched among the family's italics, an upright among its uprights.
export function nearestStyle(styles: string[], weight: number, italic = false): string | undefined {
  const rank = (value: number): [number, number] => {
    if (weight >= 400 && weight <= 500) {
      if (value >= weight && value <= 500) return [0, value - weight]
      return value < weight ? [1, weight - value] : [2, value - weight]
    }
    if (weight < 400) return value <= weight ? [0, weight - value] : [1, value - weight]
    return value >= weight ? [0, value - weight] : [1, weight - value]
  }
  const weighed = styles.flatMap((style) => {
    const words = style.toLowerCase().replace(/\s+/g, "")
    if (words.includes("italic") !== italic) return []
    const value = WEIGHTS[words.replace("italic", "") || "regular"]
    return value ? [{ style, rank: rank(value) }] : []
  })
  weighed.sort((a, b) => a.rank[0] - b.rank[0] || a.rank[1] - b.rank[1])
  return weighed[0]?.style
}
