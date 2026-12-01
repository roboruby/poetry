import { beforeEach, describe, expect, it, vi } from "vitest"
import { Application } from "@hotwired/stimulus"
import { registerPoetryControllers } from "@poetry/controllers"

// poetry--core--deferred JS-unit: failure becomes a visible, retryable
// state. What this file proves: turbo:frame-missing is intercepted
// (preventDefault - Turbo's own "Content missing" swap never runs), the
// frame reflects data-error, the placeholder hides, the error template
// stamps ONCE (a second failure doesn't duplicate it), and retry()
// restores the loading posture and re-arms src (the no-Turbo fallback
// path - real hosts get FrameElement#reload()).

const nextFrame = () => new Promise((resolve) => setTimeout(resolve, 0))

const markup = () => `
  <turbo-frame id="region" loading="lazy"
               data-controller="poetry--core--deferred"
               data-poetry--core--deferred-src-value="/fragment">
    <div id="ph" data-poetry--core--deferred-target="placeholder">loading…</div>
    <template data-poetry--core--deferred-target="error">
      <div data-slot="deferred-error">
        failed
        <button id="again" type="button"
                data-action="click->poetry--core--deferred#retry">Retry</button>
      </div>
    </template>
  </turbo-frame>`

// A morph reaching an element: Turbo's cancelable event, carrying the
// element the new render pairs it with (none when the element is going).
const morph = (target, next) => {
  const event = new CustomEvent("turbo:before-morph-element", {
    bubbles: true, cancelable: true, detail: { currentElement: target, newElement: next }
  })
  target.dispatchEvent(event)
  return event
}

// The frame as the server renders it again: the placeholder, no src.
const rendered = (source = "/fragment") => {
  const frame = document.createElement("turbo-frame")
  frame.id = "region"
  frame.setAttribute("data-poetry--core--deferred-src-value", source)
  return frame
}

// The frame after it loaded: Turbo's complete mark, the fragment inside,
// and a reload() that records what it saw.
const load = () => {
  const region = document.getElementById("region")
  region.setAttribute("complete", "")
  region.innerHTML = `<p id="loaded">loaded content</p>`
  region.reload = vi.fn(() => { region.dataset.refreshAtReload = region.getAttribute("refresh") || "" })
  return region
}

const fail = (type = "turbo:frame-missing") => {
  const event = new CustomEvent(type, { bubbles: true, cancelable: true })
  document.getElementById("region").dispatchEvent(event)
  return event
}

describe("poetry--core--deferred", () => {
  let application

  beforeEach(async () => {
    document.body.innerHTML = markup()
    application = Application.start()
    registerPoetryControllers(application)
    await nextFrame()
    return async () => {
      document.body.replaceChildren()
      await nextFrame()
      application.stop()
    }
  })

  it("turns frame-missing into the error state and cancels Turbo's default", async () => {
    const event = fail()

    expect(event.defaultPrevented).toBe(true)
    const region = document.getElementById("region")
    expect(region.hasAttribute("data-error")).toBe(true)
    expect(document.getElementById("ph").hidden).toBe(true)
    expect(region.querySelectorAll("[data-slot=deferred-error]").length).toBe(1)
  })

  it("handles network errors and never stamps the error content twice", () => {
    fail("turbo:fetch-request-error")
    fail("turbo:fetch-request-error")

    const region = document.getElementById("region")
    expect(region.hasAttribute("data-error")).toBe(true)
    expect(region.querySelectorAll("[data-slot=deferred-error]").length).toBe(1)
  })

  it("connect arms src from the value - no fetch can predate the instance", () => {
    const region = document.getElementById("region")

    expect(region.getAttribute("src")).toBe("/fragment")
  })

  it("a 4xx/5xx frame response is cancelled and becomes the error state", () => {
    // Turbo 8 fires NO frame-missing for error responses - it promotes
    // them to a full-page visit unless before-fetch-response is cancelled.
    const region = document.getElementById("region")
    const event = new CustomEvent("turbo:before-fetch-response", {
      bubbles: true, cancelable: true, detail: { fetchResponse: { succeeded: false } }
    })
    region.dispatchEvent(event)

    expect(event.defaultPrevented).toBe(true)
    expect(region.hasAttribute("data-error")).toBe(true)
    expect(region.querySelectorAll("[data-slot=deferred-error]").length).toBe(1)

    // A successful response passes through untouched.
    const ok = new CustomEvent("turbo:before-fetch-response", {
      bubbles: true, cancelable: true, detail: { fetchResponse: { succeeded: true } }
    })
    region.dispatchEvent(ok)

    expect(ok.defaultPrevented).toBe(false)
  })

  it("keeps what it loaded through a morph and reloads the frame by morphing", async () => {
    const region = load()

    const event = morph(region, rendered())

    expect(event.defaultPrevented).toBe(true)
    expect(region.reload).not.toHaveBeenCalled()
    await nextFrame()
    expect(region.reload).toHaveBeenCalledTimes(1)
    expect(region.dataset.refreshAtReload).toBe("morph")
    expect(region.hasAttribute("refresh")).toBe(false)
    expect(document.getElementById("loaded")).not.toBeNull()
  })

  it("lets go of a frame the new render no longer has", async () => {
    const region = load()

    const event = morph(region, undefined)

    expect(event.defaultPrevented).toBe(false)
    await nextFrame()
    expect(region.reload).not.toHaveBeenCalled()
  })

  it("leaves a frame that has loaded nothing, or shows its error, to the morph", async () => {
    const region = document.getElementById("region")
    region.reload = vi.fn()

    expect(morph(region, rendered()).defaultPrevented).toBe(false)

    load()
    fail()
    expect(morph(region, rendered()).defaultPrevented).toBe(false)
    await nextFrame()
    expect(region.reload).not.toHaveBeenCalled()
  })

  it("starts over when the new render names another source", async () => {
    const region = load()

    const event = morph(region, rendered("/another"))

    expect(event.defaultPrevented).toBe(false)
    await nextFrame()
    expect(region.reload).not.toHaveBeenCalled()
  })

  it("leaves the morph of an element inside the frame alone", async () => {
    const region = load()
    const inside = document.getElementById("loaded")

    const event = morph(inside, inside.cloneNode(true))

    expect(event.defaultPrevented).toBe(false)
    await nextFrame()
    expect(region.reload).not.toHaveBeenCalled()
  })

  // Idiomorph moves an element by taking it out and putting it back, and
  // Stimulus answers with a disconnect and a connect before a timer runs.
  it("still reloads when the morph moved the frame, a disconnect and a connect later", async () => {
    const region = load()

    morph(region, rendered())
    const parent = region.parentNode
    region.remove()
    parent.appendChild(region)
    await nextFrame()

    expect(region.reload).toHaveBeenCalledTimes(1)
    expect(region.dataset.refreshAtReload).toBe("morph")
  })

  it("does not reload a frame that left the page before the morph was over", async () => {
    const region = load()

    morph(region, rendered())
    region.remove()
    await nextFrame()

    expect(region.reload).not.toHaveBeenCalled()
  })

  // What Turbo sends once a morph has gone through an element.
  const morphed = (target) => target.dispatchEvent(new CustomEvent("turbo:morph-element", { bubbles: true }))

  it("arms the frame again after a morph took its src away", () => {
    const region = document.getElementById("region")
    region.removeAttribute("src")

    morphed(region)

    expect(region.getAttribute("src")).toBe("/fragment")
  })

  it("arms it with the source the new render names", () => {
    const region = document.getElementById("region")
    region.removeAttribute("src")
    region.setAttribute("data-poetry--core--deferred-src-value", "/another")

    morphed(region)

    expect(region.getAttribute("src")).toBe("/another")
  })

  it("goes back to the placeholder when the morph went through a frame showing its error", () => {
    const region = document.getElementById("region")
    fail()
    // The morph: the server rendered neither the error mark, the card nor a src.
    region.removeAttribute("data-error")
    region.querySelector("[data-slot=deferred-error]").remove()
    region.removeAttribute("src")

    morphed(region)

    expect(document.getElementById("ph").hidden).toBe(false)
    expect(region.getAttribute("src")).toBe("/fragment")
    fail()
    expect(region.querySelectorAll("[data-slot=deferred-error]").length).toBe(1)
  })

  it("leaves a frame alone when the morph went through an element inside it", () => {
    const region = load()
    region.removeAttribute("src")

    morphed(document.getElementById("loaded"))

    expect(region.hasAttribute("src")).toBe(false)
  })

  it("retry restores the loading posture and re-arms src", async () => {
    fail()
    await nextFrame() // Stimulus binds the stamped button's action via MutationObserver
    document.getElementById("again").click()
    await nextFrame()

    const region = document.getElementById("region")
    expect(region.hasAttribute("data-error")).toBe(false)
    expect(region.querySelector("[data-slot=deferred-error]")).toBeNull()
    expect(document.getElementById("ph").hidden).toBe(false)
    expect(region.getAttribute("src")).toBe("/fragment")

    // A failure AFTER retry stamps again - the cycle is repeatable.
    fail()
    expect(region.querySelectorAll("[data-slot=deferred-error]").length).toBe(1)
  })
})
