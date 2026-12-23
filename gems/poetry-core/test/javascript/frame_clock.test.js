import { describe, expect, it, vi } from "vitest"

// The animation frame clock across tests (setup.js). The first test does
// what a loaded machine did to the hover card's and the announcer's tests:
// with no real frame pending, a focused element leaves the page under fake
// timers, so jsdom's focus fix-up asks for a frame on the fake clock, and
// vi.useRealTimers() throws that frame's timer away. The second test, next
// in the same file, must still get its animation frames.
const settle = (ms) => new Promise((resolve) => setTimeout(resolve, ms))

describe("the animation frame clock", () => {
  it("strands jsdom's frame on the fake clock (the setup)", async () => {
    document.body.innerHTML = `<button id="focused">focused</button>`
    document.getElementById("focused").focus()
    await settle(50) // the frame focus() asked for has come and gone

    vi.useFakeTimers()
    document.getElementById("focused").remove()
    vi.useRealTimers()

    expect(document.getElementById("focused")).toBe(null)
  })

  it("still runs animation frames in the next test", async () => {
    let ran = false

    requestAnimationFrame(() => { ran = true })

    await vi.waitFor(() => expect(ran).toBe(true), { timeout: 1000 })
  })
})
