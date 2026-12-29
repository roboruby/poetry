import { beforeEach, describe, expect, it, vi } from "vitest"
import { Application } from "@hotwired/stimulus"
import { registerPoetryControllers } from "@poetry/controllers"
import { morphChildren } from "./support/morph"

// The TagGroup removal engine: Delete/
// Backspace removes the focused tag (row-origin keys only) when it carries
// a remove button and leaves a tag that carries none, the remove
// button removes exactly its own tag, focus recovers forward-then-backward
// skipping disabled tags, the last removal hands focus to the container
// (role flips grid->group), removal is cancelable, the live region is
// polite only while focus is within, and Enter on a link tag follows it.
// In a group that selects, a click, Space and Enter toggle a tag: the
// bare data-selected, aria-selected and the tag's checkbox move together,
// the form hears one change, the count is said and selection-change says
// what the gesture did.

const nextFrame = () => new Promise((resolve) => setTimeout(resolve, 0))

const IDENTIFIER = "poetry--core--tag-group"

const el = (id) => document.getElementById(id)

// A tag as the component renders it. selected: the server's word (the
// bare data-selected, and aria-selected unless aria: false leaves it for
// the controller to derive); posts: the field name of the tag's selection
// checkbox, which a disabled tag carries disabled, checked as the tag is
// selected unless checked: says otherwise. removable: false leaves the
// remove button out, as a tag rendered removable: false.
const tag = (id, {
  disabled = false, value = id, href = null, selected = null, aria = true, posts = null, checked = Boolean(selected),
  removable = true
} = {}) => `
  <div id="${id}" role="row" data-slot="tag-group-tag" data-value="${value}"
       tabindex="-1" ${disabled ? 'data-disabled=""' : ""}
       ${selected ? "data-selected" : ""} ${selected !== null && aria ? `aria-selected="${selected}"` : ""}>
    <span role="gridcell">${href ? `<a id="${id}-link" href="${href}" data-slot="tag-group-link" tabindex="-1">${id}</a>` : `<span id="${id}-text">${id}</span>`}
      ${removable ? `<button id="${id}-remove" tabindex="0" aria-label="Remove" data-slot="tag-group-remove"
                            data-action="click->${IDENTIFIER}#remove">×</button>` : ""}
      <input type="hidden" name="tags[]" value="${value}">
      ${posts ? `<input type="checkbox" id="${id}-selection" name="${posts}" value="${value}"
                        data-slot="tag-group-selection-input" aria-hidden="true" tabindex="-1"
                        ${checked ? "checked" : ""} ${disabled ? "disabled" : ""}>` : ""}
    </span>
  </div>`

// The grid. mode: the selection mode value, with the click action a group
// that selects is wired with; a mode of null renders neither, as a group
// that does not select. label: the count announcement's words.
const groupMarkup = (tags, { mode = null, label = null } = {}) => `
  <div id="group" role="grid" aria-label="Tags" aria-live="off"
       aria-atomic="false" aria-relevant="additions"
       data-controller="${IDENTIFIER}"
       ${mode ? `data-${IDENTIFIER}-selection-mode-value="${mode}"` : ""}
       ${label ? `data-${IDENTIFIER}-selected-label-value="${label}"` : ""}
       data-action="keydown->${IDENTIFIER}#keydown ${mode ? `click->${IDENTIFIER}#select` : ""}">
    ${tags.join("\n")}
  </div>`

const pressOn = (element, key) =>
  element.dispatchEvent(new KeyboardEvent("keydown", { key, bubbles: true, cancelable: true }))

describe("poetry--core--tag-group", () => {
  let application

  beforeEach(async () => {
    document.body.innerHTML = `<div id="host"></div>`
    application = Application.start()
    registerPoetryControllers(application)
    await nextFrame()
    return async () => {
      el("host")?.replaceChildren()
      await nextFrame()
      application.stop()
    }
  })

  async function mount(tags = [tag("alpha"), tag("beta"), tag("gamma")], options = {}) {
    el("host").innerHTML = groupMarkup(tags, options)
    await nextFrame()
  }

  it("Delete on a focused tag removes it (and its hidden input) and focuses the NEXT tag", async () => {
    await mount()

    el("beta").focus()
    pressOn(el("beta"), "Delete")

    expect(el("beta")).toBeNull()
    expect(document.querySelectorAll("input[name='tags[]']").length).toBe(2)
    expect(document.activeElement).toBe(el("gamma"))
  })

  it("removing the LAST tag focuses the previous; a disabled neighbor is skipped", async () => {
    await mount([tag("alpha"), tag("beta", { disabled: true }), tag("gamma")])

    el("gamma").focus()
    pressOn(el("gamma"), "Backspace")

    expect(el("gamma")).toBeNull()
    expect(document.activeElement).toBe(el("alpha")) // beta is disabled: skipped
  })

  it("keys from the tag's inner remove button never drive removal", async () => {
    await mount()

    el("beta-remove").focus()
    pressOn(el("beta-remove"), "Delete")

    expect(el("beta")).not.toBeNull()
  })

  it("a disabled tag ignores Delete", async () => {
    await mount([tag("alpha", { disabled: true }), tag("beta")])

    el("alpha").focus()
    pressOn(el("alpha"), "Delete")

    expect(el("alpha")).not.toBeNull()
  })

  // What the page hears of removals, and what the application was handed
  // as thrown: a check that nothing happened must not pass on a throw.
  const removals = () => {
    const heard = []
    const raised = []

    el("group").addEventListener("poetry:tag-group:remove", (event) => heard.push(event.detail.value))
    application.handleError = (error) => raised.push(error)
    return { heard, raised }
  }

  const keydown = (key) => new KeyboardEvent("keydown", { key, bubbles: true, cancelable: true })

  it("Delete and Backspace leave a tag with no remove button, and leave the key to the page", async () => {
    await mount([tag("alpha", { removable: false }), tag("beta")])

    const { heard, raised } = removals()
    const keys = [keydown("Delete"), keydown("Backspace")]

    el("alpha").focus()
    keys.forEach((key) => el("alpha").dispatchEvent(key))

    expect(el("alpha")).not.toBeNull()
    expect(document.querySelectorAll("input[name='tags[]']").length).toBe(2)
    expect(keys.map((key) => key.defaultPrevented)).toEqual([false, false])
    expect(heard).toEqual([])
    expect(raised).toEqual([])
    expect(document.activeElement).toBe(el("alpha"))
  })

  // What the tag's content holds is the page's: only the tag's own remove
  // button makes it a tag a key removes.
  it("a button in the content of a tag with no remove button does not make Delete remove it", async () => {
    await mount([tag("alpha", { removable: false }), tag("beta")])

    el("alpha-text").insertAdjacentHTML("afterend", `<button type="button" id="alpha-more">more</button>`)

    const { heard, raised } = removals()
    const remove = keydown("Delete")

    el("alpha").focus()
    el("alpha").dispatchEvent(remove)

    expect(el("alpha")).not.toBeNull()
    expect(remove.defaultPrevented).toBe(false)
    expect(heard).toEqual([])
    expect(raised).toEqual([])
  })

  it("Delete and Backspace on a tag with a remove button remove it and take the key", async () => {
    await mount()

    const { heard, raised } = removals()
    const keys = [keydown("Delete"), keydown("Backspace")]

    el("alpha").focus()
    el("alpha").dispatchEvent(keys[0])
    el("beta").dispatchEvent(keys[1]) // the removal moved focus here

    expect([el("alpha"), el("beta")]).toEqual([null, null])
    expect(keys.map((key) => key.defaultPrevented)).toEqual([true, true])
    expect(heard).toEqual(["alpha", "beta"])
    expect(raised).toEqual([])
    expect(document.activeElement).toBe(el("gamma"))
  })

  it("a removal lands focus on a neighbour with no remove button, and the next press leaves it", async () => {
    await mount([tag("alpha", { removable: false }), tag("beta"), tag("gamma", { removable: false }), tag("delta")])

    const { heard, raised } = removals()

    el("beta").focus()
    pressOn(el("beta"), "Delete")

    expect(el("beta")).toBeNull()
    expect(document.activeElement).toBe(el("gamma")) // forward, to a tag that stays

    pressOn(el("gamma"), "Delete")
    pressOn(el("gamma"), "Backspace")

    expect(el("gamma")).not.toBeNull()
    expect(document.activeElement).toBe(el("gamma"))

    el("delta").focus()
    pressOn(el("delta"), "Backspace")

    expect(el("delta")).toBeNull()
    expect(document.activeElement).toBe(el("gamma")) // backward, none being after it
    expect(heard).toEqual(["beta", "delta"])
    expect(raised).toEqual([])
    expect(el("group").getAttribute("role")).toBe("grid")
    expect(Array.from(document.querySelectorAll("input[name='tags[]']")).map((input) => input.value))
      .toEqual(["alpha", "gamma"])
  })

  it("a link tag with no remove button is left by Delete and still follows its link on Enter", async () => {
    await mount([tag("rails", { href: "#rails", removable: false }), tag("ruby")])

    const { heard, raised } = removals()
    const followed = []
    const remove = keydown("Delete")

    el("group").addEventListener("click", (event) => {
      followed.push(event.target.closest("a")?.getAttribute("href"))
      event.preventDefault()
    })

    el("rails").focus()
    el("rails").dispatchEvent(remove)
    pressOn(el("rails"), "Enter")

    expect(el("rails")).not.toBeNull()
    expect(remove.defaultPrevented).toBe(false)
    expect(followed).toEqual(["#rails"])
    expect(heard).toEqual([])
    expect(raised).toEqual([])
  })

  it("the remove button removes exactly its own tag", async () => {
    await mount()

    el("alpha-remove").dispatchEvent(new MouseEvent("click", { bubbles: true, cancelable: true }))

    expect(el("alpha")).toBeNull()
    expect(el("beta")).not.toBeNull()
    expect(el("gamma")).not.toBeNull()
  })

  it("removal is CANCELABLE - a Turbo host preventDefault()s and owns the render", async () => {
    await mount()

    el("group").addEventListener("poetry:tag-group:remove", (event) => {
      expect(event.detail.value).toBe("beta")
      event.preventDefault()
    })

    el("beta").focus()
    pressOn(el("beta"), "Delete")

    expect(el("beta")).not.toBeNull()
  })

  it("removing the last tag hands focus to the container and flips role grid->group", async () => {
    await mount([tag("alpha")])

    el("alpha").focus()
    pressOn(el("alpha"), "Delete")

    expect(el("group").getAttribute("role")).toBe("group")
    expect(el("group").hasAttribute("data-empty")).toBe(true)
    expect(el("group").getAttribute("tabindex")).toBe("0")
    expect(document.activeElement).toBe(el("group"))
  })

  it("the live region is polite only while focus is within", async () => {
    await mount()

    expect(el("group").getAttribute("aria-live")).toBe("off")

    el("alpha").focus()
    expect(el("group").getAttribute("aria-live")).toBe("polite")

    el("alpha").blur()
    expect(el("group").getAttribute("aria-live")).toBe("off")
  })

  // A link tag's text is an <a tabindex="-1">: the tag is the stop, so
  // Enter on the tag is the only way a keyboard follows the link.
  async function mountLinks() {
    await mount([tag("rails", { href: "#rails" }), tag("ruby"), tag("soon", { href: "#soon", disabled: true })])

    const followed = []

    el("group").addEventListener("click", (event) => {
      const link = event.target.closest("a")

      if (link) followed.push(link.getAttribute("href"))
      event.preventDefault()
    })
    return followed
  }

  it("Enter on a link tag follows its link and keeps the tag", async () => {
    const followed = await mountLinks()
    const enter = new KeyboardEvent("keydown", { key: "Enter", bubbles: true, cancelable: true })

    el("rails").focus()
    el("rails").dispatchEvent(enter)

    expect(followed).toEqual(["#rails"])
    expect(enter.defaultPrevented).toBe(true)
    expect(el("rails")).not.toBeNull()
  })

  it("Enter on a tag with no link does nothing and leaves the key alone", async () => {
    const followed = await mountLinks()
    const enter = new KeyboardEvent("keydown", { key: "Enter", bubbles: true, cancelable: true })

    el("ruby").focus()
    el("ruby").dispatchEvent(enter)

    expect(followed).toEqual([])
    expect(enter.defaultPrevented).toBe(false)
    expect(el("ruby")).not.toBeNull()
  })

  it("Enter on a disabled link tag follows nothing", async () => {
    const followed = await mountLinks()

    el("soon").focus()
    pressOn(el("soon"), "Enter")

    expect(followed).toEqual([])
  })

  it("Enter from a link tag's remove button never follows the link", async () => {
    const followed = await mountLinks()

    el("rails-remove").focus()
    pressOn(el("rails-remove"), "Enter")

    expect(followed).toEqual([])
    expect(el("rails")).not.toBeNull()
  })

  // -- selection ------------------------------------------------------------------

  const click = (id, options = {}) =>
    el(id).dispatchEvent(new MouseEvent("click", { bubbles: true, cancelable: true, ...options }))

  // What each tag says: its id, whether it wears data-selected, and its
  // aria-selected.
  const said = () => Array.from(document.querySelectorAll("[data-slot='tag-group-tag']"))
    .map((row) => [row.id, row.hasAttribute("data-selected"), row.getAttribute("aria-selected")])

  // Every selection-change heard from here on.
  const selectionChanges = () => {
    const heard = []

    el("host").addEventListener("poetry:tag-group:selection-change", (event) => heard.push(event.detail))
    return heard
  }

  const plain = (id, options = {}) => tag(id, { selected: false, ...options })

  async function mountInForm(tags, options = {}) {
    el("host").innerHTML = `<form id="form">${groupMarkup(tags, options)}</form>`
    await nextFrame()
  }

  const polite = () => document.querySelector('[data-poetry-announce-region="polite"]')?.textContent ?? ""

  // Every distinct text the polite live region shows from here on.
  const listen = () => {
    const spoken = []
    const observer = new MutationObserver(() => {
      const text = polite()

      if (text !== "" && spoken.at(-1) !== text) spoken.push(text)
    })

    observer.observe(document.body, { childList: true, characterData: true, subtree: true })
    return { spoken, stop: () => observer.disconnect() }
  }

  it("a group that does not select answers no click, Space or Enter, even wired for them", async () => {
    await mount([tag("alpha"), tag("beta", { selected: true })], { mode: "none" })

    const heard = selectionChanges()
    const space = new KeyboardEvent("keydown", { key: " ", bubbles: true, cancelable: true })

    click("alpha-text")
    el("alpha").focus()
    el("alpha").dispatchEvent(space)
    pressOn(el("alpha"), "Enter")

    expect(said()).toEqual([["alpha", false, null], ["beta", true, "true"]])
    expect(space.defaultPrevented).toBe(false)
    expect(heard).toEqual([])
    expect(el("group").hasAttribute("aria-multiselectable")).toBe(false)
  })

  it("multiple: a click toggles one tag on and off and the others keep their own", async () => {
    await mount([plain("alpha"), plain("beta"), plain("gamma")], { mode: "multiple" })

    const heard = selectionChanges()

    click("gamma-text")
    expect(said()).toEqual([["alpha", false, "false"], ["beta", false, "false"], ["gamma", true, "true"]])
    expect(heard.at(-1)).toEqual({ values: ["gamma"], selected: ["gamma"], deselected: [] })

    click("alpha") // the tag's own padding
    expect(said()).toEqual([["alpha", true, "true"], ["beta", false, "false"], ["gamma", true, "true"]])
    expect(heard.at(-1)).toEqual({ values: ["alpha", "gamma"], selected: ["alpha"], deselected: [] })

    click("gamma-text")
    expect(said()).toEqual([["alpha", true, "true"], ["beta", false, "false"], ["gamma", false, "false"]])
    expect(heard.at(-1)).toEqual({ values: ["alpha"], selected: [], deselected: ["gamma"] })
    expect(heard.length).toBe(3)
  })

  it("single: choosing a tag takes the selection from the other, and pressing it again leaves none", async () => {
    await mount([plain("alpha", { selected: true }), plain("beta"), plain("gamma")], { mode: "single" })

    const heard = selectionChanges()

    click("beta-text")
    expect(said()).toEqual([["alpha", false, "false"], ["beta", true, "true"], ["gamma", false, "false"]])
    expect(heard).toEqual([{ values: ["beta"], selected: ["beta"], deselected: ["alpha"] }])

    click("beta-text")
    expect(said()).toEqual([["alpha", false, "false"], ["beta", false, "false"], ["gamma", false, "false"]])
    expect(heard.at(-1)).toEqual({ values: [], selected: [], deselected: ["beta"] })
    expect(heard.length).toBe(2)
  })

  it("single: a disabled tag rendered selected gives the selection up to the tag chosen", async () => {
    await mount([
      plain("alpha", { selected: true, disabled: true, posts: "picked" }), plain("beta", { posts: "picked" })
    ], { mode: "single" })

    const heard = selectionChanges()

    click("beta-text")

    expect(said()).toEqual([["alpha", false, "false"], ["beta", true, "true"]])
    expect([el("alpha-selection").checked, el("beta-selection").checked]).toEqual([false, true])
    expect(heard).toEqual([{ values: ["beta"], selected: ["beta"], deselected: ["alpha"] }])
  })

  it("Space and Enter on a focused tag toggle it and take the key", async () => {
    await mount([plain("alpha"), plain("beta")], { mode: "multiple" })

    const space = new KeyboardEvent("keydown", { key: " ", bubbles: true, cancelable: true })
    const enter = new KeyboardEvent("keydown", { key: "Enter", bubbles: true, cancelable: true })

    el("alpha").focus()
    el("alpha").dispatchEvent(space)
    expect(said()[0]).toEqual(["alpha", true, "true"])
    expect(space.defaultPrevented).toBe(true)

    el("alpha").dispatchEvent(enter)
    expect(said()[0]).toEqual(["alpha", false, "false"])
    expect(enter.defaultPrevented).toBe(true)
    expect(document.activeElement).toBe(el("alpha"))
  })

  it("Space and Enter from a tag's remove button select nothing and stay the button's", async () => {
    await mount([plain("alpha"), plain("beta")], { mode: "multiple" })

    const heard = selectionChanges()
    const keys = [" ", "Enter"].map((key) => new KeyboardEvent("keydown", { key, bubbles: true, cancelable: true }))

    el("alpha-remove").focus()
    keys.forEach((key) => el("alpha-remove").dispatchEvent(key))

    expect(said()[0]).toEqual(["alpha", false, "false"])
    expect(keys.map((key) => key.defaultPrevented)).toEqual([false, false])
    expect(heard).toEqual([])
  })

  it("a held key toggles once, and a chord with Ctrl, Alt or Meta is left to the page", async () => {
    await mount([plain("alpha")], { mode: "multiple" })

    const heard = selectionChanges()
    const key = (options) => new KeyboardEvent("keydown", { key: " ", bubbles: true, cancelable: true, ...options })
    const held = key({ repeat: true })
    const chords = [key({ ctrlKey: true }), key({ altKey: true }), key({ metaKey: true })]

    el("alpha").focus()
    el("alpha").dispatchEvent(key())
    el("alpha").dispatchEvent(held)

    expect(said()).toEqual([["alpha", true, "true"]])
    expect(held.defaultPrevented).toBe(true) // still no scroll

    chords.forEach((chord) => el("alpha").dispatchEvent(chord))

    expect(said()).toEqual([["alpha", true, "true"]])
    expect(chords.map((chord) => chord.defaultPrevented)).toEqual([false, false, false])
    expect(heard.length).toBe(1)
  })

  it("a link tag is never selected: its click and its Enter follow the link, and Space is left alone", async () => {
    await mount([tag("rails", { href: "#rails" }), plain("ruby")], { mode: "multiple" })

    const followed = []
    const heard = selectionChanges()
    const space = new KeyboardEvent("keydown", { key: " ", bubbles: true, cancelable: true })

    el("group").addEventListener("click", (event) => {
      const link = event.target.closest("a")

      if (link) followed.push(link.getAttribute("href"))
      event.preventDefault()
    })

    click("rails-link")
    click("rails") // the tag's own padding
    el("rails").focus()
    pressOn(el("rails"), "Enter")
    el("rails").dispatchEvent(space)

    expect(followed).toEqual(["#rails", "#rails"])
    expect(said()).toEqual([["rails", false, null], ["ruby", false, "false"]])
    expect(space.defaultPrevented).toBe(false)
    expect(heard).toEqual([])
  })

  it("the remove button removes its tag and selects none, a refused removal included", async () => {
    await mount([plain("alpha"), plain("beta"), plain("gamma")], { mode: "multiple" })

    const heard = selectionChanges()

    click("alpha-remove")

    expect(el("alpha")).toBeNull()
    expect(said()).toEqual([["beta", false, "false"], ["gamma", false, "false"]])

    el("group").addEventListener("poetry:tag-group:remove", (event) => event.preventDefault())
    click("beta-remove")

    expect(said()).toEqual([["beta", false, "false"], ["gamma", false, "false"]])
    expect(heard).toEqual([])
  })

  it("a click on a control inside a tag keeps its own job", async () => {
    await mount([plain("alpha")], { mode: "multiple" })

    el("alpha-text").insertAdjacentHTML("afterend", `
      <button type="button" id="alpha-more"><span id="alpha-more-text">more</span></button>
      <span id="alpha-menu" role="button" tabindex="0">menu</span>`)

    for (const id of ["alpha-more", "alpha-more-text", "alpha-menu"]) {
      click(id)
      expect(said(), id).toEqual([["alpha", false, "false"]])
    }

    click("alpha-text")
    expect(said()).toEqual([["alpha", true, "true"]])
  })

  it("a click that ends a text selection in the tag selects nothing", async () => {
    await mount([plain("alpha"), plain("beta")], { mode: "multiple" })

    window.getSelection().selectAllChildren(el("alpha-text"))
    click("alpha-text")
    expect(said()[0]).toEqual(["alpha", false, "false"])

    // Words selected in another tag are no reason to hold this one back.
    click("beta-text")
    expect(said()[1]).toEqual(["beta", true, "true"])

    window.getSelection().removeAllRanges()
    click("alpha-text")
    expect(said()[0]).toEqual(["alpha", true, "true"])
  })

  it("a click outside every tag, on the grid itself, selects nothing", async () => {
    await mount([plain("alpha")], { mode: "multiple" })

    const heard = selectionChanges()
    const raised = []

    application.handleError = (error) => raised.push(error)
    click("group")

    expect(said()).toEqual([["alpha", false, "false"]])
    expect(heard).toEqual([])
    expect(raised).toEqual([])
  })

  it("a disabled tag ignores a click, Space and Enter and keeps the state it was rendered with", async () => {
    await mount([
      plain("alpha", { selected: true, disabled: true }), plain("beta", { disabled: true }), plain("gamma")
    ], { mode: "multiple" })

    const heard = selectionChanges()
    const space = new KeyboardEvent("keydown", { key: " ", bubbles: true, cancelable: true })

    for (const id of ["alpha", "beta"]) {
      click(`${id}-text`)
      el(id).focus()
      pressOn(el(id), " ")
      pressOn(el(id), "Enter")
    }
    el("beta").dispatchEvent(space)

    expect(said()).toEqual([["alpha", true, "true"], ["beta", false, "false"], ["gamma", false, "false"]])
    expect(space.defaultPrevented).toBe(false)
    expect(heard).toEqual([])
  })

  it("multiple: each tag's checkbox follows it, and the form hears one change from the pressed one", async () => {
    await mountInForm([
      plain("alpha", { selected: true, posts: "picked[]" }), plain("beta", { posts: "picked[]" })
    ], { mode: "multiple" })

    const posted = () => new FormData(el("form")).getAll("picked[]")
    const changed = []

    el("form").addEventListener("change", (event) => changed.push(event.target.id))

    click("beta-text")
    expect([el("alpha-selection").checked, el("beta-selection").checked]).toEqual([true, true])
    expect(posted()).toEqual(["alpha", "beta"])
    expect(changed).toEqual(["beta-selection"])

    click("alpha-text")
    expect([el("alpha-selection").checked, el("beta-selection").checked]).toEqual([false, true])
    expect(posted()).toEqual(["beta"])
    expect(changed).toEqual(["beta-selection", "alpha-selection"])
  })

  it("single: one change is heard for the gesture though two checkboxes moved, and one value posts", async () => {
    await mountInForm([
      plain("alpha", { selected: true, posts: "picked" }), plain("beta", { posts: "picked" })
    ], { mode: "single" })

    const changed = []

    el("form").addEventListener("change", (event) => changed.push(event.target.id))
    click("beta-text")

    expect(new FormData(el("form")).getAll("picked")).toEqual(["beta"])
    expect(changed).toEqual(["beta-selection"])
  })

  it("a form reset puts the tags back to the selection that was rendered", async () => {
    await mountInForm([
      plain("alpha", { selected: true, posts: "picked[]" }), plain("beta", { posts: "picked[]" }), plain("gamma")
    ], { mode: "multiple" })

    const heard = selectionChanges()

    click("alpha-text")
    click("beta-text")
    click("gamma-text")
    expect(said()).toEqual([["alpha", false, "false"], ["beta", true, "true"], ["gamma", true, "true"]])

    el("form").reset()

    // The tags with a checkbox follow it; gamma has none to go back to.
    await vi.waitFor(() => {
      expect(said()).toEqual([["alpha", true, "true"], ["beta", false, "false"], ["gamma", true, "true"]])
    })
    expect([el("alpha-selection").checked, el("beta-selection").checked]).toEqual([true, false])
    expect(heard.length).toBe(3) // the reset is the form's doing: no selection-change
  })

  it("a reset an app prevented changes nothing, not a tag whose checkbox a script ticked", async () => {
    await mountInForm([plain("alpha", { posts: "picked[]" }), plain("beta", { posts: "picked[]" })], { mode: "multiple" })

    click("alpha-text")
    el("beta-selection").checked = true
    el("form").addEventListener("reset", (event) => event.preventDefault())
    el("form").reset()
    await new Promise((resolve) => setTimeout(resolve, 50))

    expect(said()).toEqual([["alpha", true, "true"], ["beta", false, "false"]])
  })

  it("a group taken off the page no longer follows its form's reset", async () => {
    await mountInForm([plain("alpha", { posts: "picked[]" })], { mode: "multiple" })

    const group = el("group")
    const row = el("alpha")
    const input = el("alpha-selection")

    click("alpha-text")
    group.remove()
    await nextFrame()

    input.checked = false
    el("form").reset()
    await new Promise((resolve) => setTimeout(resolve, 50))

    expect(row.hasAttribute("data-selected")).toBe(true)
  })

  it("connect derives aria-selected and the checkbox from data-selected again", async () => {
    await mount([
      tag("alpha", { selected: true, aria: false, posts: "picked[]", checked: false }),
      tag("beta", { selected: false, aria: false, posts: "picked[]", checked: true }),
      tag("rails", { href: "#rails" })
    ], { mode: "multiple" })

    expect(said()).toEqual([["alpha", true, "true"], ["beta", false, "false"], ["rails", false, null]])
    expect([el("alpha-selection").checked, el("beta-selection").checked]).toEqual([true, false])
  })

  it("single: of two tags rendered selected, connect keeps the first", async () => {
    const heard = selectionChanges()

    await mount([plain("alpha"), plain("beta", { selected: true }), plain("gamma", { selected: true })],
      { mode: "single" })

    expect(said()).toEqual([["alpha", false, "false"], ["beta", true, "true"], ["gamma", false, "false"]])
    expect(heard).toEqual([])
  })

  it("multiple: connect keeps every tag rendered selected", async () => {
    await mount([plain("alpha", { selected: true }), plain("beta", { selected: true })], { mode: "multiple" })

    expect(said()).toEqual([["alpha", true, "true"], ["beta", true, "true"]])
  })

  it("a tag already in its state announces no state change on connect; a flip announces one", async () => {
    const flips = []

    el("host").addEventListener("poetry:state-change", (event) => flips.push([event.target.id, event.detail.state]))
    await mount([plain("alpha", { selected: true }), plain("beta")], { mode: "multiple" })

    expect(flips).toEqual([])

    click("beta-text")
    expect(flips).toEqual([["beta", "selected"]])
  })

  it("removing a selected tag says it left the selection; removing another says nothing", async () => {
    await mount([plain("alpha", { selected: true }), plain("beta"), plain("gamma", { selected: true })],
      { mode: "multiple" })

    const heard = selectionChanges()

    click("beta-remove")
    expect(heard).toEqual([])

    el("alpha").focus()
    pressOn(el("alpha"), "Delete")

    expect(el("alpha")).toBeNull()
    expect(heard).toEqual([{ values: ["gamma"], selected: [], deselected: ["alpha"] }])
    expect(document.activeElement).toBe(el("gamma"))
  })

  it("a selected tag with no remove button keeps its place and its selection under Delete and Backspace", async () => {
    await mount([
      plain("alpha", { selected: true, removable: false, posts: "picked[]" }), plain("beta")
    ], { mode: "multiple" })

    const heard = selectionChanges()
    const { heard: removed, raised } = removals()

    el("alpha").focus()
    pressOn(el("alpha"), "Delete")
    pressOn(el("alpha"), "Backspace")

    expect(said()).toEqual([["alpha", true, "true"], ["beta", false, "false"]])
    expect(el("alpha-selection").checked).toBe(true)
    expect([heard, removed, raised]).toEqual([[], [], []])

    pressOn(el("alpha"), " ") // the selection keys are still the tag's
    expect(said()).toEqual([["alpha", false, "false"], ["beta", false, "false"]])
  })

  it("removing a tag in a group that does not select says nothing of a selection", async () => {
    await mount([tag("alpha", { selected: true })])

    const heard = selectionChanges()

    click("alpha-remove")

    expect(el("alpha")).toBeNull()
    expect(heard).toEqual([])
  })

  it("aria-multiselectable is a multiple grid's alone, and goes with the last tag", async () => {
    await mount([plain("alpha")], { mode: "single" })
    expect(el("group").hasAttribute("aria-multiselectable")).toBe(false)

    await mount([plain("alpha")], { mode: "multiple" })
    expect(el("group").getAttribute("aria-multiselectable")).toBe("true")

    click("alpha-remove")

    expect(el("group").getAttribute("role")).toBe("group")
    expect(el("group").hasAttribute("aria-multiselectable")).toBe(false)
  })

  it("a gesture says the count once, in the words the group was given", async () => {
    await mount([plain("alpha", { selected: true }), plain("beta"), plain("gamma")], { mode: "single" })

    const { spoken, stop } = listen()

    click("beta-text") // alpha gives way to beta: two tags written, one count said
    await vi.waitFor(() => expect(polite()).toBe("1 selected"))
    await new Promise((resolve) => setTimeout(resolve, 250))
    stop()

    expect(spoken).toEqual(["1 selected"])

    await mount([plain("alpha", { selected: true }), plain("beta")], { mode: "multiple", label: "%{count} chosen" })
    click("beta-text")

    await vi.waitFor(() => expect(polite()).toBe("2 chosen"))
  })

  it("removing a selected tag says no count", async () => {
    await mount([plain("alpha", { selected: true }), plain("beta")], { mode: "multiple" })

    const { spoken, stop } = listen()

    click("alpha-remove")
    await new Promise((resolve) => setTimeout(resolve, 350))
    stop()

    expect(spoken).toEqual([])
  })

  it("a click something inside the tag already answered selects nothing", async () => {
    await mount([plain("alpha")], { mode: "multiple" })

    el("alpha-text").addEventListener("click", (event) => event.preventDefault(), { once: true })
    click("alpha-text")
    expect(said()).toEqual([["alpha", false, "false"]])

    click("alpha-text")
    expect(said()).toEqual([["alpha", true, "true"]])
  })

  // The tag that holds the group's Tab stop wears tabindex 0, as a
  // control does: it is the tag itself, not a control inside it.
  it("a click on the tag that is the Tab stop selects it", async () => {
    await mount([plain("alpha")], { mode: "multiple" })

    el("alpha").setAttribute("tabindex", "0")
    click("alpha-text")

    expect(said()).toEqual([["alpha", true, "true"]])
  })

  // A scrolling region a keyboard can reach wears tabindex 0, as a control
  // does: it is outside the tag, so the click is still the tag's.
  it("a group inside a focusable region still selects its own tags", async () => {
    el("host").innerHTML = `<div id="around" tabindex="0">${groupMarkup([plain("alpha")], { mode: "multiple" })}</div>`
    await nextFrame()

    click("alpha-text")

    expect(said()).toEqual([["alpha", true, "true"]])
  })

  // A plain click leaves a caret where it landed: a selection, but a
  // collapsed one, with no words in it.
  it("the caret a click leaves in the tag holds nothing back", async () => {
    await mount([plain("alpha")], { mode: "multiple" })

    window.getSelection().collapse(el("alpha-text").firstChild, 1)
    click("alpha-text")

    expect(said()).toEqual([["alpha", true, "true"]])
  })

  it("a link tag wearing a selected mark it should not have is counted in no selection", async () => {
    await mount([tag("rails", { href: "#rails", selected: true, aria: false }), plain("ruby")], { mode: "multiple" })

    const heard = selectionChanges()

    click("ruby-text")
    expect(heard).toEqual([{ values: ["ruby"], selected: ["ruby"], deselected: [] }])

    click("rails-remove")
    expect(heard.length).toBe(1)
  })
  // What Turbo dispatches for every attribute a morph would sync; the
  // guard cancels it for what the client owns.
  const morphKeeps = (id, attributeName) => {
    const event = new CustomEvent("turbo:before-morph-attribute", {
      bubbles: true, cancelable: true, detail: { attributeName, mutationType: "update" }
    })

    el(id).dispatchEvent(event)
    return event.defaultPrevented
  }

  it("a Turbo morph keeps the tag a person toggled and lets an untouched tag follow the server", async () => {
    await mount([
      plain("alpha", { posts: "picked[]" }), plain("beta", { selected: true, posts: "picked[]" })
    ], { mode: "multiple" })

    click("alpha-text")
    await nextFrame() // the guard's observer delivers in a microtask

    expect(["data-selected", "aria-selected"].map((name) => morphKeeps("alpha", name))).toEqual([true, true])
    expect(morphKeeps("alpha-selection", "checked")).toBe(true)
    expect(["data-selected", "aria-selected"].map((name) => morphKeeps("beta", name))).toEqual([false, false])
    expect(morphKeeps("beta-selection", "checked")).toBe(false)
  })

  describe("a selection that posts, under a morph", () => {
    const page = (mode, ...selected) =>
      groupMarkup(["alpha", "beta", "gamma"].map((id) => tag(id, { selected: selected.includes(id), posts: "picked[]" })), { mode })
    const start = async (mode, ...selected) => {
      el("host").innerHTML = `<form id="form">${page(mode, ...selected)}</form>`
      await nextFrame()
    }
    const serve = (mode, ...selected) => morphChildren(el("form"), page(mode, ...selected))
    const press = async (id) => {
      el(`${id}-text`).click()
      await nextFrame()
    }
    const drawn = () => ["alpha", "beta", "gamma"].filter((id) => {
      expect(el(id).getAttribute("aria-selected")).toBe(String(el(id).hasAttribute("data-selected")))
      return el(id).hasAttribute("data-selected")
    })
    const posts = () => new FormData(el("form")).getAll("picked[]")
    const expectBoth = (...ids) => {
      expect(drawn()).toEqual(ids)
      expect(posts()).toEqual(ids)
    }

    it("no one touched is the server's, drawn and posted", async () => {
      await start("multiple", "alpha")

      await serve("multiple", "beta", "gamma")

      expectBoth("beta", "gamma")
    })

    it("keeps each tag a person toggled, and takes the server's for the rest", async () => {
      await start("multiple", "alpha")
      await press("beta")

      await serve("multiple", "gamma")

      expectBoth("beta", "gamma")
    })

    it("follows the server where a person changed and changed back, or it came to agree", async () => {
      await start("multiple")
      await press("alpha")
      await press("alpha")
      await press("beta")

      await serve("multiple", "alpha", "beta")
      expectBoth("alpha", "beta")

      await serve("multiple", "gamma")
      expectBoth("gamma")
    })

    it("single stays one tag: the person's while it differs, then the server's", async () => {
      await start("single", "alpha")
      await press("beta")

      await serve("single", "gamma")
      expectBoth("beta")

      await serve("single", "beta")
      expectBoth("beta")

      await serve("single", "alpha")
      expectBoth("alpha")
    })

    it("a reset after a morph gives what the server rendered last", async () => {
      await start("single", "alpha")
      await press("beta")
      await serve("single", "gamma")

      el("form").reset()
      await new Promise((resolve) => requestAnimationFrame(() => resolve()))

      expectBoth("gamma")
    })
  })
})
