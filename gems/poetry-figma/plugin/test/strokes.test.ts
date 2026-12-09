import { describe, expect, it } from "vitest"
import { scaleStrokes } from "../src/strokes"

// A 16 px master's shapes, drawn from a 24 px svg at stroke-width 2, carry 1.333.
const master = () => [{ strokeWeight: 1.333 }, { strokeWeight: 1.333 }]

describe("an icon drawn at another size than its master", () => {
  it("scales its strokes with it, as Chrome scales an svg's", () => {
    const shapes = [{ strokeWeight: 1.333 }, { strokeWeight: 1.333 }]
    const sources = master()
    scaleStrokes(12, 16, shapes.map((shape, i) => ({ shape, source: sources[i] })))
    expect(shapes.map((s) => s.strokeWeight)).toEqual([1, 1])
  })

  it("gives the same weights when applied again", () => {
    const shapes = [{ strokeWeight: 1.333 }]
    const pairs = shapes.map((shape) => ({ shape, source: master()[0] }))
    scaleStrokes(12, 16, pairs)
    scaleStrokes(12, 16, pairs)
    expect(shapes[0].strokeWeight).toBe(1)
  })

  it("takes its master's weights back at its master's size, and leaves a mixed weight alone", () => {
    const mixed = Symbol("mixed")
    const shapes: { strokeWeight: number | symbol }[] = [{ strokeWeight: 1 }, { strokeWeight: 3 }]
    scaleStrokes(16, 16, [{ shape: shapes[0], source: { strokeWeight: 1.333 } }, { shape: shapes[1], source: { strokeWeight: mixed } }])
    expect(shapes.map((s) => s.strokeWeight)).toEqual([1.333, 3])
  })
})
