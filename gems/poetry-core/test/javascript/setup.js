import { beforeEach } from "vitest"

// jsdom does not implement HTMLDialogElement's methods (a known gap). This
// is a MINIMAL test shim so poetry's controller logic (state sync, backdrop
// discrimination, scroll lock) is unit-testable; the platform's real
// behavior - top-layer, focus trap, focus return - is covered by the
// browser-verification loop, never asserted through jsdom.
if (typeof HTMLDialogElement !== "undefined" && !HTMLDialogElement.prototype.showModal) {
  HTMLDialogElement.prototype.show = function () {
    this.setAttribute("open", "")
  }
  HTMLDialogElement.prototype.showModal = function () {
    this.setAttribute("open", "")
  }
  HTMLDialogElement.prototype.close = function (returnValue) {
    if (returnValue !== undefined) this.returnValue = returnValue
    this.removeAttribute("open")
    this.dispatchEvent(new Event("close"))
  }
}

// jsdom times each animation frame with the global setTimeout and holds the
// timer until it fires, asking for no other frame meanwhile. Under Vitest's
// fake timers requestAnimationFrame itself is faked, but jsdom still asks for
// a frame of its own when a focused element leaves the page (its focus
// fix-up). If no real frame is already pending, that frame takes a FAKE
// timer, vi.useRealTimers() throws it away unrun, and jsdom waits for it
// forever: no requestAnimationFrame runs for the rest of the file. It needs
// the real 16 ms frame to fire in the middle of a fake-timer test, so only a
// loaded machine showed it (the hover card's server-pinned portal and the
// live-region announcer's text, in 19 and 14 of 24 runs at six suites at
// once). Each test starts with jsdom's scheduler let go of: dropping the
// document's frame request clears the timer it holds, and the next request
// takes a real one. frame_clock.test.js proves it.
beforeEach(() => {
  const dom = globalThis.jsdom

  dom?.window?._renderingScheduler?.cancelFrame(dom.window._document)
})
