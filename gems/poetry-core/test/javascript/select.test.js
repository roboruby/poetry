import { beforeEach, describe, expect, it } from "vitest"
import { Application } from "@hotwired/stimulus"
import { registerPoetryControllers } from "@poetry/controllers"
import { morphChildren } from "./support/morph"

// poetry--core--select JS-unit (geometry-free; popper is markup-owned and
// exercised in its own suite): the listbox state machine - open focuses the
// SELECTED option for every reason, the 5-step commit pipeline in order
// (native select FIRST + real change/input), the cancelable select event,
// the three menu-family deltas (Tab inert, closed-trigger typeahead
// commits, Left/Right no-ops), autofill adoption via nativeChanged, Esc
// no-commit, scroll-button visibility, and reconcile-on-connect.

const nextFrame = () => new Promise((resolve) => setTimeout(resolve, 0))
const flushMicrotasks = () => Promise.resolve().then(() => Promise.resolve())
const el = (id) => document.getElementById(id)

const press = (element, key, options = {}) =>
  element.dispatchEvent(new KeyboardEvent("keydown", { key, bubbles: true, cancelable: true, ...options }))

const click = (element) =>
  element.dispatchEvent(new MouseEvent("click", { bubbles: true, cancelable: true }))

const pressEscape = () =>
  window.dispatchEvent(new KeyboardEvent("keydown", { key: "Escape", bubbles: true }))

const mouse = (type, element) =>
  element.dispatchEvent(new MouseEvent(type, { bubbles: true, cancelable: true }))

// What a mousedown's default does: focus goes to what was pressed when
// that can hold focus, and leaves everything when it cannot.
const land = (element) => {
  mouse("mousedown", element)

  if (element.matches("button, a[href], input, [tabindex]")) element.focus()
  else document.activeElement?.blur()
}

// The first half of a mouse's press as a browser sends it: the
// pointerdown, what its listeners left in the microtask queue (a layer
// that closed on it disconnects there), then the mousedown.
const pressDown = async (element) => {
  mouse("pointerdown", element)
  await flushMicrotasks()
  land(element)
}

// The second half: the release and its click.
const release = (element) => {
  mouse("pointerup", element)
  mouse("mouseup", element)
  mouse("click", element)
}

// Under a modal listbox the page takes no press: each one lands on the
// root element, as a press on an empty part of the page does.
const nothing = () => document.documentElement

const settled = async () => {
  await nextFrame()
  await nextFrame()
}

const pointerover = (element, relatedTarget = null) =>
  element.dispatchEvent(new MouseEvent("pointerover", { bubbles: true, relatedTarget }))

const pointerout = (element, relatedTarget = null) =>
  element.dispatchEvent(new MouseEvent("pointerout", { bubbles: true, relatedTarget }))

const pointermove = (element) =>
  element.dispatchEvent(new MouseEvent("pointermove", { bubbles: true }))

// A pointer that moves onto an element, as a browser sends it: the event
// of entering it, then the movement itself. A list that opens under a
// pointer at rest is sent the first and never the second.
const moveOnto = (element, relatedTarget = null) => {
  pointerover(element, relatedTarget)
  pointermove(element)
}

const FRUITS = [
  ["apple", "Apple"],
  ["banana", "Banana"],
  ["blueberry", "Blueberry"],
  ["cherry", "Cherry"]
]

const markup = ({ value = "", open = false, disabledValues = [], loop = false, label = "", triggerAria = "",
                  modal = null } = {}) => {
  const selectedLabel = FRUITS.find(([v]) => v === value)?.[1]
  return `
    <button id="outside">outside</button>
    ${label}
    <div id="root" data-slot="select" data-component="select"
         data-controller="poetry--core--select"
         data-poetry--core--select-open-value="${open}"
         data-poetry--core--select-value-value="${value}"
         ${modal === null ? "" : `data-poetry--core--select-modal-value="${modal}"`}
         data-poetry--core--select-loop-value="${loop}">
      <select id="native" data-slot="select-native" aria-hidden="true" tabindex="-1" name="fruit"
              data-action="change->poetry--core--select#nativeChanged">
        <option value=""></option>
        ${FRUITS.map(([v, label]) => `<option value="${v}" ${v === value ? "selected" : ""}>${label}</option>`).join("")}
      </select>
      <button type="button" id="trigger" data-slot="select-trigger" role="combobox"
              aria-controls="content" aria-expanded="false" aria-autocomplete="none" ${triggerAria}
              ${value ? "" : "data-placeholder"}
              data-action="poetry--core--select#toggle keydown->poetry--core--select#triggerKeydown">
        <span id="display" data-slot="select-value" data-placeholder="Pick a fruit">${selectedLabel ?? "Pick a fruit"}</span>
      </button>
      <div id="content" data-slot="select-content" role="listbox" tabindex="-1"
           data-closed ${open ? "" : "hidden"}>
        <div id="scroll-up" data-slot="select-scroll-up-button" aria-hidden="true" hidden
             data-action="pointerenter->poetry--core--select#scrollHoldStart pointerleave->poetry--core--select#scrollHoldStop"></div>
        <div id="viewport" data-slot="select-viewport" role="listbox" aria-labelledby="trigger">
          ${FRUITS.map(([v, label]) => `
            <div id="item-${v}" data-slot="select-item" role="option" tabindex="-1"
                 data-poetry-collection-item data-value="${v}"
                 aria-selected="${v === value}" ${v === value ? "data-selected" : ""}
                 ${disabledValues.includes(v) ? "data-disabled aria-disabled=\"true\"" : ""}
                 data-action="click->poetry--core--select#commit">
              <span data-slot="select-item-indicator" aria-hidden="true"></span>
              <span data-slot="select-item-text">${label}</span>
            </div>`).join("")}
        </div>
        <div id="scroll-down" data-slot="select-scroll-down-button" aria-hidden="true" hidden></div>
      </div>
    </div>`
}

const controller = (application) =>
  application.getControllerForElementAndIdentifier(el("root"), "poetry--core--select")

const ariaSelected = () => FRUITS.map(([v]) => el(`item-${v}`).getAttribute("aria-selected"))

async function mount(options = {}) {
  document.body.innerHTML = markup(options)
  const application = Application.start()
  registerPoetryControllers(application)
  await nextFrame()
  return application
}

async function open() {
  el("trigger").focus() // browsers focus on mousedown; jsdom clicks don't
  click(el("trigger"))
  await flushMicrotasks()
  await nextFrame()
}

describe("poetry--core--select", () => {
  let application

  beforeEach(async () => {
    application = await mount({ value: "banana" })
    return async () => {
      document.body.replaceChildren()
      await nextFrame()
      application.stop()
    }
  })

  describe("open / close", () => {
    it("pointer open focuses the SELECTED option (the menu-family delta) and flips the aria/state pair", async () => {
      await open()

      expect(el("trigger").getAttribute("aria-expanded")).toBe("true")
      expect(el("trigger").hasAttribute("data-popup-open")).toBe(true)
      expect(el("content").hasAttribute("data-open")).toBe(true)
      expect(el("content").hidden).toBe(false)
      expect(el("content").getAttribute("data-open-reason")).toBe("trigger-press")
      expect(el("content").hasAttribute("data-open-seed")).toBe(false)
      expect(document.activeElement).toBe(el("item-banana"))
    })

    it("a REAL trigger press on an open select closes once and never re-opens (pointerdown, then click)", async () => {
      await open()

      // A real press reaches the dismissable layer as pointerdown FIRST (the
      // trigger sits outside the content) - without the trigger veto that
      // closes on pointerdown and the trailing click re-opens.
      el("trigger").dispatchEvent(new MouseEvent("pointerdown", { bubbles: true }))
      click(el("trigger"))
      await flushMicrotasks()
      await nextFrame()

      expect(el("content").hidden).toBe(true)
      expect(el("trigger").getAttribute("aria-expanded")).toBe("false")
    })

    it("all four trigger open keys focus the selected option; with no value, the first enabled", async () => {
      for (const key of ["Enter", " ", "ArrowDown", "ArrowUp"]) {
        press(el("trigger"), key)
        await flushMicrotasks()
        await nextFrame()

        expect(document.activeElement).toBe(el("item-banana"))
        expect(el("content").getAttribute("data-open-reason")).toBe("list-navigation")
        expect(el("content").getAttribute("data-open-seed")).toBe("selected")

        controller(application).close()
        await nextFrame()
      }

      application.stop()
      application = await mount()
      press(el("trigger"), "ArrowDown")
      await flushMicrotasks()
      await nextFrame()

      expect(document.activeElement).toBe(el("item-apple"))
      expect(el("content").getAttribute("data-open-reason")).toBe("list-navigation")
      expect(el("content").getAttribute("data-open-seed")).toBe("first")
    })

    it("Esc closes WITHOUT committing and returns focus to the trigger", async () => {
      await open()
      press(el("item-banana"), "ArrowDown") // highlight cherry... (blueberry)
      pressEscape()
      await nextFrame()

      expect(el("content").hidden).toBe(true)
      expect(el("trigger").getAttribute("aria-expanded")).toBe("false")
      expect(el("native").value).toBe("banana") // value untouched
      expect(ariaSelected()).toEqual(["false", "true", "false", "false"])
      expect(document.activeElement).toBe(el("trigger"))
    })

    it("Tab is INERT while open (focus stays in the listbox)", async () => {
      await open()

      const handled = press(el("item-banana"), "Tab")

      expect(handled).toBe(false) // preventDefault'ed
      expect(el("content").hasAttribute("data-open")).toBe(true)
    })
  })

  describe("the commit pipeline", () => {
    it("click commits: native FIRST with real change/input, aria-selected + data-selected together, display sync, close + focus return", async () => {
      await open()

      const order = []
      el("root").addEventListener("change", (event) => {
        if (event.target === el("native")) {
          order.push(["native-change", el("native").value, el("display").textContent])
        }
      })
      el("root").addEventListener("poetry:select:change", (event) => order.push(["change", event.detail]))

      click(el("item-cherry"))
      await nextFrame()

      // the native change fired BEFORE the display was written (native-first)
      expect(order[0]).toEqual(["native-change", "cherry", "Banana"])
      expect(order[1]).toEqual(["change", { value: "cherry", label: "Cherry", previous: "banana" }])

      expect(el("native").value).toBe("cherry")
      expect(ariaSelected()).toEqual(["false", "false", "false", "true"])
      expect(el("item-cherry").hasAttribute("data-selected")).toBe(true)
      expect(el("item-banana").hasAttribute("data-selected")).toBe(false)
      expect(el("display").textContent).toBe("Cherry")
      expect(el("trigger").hasAttribute("data-placeholder")).toBe(false)

      expect(el("content").hidden).toBe(true) // single-select always closes on commit
      expect(document.activeElement).toBe(el("trigger"))
    })

    it("Enter and Space commit the focused option", async () => {
      await open()
      press(el("item-banana"), "ArrowDown") // roving: focus blueberry
      expect(document.activeElement).toBe(el("item-blueberry"))

      press(el("item-blueberry"), "Enter")
      await nextFrame()

      expect(el("native").value).toBe("blueberry")
      expect(el("display").textContent).toBe("Blueberry")
      expect(el("content").hidden).toBe(true)
    })

    it("arrows move highlight ONLY - the value does not follow focus", async () => {
      await open()
      press(el("item-banana"), "ArrowDown")
      press(el("item-blueberry"), "ArrowDown")

      expect(document.activeElement).toBe(el("item-cherry"))
      expect(el("native").value).toBe("banana")
      expect(ariaSelected()).toEqual(["false", "true", "false", "false"])
    })

    it("the select event is cancelable: preventDefault keeps the listbox open and the value unchanged", async () => {
      await open()
      el("content").addEventListener("poetry:select:select", (event) => event.preventDefault(), { once: true })

      click(el("item-cherry"))
      await nextFrame()

      expect(el("content").hasAttribute("data-open")).toBe(true)
      expect(el("native").value).toBe("banana")

      click(el("item-cherry")) // un-vetoed: commits
      await nextFrame()
      expect(el("native").value).toBe("cherry")
    })

    it("committing the already-selected value closes without a change event", async () => {
      await open()

      const seen = []
      el("root").addEventListener("poetry:select:change", (event) => seen.push(event.detail))

      click(el("item-banana"))
      await nextFrame()

      expect(seen).toEqual([])
      expect(el("content").hidden).toBe(true)
    })

    it("disabled options cannot be committed and are skipped by arrows", async () => {
      application.stop()
      application = await mount({ value: "banana", disabledValues: ["blueberry"] })
      await open()

      click(el("item-blueberry"))
      expect(el("native").value).toBe("banana")
      expect(el("content").hasAttribute("data-open")).toBe(true)

      press(el("item-banana"), "ArrowDown")
      expect(document.activeElement).toBe(el("item-cherry")) // blueberry filtered
    })
  })

  describe("hover highlight (focus follows the pointer)", () => {
    it("a pointer moving onto an enabled option focuses it - the themes' focus: styling IS the hover highlight", async () => {
      await open()

      moveOnto(el("item-cherry"))

      expect(document.activeElement).toBe(el("item-cherry"))
    })

    it("a pointer moving onto a DISABLED option clears the highlight to the content instead", async () => {
      application.stop()
      application = await mount({ value: "banana", disabledValues: ["blueberry"] })
      await open()

      moveOnto(el("item-blueberry"))

      expect(document.activeElement).toBe(el("content"))
    })

    it("leaving an option for blank space hands focus back to the content (highlight clears)", async () => {
      await open()

      moveOnto(el("item-cherry"))
      pointerout(el("item-cherry"), el("viewport"))

      expect(document.activeElement).toBe(el("content"))
    })

    it("touch pointers never hover-highlight (tap semantics)", async () => {
      await open()
      const before = document.activeElement

      for (const type of ["pointerover", "pointermove", "pointerover"]) {
        const touch = new MouseEvent(type, { bubbles: true })
        Object.defineProperty(touch, "pointerType", { value: "touch" })
        el("item-cherry").dispatchEvent(touch)
      }

      expect(document.activeElement).toBe(before)
    })

    // A list that opens under a pointer that has not moved is sent the
    // events of a pointer entering the row there, and no movement.
    describe("under a pointer at rest", () => {
      it("a row that came under the pointer takes no highlight: the list opens on the chosen option", async () => {
        await open()

        pointerover(el("item-cherry"))

        expect(document.activeElement).toBe(el("item-banana"))
      })

      it("a disabled row that came under the pointer does not clear the highlight either", async () => {
        application.stop()
        application = await mount({ value: "banana", disabledValues: ["blueberry"] })
        await open()

        pointerover(el("item-blueberry"))

        expect(document.activeElement).toBe(el("item-banana"))
      })

      it("the first movement gives the highlight to the row the pointer stands on, and each row it enters after takes it", async () => {
        await open()
        pointerover(el("item-cherry"))

        pointermove(el("item-cherry"))
        expect(document.activeElement).toBe(el("item-cherry"))

        pointerover(el("item-apple"))
        expect(document.activeElement).toBe(el("item-apple"))
      })

      it("a movement over no row gives the highlight to none, and the next row entered takes it", async () => {
        await open()

        pointermove(el("viewport"))
        expect(document.activeElement).toBe(el("item-banana"))

        pointerover(el("item-cherry"))
        expect(document.activeElement).toBe(el("item-cherry"))
      })

      it("a row that left the pointer keeps the focus the keyboard gave it", async () => {
        await open()

        pointerout(el("item-banana"), el("viewport"))

        expect(document.activeElement).toBe(el("item-banana"))
      })

      it("a key puts the pointer at rest again: a row the keyboard scrolled under it takes no highlight", async () => {
        await open()
        moveOnto(el("item-apple"))
        expect(document.activeElement).toBe(el("item-apple"))

        press(el("item-apple"), "ArrowDown")
        expect(document.activeElement).toBe(el("item-banana"))

        // The list scrolled: another row stands under the pointer, which did not move.
        pointerout(el("item-apple"), el("item-cherry"))
        pointerover(el("item-cherry"))
        expect(document.activeElement).toBe(el("item-banana"))

        pointermove(el("item-cherry"))
        expect(document.activeElement).toBe(el("item-cherry"))
      })

      it("a typed letter puts the pointer at rest as an arrow does", async () => {
        await open()
        moveOnto(el("item-apple"))

        press(el("item-apple"), "c")
        expect(document.activeElement).toBe(el("item-cherry"))

        pointerover(el("item-blueberry"))
        expect(document.activeElement).toBe(el("item-cherry"))
      })

      it("each open starts with the pointer at rest again", async () => {
        await open()
        moveOnto(el("item-cherry"))
        expect(document.activeElement).toBe(el("item-cherry"))

        pressEscape()
        await nextFrame()
        await open()
        pointerover(el("item-apple"))

        expect(document.activeElement).toBe(el("item-banana"))
      })
    })
  })

  describe("typeahead", () => {
    it("OPEN typeahead moves focus only (never commits)", async () => {
      await open()

      press(el("item-banana"), "c")

      expect(document.activeElement).toBe(el("item-cherry"))
      expect(el("native").value).toBe("banana")
    })

    it("CLOSED-trigger typeahead COMMITS the match without opening (native select parity)", async () => {
      const natives = []
      el("root").addEventListener("change", (event) => {
        if (event.target === el("native")) natives.push(el("native").value)
      })

      press(el("trigger"), "c")

      expect(el("content").hidden).toBe(true) // never opened
      expect(el("native").value).toBe("cherry")
      expect(el("display").textContent).toBe("Cherry")
      expect(ariaSelected()).toEqual(["false", "false", "false", "true"])
      expect(natives).toEqual(["cherry"])
    })

    it("opening drops a closed-trigger search: the first Space commits (Base UI #5816)", async () => {
      el("trigger").focus()
      press(el("trigger"), "c") // commits cherry, the buffer stays live for a beat
      press(el("trigger"), "Enter")
      await flushMicrotasks()
      await nextFrame()
      expect(document.activeElement).toBe(el("item-cherry"))

      press(el("item-cherry"), "ArrowUp")
      press(el("item-blueberry"), " ")
      await nextFrame()

      expect(el("native").value).toBe("blueberry")
      expect(el("content").hidden).toBe(true)
    })

    it("Left/Right are no-ops in the flat listbox (no menu map leak)", async () => {
      await open()

      press(el("item-banana"), "ArrowRight")
      press(el("item-banana"), "ArrowLeft")

      expect(document.activeElement).toBe(el("item-banana"))
      expect(el("native").value).toBe("banana")
      expect(el("content").hasAttribute("data-open")).toBe(true)
    })
  })

  describe("the sync invariant's other write paths", () => {
    it("nativeChanged (autofill) adopts the native value into the UI without re-dispatching native events", async () => {
      const natives = []
      el("root").addEventListener("change", (event) => {
        if (event.target === el("native")) natives.push(el("native").value)
      })
      const changes = []
      el("root").addEventListener("poetry:select:change", (event) => changes.push(event.detail))

      el("native").value = "apple"
      el("native").dispatchEvent(new Event("change", { bubbles: true })) // the autofill write

      expect(natives).toEqual(["apple"]) // only the autofill's own event - no loop
      expect(changes).toEqual([{ value: "apple", label: "Apple", previous: "banana" }])
      expect(el("display").textContent).toBe("Apple")
      expect(ariaSelected()).toEqual(["true", "false", "false", "false"])
    })

    it("setValue runs the pipeline; clearing restores the placeholder + data-placeholder", async () => {
      controller(application).setValue("apple")
      expect(el("display").textContent).toBe("Apple")

      controller(application).setValue("")
      expect(el("display").textContent).toBe("Pick a fruit")
      expect(el("trigger").hasAttribute("data-placeholder")).toBe(true)
      expect(el("native").value).toBe("")
      expect(ariaSelected()).toEqual(["false", "false", "false", "false"])
    })
  })

  describe("scroll buttons", () => {
    const stubViewport = ({ scrollTop, clientHeight = 100, scrollHeight = 300 }) => {
      Object.defineProperty(el("viewport"), "scrollTop", { value: scrollTop, writable: true, configurable: true })
      Object.defineProperty(el("viewport"), "clientHeight", { value: clientHeight, configurable: true })
      Object.defineProperty(el("viewport"), "scrollHeight", { value: scrollHeight, configurable: true })
    }

    it("visibility syncs per scroll extremes", async () => {
      stubViewport({ scrollTop: 0 })
      controller(application).syncScrollButtons()
      expect(el("scroll-up").hidden).toBe(true)
      expect(el("scroll-down").hidden).toBe(false)

      stubViewport({ scrollTop: 100 })
      controller(application).syncScrollButtons()
      expect(el("scroll-up").hidden).toBe(false)
      expect(el("scroll-down").hidden).toBe(false)

      stubViewport({ scrollTop: 200 })
      controller(application).syncScrollButtons()
      expect(el("scroll-up").hidden).toBe(false)
      expect(el("scroll-down").hidden).toBe(true)
    })
  })

  describe("reconcile-on-connect", () => {
    it("server-rendered value: the display, aria, and native agree at connect (no events)", async () => {
      application.stop()

      const changes = []
      document.body.innerHTML = markup({ value: "cherry" })
      document.body.addEventListener("poetry:select:change", (event) => changes.push(event.detail))

      application = Application.start()
      registerPoetryControllers(application)
      await nextFrame()

      expect(changes).toEqual([])
      expect(el("display").textContent).toBe("Cherry")
      expect(el("native").value).toBe("cherry")
      expect(ariaSelected()).toEqual(["false", "false", "false", "true"])
    })

    it("with no Value given, the native select's value is adopted (serialization truth)", async () => {
      application.stop()
      document.body.innerHTML = markup()
      el("native").value = "blueberry"

      application = Application.start()
      registerPoetryControllers(application)
      await nextFrame()

      expect(controller(application).valueValue).toBe("blueberry")
      expect(el("display").textContent).toBe("Blueberry")
      expect(ariaSelected()).toEqual(["false", "false", "true", "false"])
    })

    it("a server-rendered OPEN select activates its layer stack on connect", async () => {
      application.stop()
      application = await mount({ value: "banana", open: true })

      expect(el("content").getAttribute("data-controller")).toContain("poetry--core--roving-focus")
      expect(controller(application).openValue).toBe(true)

      // and it still closes cleanly
      pressEscape()
      await nextFrame()
      expect(el("content").hidden).toBe(true)
    })
  })

  describe("portal-on-open", () => {
    it("open portals the content to body + flips popper to absolute; close restores both and focus returns", async () => {
      await open()

      expect(el("content").parentNode).toBe(document.body)
      expect(el("root").getAttribute("data-poetry--core--popper-strategy-value")).toBe("absolute")
      // the selected option holds REAL focus inside the portaled listbox
      expect(document.activeElement).toBe(el("item-banana"))

      pressEscape()
      await nextFrame()

      expect(el("content").hidden).toBe(true)
      expect(el("content").parentNode).toBe(el("root"))
      expect(el("root").getAttribute("data-poetry--core--popper-strategy-value")).toBe("fixed")
      expect(document.activeElement).toBe(el("trigger"))
    })

    it("an item press inside the PORTALED listbox still commits through the native-first pipeline", async () => {
      await open()
      expect(el("content").parentNode).toBe(document.body)

      click(el("item-cherry"))
      await nextFrame()

      expect(el("native").value).toBe("cherry")
      expect(el("content").hidden).toBe(true)
      expect(el("content").parentNode).toBe(el("root"))
    })

    it("a server-pinned open select portals one frame after connect (the popper cache order)", async () => {
      application.stop()
      application = await mount({ value: "banana", open: true })

      // (the deferral itself is a rAF - too fast to assert against
      // jsdom's 16ms rAF timer without flaking; the OUTCOME is the pin)
      await new Promise((resolve) => setTimeout(resolve, 40))

      expect(el("content").parentNode).toBe(document.body)
      expect(el("root").getAttribute("data-poetry--core--popper-strategy-value")).toBe("absolute")
    })

    it("disconnecting an open select never strands content at body (drop-never-strand)", async () => {
      await open()
      expect(el("content").parentNode).toBe(document.body)

      document.getElementById("root").remove()
      await nextFrame()

      expect(document.getElementById("content")).toBe(null)
    })
  })

  describe("the listbox's name (the select-only combobox pattern)", () => {
    it("names the listbox by the trigger's label[for], never by the trigger's text (the value)", async () => {
      application.stop()
      application = await mount({ value: "banana", label: '<label for="trigger">Fruit</label>' })

      const label = document.querySelector('label[for="trigger"]')

      expect(label.id).toBe("trigger-label")
      expect(el("viewport").getAttribute("aria-labelledby")).toBe("trigger-label")

      await open()

      expect(el("viewport").getAttribute("aria-labelledby")).toBe("trigger-label")
    })

    it("references a label's own id as it is", async () => {
      application.stop()
      application = await mount({ label: '<label id="fruit-label" for="trigger">Fruit</label>' })

      expect(el("viewport").getAttribute("aria-labelledby")).toBe("fruit-label")
    })

    it("names it again on open after a morph put the server's naming back", async () => {
      application.stop()
      application = await mount({ label: '<label for="trigger">Fruit</label>' })

      el("viewport").setAttribute("aria-labelledby", "trigger")
      document.querySelector('label[for="trigger"]').removeAttribute("id")

      await open()

      expect(el("viewport").getAttribute("aria-labelledby")).toBe("trigger-label")
    })

    it("leaves a trigger named by aria-label or aria-labelledby to the server's naming", async () => {
      application.stop()
      application = await mount({ label: '<label for="trigger">Fruit</label>', triggerAria: 'aria-label="Fruit"' })

      expect(el("viewport").getAttribute("aria-labelledby")).toBe("trigger")
      expect(document.querySelector('label[for="trigger"]').hasAttribute("id")).toBe(false)
    })

    it("never takes an id another element already holds", async () => {
      application.stop()
      application = await mount({ label: '<span id="trigger-label">taken</span><label for="trigger">Fruit</label>' })

      expect(document.querySelector('label[for="trigger"]').hasAttribute("id")).toBe(false)
      expect(el("viewport").getAttribute("aria-labelledby")).toBe("trigger")
    })
  })

  describe("the active option on open (the listbox pattern)", () => {
    it("a pointer open with no value makes the first enabled option the active one", async () => {
      application.stop()
      application = await mount({ disabledValues: ["apple"] })

      await open()

      expect(document.activeElement).toBe(el("item-banana"))
    })
  })

  // A press outside closes the listbox and then lands on the page. Left to
  // the browser, focus ended on the page body: under a modal listbox every
  // press lands on nothing, and it took focus from the trigger a moment
  // after the close had returned it there.
  describe("where focus is once a press outside is over", () => {
    const openWithKey = async () => {
      el("trigger").focus()
      press(el("trigger"), "ArrowDown")
      await flushMicrotasks()
      await nextFrame()
    }

    it.each([
      ["opened by a press", open],
      ["opened by a key", openWithKey]
    ])("modal, %s: a press on nothing focusable leaves focus on the trigger", async (_which, opening) => {
      await opening()
      expect(document.activeElement).toBe(el("item-banana"))

      await pressDown(nothing())
      release(nothing())
      await settled()

      expect(el("content").hasAttribute("data-closed")).toBe(true)
      expect(document.activeElement).toBe(el("trigger"))
      expect(el("native").value).toBe("banana")
    })

    it("focus is left alone while the button is down, and returns on the release", async () => {
      await open()

      await pressDown(nothing())
      await settled()
      expect(el("content").hasAttribute("data-closed")).toBe(true)
      expect(document.activeElement).toBe(document.body)

      release(nothing())
      await settled()
      expect(document.activeElement).toBe(el("trigger"))
    })

    it("not modal: a press on nothing focusable leaves focus on the trigger", async () => {
      application.stop()
      application = await mount({ value: "banana", modal: false })
      await open()

      await pressDown(nothing())
      release(nothing())
      await settled()

      expect(el("content").hasAttribute("data-closed")).toBe(true)
      expect(document.activeElement).toBe(el("trigger"))
    })

    it("not modal: a control the press landed on takes focus and keeps it", async () => {
      application.stop()
      application = await mount({ value: "banana", modal: false })
      await open()

      await pressDown(el("outside"))
      release(el("outside"))
      await settled()

      expect(el("content").hasAttribute("data-closed")).toBe(true)
      expect(document.activeElement).toBe(el("outside"))
    })

    it("a new press ends the watch: its release moves no focus", async () => {
      application.stop()
      application = await mount({ value: "banana", modal: false })
      await open()

      await pressDown(nothing()) // never released where the page could see it
      await pressDown(nothing())
      release(nothing())
      await settled()

      expect(document.activeElement).toBe(document.body)
    })

    it("Escape is followed by nothing: a later release moves no focus", async () => {
      await open()

      pressEscape()
      await settled()
      expect(document.activeElement).toBe(el("trigger"))

      el("trigger").blur()
      release(nothing())
      await settled()

      expect(document.activeElement).toBe(document.body)
    })

    it("a pick is followed by nothing: a later release moves no focus", async () => {
      await open()

      click(el("item-cherry"))
      await settled()
      expect(document.activeElement).toBe(el("trigger"))

      el("trigger").blur()
      release(nothing())
      await settled()

      expect(document.activeElement).toBe(document.body)
    })
  })
})

// A select that takes several values (the multiple Value): the value is a
// list, a press toggles an option and the listbox stays open, the trigger
// shows the chosen labels in the list's order, and the native select is one
// that takes several. Each test mounts once, and anything an action throws
// fails it: Stimulus hands an action's exception to the application, so a
// test of "nothing changed" would pass on a throw.
const ANIMALS = [
  ["cat", "Cat"],
  ["dog", "Dog"],
  ["kangaroo", "Kangaroo"],
  ["panda", "Panda"]
]

const severalMarkup = ({ values = [], declared = values, open = false, disabledValues = [], separator = ", " } = {}) => {
  const labels = values.map((value) => ANIMALS.find(([v]) => v === value)[1])
  return `
    <button id="outside">outside</button>
    <div id="root" data-slot="select" data-component="select"
         data-controller="poetry--core--select"
         data-poetry--core--select-open-value="${open}"
         data-poetry--core--select-value-value='${declared === null ? "" : JSON.stringify(declared)}'
         data-poetry--core--select-multiple-value="true">
      <select id="native" data-slot="select-native" aria-hidden="true" tabindex="-1" name="pets[]" multiple
              data-action="change->poetry--core--select#nativeChanged">
        ${ANIMALS.map(([v, label]) => `<option value="${v}" ${values.includes(v) ? "selected" : ""}>${label}</option>`).join("")}
      </select>
      <button type="button" id="trigger" data-slot="select-trigger" role="combobox"
              aria-controls="content" aria-expanded="false" aria-autocomplete="none"
              ${labels.length > 0 ? "" : "data-placeholder"}
              data-action="poetry--core--select#toggle keydown->poetry--core--select#triggerKeydown">
        <span id="display" data-slot="select-value" data-placeholder="Select animals"
              ${separator === null ? "" : `data-separator="${separator}"`}>${labels.length > 0 ? labels.join(separator ?? ", ") : "Select animals"}</span>
      </button>
      <div id="content" data-slot="select-content" tabindex="-1" data-closed ${open ? "" : "hidden"}>
        <div id="viewport" data-slot="select-viewport" role="listbox" aria-labelledby="trigger"
             aria-multiselectable="true">
          ${ANIMALS.map(([v, label]) => `
            <div id="item-${v}" data-slot="select-item" role="option" tabindex="-1"
                 data-poetry-collection-item data-value="${v}"
                 aria-selected="${values.includes(v)}" ${values.includes(v) ? "data-selected" : ""}
                 ${disabledValues.includes(v) ? "data-disabled aria-disabled=\"true\"" : ""}
                 data-action="click->poetry--core--select#commit">
              <span data-slot="select-item-indicator" aria-hidden="true"></span>
              <span data-slot="select-item-text">${label}</span>
            </div>`).join("")}
        </div>
      </div>
    </div>`
}

const nativeValues = () => Array.from(el("native").options).filter((option) => option.selected).map((option) => option.value)

const chosen = () => ANIMALS.map(([v]) => v).filter((v) => {
  const item = el(`item-${v}`)
  const selected = item.getAttribute("aria-selected") === "true"

  expect(item.hasAttribute("data-selected"), `${v}: aria-selected and data-selected say the same`).toBe(selected)

  return selected
})

describe("poetry--core--select with several values", () => {
  let application
  let raised

  async function start(options = {}) {
    document.body.innerHTML = severalMarkup(options)
    application = Application.start()
    application.handleError = (error) => raised.push(error)
    registerPoetryControllers(application)
    await nextFrame()
  }

  // What the page heard: the native select's own events and the select's
  // change, in the order they came, each with what the trigger showed then.
  function listen() {
    const heard = []

    el("root").addEventListener("input", (event) => {
      if (event.target === el("native")) heard.push(["native-input", nativeValues(), el("display").textContent])
    })
    el("root").addEventListener("change", (event) => {
      if (event.target === el("native")) heard.push(["native-change", nativeValues(), el("display").textContent])
    })
    el("root").addEventListener("poetry:select:change", (event) => heard.push(["change", event.detail]))

    return heard
  }

  beforeEach(() => {
    raised = []

    return async () => {
      expect(raised, "no action threw").toEqual([])
      document.body.replaceChildren()
      await nextFrame()
      application.stop()
    }
  })

  describe("at connect", () => {
    it("the server's list stands as it was rendered, and nothing is announced", async () => {
      const heard = []
      const hear = (event) => heard.push(event.type)

      for (const type of ["poetry:select:change", "change", "input"]) document.body.addEventListener(type, hear)
      await start({ values: ["dog", "cat"] })
      for (const type of ["poetry:select:change", "change", "input"]) document.body.removeEventListener(type, hear)

      expect(heard).toEqual([])
      expect(el("display").textContent).toBe("Dog, Cat")
      expect(el("trigger").hasAttribute("data-placeholder")).toBe(false)
      expect(nativeValues()).toEqual(["cat", "dog"])
      expect(chosen()).toEqual(["cat", "dog"])
      expect(controller(application).valueValue).toBe('["dog","cat"]')
    })

    it("an empty list shows the placeholder and chooses nothing", async () => {
      await start()

      expect(el("display").textContent).toBe("Select animals")
      expect(el("trigger").hasAttribute("data-placeholder")).toBe(true)
      expect(nativeValues()).toEqual([])
      expect(chosen()).toEqual([])
      expect(controller(application).valueValue).toBe("[]")
    })

    it("the markup is brought to the list the Value names: its order in the trigger, and options chosen by it", async () => {
      await start({ values: ["cat"], declared: ["kangaroo", "cat"] })

      expect(el("display").textContent).toBe("Kangaroo, Cat")
      expect(nativeValues()).toEqual(["cat", "kangaroo"])
      expect(chosen()).toEqual(["cat", "kangaroo"])
    })

    it("a value no option carries, and a repeat, are dropped from the list", async () => {
      await start({ values: ["cat"], declared: ["emu", "cat", "cat"] })

      expect(controller(application).valueValue).toBe('["cat"]')
      expect(el("display").textContent).toBe("Cat")
      expect(nativeValues()).toEqual(["cat"])
    })

    it("with no Value given, the native select's chosen options are the list", async () => {
      await start({ values: ["dog", "panda"], declared: null })

      expect(controller(application).valueValue).toBe('["dog","panda"]')
      expect(el("display").textContent).toBe("Dog, Panda")
      expect(chosen()).toEqual(["dog", "panda"])
    })

    it("a Value that names no option gives way to the native select's too", async () => {
      await start({ values: ["dog"], declared: ["emu"] })

      expect(controller(application).valueValue).toBe('["dog"]')
      expect(el("display").textContent).toBe("Dog")
    })

    it("a bare value in the Value is a list of one", async () => {
      document.body.innerHTML = severalMarkup().replace("value-value='[]'", 'value-value="kangaroo"')
      application = Application.start()
      application.handleError = (error) => raised.push(error)
      registerPoetryControllers(application)
      await nextFrame()

      expect(controller(application).valueValue).toBe('["kangaroo"]')
      expect(el("display").textContent).toBe("Kangaroo")
      expect(nativeValues()).toEqual(["kangaroo"])
    })
  })

  describe("a press on an option", () => {
    it("adds it to the list and leaves the listbox open: native first, then the options, the trigger and the event", async () => {
      await start({ values: ["dog"] })
      await open()

      const heard = listen()

      click(el("item-cat"))
      await nextFrame()

      expect(heard).toEqual([
        ["native-input", ["cat", "dog"], "Dog"],
        ["native-change", ["cat", "dog"], "Dog"],
        ["change", { value: ["dog", "cat"], label: ["Dog", "Cat"], previous: ["dog"] }]
      ])
      expect(nativeValues()).toEqual(["cat", "dog"])
      expect(chosen()).toEqual(["cat", "dog"])
      expect(el("display").textContent).toBe("Dog, Cat")
      expect(controller(application).valueValue).toBe('["dog","cat"]')

      expect(el("content").hasAttribute("data-open")).toBe(true)
      expect(el("content").hidden).toBe(false)
      expect(el("trigger").getAttribute("aria-expanded")).toBe("true")
      expect(controller(application).openValue).toBe(true)
    })

    it("takes a chosen option out, and the last one out brings the placeholder back", async () => {
      await start({ values: ["dog", "cat"] })
      await open()

      const heard = listen()

      click(el("item-dog"))
      await nextFrame()

      expect(el("display").textContent).toBe("Cat")
      expect(chosen()).toEqual(["cat"])
      expect(nativeValues()).toEqual(["cat"])
      expect(el("trigger").hasAttribute("data-placeholder")).toBe(false)

      click(el("item-cat"))
      await nextFrame()

      expect(el("display").textContent).toBe("Select animals")
      expect(el("trigger").hasAttribute("data-placeholder")).toBe(true)
      expect(chosen()).toEqual([])
      expect(nativeValues()).toEqual([])
      expect(controller(application).valueValue).toBe("[]")
      expect(heard.filter(([kind]) => kind === "change").map(([, detail]) => detail)).toEqual([
        { value: ["cat"], label: ["Cat"], previous: ["dog", "cat"] },
        { value: [], label: [], previous: ["cat"] }
      ])
      expect(el("content").hasAttribute("data-open")).toBe(true)
    })

    it("toggles once: the option's own action and the list's listener are one press", async () => {
      await start({ values: ["dog"] })

      const heard = listen()

      // Closed, the list is still in the select, where the option's action
      // and the content's listener both hear the click.
      click(el("item-cat"))
      await nextFrame()

      expect(heard.filter(([kind]) => kind === "change")).toHaveLength(1)
      expect(chosen()).toEqual(["cat", "dog"])
    })

    it("shows the labels in the order they were chosen, whatever the options' order", async () => {
      await start()
      await open()

      click(el("item-kangaroo"))
      click(el("item-cat"))
      click(el("item-dog"))
      await nextFrame()

      expect(el("display").textContent).toBe("Kangaroo, Cat, Dog")
      expect(nativeValues()).toEqual(["cat", "dog", "kangaroo"])
    })

    it("joins with the separator the value display carries, and with a comma when it carries none", async () => {
      await start({ values: ["dog"], separator: " + " })
      await open()
      click(el("item-cat"))

      expect(el("display").textContent).toBe("Dog + Cat")

      el("display").removeAttribute("data-separator")
      click(el("item-panda"))

      expect(el("display").textContent).toBe("Dog, Cat, Panda")
    })

    it("reads an option's label from its text value when it has one", async () => {
      await start()
      el("item-cat").dataset.textValue = "Felis catus"
      await open()

      const heard = listen()

      click(el("item-cat"))

      expect(el("display").textContent).toBe("Felis catus")
      expect(heard.at(-1)).toEqual(["change", { value: ["cat"], label: ["Felis catus"], previous: [] }])
    })

    it("does nothing on a disabled option", async () => {
      await start({ values: ["dog"], disabledValues: ["cat"] })
      await open()

      const heard = listen()

      click(el("item-cat"))
      press(el("item-cat"), "Enter")
      await nextFrame()

      expect(heard).toEqual([])
      expect(chosen()).toEqual(["dog"])
      expect(el("content").hasAttribute("data-open")).toBe(true)
    })

    it("can be refused: a prevented select event leaves the list and the listbox as they were", async () => {
      await start({ values: ["dog"] })
      await open()

      const asked = []

      el("content").addEventListener("poetry:select:select", (event) => {
        asked.push([event.detail.value, event.detail.label, event.detail.item])
        event.preventDefault()
      }, { once: true })

      click(el("item-cat"))
      await nextFrame()

      expect(asked).toEqual([["cat", "Cat", el("item-cat")]])
      expect(chosen()).toEqual(["dog"])
      expect(el("content").hasAttribute("data-open")).toBe(true)

      click(el("item-cat"))

      expect(chosen()).toEqual(["cat", "dog"])
    })

    it("still toggles in the list once it has moved to the body", async () => {
      await start({ values: ["dog"] })
      await open()
      expect(el("content").parentNode).toBe(document.body)

      click(el("item-kangaroo"))
      await nextFrame()

      expect(chosen()).toEqual(["dog", "kangaroo"])
      expect(el("content").parentNode).toBe(document.body)
    })
  })

  describe("the keyboard", () => {
    it("Enter and Space toggle the option under focus and leave the listbox open, focus where it was", async () => {
      await start({ values: ["dog"] })
      await open()
      expect(document.activeElement).toBe(el("item-dog"))

      press(el("item-dog"), "ArrowDown")
      expect(document.activeElement).toBe(el("item-kangaroo"))

      const entered = press(el("item-kangaroo"), "Enter")
      await nextFrame()

      expect(entered).toBe(false)
      expect(chosen()).toEqual(["dog", "kangaroo"])
      expect(el("content").hasAttribute("data-open")).toBe(true)
      expect(document.activeElement).toBe(el("item-kangaroo"))

      const spaced = press(el("item-kangaroo"), " ")
      await nextFrame()

      expect(spaced).toBe(false)
      expect(chosen()).toEqual(["dog"])
      expect(el("display").textContent).toBe("Dog")
      expect(el("content").hasAttribute("data-open")).toBe(true)
      expect(document.activeElement).toBe(el("item-kangaroo"))
    })

    it("arrows and typed letters move focus and choose nothing", async () => {
      await start({ values: ["dog"] })
      await open()

      const heard = listen()

      press(el("item-dog"), "ArrowDown")
      press(el("item-kangaroo"), "p")

      expect(document.activeElement).toBe(el("item-panda"))
      expect(heard).toEqual([])
      expect(chosen()).toEqual(["dog"])
    })

    it("Escape closes with the list as it stands and returns focus to the trigger", async () => {
      await start({ values: ["dog"] })
      await open()
      click(el("item-cat"))

      pressEscape()
      await nextFrame()

      expect(el("content").hidden).toBe(true)
      expect(el("trigger").getAttribute("aria-expanded")).toBe("false")
      expect(document.activeElement).toBe(el("trigger"))
      expect(chosen()).toEqual(["cat", "dog"])
      expect(el("display").textContent).toBe("Dog, Cat")
    })

    it("the trigger closes it too", async () => {
      await start({ values: ["dog"] })
      await open()
      click(el("item-cat"))

      el("trigger").dispatchEvent(new MouseEvent("pointerdown", { bubbles: true }))
      click(el("trigger"))
      await flushMicrotasks()
      await nextFrame()

      expect(el("content").hidden).toBe(true)
      expect(chosen()).toEqual(["cat", "dog"])
    })

    it("Tab stays inert while it is open", async () => {
      await start({ values: ["dog"] })
      await open()

      expect(press(el("item-dog"), "Tab")).toBe(false)
      expect(el("content").hasAttribute("data-open")).toBe(true)
    })

    it("opens on the first chosen option in the options' order, and on the first enabled one when none is chosen", async () => {
      await start({ values: ["kangaroo", "dog"] })
      await open()

      expect(document.activeElement).toBe(el("item-dog"))
    })

    it("opens on the first enabled option when the list is empty, by pointer and by key", async () => {
      await start({ disabledValues: ["cat"] })
      press(el("trigger"), "ArrowDown")
      await flushMicrotasks()
      await nextFrame()

      expect(document.activeElement).toBe(el("item-dog"))
      expect(el("content").getAttribute("data-open-seed")).toBe("first")
    })

    it("opens by key on a chosen option, seeded as selected", async () => {
      await start({ values: ["kangaroo"] })
      press(el("trigger"), "Enter")
      await flushMicrotasks()
      await nextFrame()

      expect(document.activeElement).toBe(el("item-kangaroo"))
      expect(el("content").getAttribute("data-open-seed")).toBe("selected")
    })

    it("a letter typed on the closed trigger does nothing, and is left to the page", async () => {
      await start({ values: ["dog"] })

      const heard = listen()
      const typed = press(el("trigger"), "c")

      await nextFrame()

      expect(typed).toBe(true)
      expect(heard).toEqual([])
      expect(chosen()).toEqual(["dog"])
      expect(el("display").textContent).toBe("Dog")
      expect(el("content").hidden).toBe(true)
    })
  })

  describe("the list from outside", () => {
    it("setValue takes a whole list, in its order, and says so once", async () => {
      await start({ values: ["dog"] })

      const heard = listen()

      controller(application).setValue(["panda", "cat"])

      expect(heard).toEqual([
        ["native-input", ["cat", "panda"], "Dog"],
        ["native-change", ["cat", "panda"], "Dog"],
        ["change", { value: ["panda", "cat"], label: ["Panda", "Cat"], previous: ["dog"] }]
      ])
      expect(el("display").textContent).toBe("Panda, Cat")
      expect(chosen()).toEqual(["cat", "panda"])

      controller(application).setValue(["panda", "cat"])

      expect(heard).toHaveLength(3)
    })

    it("setValue takes a reorder as a change, since the trigger shows the order", async () => {
      await start({ values: ["dog", "cat"] })

      const heard = listen()

      controller(application).setValue(["cat", "dog"])

      expect(el("display").textContent).toBe("Cat, Dog")
      expect(heard.at(-1)).toEqual(["change", { value: ["cat", "dog"], label: ["Cat", "Dog"], previous: ["dog", "cat"] }])
    })

    it("setValue drops repeats and values no option carries, reads one value as a list of one, and clears on an empty list or nothing", async () => {
      await start({ values: ["dog"] })
      const select = controller(application)

      select.setValue(["cat", "emu", "cat", 7])
      expect(select.valueValue).toBe('["cat"]')

      select.setValue("kangaroo")
      expect(select.valueValue).toBe('["kangaroo"]')
      expect(el("display").textContent).toBe("Kangaroo")

      select.setValue('["dog","panda"]')
      expect(nativeValues()).toEqual(["dog", "panda"])

      select.setValue([])
      expect(select.valueValue).toBe("[]")
      expect(el("display").textContent).toBe("Select animals")
      expect(el("trigger").hasAttribute("data-placeholder")).toBe(true)

      select.setValue(["dog"])
      select.setValue(null)
      expect(nativeValues()).toEqual([])

      select.setValue(["dog"])
      select.setValue("")
      expect(chosen()).toEqual([])
    })

    it("reads a number in a list as the text an option carries, from setValue and from the Value", async () => {
      await start({ values: ["dog"] })
      el("item-panda").dataset.value = "7"
      el("native").options[3].value = "7"

      controller(application).setValue([7, "dog"])

      expect(controller(application).valueValue).toBe('["7","dog"]')
      expect(el("display").textContent).toBe("Panda, Dog")
      expect(chosen()).toEqual(["dog", "panda"])

      el("root").setAttribute("data-poetry--core--select-value-value", "[7]")
      await nextFrame()

      expect(el("display").textContent).toBe("Panda")
      expect(nativeValues()).toEqual(["7"])

      el("root").setAttribute("data-poetry--core--select-value-value", "7")
      await nextFrame()
      controller(application).setValue(["dog"])
      controller(application).setValue("7")

      expect(el("display").textContent).toBe("Panda")
    })

    it("a list written to the Value is applied, and the select's own writing of it is not answered", async () => {
      await start({ values: ["dog"] })

      const heard = listen()

      el("root").setAttribute("data-poetry--core--select-value-value", '["cat","kangaroo"]')
      await nextFrame()

      expect(el("display").textContent).toBe("Cat, Kangaroo")
      expect(chosen()).toEqual(["cat", "kangaroo"])
      expect(heard.filter(([kind]) => kind === "change")).toHaveLength(1)

      click(el("item-dog"))
      await nextFrame()

      expect(heard.filter(([kind]) => kind === "change")).toHaveLength(2)
    })

    it("a change on the native select is adopted, in its options' order, without writing the native select again", async () => {
      await start({ values: ["dog"] })

      const heard = listen()

      el("native").options[3].selected = true
      el("native").options[0].selected = true
      el("native").dispatchEvent(new Event("change", { bubbles: true }))

      // The select hears the native select's change on the native select
      // itself, before a listener further up; that change is the only one.
      expect(heard).toEqual([
        ["change", { value: ["cat", "dog", "panda"], label: ["Cat", "Dog", "Panda"], previous: ["dog"] }],
        ["native-change", ["cat", "dog", "panda"], "Cat, Dog, Panda"]
      ])
      expect(el("display").textContent).toBe("Cat, Dog, Panda")
      expect(chosen()).toEqual(["cat", "dog", "panda"])
    })

    it("the select's own change on the native select does not come back as a reorder", async () => {
      await start({ values: ["kangaroo"] })
      await open()

      const heard = listen()

      click(el("item-cat"))
      await nextFrame()

      expect(el("display").textContent).toBe("Kangaroo, Cat")
      expect(controller(application).valueValue).toBe('["kangaroo","cat"]')
      expect(heard.filter(([kind]) => kind === "change")).toHaveLength(1)
    })

    it("a native change that leaves the same options chosen changes nothing, and one with fewer is taken", async () => {
      await start({ values: ["kangaroo", "cat"] })

      const heard = listen()

      el("native").dispatchEvent(new Event("change", { bubbles: true }))

      expect(heard).toEqual([["native-change", ["cat", "kangaroo"], "Kangaroo, Cat"]])
      expect(el("display").textContent).toBe("Kangaroo, Cat")

      el("native").options[0].selected = false
      el("native").options[1].selected = true
      el("native").dispatchEvent(new Event("change", { bubbles: true }))

      expect(el("display").textContent).toBe("Dog, Kangaroo")

      el("native").options[1].selected = false
      el("native").dispatchEvent(new Event("change", { bubbles: true }))

      expect(el("display").textContent).toBe("Kangaroo")
      expect(chosen()).toEqual(["kangaroo"])
    })
  })

  describe("a press outside", () => {
    it("closes the list with what was chosen and leaves focus on the trigger", async () => {
      await start({ values: ["dog"] })
      await open()
      click(el("item-cat"))

      await pressDown(nothing())
      release(nothing())
      await settled()

      expect(el("content").hasAttribute("data-closed")).toBe(true)
      expect(document.activeElement).toBe(el("trigger"))
      expect(chosen()).toEqual(["cat", "dog"])
    })
  })

  describe("rendered open", () => {
    it("a select the server rendered open takes its layers and toggles as any other", async () => {
      await start({ values: ["dog"], open: true })

      expect(el("content").getAttribute("data-controller")).toContain("poetry--core--roving-focus")

      click(el("item-cat"))
      await nextFrame()

      expect(chosen()).toEqual(["cat", "dog"])
      expect(controller(application).openValue).toBe(true)
    })
  })
})

// A morph writes the server's choice over the person's in the native
// select and on the root; what is shown, marked and posted must be one
// choice, and restoring it is nobody's change.
describe("poetry--core--select under a morph and a form reset", () => {
  const HEARD = ["input", "change", "poetry:select:change"]
  let application
  let heard
  const hear = (event) => heard.push(event.type)

  const start = async (html) => {
    document.body.innerHTML = `<div id="host"><form id="form">${html}</form></div>`
    application = Application.start()
    registerPoetryControllers(application)
    await nextFrame()
  }
  const morph = (html) => morphChildren(el("host"), `<form id="form">${html}</form>`)
  const reset = async () => {
    el("form").reset()
    await new Promise((resolve) => requestAnimationFrame(resolve))
  }
  const held = () => el("root").getAttribute("data-poetry--core--select-value-value")
  const marked = () => [...document.querySelectorAll("[data-slot=select-item]")]
    .filter((item) => item.hasAttribute("data-selected") && item.getAttribute("aria-selected") === "true")
    .map((item) => item.dataset.value)
  const posted = () => [...el("native").selectedOptions].map((option) => option.value).filter(Boolean)

  beforeEach(() => {
    heard = []
    for (const type of HEARD) document.addEventListener(type, hear)
    return async () => {
      for (const type of HEARD) document.removeEventListener(type, hear)
      document.body.replaceChildren()
      await nextFrame()
      application.stop()
    }
  })

  it("one value: the person's stays whatever the server renders, and a reset gives the server's last", async () => {
    await start(markup({ value: "apple" }))
    controllerOf().setValue("banana")
    await nextFrame()
    heard = []

    for (const served of ["apple", "cherry"]) {
      await morph(markup({ value: served }))
      expect([el("display").textContent, held(), marked(), posted()]).toEqual(["Banana", "banana", ["banana"], ["banana"]])
    }
    await reset()
    expect([el("display").textContent, held(), marked(), posted()]).toEqual(["Cherry", "cherry", ["cherry"], ["cherry"]])
    expect(heard).toEqual([])
  })

  it("one value: the server's lands when untouched, changed back or agreed with, and sends nothing", async () => {
    await start(markup({ value: "apple" }))
    await morph(markup({ value: "cherry" }))
    expect([el("display").textContent, marked(), posted()]).toEqual(["Cherry", ["cherry"], ["cherry"]])
    expect(heard).toEqual([])

    controllerOf().setValue("banana")
    controllerOf().setValue("cherry")
    await morph(markup({ value: "apple" }))
    expect(marked()).toEqual(["apple"])

    controllerOf().setValue("banana")
    await morph(markup({ value: "banana" }))
    await morph(markup({ value: "cherry" }))
    expect([el("display").textContent, marked(), posted()]).toEqual(["Cherry", ["cherry"], ["cherry"]])
  })

  it("one value: a choice the new render does not offer gives way to the server's", async () => {
    await start(markup({ value: "apple" }))
    controllerOf().setValue("banana")
    await nextFrame()
    await morph(markup({ value: "cherry" }).replaceAll('value="banana"', 'value="gone"'))
    expect([el("display").textContent, marked(), posted()]).toEqual(["Cherry", ["cherry"], ["cherry"]])
  })

  it("several values: each is the person's or the server's on its own", async () => {
    await start(severalMarkup({ values: ["cat"] }))
    controllerOf().setValue(["cat", "dog"])
    await nextFrame()
    heard = []

    await morph(severalMarkup({ values: ["cat"] }))
    expect([marked().sort(), posted().sort()]).toEqual([["cat", "dog"], ["cat", "dog"]])
    expect(JSON.parse(held())).toEqual(["cat", "dog"])

    // The server takes the first out and puts a third in.
    await morph(severalMarkup({ values: ["panda"] }))
    expect([marked().sort(), posted().sort(), JSON.parse(held()).sort()]).toEqual(Array(3).fill(["dog", "panda"].sort()))

    await reset()
    expect([marked(), posted(), JSON.parse(held())]).toEqual(Array(3).fill(["panda"]))
    expect(heard).toEqual([])
  })

  const controllerOf = () => application.getControllerForElementAndIdentifier(el("root"), "poetry--core--select")
})
