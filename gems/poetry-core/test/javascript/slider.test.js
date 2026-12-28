import { beforeEach, describe, expect, it } from "vitest"
import { Application } from "@hotwired/stimulus"
import { registerPoetryControllers } from "@poetry/controllers"
import { morphChildren } from "./support/morph"

// poetry--core--slider JS-unit: the math core (snap/clamp/neighbor-gap with
// decimal precision), the APG keyboard map under orientation x RTL x
// inverted, nearest-thumb pointer capture with absolute projection (stubbed
// track geometry - jsdom has none), dynamic per-thumb aria bounds, the
// change-per-mutation / commit-per-gesture split, and hidden-input sync
// with native events on commit.

const nextFrame = () => new Promise((resolve) => setTimeout(resolve, 0))
const el = (id) => document.getElementById(id)

const press = (element, key, options = {}) =>
  element.dispatchEvent(new KeyboardEvent("keydown", { key, bubbles: true, cancelable: true, ...options }))

// jsdom has no PointerEvent - MouseEvent with pointer types carries the
// same clientX/clientY the controller reads.
const pointer = (element, type, { x = 0, y = 0 } = {}) =>
  element.dispatchEvent(new MouseEvent(type, { bubbles: true, cancelable: true, clientX: x, clientY: y }))

const RECT = { left: 0, right: 100, top: 0, bottom: 100, width: 100, height: 100 }

const markup = ({
  values = [50], min = 0, max = 100, step = 1, gap = 0,
  orientation = "horizontal", inverted = false, dir = null, disabled = false, name = "volume",
  valueText = null, texts = null, alignment = null, output = null
} = {}) => `
  <div id="shell" ${dir ? `dir="${dir}"` : ""}>
    <div id="slider" data-slot="slider" data-component="slider"
         data-controller="poetry--core--slider"
         data-poetry--core--slider-min-value="${min}"
         data-poetry--core--slider-max-value="${max}"
         data-poetry--core--slider-step-value="${step}"
         data-poetry--core--slider-value-value="${JSON.stringify(values).replace(/"/g, "&quot;")}"
         data-poetry--core--slider-min-steps-between-thumbs-value="${gap}"
         data-poetry--core--slider-orientation-value="${orientation}"
         data-poetry--core--slider-inverted-value="${inverted}"
         ${valueText === null ? "" : `data-poetry--core--slider-value-text-value="${valueText}"`}
         ${alignment === null ? "" : `data-poetry--core--slider-thumb-alignment-value="${alignment}"`}
         data-orientation="${orientation}" ${disabled ? "data-disabled" : ""}
         data-action="pointerdown->poetry--core--slider#pointerdown">
      ${output === null ? "" : `<output id="output" data-slot="slider-value" aria-live="off"
         data-poetry--core--slider-target="output">${output}</output>`}
      <div id="track" data-slot="slider-track" data-poetry--core--slider-target="track">
        <div id="range" data-slot="slider-range" data-poetry--core--slider-target="range"></div>
      </div>
      ${values.map((v, i) => `
        <div id="thumb-${i}" data-slot="slider-thumb" role="slider" tabindex="${disabled ? -1 : 0}"
             aria-valuemin="${min}" aria-valuemax="${max}" aria-valuenow="${v}"
             ${texts === null ? "" : `aria-valuetext="${texts[i]}"`}
             aria-orientation="${orientation}" aria-label="Thumb ${i}"
             data-poetry--core--slider-target="thumb"
             data-action="keydown->poetry--core--slider#keydown"></div>
        <input type="hidden" name="${name}${values.length > 1 ? "[]" : ""}" value="${v}"
               data-poetry--core--slider-target="input">`).join("")}
    </div>
  </div>`

// A thumb drawn 10px along the axis: what edge alignment insets the pointer by.
const THUMB = { left: 0, right: 10, top: 0, bottom: 10, width: 10, height: 10 }

async function mount(options = {}) {
  document.body.innerHTML = markup(options)
  el("track").getBoundingClientRect = () => ({ ...RECT })
  document.querySelectorAll("[data-slot='slider-thumb']").forEach((thumb) => {
    thumb.getBoundingClientRect = () => ({ ...THUMB })
  })
  const application = Application.start()
  registerPoetryControllers(application)
  await nextFrame()
  return application
}

const now = (i = 0) => el(`thumb-${i}`).getAttribute("aria-valuenow")
const inputs = () => Array.from(document.querySelectorAll("input[type=hidden]")).map((input) => input.value)

describe("poetry--core--slider", () => {
  let application

  beforeEach(async () => {
    application = await mount()
    return async () => {
      document.body.replaceChildren()
      await nextFrame()
      application.stop()
    }
  })

  describe("keyboard math", () => {
    it("arrows step +-1 step; Up/Right increment, Down/Left decrement", () => {
      press(el("thumb-0"), "ArrowRight")
      expect(now()).toBe("51")

      press(el("thumb-0"), "ArrowUp")
      expect(now()).toBe("52")

      press(el("thumb-0"), "ArrowLeft")
      press(el("thumb-0"), "ArrowDown")
      expect(now()).toBe("50")
    })

    it("Shift+Arrow and PageUp/PageDown step x10; Home/End hit min/max", () => {
      press(el("thumb-0"), "ArrowRight", { shiftKey: true })
      expect(now()).toBe("60")

      press(el("thumb-0"), "PageDown")
      expect(now()).toBe("50")

      press(el("thumb-0"), "PageUp")
      expect(now()).toBe("60")

      press(el("thumb-0"), "End")
      expect(now()).toBe("100")

      press(el("thumb-0"), "Home")
      expect(now()).toBe("0")
    })

    it("clamps at min/max and handled keys preventDefault", () => {
      press(el("thumb-0"), "End")
      const handled = press(el("thumb-0"), "ArrowRight") // dispatchEvent false = preventDefault'ed

      expect(handled).toBe(false)
      expect(now()).toBe("100")

      press(el("thumb-0"), "Home")
      press(el("thumb-0"), "ArrowLeft")
      expect(now()).toBe("0")
    })

    it("horizontal RTL swaps Left/Right ONLY (Up/Down unchanged)", async () => {
      application.stop()
      application = await mount({ dir: "rtl" })

      press(el("thumb-0"), "ArrowLeft") // rtl: Left increments
      expect(now()).toBe("51")

      press(el("thumb-0"), "ArrowRight")
      expect(now()).toBe("50")

      press(el("thumb-0"), "ArrowUp") // vertical pair untouched
      expect(now()).toBe("51")
    })

    it("inverted flips the increments; rtl + inverted cancels back to ltr math", async () => {
      application.stop()
      application = await mount({ inverted: true })

      press(el("thumb-0"), "ArrowRight")
      expect(now()).toBe("49")

      press(el("thumb-0"), "PageUp")
      expect(now()).toBe("39")

      application.stop()
      application = await mount({ inverted: true, dir: "rtl" })

      press(el("thumb-0"), "ArrowRight") // both flips cancel
      expect(now()).toBe("51")
    })

    it("decimal steps land on the exact grid (0.1 + 0.2 is 0.3)", async () => {
      application.stop()
      application = await mount({ values: [0.2], min: 0, max: 1, step: 0.1 })

      press(el("thumb-0"), "ArrowRight")
      expect(now()).toBe("0.3")

      press(el("thumb-0"), "ArrowRight")
      expect(now()).toBe("0.4")
    })
  })

  describe("range mode (two thumbs + min gap)", () => {
    beforeEach(async () => {
      application.stop()
      application = await mount({ values: [20, 80], gap: 2, name: "price" })
    })

    it("thumbs clamp at neighbor +- the gap and never cross", () => {
      press(el("thumb-0"), "End") // low thumb's effective max = 80 - 2
      expect(now(0)).toBe("78")

      press(el("thumb-1"), "Home") // high thumb's effective min = 78 + 2
      expect(now(1)).toBe("80")
    })

    it("aria-valuemin/max are DYNAMIC: a neighbor's move rewrites the other thumb's bounds", () => {
      expect(el("thumb-0").getAttribute("aria-valuemax")).toBe("78") // 80 - gap
      expect(el("thumb-1").getAttribute("aria-valuemin")).toBe("22") // 20 + gap

      press(el("thumb-0"), "ArrowRight", { shiftKey: true }) // low: 20 -> 30

      expect(now(0)).toBe("30")
      expect(el("thumb-1").getAttribute("aria-valuemin")).toBe("32") // rewritten
      expect(el("thumb-0").getAttribute("aria-valuemax")).toBe("78")
    })

    it("geometry vars track both thumbs", () => {
      expect(el("slider").style.getPropertyValue("--slider-start")).toBe("20%")
      expect(el("slider").style.getPropertyValue("--slider-end")).toBe("80%")

      press(el("thumb-1"), "ArrowLeft", { shiftKey: true })
      expect(el("slider").style.getPropertyValue("--slider-end")).toBe("70%")
    })
  })

  describe("pointer path (stubbed geometry: 100px track at origin)", () => {
    it("pointerdown jumps the nearest thumb to the pointer value, focuses it, and drags absolutely", () => {
      pointer(el("slider"), "pointerdown", { x: 30 })

      expect(now()).toBe("30")
      expect(document.activeElement).toBe(el("thumb-0"))
      expect(el("slider").hasAttribute("data-dragging")).toBe(true)

      pointer(window, "pointermove", { x: 62 })
      expect(now()).toBe("62")

      pointer(window, "pointermove", { x: 130 }) // past the track: clamps to max
      expect(now()).toBe("100")

      pointer(window, "pointerup", {})
      expect(el("slider").hasAttribute("data-dragging")).toBe(false)
    })

    it("range: the nearest thumb wins; a tie resolves to the LATER index; overshoot clamps, never swaps", async () => {
      application.stop()
      application = await mount({ values: [40, 60], name: "price" })

      pointer(el("slider"), "pointerdown", { x: 50 }) // equidistant tie -> the later thumb
      expect(document.activeElement).toBe(el("thumb-1"))
      expect(now(1)).toBe("50")

      pointer(window, "pointermove", { x: 10 }) // overshoot past the low thumb
      expect(now(1)).toBe("40") // clamped at the neighbor, no swap
      expect(now(0)).toBe("40")

      pointer(window, "pointerup", {})
    })

    it("vertical grows bottom-up", async () => {
      application.stop()
      application = await mount({ orientation: "vertical" })

      pointer(el("slider"), "pointerdown", { y: 25 }) // 25px from the top of a 100px track
      expect(now()).toBe("75")

      pointer(window, "pointerup", {})
    })

    it("horizontal RTL flips the pointer projection", async () => {
      application.stop()
      application = await mount({ dir: "rtl" })

      pointer(el("slider"), "pointerdown", { x: 30 })
      expect(now()).toBe("70")

      pointer(window, "pointerup", {})
    })
  })

  describe("events + hidden inputs", () => {
    it("change fires per mutation; commit once per pointer gesture; inputs sync + native change on commit only", () => {
      const changes = []
      const commits = []
      const nativeChanges = []
      el("slider").addEventListener("poetry:slider:change", (event) => changes.push(event.detail))
      el("slider").addEventListener("poetry:slider:commit", (event) => commits.push(event.detail))
      el("slider").addEventListener("change", (event) => {
        if (event.target instanceof HTMLInputElement) nativeChanges.push(event.target.value)
      })

      pointer(el("slider"), "pointerdown", { x: 30 })
      pointer(window, "pointermove", { x: 40 })
      pointer(window, "pointermove", { x: 45 })

      expect(changes).toEqual([
        { value: [30], index: 0 },
        { value: [40], index: 0 },
        { value: [45], index: 0 }
      ])
      expect(commits).toEqual([])
      expect(inputs()).toEqual(["50"]) // not yet committed

      pointer(window, "pointerup", {})

      expect(commits).toEqual([{ value: [45] }])
      expect(inputs()).toEqual(["45"])
      expect(nativeChanges).toEqual(["45"])
    })

    it("pointercancel ends the drag and commits: a later pointer no longer steers the thumb (Base UI #5639)", () => {
      const commits = []
      el("slider").addEventListener("poetry:slider:commit", (event) => commits.push(event.detail))

      pointer(el("slider"), "pointerdown", { x: 30 })
      pointer(window, "pointermove", { x: 40 })
      pointer(window, "pointercancel", {})

      expect(commits).toEqual([{ value: [40] }])
      expect(el("slider").hasAttribute("data-dragging")).toBe(false)

      pointer(window, "pointermove", { x: 90 }) // a hover after the cancel
      pointer(window, "pointerup", {})

      expect(inputs()).toEqual(["40"])
      expect(commits).toEqual([{ value: [40] }])
    })

    it("keyboard commits per keydown (Radix-exact) and syncs the input", () => {
      const commits = []
      el("slider").addEventListener("poetry:slider:commit", (event) => commits.push(event.detail))

      press(el("thumb-0"), "ArrowRight")
      press(el("thumb-0"), "ArrowRight")

      expect(commits).toEqual([{ value: [51] }, { value: [52] }])
      expect(inputs()).toEqual(["52"])
    })

    it("a clamped no-op keystroke fires neither change nor commit", () => {
      const events = []
      el("slider").addEventListener("poetry:slider:change", () => events.push("change"))
      el("slider").addEventListener("poetry:slider:commit", () => events.push("commit"))

      press(el("thumb-0"), "Home")
      events.length = 0

      press(el("thumb-0"), "ArrowLeft") // already at min

      expect(events).toEqual([])
    })
  })

  it("setValue is the programmatic surface (snapped, clamped, committed)", async () => {
    const controller = application.getControllerForElementAndIdentifier(el("slider"), "poetry--core--slider")

    controller.setValue([77.4])
    expect(now()).toBe("77")
    expect(inputs()).toEqual(["77"])

    controller.setValue([1, 2]) // wrong thumb count rejected
    expect(now()).toBe("77")
  })

  it("disabled guard: keyboard and pointer are no-ops", async () => {
    application.stop()
    application = await mount({ disabled: true })

    press(el("thumb-0"), "ArrowRight")
    pointer(el("slider"), "pointerdown", { x: 10 })

    expect(now()).toBe("50")
    expect(el("slider").hasAttribute("data-dragging")).toBe(false)
  })

  it("reconcile-on-connect projects the server value into aria + vars + inputs", async () => {
    application.stop()
    application = await mount({ values: [25] })

    expect(now()).toBe("25")
    expect(el("slider").style.getPropertyValue("--slider-end")).toBe("25%")
    expect(el("thumb-0").getAttribute("aria-valuemin")).toBe("0")
    expect(el("thumb-0").getAttribute("aria-valuemax")).toBe("100")
  })

  describe("the words a thumb says (aria-valuetext)", () => {
    const text = (i = 0) => el(`thumb-${i}`).getAttribute("aria-valuetext")

    it("a format is re-applied on every move, by key and by pointer", async () => {
      application.stop()
      application = await mount({ values: [40], valueText: "%{value} GB", texts: ["40 GB"] })

      expect(text()).toBe("40 GB")

      press(el("thumb-0"), "ArrowRight")
      press(el("thumb-0"), "ArrowRight")
      expect(text()).toBe("42 GB")

      pointer(el("slider"), "pointerdown", { x: 75 })
      expect(text()).toBe("75 GB")
      pointer(window, "pointerup", {})
    })

    it("each thumb of a range says its own value; the neighbour that did not move keeps its words", async () => {
      application.stop()
      application = await mount({ values: [200, 800], max: 1000, step: 10, valueText: "$%{value}",
        texts: ["$200", "$800"] })

      press(el("thumb-1"), "ArrowLeft")

      expect([text(0), text(1)]).toEqual(["$200", "$790"])
    })

    it("without a format the server's words stay until the thumb moves off their value, then it says its number", async () => {
      application.stop()
      application = await mount({ values: [30], texts: ["thirty of a hundred"] })

      expect(text()).toBe("thirty of a hundred") // kept on connect

      press(el("thumb-0"), "ArrowRight")
      expect(text()).toBeNull() // no stale words: aria-valuenow (31) speaks
      expect(now()).toBe("31")

      press(el("thumb-0"), "ArrowLeft")
      expect(text()).toBe("thirty of a hundred") // back where they were written for
    })

    it("a thumb given no words never gains any", () => {
      press(el("thumb-0"), "ArrowRight")

      expect(text()).toBeNull()
    })
  })

  describe("the readout (the output target)", () => {
    const readout = () => el("output").textContent

    it("follows every move, worded as the thumbs are", async () => {
      application.stop()
      application = await mount({ values: [40], output: "40" })

      press(el("thumb-0"), "ArrowRight")
      press(el("thumb-0"), "ArrowRight")
      expect(readout()).toBe("42")

      pointer(el("slider"), "pointerdown", { x: 30 })
      pointer(window, "pointermove", { x: 35 })
      expect(readout()).toBe("35") // per mutation, not only on commit
      pointer(window, "pointerup", {})
    })

    it("a range reads low–high with an en dash, through the format", async () => {
      application.stop()
      application = await mount({ values: [20, 70], output: "20–70" })

      press(el("thumb-1"), "ArrowRight")
      expect(readout()).toBe("20–71")

      application.stop()
      application = await mount({ values: [200, 800], max: 1000, step: 10, valueText: "$%{value}",
        texts: ["$200", "$800"], output: "$200–$800" })

      press(el("thumb-0"), "ArrowRight")
      expect(readout()).toBe("$210–$800")
    })

    it("more than two thumbs are listed with commas; words a thumb lost fall back to its number", async () => {
      application.stop()
      application = await mount({ values: [10, 50, 90], texts: ["ten", "fifty", "ninety"], output: "" })

      expect(readout()).toBe("ten, fifty, ninety")

      press(el("thumb-1"), "ArrowRight")
      expect(readout()).toBe("ten, 51, ninety")
    })
  })

  describe("a thumb kept inside the track (thumbAlignment edge)", () => {
    it("reads the pointer over the track less one thumb: half a thumb in is either end", async () => {
      application.stop()
      application = await mount({ values: [50], alignment: "edge" })

      for (const [x, value] of [[5, "0"], [0, "0"], [14, "10"], [50, "50"], [95, "100"], [100, "100"]]) {
        pointer(el("slider"), "pointerdown", { x })
        expect(now(), `x ${x}`).toBe(value)
        pointer(window, "pointerup", {})
      }
    })

    it("drags on the same span, and a centred thumb still reads the whole track", async () => {
      application.stop()
      application = await mount({ values: [50], alignment: "edge" })

      pointer(el("slider"), "pointerdown", { x: 50 })
      pointer(window, "pointermove", { x: 86 })
      expect(now()).toBe("90")
      pointer(window, "pointerup", {})

      application.stop()
      application = await mount({ values: [50] })

      pointer(el("slider"), "pointerdown", { x: 14 })
      expect(now()).toBe("14")
      pointer(window, "pointerup", {})
    })

    it("vertical reads bottom-up over the inset span; RTL mirrors it", async () => {
      application.stop()
      application = await mount({ values: [50], alignment: "edge", orientation: "vertical" })

      pointer(el("slider"), "pointerdown", { y: 14 }) // 9px under the top end of the span
      expect(now()).toBe("90")
      pointer(window, "pointerup", {})

      application.stop()
      application = await mount({ values: [50], alignment: "edge", dir: "rtl" })

      pointer(el("slider"), "pointerdown", { x: 14 })
      expect(now()).toBe("90")
      pointer(window, "pointerup", {})
    })
  })

  describe("under a morph and a form reset", () => {
    const inForm = (options) => `<form id="form">${markup(options)}</form>`
    const remount = async (options) => {
      document.body.replaceChildren()
      await nextFrame()
      document.body.innerHTML = inForm(options)
      await nextFrame()
    }
    const held = () => el("slider").getAttribute("data-poetry--core--slider-value-value")
    const reset = async () => {
      el("form").reset()
      await new Promise((resolve) => requestAnimationFrame(resolve))
    }

    it("keeps the person's value whatever the server renders, with no event, and a reset gives the server's last", async () => {
      await remount({ values: [50] })
      press(el("thumb-0"), "ArrowRight")
      const heard = []
      for (const type of ["input", "change", "poetry:slider:change", "poetry:slider:commit"]) {
        document.addEventListener(type, () => heard.push(type))
      }

      for (const served of [50, 30]) {
        await morphChildren(document.body, inForm({ values: [served] }))
        expect([now(), inputs(), held()]).toEqual(["51", ["51"], "[51]"])
        expect(el("slider").style.getPropertyValue("--slider-end")).toBe("51%")
      }
      await reset()
      expect([now(), inputs(), held()]).toEqual(["30", ["30"], "[30]"])
      expect(heard).toEqual([])
    })

    it("follows the server when untouched, changed back, or agreed with", async () => {
      await remount({ values: [50] })
      await morphChildren(document.body, inForm({ values: [30] }))
      expect([now(), inputs()]).toEqual(["30", ["30"]])

      press(el("thumb-0"), "ArrowRight")
      press(el("thumb-0"), "ArrowLeft")
      await morphChildren(document.body, inForm({ values: [40] }))
      expect([now(), inputs()]).toEqual(["40", ["40"]])

      press(el("thumb-0"), "ArrowRight")
      await morphChildren(document.body, inForm({ values: [41] }))
      await morphChildren(document.body, inForm({ values: [20] }))
      expect([now(), inputs()]).toEqual(["20", ["20"]])
      await reset()
      expect(now()).toBe("20")
    })

    it("keeps a value a host wrote, and holds the person's to bounds the server moved", async () => {
      await remount({ values: [50] })
      el("slider").setAttribute("data-poetry--core--slider-value-value", "[70]")
      await nextFrame()
      await morphChildren(document.body, inForm({ values: [50] }))
      expect([now(), inputs()]).toEqual(["70", ["70"]])

      await morphChildren(document.body, inForm({ values: [50], max: 60 }))
      expect([now(), inputs(), held()]).toEqual(["60", ["60"], "[60]"])
    })

    it("keeps a range whole, and gives the server's words back with its value", async () => {
      const options = { values: [20, 80], texts: ["cold", "hot"], output: "" }
      await remount(options)
      press(el("thumb-0"), "ArrowRight")
      await morphChildren(document.body, inForm(options))
      expect(inputs()).toEqual(["21", "80"])
      expect(el("thumb-0").hasAttribute("aria-valuetext")).toBe(false)
      expect(el("output").textContent).toBe("21–hot")

      await reset()
      expect(inputs()).toEqual(["20", "80"])
      expect(el("output").textContent).toBe("cold–hot")
    })

    it("a drag goes on through a morph, and its release is one change", async () => {
      await remount({ values: [50] })
      el("track").getBoundingClientRect = () => ({ ...RECT })
      pointer(el("slider"), "pointerdown", { x: 60 })
      await morphChildren(document.body, inForm({ values: [50] }))
      expect(now()).toBe("60")

      const heard = []
      el("slider").addEventListener("change", (event) => heard.push(event.target.value))
      pointer(window, "pointermove", { x: 65 })
      pointer(window, "pointerup")
      expect(heard).toEqual(["65"])
      expect(inputs()).toEqual(["65"])
    })
  })
})
