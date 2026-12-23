import { afterEach, beforeEach, expect, it, vi } from "vitest"

// What useLayout asks of the engine's view path. The timing itself is the
// browser's to play and jsdom has no view transitions; the path takes the
// spring's generator and quietly eases over 300ms when given its name.
const animateView = vi.fn(async (update) => { update() })
const spring = () => {}
vi.mock("@poetry/motion/load_engine", () => ({ loadEngine: async () => ({ animateView, spring }) }))
const { useLayout } = await import("@poetry/motion/behaviors/layout")

beforeEach(() => {
  vi.clearAllMocks()
  window.matchMedia = vi.fn(() => ({ matches: false, addEventListener: () => {} }))
  document.startViewTransition = () => {}
})

afterEach(() => { delete document.startViewTransition })

it("hands the view transition the spring's own generator and numbers", async () => {
  const update = vi.fn()
  await useLayout({}, { spring: "300 10 1", duration: 700 })(update)
  expect(update).toHaveBeenCalledOnce()
  expect(animateView).toHaveBeenCalledWith(update, { type: spring, stiffness: 300, damping: 10, mass: 1 })
})

it("times it by the duration without one", async () => {
  await useLayout({}, { duration: 700 })(() => {})
  await useLayout({})(() => {})
  expect(animateView.mock.calls.map((call) => call[1])).toEqual([{ duration: 0.7 }, { duration: 0.3 }])
})
