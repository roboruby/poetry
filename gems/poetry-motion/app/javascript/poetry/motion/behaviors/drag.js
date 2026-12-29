// useDrag: free dragging with pointer capture, an axis lock and bounds,
// written to the element's translate. On release the element springs back
// to its own style unless onEnd keeps it (returns true). Dragging is
// direct manipulation, so it works under reduced motion; only the spring
// back is skipped there.
import { useMorphSettle, useMorphStyle } from "@poetry/controllers/behaviors/morph_settle"
import { scopeOf } from "@poetry/controllers/helpers/scope"
import { useSpring } from "@poetry/motion/behaviors/spring"
import { prefersReducedMotion } from "@poetry/motion/policy"

/**
 * Makes `element` draggable until teardown(controller).
 *
 * @param {Object} controller - the Stimulus controller instance
 * @param {HTMLElement} element - the element to drag
 * @param {{ axis?: "x"|"y", bounds?: { left?: number, right?: number, top?: number, bottom?: number }|Function,
 *   onMove?: (offset: { x: number, y: number }) => void,
 *   onEnd?: (offset: { x: number, y: number }) => boolean|void, spring?: string|Object }} [options]
 * @returns {() => void} stops early; teardown stops it otherwise
 */
export function useDrag(controller, element, options = {}) {
  const scope = scopeOf(controller)
  const x = useSpring(controller, element, "--motion-drag-x", { unit: "px", spring: options.spring })
  const y = useSpring(controller, element, "--motion-drag-y", { unit: "px", spring: options.spring })
  // Bounds may be a function, measured when each drag starts (the parent's box).
  const boundsNow = () => (typeof options.bounds === "function" ? options.bounds() : options.bounds) ?? {}
  let bounds = {}
  const clamp = (value, low, high) => Math.min(high ?? Infinity, Math.max(low ?? -Infinity, value))
  let start = null
  // Pointer capture throws for a pointer the browser no longer tracks (it
  // was lost or cancelled); the drag goes on without it.
  const capture = (call) => {
    try {
      call()
    } catch (_error) {
      // nothing to capture or release
    }
  }

  const place = (offset) => {
    element.style.setProperty("--motion-drag-x", `${offset.x}px`)
    element.style.setProperty("--motion-drag-y", `${offset.y}px`)
    element.style.translate = "var(--motion-drag-x, 0px) var(--motion-drag-y, 0px)"
  }
  const offsetFor = (event) => ({
    x: options.axis === "y" ? 0 : clamp(event.clientX - start.x, bounds.left, bounds.right),
    y: options.axis === "x" ? 0 : clamp(event.clientY - start.y, bounds.top, bounds.bottom),
  })

  const stops = [
    scope.listen(element, "pointerdown", (event) => {
      if (event.button !== 0) return
      start = { x: event.clientX, y: event.clientY, pointer: event.pointerId }
      bounds = boundsNow()
      capture(() => element.setPointerCapture?.(event.pointerId))
      element.dataset.dragging = ""
    }),
    scope.listen(element, "pointermove", (event) => {
      if (!start || event.pointerId !== start.pointer) return
      const offset = offsetFor(event)
      place(offset)
      options.onMove?.(offset)
    }),
    scope.listen(element, "pointerup", (event) => end(event)),
    scope.listen(element, "pointercancel", (event) => end(event)),
  ]
  const end = (event) => {
    if (!start || event.pointerId !== start.pointer) return
    const offset = offsetFor(event)
    start = null
    delete element.dataset.dragging
    capture(() => element.releasePointerCapture?.(event.pointerId))
    if (options.onEnd?.(offset) === true) return
    if (prefersReducedMotion()) {
      settle()
      return
    }
    Promise.all([x.set(0), y.set(0)]).then(settle)
  }
  const settle = () => {
    element.style.removeProperty("--motion-drag-x")
    element.style.removeProperty("--motion-drag-y")
    element.style.removeProperty("translate")
  }
  // What was dropped here stays here, and a drag goes on, through a morph.
  useMorphStyle(controller, element, ["translate"])
  useMorphSettle(controller, () => { if (start) element.dataset.dragging = "" })
  const undo = scope.defer(() => {
    delete element.dataset.dragging
    settle()
  })

  return () => {
    for (const stop of stops) stop()
    undo()
  }
}
