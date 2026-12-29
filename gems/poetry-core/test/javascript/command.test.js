import { beforeEach, describe, expect, it } from "vitest"
import { Application } from "@hotwired/stimulus"
import { registerPoetryControllers } from "@poetry/controllers"
import { morphChildren } from "./support/morph.js"

// poetry--core--command JS-unit: the
// activedescendant palette engine. The filter pass is HIDE-ONLY (childNodes
// order asserted before/after - DOM order is the ranking authority), the
// highlight is the data-highlighted + aria-activedescendant twin-write with
// real focus pinned to the input, activation is a cancelable event and
// nothing more (engine purity - Combobox's build dependency), and the three
// deliberate deltas from the usual palette convention are pinned: Home/End
// move the CARET, Space types, and aria-selected is NEVER written by this
// controller.

const nextFrame = () => new Promise((resolve) => setTimeout(resolve, 0))
const wait = (ms) => new Promise((resolve) => setTimeout(resolve, ms))
const el = (id) => document.getElementById(id)

const press = (element, key, options = {}) => {
  const event = new KeyboardEvent("keydown", { key, bubbles: true, cancelable: true, ...options })
  element.dispatchEvent(event)
  return event
}

const type = (query) => {
  el("input").value = query
  el("input").dispatchEvent(new Event("input", { bubbles: true }))
}

const pointermove = (element) =>
  element.dispatchEvent(new Event("pointermove", { bubbles: true }))

// The demo item set: two groups + a separator; Calendar carries
// keywords, Calculator can be disabled per test.
const GROUPS = [
  ["suggestions", "Suggestions", [
    ["calendar", "Calendar", { keywords: "schedule dates" }],
    ["search-emoji", "Search Emoji", {}],
    ["calculator", "Calculator", {}]
  ]],
  ["settings", "Settings", [
    ["profile", "Profile", {}],
    ["billing", "Billing", {}],
    ["settings", "Settings", {}]
  ]]
]

const itemHtml = ([value, label, options], { disabledValues, highlightedValue, hover }) => `
  <div id="item-${value}" data-slot="command-item" role="option"
       data-poetry-collection-item data-value="${value}"
       ${options.keywords ? `data-keywords="${options.keywords}"` : ""}
       ${options.filterValue ? `data-filter-value="${options.filterValue}"` : ""}
       ${options.alwaysRender ? "data-always-render" : ""}
       ${disabledValues.includes(value) ? 'data-disabled aria-disabled="true"' : ""}
       ${highlightedValue === value ? "data-highlighted" : ""}
       data-action="click->poetry--core--command#activate${hover ? " pointermove->poetry--core--command#pointerHighlight" : ""}">
    <span data-slot="command-item-text">${label}</span>
  </div>`

const markup = ({ filter = true, loop = false, disabledValues = [], highlightedValue = null, extraItems = "", clear = false, query = "", disabled = false, autoHighlight = null, hover = true } = {}) => `
  <div id="root" data-slot="command" data-component="command"
       data-controller="poetry--core--command"
       data-poetry--core--command-filter-value="${filter}"
       data-poetry--core--command-loop-value="${loop}"
       ${autoHighlight ? `data-poetry--core--command-auto-highlight-value="${autoHighlight}"` : ""}>
    <div data-slot="command-input-wrapper">
      <input id="input" data-slot="command-input" type="text" role="combobox"
             aria-expanded="true" aria-controls="list" aria-autocomplete="list"
             autocomplete="off" autocorrect="off" spellcheck="false"
             value="${query}" ${disabled ? "disabled" : ""}
             data-action="input->poetry--core--command#filterInput keydown->poetry--core--command#keydown">
      ${clear ? `<button id="clear" type="button" data-slot="command-clear" tabindex="-1" aria-label="Clear search"
                         aria-controls="input" hidden
                         data-action="pointerdown->poetry--core--command#holdFocus click->poetry--core--command#clear">x</button>` : ""}
    </div>
    <div id="list" data-slot="command-list" role="listbox" tabindex="-1" aria-label="Commands">
      <div id="empty" data-slot="command-empty" role="option" aria-disabled="true" hidden>No results found.</div>
      ${GROUPS.map(([slug, heading, items]) => `
        <div id="group-${slug}" data-slot="command-group" role="group" aria-labelledby="heading-${slug}">
          <div id="heading-${slug}" data-slot="command-group-heading">${heading}</div>
          ${items.map((item) => itemHtml(item, { disabledValues, highlightedValue, hover })).join("")}
        </div>`).join(`
        <div id="separator" data-slot="command-separator" role="separator"></div>`)}
      ${extraItems}
    </div>
    <span id="status" data-slot="command-status" role="status" aria-live="polite"
          data-zero="0 results" data-one="1 result" data-other="%{count} results"></span>
  </div>`

const ALL_VALUES = GROUPS.flatMap(([, , items]) => items.map(([value]) => value))
const visibleValues = () =>
  ALL_VALUES.filter((value) => !el(`item-${value}`).closest("[hidden]"))
const highlightedId = () => document.querySelector("[data-highlighted]")?.id ?? null
const activedescendant = () => el("input").getAttribute("aria-activedescendant")
// Every option wearing the mark, shown or not: there is never more than one.
const markedIds = () => Array.from(document.querySelectorAll("[data-highlighted]")).map((item) => item.id)
// What a person sees highlighted: the marked option, unless the filter hid it.
const shownHighlightId = () => document.querySelector("[data-highlighted]:not([hidden])")?.id ?? null
const heard = (name, read = (event) => event.detail.value) => {
  const events = []
  el("root").addEventListener(name, (event) => events.push(read(event)))
  return events
}
// An action that throws is caught by Stimulus and only logged, so a test
// of "nothing happened" also asks that nothing was raised.
const raisedIn = (application) => {
  const raised = []
  application.handleError = (error) => raised.push(error)
  return raised
}
const click = (element) => element.dispatchEvent(new MouseEvent("click", { bubbles: true, cancelable: true }))

async function mount(options = {}) {
  document.body.innerHTML = markup(options)
  const application = Application.start()
  registerPoetryControllers(application)
  await nextFrame()
  return application
}

describe("poetry--core--command", () => {
  let application

  beforeEach(async () => {
    application = await mount()
    return async () => {
      document.body.replaceChildren()
      await nextFrame()
      application.stop()
    }
  })

  describe("connect", () => {
    it("seats the initial highlight on the first enabled item and twin-writes activedescendant", () => {
      expect(highlightedId()).toBe("item-calendar")
      expect(activedescendant()).toBe("item-calendar")
    })

    it("respects a server-rendered data-highlighted seed (the value: option)", async () => {
      application.stop()
      application = await mount({ highlightedValue: "profile" })

      expect(highlightedId()).toBe("item-profile")
      expect(activedescendant()).toBe("item-profile")
    })

    it("skips a disabled first item when seating", async () => {
      application.stop()
      application = await mount({ disabledValues: ["calendar"] })

      expect(highlightedId()).toBe("item-search-emoji")
    })

    it("reconciles a non-empty input silently (morph/stream re-render)", async () => {
      application.stop()
      document.body.innerHTML = markup()
      el("input").value = "cal"
      application = Application.start()
      registerPoetryControllers(application)
      await nextFrame()

      expect(visibleValues()).toEqual(["calendar", "calculator"])
      expect(highlightedId()).toBe("item-calendar")
      expect(el("status").textContent).toBe("") // silent: no announcement for server-declared state
    })
  })

  describe("the filter pass", () => {
    it("hides score-0 items (hidden + data-hidden) and keeps matches, hide-only", () => {
      type("cal")

      expect(visibleValues()).toEqual(["calendar", "calculator"])

      const hiddenItem = el("item-profile")
      expect(hiddenItem.hasAttribute("hidden")).toBe(true)
      expect(hiddenItem.hasAttribute("data-hidden")).toBe(true)

      type("")

      expect(visibleValues()).toEqual(ALL_VALUES)
      expect(hiddenItem.hasAttribute("hidden")).toBe(false)
      expect(hiddenItem.hasAttribute("data-hidden")).toBe(false)
    })

    it("NEVER reorders the DOM (order asserted before/after a pass)", () => {
      const order = () => Array.from(el("list").querySelectorAll("[data-slot=command-item]")).map((item) => item.id)
      const before = order()

      type("s") // mixed bands: keyword (calendar) + prefix (search-emoji, settings)

      expect(order()).toEqual(before)

      type("")

      expect(order()).toEqual(before)
    })

    it("hides a group when ALL its items hide; separators hide whenever the query is non-empty", () => {
      type("cal")

      expect(el("group-suggestions").hasAttribute("hidden")).toBe(false)
      expect(el("group-settings").hasAttribute("hidden")).toBe(true)
      expect(el("separator").hasAttribute("hidden")).toBe(true)

      type("")

      expect(el("group-settings").hasAttribute("hidden")).toBe(false)
      expect(el("separator").hasAttribute("hidden")).toBe(false)
    })

    it("re-seats the highlight on the top score band, DOM order breaking ties", () => {
      // "s": calendar matches by KEYWORD (1, first in DOM), search-emoji and
      // settings by PREFIX (4) - the band outranks DOM position...
      type("s")

      expect(visibleValues()).toEqual(["calendar", "search-emoji", "settings"])
      expect(highlightedId()).toBe("item-search-emoji")

      // ...and DOM order breaks the tie within the prefix band.
      type("cal") // calendar + calculator both prefix (4)

      expect(highlightedId()).toBe("item-calendar")
    })

    it("matches by keywords and by data-filter-value", async () => {
      type("sched") // calendar's keyword

      expect(visibleValues()).toEqual(["calendar"])

      application.stop()
      application = await mount({
        extraItems: `<div id="item-rich" data-slot="command-item" role="option"
                          data-poetry-collection-item data-value="rich" data-filter-value="Zebra">
                       <span data-slot="command-item-text">🦓</span>
                     </div>`
      })
      type("zeb")

      expect(el("item-rich").hasAttribute("hidden")).toBe(false)
      expect(el("item-calendar").hasAttribute("hidden")).toBe(true)
    })

    it("zero match: everything hides, the empty part shows, the list says data-empty, both highlight writes clear", () => {
      type("zzz")

      expect(visibleValues()).toEqual([])
      expect(el("empty").hidden).toBe(false)
      expect(el("list").hasAttribute("data-empty")).toBe(true)
      expect(highlightedId()).toBeNull()
      expect(activedescendant()).toBeNull()

      type("cal")

      expect(el("empty").hidden).toBe(true)
      expect(el("list").hasAttribute("data-empty")).toBe(false)
      expect(highlightedId()).toBe("item-calendar")
    })

    it("data-always-render items survive a non-matching query", async () => {
      application.stop()
      application = await mount({
        extraItems: `<div id="item-pinned" data-slot="command-item" role="option"
                          data-poetry-collection-item data-value="pinned" data-always-render>
                       <span data-slot="command-item-text">Recent</span>
                     </div>`
      })
      type("zzz")

      expect(el("item-pinned").hasAttribute("hidden")).toBe(false)
      expect(el("item-pinned").hasAttribute("data-hidden")).toBe(false)
      expect(el("empty").hidden).toBe(true) // still one visible item
    })

    it("dispatches poetry:command:filter {query, visible} after each pass", () => {
      const events = []
      el("root").addEventListener("poetry:command:filter", (event) => events.push(event.detail))

      type("cal")
      type("zzz")

      expect(events).toEqual([{ query: "cal", visible: 2 }, { query: "zzz", visible: 0 }])
    })

    it("stream-appended items join the next pass (the DOM is the store)", () => {
      el("group-suggestions").insertAdjacentHTML("beforeend", `
        <div id="item-late" data-slot="command-item" role="option"
             data-poetry-collection-item data-value="late">
          <span data-slot="command-item-text">Later Addition</span>
        </div>`)

      type("late")

      expect(el("item-late").hasAttribute("hidden")).toBe(false)
      expect(el("item-calendar").hasAttribute("hidden")).toBe(true)
      expect(highlightedId()).toBe("item-late")
    })

    it("results that replace the list after the keystroke get the highlight at once (Base UI #5818)", async () => {
      application.stop()
      application = await mount({ filter: false })

      el("input").focus()
      type("gr")
      expect(highlightedId()).not.toBe(null) // seated on the stale results

      // The server answers: a frame render swaps the list's children.
      el("group-suggestions").innerHTML = `
        <div id="item-grace" data-slot="command-item" role="option"
             data-poetry-collection-item data-value="grace">
          <span data-slot="command-item-text">Grace Hopper</span>
        </div>`
      for (const group of el("list").querySelectorAll("[data-slot=command-group]")) {
        if (group.id !== "group-suggestions") group.remove()
      }
      await nextFrame()

      expect(highlightedId()).toBe("item-grace")
      expect(el("input").getAttribute("aria-activedescendant")).toBe("item-grace")
    })

    it("a refill with no live search drops the dangling activedescendant", async () => {
      const seated = el("input").getAttribute("aria-activedescendant")
      expect(seated).not.toBe(null)

      el(seated).remove()
      await nextFrame()

      expect(el("input").hasAttribute("aria-activedescendant")).toBe(false)
    })

    it("filter:false skips hiding entirely but still re-seats highlight + announces", async () => {
      application.stop()
      application = await mount({ filter: false })

      const events = []
      el("root").addEventListener("poetry:command:filter", (event) => events.push(event.detail))

      type("bil")

      expect(visibleValues()).toEqual(ALL_VALUES) // the server owns visibility
      expect(highlightedId()).toBe("item-billing") // top score still seats
      expect(events).toEqual([{ query: "bil", visible: 6 }])
    })
  })

  describe("the status live region", () => {
    it("announces the debounced result count once per keystroke burst", async () => {
      type("c")
      type("ca")
      type("cal")

      expect(el("status").textContent).toBe("") // debounced - nothing yet

      await wait(150)

      expect(el("status").textContent).toBe("2 results")
    })

    it("uses the zero / one templates", async () => {
      type("zzz")
      await wait(150)
      expect(el("status").textContent).toBe("0 results")

      type("sched")
      await wait(150)
      expect(el("status").textContent).toBe("1 result")
    })

    // What lands in the region from now on: what a screen reader is told.
    const told = () => {
      const said = []
      new MutationObserver((records) => {
        for (const record of records) for (const node of record.addedNodes) said.push(node.textContent)
      }).observe(el("status"), { childList: true })
      return said
    }
    const calm = itemHtml(["calm", "Calm", {}], { disabledValues: [] })

    it("leaves the count standing through a morph, and says it again only where it is another", async () => {
      type("cal")
      await wait(150)
      const said = told()
      await morphChildren(document.body, markup())
      await wait(150)
      expect([el("status").textContent, said]).toEqual(["2 results", []])

      await morphChildren(document.body, markup({ extraItems: calm }))
      await wait(150)
      expect([el("status").textContent, said]).toEqual(["3 results", ["3 results"]])
    })

    it("says a count the morph came before once, of what shows then", async () => {
      type("cal")
      const said = told()
      await morphChildren(document.body, markup({ extraItems: calm }))
      await wait(150)
      expect(said).toEqual(["3 results"])
    })

    it("says nothing after a morph where nothing was typed", async () => {
      const said = told()
      await morphChildren(document.body, markup({ extraItems: calm }))
      await wait(150)
      expect([el("status").textContent, said]).toEqual(["", []])
    })

    it("leaves words the server renders in the region, then says the count", async () => {
      type("cal")
      await wait(150)
      const said = told()
      await morphChildren(document.body, markup().replace(/(<span id="status"[^>]*>)/, "$1Loading"))
      expect(said).toEqual(["Loading", "2 results"])
    })
  })

  describe("a list a morph puts in the place of the old one", () => {
    it("is the one that is listened to", async () => {
      const chosen = heard("poetry:command:select")
      const old = el("list")
      const next = old.cloneNode(true)
      old.replaceWith(next)
      el("root").dispatchEvent(new CustomEvent("turbo:before-morph-element", { bubbles: true, detail: {} }))
      await nextFrame()

      click(el("item-profile"))
      expect(chosen).toEqual(["profile"])

      // Results a stream answers with: seated and counted as a key press has them.
      el("input").focus()
      type("cal")
      next.innerHTML = ["calm", "call", "calf"].map((value) => itemHtml([value, value, {}], { disabledValues: [], hover: false })).join("")
      await wait(150)
      expect([highlightedId(), el("status").textContent]).toEqual(["item-calm", "3 results"])

      // No action on the option itself: the list hears the press, once.
      el("item-call").removeAttribute("data-action")
      click(el("item-call"))
      const calf = el("item-calf")
      old.append(calf)
      click(calf)
      expect(chosen).toEqual(["profile", "call"])
    })
  })

  describe("the activedescendant keyboard map", () => {
    it("ArrowDown / ArrowUp move the highlight over visible enabled items; focus never leaves the input", () => {
      el("input").focus()

      press(el("input"), "ArrowDown")
      expect(highlightedId()).toBe("item-search-emoji")
      expect(activedescendant()).toBe("item-search-emoji")

      press(el("input"), "ArrowUp")
      expect(highlightedId()).toBe("item-calendar")
      expect(document.activeElement).toBe(el("input"))
    })

    it("arrows prevent default (the caret never moves vertically)", () => {
      expect(press(el("input"), "ArrowDown").defaultPrevented).toBe(true)
      expect(press(el("input"), "ArrowUp").defaultPrevented).toBe(true)
    })

    it("loop:false stops at the ends; loop:true wraps", async () => {
      press(el("input"), "ArrowUp") // already first
      expect(highlightedId()).toBe("item-calendar")

      application.stop()
      application = await mount({ loop: true })

      press(el("input"), "ArrowUp")
      expect(highlightedId()).toBe("item-settings") // wrapped to last
      press(el("input"), "ArrowDown")
      expect(highlightedId()).toBe("item-calendar") // and back
    })

    it("Meta/Ctrl+Arrows jump to the last / first visible enabled item (upstream-palette parity)", () => {
      press(el("input"), "ArrowDown", { metaKey: true })
      expect(highlightedId()).toBe("item-settings")

      press(el("input"), "ArrowUp", { ctrlKey: true })
      expect(highlightedId()).toBe("item-calendar")
    })

    it("arrows walk visible ∩ enabled only (hidden and disabled skipped)", async () => {
      application.stop()
      application = await mount({ disabledValues: ["search-emoji"] })

      type("c") // visible: calendar (prefix), calculator (prefix), search-emoji... hidden? "search emoji" has no c... yes hidden

      expect(highlightedId()).toBe("item-calendar")
      press(el("input"), "ArrowDown")
      expect(highlightedId()).toBe("item-calculator") // search-emoji hidden AND disabled - skipped
    })

    it("hidden item ids never land in aria-activedescendant", () => {
      type("cal")
      press(el("input"), "ArrowDown", { metaKey: true })

      expect(activedescendant()).toBe("item-calculator")
      expect(el(activedescendant()).closest("[hidden]")).toBeNull()
    })

    it("Home / End / ArrowLeft / ArrowRight fall through to the input (caret, not list - the documented palette delta)", () => {
      type("cal")
      const seatBefore = highlightedId()

      for (const key of ["Home", "End", "ArrowLeft", "ArrowRight"]) {
        expect(press(el("input"), key).defaultPrevented).toBe(false)
      }

      expect(highlightedId()).toBe(seatBefore)
    })

    it("Space types a space - never activates (the family delta vs Select/menus)", () => {
      let selected = false
      el("root").addEventListener("poetry:command:select", () => { selected = true })

      expect(press(el("input"), " ").defaultPrevented).toBe(false)
      expect(selected).toBe(false)
    })

    it("Esc and Tab are NOT handled (the hosting layer owns them)", () => {
      expect(press(el("input"), "Escape").defaultPrevented).toBe(false)
      expect(press(el("input"), "Tab").defaultPrevented).toBe(false)
    })
  })

  describe("activation (an event, not an action)", () => {
    it("Enter dispatches cancelable poetry:command:select for the highlighted item and prevents default", () => {
      let detail = null
      let cancelable = false
      el("root").addEventListener("poetry:command:select", (event) => {
        detail = event.detail
        cancelable = event.cancelable
      })

      const event = press(el("input"), "Enter")

      expect(event.defaultPrevented).toBe(true)
      expect(cancelable).toBe(true)
      expect(detail.value).toBe("calendar")
      expect(detail.label).toBe("Calendar")
      expect(detail.item).toBe(el("item-calendar"))
    })

    it("click on an item activates it; the controller performs NO default action beyond the event", () => {
      let value = null
      el("root").addEventListener("poetry:command:select", (event) => { value = event.detail.value })

      el("item-billing").dispatchEvent(new MouseEvent("click", { bubbles: true, cancelable: true }))

      expect(value).toBe("billing")
      // Engine purity: nothing hidden, nothing selected, input untouched.
      expect(visibleValues()).toEqual(ALL_VALUES)
      expect(el("input").value).toBe("")
    })

    it("disabled items are activation no-ops", async () => {
      application.stop()
      application = await mount({ disabledValues: ["calendar"] })

      let selected = false
      el("root").addEventListener("poetry:command:select", () => { selected = true })

      el("item-calendar").dispatchEvent(new MouseEvent("click", { bubbles: true, cancelable: true }))

      expect(selected).toBe(false)
    })

    it("Enter with zero matches is a no-op", () => {
      type("zzz")

      let selected = false
      el("root").addEventListener("poetry:command:select", () => { selected = true })

      press(el("input"), "Enter")

      expect(selected).toBe(false)
    })
  })

  describe("pointer highlight", () => {
    it("pointermove highlights (twin-write); leaving the list does NOT clear (upstream-palette-exact)", () => {
      pointermove(el("item-billing"))

      expect(highlightedId()).toBe("item-billing")
      expect(activedescendant()).toBe("item-billing")

      el("list").dispatchEvent(new Event("pointerleave", { bubbles: true }))

      expect(highlightedId()).toBe("item-billing")
    })

    it("dispatches poetry:command:highlight when the activedescendant moves", () => {
      const values = []
      el("root").addEventListener("poetry:command:highlight", (event) => values.push(event.detail.value))

      pointermove(el("item-profile"))
      press(el("input"), "ArrowDown")

      expect(values).toEqual(["profile", "billing"])
    })

    it("disabled items never take pointer highlight", async () => {
      application.stop()
      application = await mount({ disabledValues: ["billing"] })

      pointermove(el("item-billing"))

      expect(highlightedId()).toBe("item-calendar") // the connect seat, unmoved
    })
  })

  describe("engine purity (the Combobox build dependency)", () => {
    it("never writes aria-selected or tabindex on options through a full session", () => {
      type("cal")
      press(el("input"), "ArrowDown")
      press(el("input"), "Enter")
      type("")

      for (const value of ALL_VALUES) {
        expect(el(`item-${value}`).hasAttribute("aria-selected")).toBe(false)
        expect(el(`item-${value}`).hasAttribute("tabindex")).toBe(false)
      }
    })
  })

  describe("the composition surface", () => {
    it("highlightItem seats a given option; reset clears the query and silently re-derives", async () => {
      const command = application.getControllerForElementAndIdentifier(el("root"), "poetry--core--command")

      command.highlightItem(el("item-settings"))
      expect(highlightedId()).toBe("item-settings")

      type("cal")
      expect(visibleValues()).toEqual(["calendar", "calculator"])

      command.reset()
      await wait(150)

      expect(el("input").value).toBe("")
      expect(visibleValues()).toEqual(ALL_VALUES)
      expect(highlightedId()).toBe("item-calendar")
    })

    it("a reset under a HIDDEN popup never unhides the empty part (the reopen 'No results' flash)", async () => {
      const command = application.getControllerForElementAndIdentifier(el("root"), "poetry--core--command")

      type("cal")
      expect(el("empty").hidden).toBe(true)

      // The host's close path hides the whole popup FIRST, then resets the
      // query - items above the list must not count as filtered out.
      el("root").hidden = true
      command.reset()
      await wait(150)

      expect(el("empty").hidden).toBe(true)
      expect(el("input").value).toBe("")

      el("root").hidden = false
    })
  })

  describe("the default says nothing new", () => {
    it("reads autoHighlight as always when the root carries no such value", () => {
      const command = application.getControllerForElementAndIdentifier(el("root"), "poetry--core--command")

      expect(el("root").hasAttribute("data-poetry--core--command-auto-highlight-value")).toBe(false)
      expect(command.autoHighlightValue).toBe("always")
    })

    it("an always written out behaves as none written", async () => {
      application.stop()
      application = await mount({ autoHighlight: "always" })

      expect(highlightedId()).toBe("item-calendar")

      type("s")
      expect(highlightedId()).toBe("item-search-emoji")

      type("   ")
      expect(highlightedId()).toBe("item-calendar")
    })

    it("the seat at connect is silent: no highlight event for what the page already shows", async () => {
      application.stop()

      const moves = []
      const listen = (event) => moves.push(event.detail.value)

      document.addEventListener("poetry:command:highlight", listen)
      application = await mount()
      document.removeEventListener("poetry:command:highlight", listen)

      expect(highlightedId()).toBe("item-calendar")
      expect(moves).toEqual([])
    })

    it("reset moves the highlight back to the first option without a highlight event", () => {
      const command = application.getControllerForElementAndIdentifier(el("root"), "poetry--core--command")

      type("bil")
      expect(highlightedId()).toBe("item-billing")

      const moves = heard("poetry:command:highlight")

      command.reset()

      expect(highlightedId()).toBe("item-calendar")
      expect(moves).toEqual([])
    })

    it("a refill over an empty query runs no pass, even in a focused input", async () => {
      const filters = heard("poetry:command:filter", (event) => event.detail.query)

      el("input").focus()
      el("item-calendar").remove()
      await nextFrame()

      expect(filters).toEqual([])
      expect(markedIds()).toEqual([])
      expect(activedescendant()).toBeNull()
    })
  })

  describe("autoHighlight typing (no option highlighted until a query is typed)", () => {
    const remount = async (options = {}) => {
      application.stop()
      application = await mount({ autoHighlight: "typing", ...options })
    }

    it("highlights nothing at connect and names no option on the input", async () => {
      await remount()

      expect(markedIds()).toEqual([])
      expect(activedescendant()).toBeNull()
    })

    it("keeps a server-rendered highlight (the value: option) with its twin on the input", async () => {
      await remount({ highlightedValue: "profile" })

      expect(markedIds()).toEqual(["item-profile"])
      expect(activedescendant()).toBe("item-profile")
    })

    it("typing highlights the top score band, exactly as always does, and says so", async () => {
      await remount()

      const moves = heard("poetry:command:highlight")

      type("s")

      expect(highlightedId()).toBe("item-search-emoji")
      expect(activedescendant()).toBe("item-search-emoji")
      expect(moves).toEqual(["search-emoji"])
    })

    it("a query deleted down to text still highlights the best match", async () => {
      await remount()

      type("cale")
      type("cal")

      expect(highlightedId()).toBe("item-calendar")
      expect(activedescendant()).toBe("item-calendar")
    })

    it("an emptied query leaves no option highlighted", async () => {
      await remount()

      type("s")
      type("")

      expect(visibleValues()).toEqual(ALL_VALUES)
      expect(markedIds()).toEqual([])
      expect(activedescendant()).toBeNull()
    })

    it("a query of spaces alone is no text: it leaves no option highlighted", async () => {
      await remount()

      type("s")
      type("   ")

      expect(visibleValues()).toEqual(ALL_VALUES)
      expect(markedIds()).toEqual([])
      expect(activedescendant()).toBeNull()
    })

    it("an emptied query clears a server-rendered highlight too: the seat is the page's until a pass", async () => {
      await remount({ highlightedValue: "profile" })

      type("b")
      expect(highlightedId()).toBe("item-billing")

      type("")
      expect(markedIds()).toEqual([])
    })

    it("ArrowDown from no highlight lands on the first enabled option", async () => {
      await remount({ disabledValues: ["calendar"] })

      press(el("input"), "ArrowDown")

      expect(highlightedId()).toBe("item-search-emoji")
      expect(activedescendant()).toBe("item-search-emoji")
    })

    it("ArrowUp from no highlight lands on the last option", async () => {
      await remount()

      press(el("input"), "ArrowUp")

      expect(highlightedId()).toBe("item-settings")
      expect(activedescendant()).toBe("item-settings")
    })

    it("Enter with no option highlighted selects nothing and raises nothing", async () => {
      await remount()

      const selects = heard("poetry:command:select")
      const raised = raisedIn(application)
      const enter = press(el("input"), "Enter")

      expect(selects).toEqual([])
      expect(raised).toEqual([])
      expect(enter.defaultPrevented).toBe(true) // still never submits a form
    })

    it("the pointer still moves the highlight", async () => {
      await remount()

      pointermove(el("item-billing"))

      expect(highlightedId()).toBe("item-billing")
      expect(activedescendant()).toBe("item-billing")
    })

    it("reset leaves no option highlighted", async () => {
      await remount()

      const command = application.getControllerForElementAndIdentifier(el("root"), "poetry--core--command")

      type("cal")
      expect(highlightedId()).toBe("item-calendar")

      command.reset()

      expect(el("input").value).toBe("")
      expect(visibleValues()).toEqual(ALL_VALUES)
      expect(markedIds()).toEqual([])
      expect(activedescendant()).toBeNull()
    })

    it("the clear button leaves no option highlighted", async () => {
      await remount({ clear: true })

      type("cal")
      expect(highlightedId()).toBe("item-calendar")

      click(el("clear"))

      expect(el("input").value).toBe("")
      expect(markedIds()).toEqual([])
      expect(activedescendant()).toBeNull()
    })

    it("connect over a query already typed highlights its best match", async () => {
      await remount({ query: "bil" })

      expect(highlightedId()).toBe("item-billing")
      expect(activedescendant()).toBe("item-billing")
    })

    it("results that replace the list under a live search are highlighted at once", async () => {
      await remount({ filter: false })

      el("input").focus()
      type("gr")

      el("group-suggestions").innerHTML = `
        <div id="item-grace" data-slot="command-item" role="option"
             data-poetry-collection-item data-value="grace">
          <span data-slot="command-item-text">Grace Hopper</span>
        </div>`
      for (const group of el("list").querySelectorAll("[data-slot=command-group]")) {
        if (group.id !== "group-suggestions") group.remove()
      }
      await nextFrame()

      expect(highlightedId()).toBe("item-grace")
      expect(activedescendant()).toBe("item-grace")
    })

    it("a change inside the list over a query of spaces runs no pass: no option highlighted is the state", async () => {
      await remount()

      const filters = heard("poetry:command:filter", (event) => event.detail.query)

      el("input").focus()
      type("   ")
      el("empty").textContent = "Nothing for that."
      await nextFrame()

      expect(filters).toEqual(["   "])
      expect(markedIds()).toEqual([])
    })
  })

  describe("autoHighlight never (the highlight moves only by an arrow, the pointer or the caller)", () => {
    const remount = async (options = {}) => {
      application.stop()
      application = await mount({ autoHighlight: "never", ...options })
    }

    // Three ArrowDowns from no highlight: Calendar, Search Emoji, Calculator.
    const arrowToCalculator = () => {
      for (let step = 0; step < 3; step += 1) press(el("input"), "ArrowDown")
    }

    it("highlights nothing at connect and names no option on the input", async () => {
      await remount()

      expect(markedIds()).toEqual([])
      expect(activedescendant()).toBeNull()
    })

    it("keeps a server-rendered highlight (the value: option) with its twin on the input", async () => {
      await remount({ highlightedValue: "profile" })

      expect(markedIds()).toEqual(["item-profile"])
      expect(activedescendant()).toBe("item-profile")
    })

    it("typing with no option highlighted highlights none", async () => {
      await remount()

      const moves = heard("poetry:command:highlight")

      type("s")

      expect(visibleValues()).toEqual(["calendar", "search-emoji", "settings"])
      expect(markedIds()).toEqual([])
      expect(activedescendant()).toBeNull()
      expect(moves).toEqual([])
    })

    it("a query that keeps the highlighted option leaves the highlight on it, with no highlight event", async () => {
      await remount()
      arrowToCalculator()

      const moves = heard("poetry:command:highlight")

      type("cal") // always would re-seat on Calendar, the first of the band

      expect(visibleValues()).toEqual(["calendar", "calculator"])
      expect(markedIds()).toEqual(["item-calculator"])
      expect(activedescendant()).toBe("item-calculator")
      expect(moves).toEqual([])
    })

    it("a query that hides the highlighted option shows none highlighted, and Enter selects nothing", async () => {
      await remount()
      arrowToCalculator()

      const selects = heard("poetry:command:select")
      const raised = raisedIn(application)

      type("calen")

      expect(visibleValues()).toEqual(["calendar"])
      expect(shownHighlightId()).toBeNull()
      expect(activedescendant()).toBeNull()

      press(el("input"), "Enter")

      expect(selects).toEqual([])
      expect(raised).toEqual([])
    })

    it("the hidden option keeps its mark, so its highlight is back when the query lets it show again", async () => {
      await remount()
      arrowToCalculator()

      const moves = heard("poetry:command:highlight")

      type("calen")
      expect(markedIds()).toEqual(["item-calculator"])
      expect(el("item-calculator").hidden).toBe(true)

      type("cal")

      expect(shownHighlightId()).toBe("item-calculator")
      expect(activedescendant()).toBe("item-calculator")
      expect(moves).toEqual([])
    })

    it("an arrow while the highlighted option is hidden starts from the edge and moves the one mark", async () => {
      await remount()
      arrowToCalculator()
      type("s") // hides Calculator; Calendar (keyword), Search Emoji and Settings show

      press(el("input"), "ArrowDown")

      expect(markedIds()).toEqual(["item-calendar"])
      expect(activedescendant()).toBe("item-calendar")

      type("") // Calculator shows again, and no longer holds the highlight

      expect(markedIds()).toEqual(["item-calendar"])
    })

    it("ArrowUp while the highlighted option is hidden lands on the last shown option", async () => {
      await remount()
      arrowToCalculator()
      type("s")

      press(el("input"), "ArrowUp")

      expect(markedIds()).toEqual(["item-settings"])
    })

    it("a highlighted option the query disables no longer answers for the input", async () => {
      await remount({ highlightedValue: "billing" })

      el("item-billing").setAttribute("data-disabled", "")
      type("b")

      expect(markedIds()).toEqual(["item-billing"])
      expect(activedescendant()).toBeNull()
    })

    it("the pointer still moves the highlight", async () => {
      await remount()

      pointermove(el("item-billing"))

      expect(markedIds()).toEqual(["item-billing"])
      expect(activedescendant()).toBe("item-billing")
    })

    it("an emptied query keeps the highlight where it was", async () => {
      await remount({ highlightedValue: "profile" })

      type("bil")
      expect(shownHighlightId()).toBeNull()

      type("")

      expect(markedIds()).toEqual(["item-profile"])
      expect(activedescendant()).toBe("item-profile")
    })

    it("reset keeps the highlight and names it on the input again", async () => {
      await remount({ highlightedValue: "profile" })

      const command = application.getControllerForElementAndIdentifier(el("root"), "poetry--core--command")

      type("bil")
      expect(activedescendant()).toBeNull()

      command.reset()

      expect(el("input").value).toBe("")
      expect(markedIds()).toEqual(["item-profile"])
      expect(activedescendant()).toBe("item-profile")
    })

    it("connect over a query that hides the rendered highlight names no option, and keeps the mark", async () => {
      await remount({ highlightedValue: "profile", query: "bil" })

      expect(visibleValues()).toEqual(["billing"])
      expect(markedIds()).toEqual(["item-profile"])
      expect(activedescendant()).toBeNull()
    })

    it("connect over a query that shows the rendered highlight names it", async () => {
      await remount({ highlightedValue: "profile", query: "pro" })

      expect(markedIds()).toEqual(["item-profile"])
      expect(activedescendant()).toBe("item-profile")
    })

    it("a rendered highlight on an option rendered hidden is kept, and the input names no option", async () => {
      application.stop()
      document.body.innerHTML = markup({ autoHighlight: "never", highlightedValue: "profile" })
      el("item-profile").hidden = true
      el("input").setAttribute("aria-activedescendant", "item-profile")
      application = Application.start()
      registerPoetryControllers(application)
      await nextFrame()

      expect(markedIds()).toEqual(["item-profile"])
      expect(activedescendant()).toBeNull()
    })

    it("a list with no input connects with nothing raised and keeps its rendered highlight", async () => {
      application.stop()
      document.body.innerHTML = markup({ autoHighlight: "never", highlightedValue: "profile" })
      el("item-profile").hidden = true
      el("input").remove()

      const raised = []

      application = new Application()
      application.handleError = (error) => raised.push(error)
      application.start()
      registerPoetryControllers(application)
      await nextFrame()

      expect(raised).toEqual([])
      expect(markedIds()).toEqual(["item-profile"])
    })

    it("a change inside the list under a live search runs no second pass", async () => {
      await remount()

      const filters = heard("poetry:command:filter", (event) => event.detail.query)
      const raised = raisedIn(application)

      el("input").focus()
      type("cal")
      // What a listener of the filter event does: write into the list.
      el("empty").textContent = "Nothing for cal."
      el("group-suggestions").insertAdjacentHTML("beforeend", `
        <div id="item-late" data-slot="command-item" role="option"
             data-poetry-collection-item data-value="late">
          <span data-slot="command-item-text">Calibrate</span>
        </div>`)
      await nextFrame()

      expect(filters).toEqual(["cal"])
      expect(markedIds()).toEqual([])
      expect(raised).toEqual([])
    })

    it("a refill that sweeps the highlighted option away drops the input's dangling name for it", async () => {
      await remount({ highlightedValue: "profile", filter: false })

      const filters = heard("poetry:command:filter", (event) => event.detail.query)

      el("input").focus()
      type("pro")
      expect(activedescendant()).toBe("item-profile")

      el("item-profile").remove()
      await nextFrame()

      expect(activedescendant()).toBeNull()
      expect(markedIds()).toEqual([])
      expect(filters).toEqual(["pro"])
    })
  })

  describe("an item without the pointermove action (highlight_on_hover: false)", () => {
    it("the pointer leaves the highlight where it is, and nothing is raised", async () => {
      application.stop()
      application = await mount({ hover: false })

      const moves = heard("poetry:command:highlight")
      const raised = raisedIn(application)

      pointermove(el("item-billing"))

      expect(markedIds()).toEqual(["item-calendar"])
      expect(activedescendant()).toBe("item-calendar")
      expect(moves).toEqual([])
      expect(raised).toEqual([])
    })

    it("a click still selects the option pressed and leaves the highlight where it is", async () => {
      application.stop()
      application = await mount({ hover: false })

      const selects = heard("poetry:command:select")

      pointermove(el("item-billing"))
      click(el("item-billing"))

      expect(selects).toEqual(["billing"])
      expect(markedIds()).toEqual(["item-calendar"])
    })

    it("with autoHighlight never a click selects from a palette that highlights nothing", async () => {
      application.stop()
      application = await mount({ hover: false, autoHighlight: "never" })

      const selects = heard("poetry:command:select")

      pointermove(el("item-billing"))
      click(el("item-billing"))

      expect(selects).toEqual(["billing"])
      expect(markedIds()).toEqual([])
      expect(activedescendant()).toBeNull()
    })
  })

describe("the clear button (show_clear:)", () => {
  const remount = async (options) => {
    application.stop()
    application = await mount({ clear: true, ...options })
  }

  it("appears once text is typed and hides again when the input empties", async () => {
    await remount()

    expect(el("clear").hidden).toBe(true)

    type("cal")
    expect(el("clear").hidden).toBe(false)

    type("")
    expect(el("clear").hidden).toBe(true)
  })

  it("a click empties the input with a real input event, runs the filter again and refocuses the input", async () => {
    await remount()

    type("cal")
    expect(visibleValues()).toEqual(["calendar", "calculator"])

    const inputs = []

    el("input").addEventListener("input", () => inputs.push(el("input").value))
    el("clear").dispatchEvent(new MouseEvent("click", { bubbles: true, cancelable: true }))

    expect(el("input").value).toBe("")
    expect(inputs).toEqual([""])
    expect(visibleValues()).toEqual(ALL_VALUES)
    expect(el("clear").hidden).toBe(true)
    expect(document.activeElement).toBe(el("input"))
  })

  it("its press keeps focus in the input", async () => {
    await remount()
    type("cal")

    const press = new MouseEvent("pointerdown", { bubbles: true, cancelable: true })

    el("clear").dispatchEvent(press)

    expect(press.defaultPrevented).toBe(true)
    expect(document.activeElement).toBe(el("input"))
  })

  it("connect shows it for a query already in the input (a morph or stream re-render)", async () => {
    await remount({ query: "set" })

    expect(el("clear").hidden).toBe(false)
  })

  it("a disabled input keeps its text when the clear is pressed", async () => {
    await remount({ query: "set", disabled: true })

    el("clear").dispatchEvent(new MouseEvent("click", { bubbles: true, cancelable: true }))

    expect(el("input").value).toBe("set")
  })
})
})
