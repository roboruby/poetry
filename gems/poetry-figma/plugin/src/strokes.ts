// An icon drawn at another size than its master scales its strokes with it, as Chrome scales an svg's: resized,
// a 12 px icon from a 16 px master kept the master's stroke weight, a third too heavy (the extra-small icon
// Buttons). Each shape's weight is set from its master's, so applying again gives the same.

export interface Stroked { strokeWeight: number | symbol }

export function scaleStrokes(width: number, mainWidth: number, pairs: { shape: Stroked; source: Stroked }[]) {
  if (!(mainWidth > 0)) return
  const scale = width / mainWidth
  for (const { shape, source } of pairs) {
    if (typeof source.strokeWeight !== "number") continue
    const weight = Math.round(source.strokeWeight * scale * 1000) / 1000
    if (shape.strokeWeight !== weight) shape.strokeWeight = weight
  }
}
