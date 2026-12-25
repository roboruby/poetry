// useEdgeScroll: while something is held near the top or bottom edge of
// a scrolling box, the box scrolls under it. The boxes are the ones
// around an element that may scroll up and down, nearest first, then the
// page; each scrolls only within the range it had when the hold began,
// and one that does not move hands on to the next.
import { scopeOf } from "@poetry/controllers/helpers/scope"

// How near a scrolling edge (px) the pointer starts to scroll the view,
// and the most the view scrolls in one frame at the very edge.
const EDGE = 48
const MAX_STEP = 18

const stepAt = (depth) => Math.ceil(MAX_STEP * Math.min(1, depth / EDGE))

/**
 * Edge scrolling for one controller, over its current scope (a scroll
 * under way stops with `teardown(controller)`).
 *
 * @param {Object} controller - the Stimulus controller instance
 * @param {Object} options
 * @param {() => Element | null} options.within - the element whose
 *   surrounding boxes scroll (the rows' container)
 * @param {() => void} options.scrolled - runs after each step that moved
 *   a box, so what is drawn under the pointer can follow
 * @returns {{ hold: () => void, at: (y: number) => void, release: () => void }}
 *   hold as the press starts, at with each pointer move, release when the hold ends
 */
export function useEdgeScroll(controller, options) {
  let frame = 0
  let limits = null
  let pointer = 0

  // The boxes around the element that may scroll up and down, nearest
  // first, then the page. A box whose overflow-x is auto computes
  // overflow-y as auto too and cannot scroll; the step tries the next
  // one when a box does not move.
  const scrollers = () => {
    const boxes = []
    for (let box = options.within()?.parentElement; box && box !== document.body; box = box.parentElement) {
      if (/(auto|scroll|overlay)/.test(getComputedStyle(box).overflowY)) boxes.push(box)
    }
    return [...boxes, document.scrollingElement ?? document.documentElement]
  }

  const release = () => {
    cancelAnimationFrame(frame)
    frame = 0
    limits = null
  }

  const step = () => {
    frame = 0
    if (!limits) return

    for (const box of scrollers()) {
      const page = box === document.scrollingElement || box === document.documentElement
      const top = page ? 0 : box.getBoundingClientRect().top
      const bottom = page ? window.innerHeight : box.getBoundingClientRect().bottom
      let by = 0
      if (pointer < top + EDGE) by = -stepAt(top + EDGE - pointer)
      else if (pointer > bottom - EDGE) by = stepAt(pointer - (bottom - EDGE))
      if (!by) continue

      // Never past the range the box had when the hold began: what is
      // drawn under the pointer (a held row's transform) adds to a box's
      // scrollable area, and following it would scroll on without end.
      const before = box.scrollTop
      const limit = limits.get(box) ?? 0
      const next = by > 0 ? Math.min(before + by, limit) : Math.max(before + by, 0)
      if (next === before) continue

      box.scrollTop = next
      if (box.scrollTop === before) continue

      options.scrolled()
      frame = requestAnimationFrame(step)
      return
    }
  }

  scopeOf(controller).defer(release)

  return {
    /**
     * Takes each box's scroll range as the press starts: no later step
     * scrolls a box past it.
     *
     * @returns {void}
     */
    hold() {
      limits = new Map(scrollers().map((box) => [box, box.scrollHeight - box.clientHeight]))
    },
    /**
     * The pointer's place now; near an edge the nearest box that can
     * still move scrolls, a step a frame, until the pointer leaves the
     * edge or the box reaches the end of its range.
     *
     * @param {number} y - the pointer's clientY
     * @returns {void}
     */
    at(y) {
      pointer = y
      if (!frame) frame = requestAnimationFrame(step)
    },
    /**
     * Ends the hold and stops a scroll under way.
     *
     * @returns {void}
     */
    release
  }
}
