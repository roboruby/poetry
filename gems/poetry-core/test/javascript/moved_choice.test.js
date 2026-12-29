import { afterEach, beforeEach, describe, expect, it } from "vitest"
import { Application } from "@hotwired/stimulus"
import { registerPoetryControllers } from "@poetry/controllers"
import { broughtTo, isChoiceMoving, servedOption } from "@poetry/controllers/helpers/moved_choice"
import { letGoOfTyped } from "@poetry/controllers/helpers/typed_text"
import { morphChildren } from "./support/morph"

// A choice stays with its own field where a morph pairs the elements by
// their place, as the one here does: nothing below is given an id but
// where a test says so. The browser gate proves the same with real
// morphs, and with Poetry's own controls (rake test:morph_state in
// poetry-ui).

const settled = () => new Promise((resolve) => setTimeout(resolve, 0))
const all = () => [...document.querySelectorAll("input:not([type=hidden]), select")]
const tick = (name, { value = "1", on = false } = {}) => `<p><input type="checkbox" name="${name}" value="${value}" ${on ? "checked" : ""}></p>`
const radios = (name, values = ["a", "b", "c"], on = "") =>
  `<p>${values.map((value) => `<input type="radio" name="${name}" value="${value}" ${value === on ? "checked" : ""}>`).join("")}</p>`
const options = (values, on) => values.map((value) => `<option value="${value}" ${on.includes(value) ? "selected" : ""}>${value}</option>`).join("")
const list = (name, values = ["a", "b", "c"], on = "") => `<p><select name="${name}">${options(values, [on])}</select></p>`
const lists = (name, values = ["a", "b", "c"], on = []) => `<p><select name="${name}" multiple>${options(values, on)}</select></p>`
const range = (name, value = 10) => `<p><input type="range" name="${name}" value="${value}"></p>`
const row = (words, more = "") => `<div><span>${words}</span><input type="checkbox" name="rows[][done]">${more}</div>`

// What is chosen, by name, in the order of the page.
const says = () => {
  const said = []
  for (const control of all()) {
    const chosen = control instanceof HTMLSelectElement
      ? [...control.selectedOptions].map((option) => option.value).join("+")
      : ["checkbox", "radio"].includes(control.type) ? (control.checked ? control.value : "") : control.value

    if (said.at(-1)?.[0] === control.name && control.type === "radio") said.at(-1)[1] += chosen
    else said.push([control.name, chosen])
  }
  return said.map((pair) => pair.join("=")).join(" ")
}
const ticks = () => [...document.querySelectorAll("input[type=checkbox]")].map((box) => box.checked)

describe("a choice through a morph", () => {
  let application
  let heard

  const start = async (html) => {
    document.body.innerHTML = `<main>${html}</main>`
    await settled()
    heard = []
  }
  const hear = (event) => heard?.push(event.type)
  const serve = (html) => morphChildren(document.body, `<main>${html}</main>`)

  beforeEach(() => {
    application = Application.start()
    registerPoetryControllers(application)
    for (const name of ["input", "change"]) document.addEventListener(name, hear)
  })
  afterEach(async () => {
    for (const name of ["input", "change"]) document.removeEventListener(name, hear)
    document.body.replaceChildren()
    await settled()
    application.stop()
  })

  describe("goes with its field, tells no one, and a reset gives the server's last", () => {
    const kinds = {
      tick: [tick, (box) => { box.checked = true }, "1", ""],
      radio: [radios, (button) => { button.parentElement.children[1].checked = true }, "b", ""],
      select: [list, (select) => { select.value = "b" }, "b", "a"],
      "select of several": [lists, (select) => { select.options[1].selected = true }, "b", ""],
      range: [range, (input) => { input.value = "40" }, "40", "10"]
    }

    it.each(Object.entries(kinds))("%s", async (_kind, [field, choose, chosen, untouched]) => {
      const page = (...names) => `<form>${names.map((name) => field(name)).join("")}</form>`

      await start(page("x", "y"))
      choose(all()[0])
      await serve(page("n", "x", "y"))
      expect(says()).toBe(`n=${untouched} x=${chosen} y=${untouched}`)

      await serve(page("y", "x"))
      expect(says()).toBe(`y=${untouched} x=${chosen}`)
      document.querySelector("form").reset()
      expect(says()).toBe(`y=${untouched} x=${untouched}`)

      choose(all().at(-1))
      await serve(page("y"))
      expect(says()).toBe(`y=${untouched}`)
      expect(heard).toEqual([])
    })
  })

  it("knows a row by its words, not by the token of a form in it", async () => {
    const token = (value) => `<button></button><input type="hidden" name="authenticity_token" value="${value}">`

    await start(row("A", token("1")) + row("B", token("2")))
    all()[0].checked = true
    await serve(row("B", token("3")) + row("A", token("4")))
    expect(ticks()).toEqual([false, true])
  })

  it("stays the person's while the server says another, and is the server's again once they agree", async () => {
    await start(list("x", ["a", "b", "c"], "a"))
    all()[0].value = "b"
    await serve(list("x", ["a", "b", "c"], "c"))
    expect(says()).toBe("x=b")

    await serve(list("x", ["a", "b", "c"], "b"))
    await serve(list("x", ["a", "b", "c"], "a"))
    expect(says()).toBe("x=a")
  })

  it("an unticked box stays so where the server had it ticked", async () => {
    await start(tick("x", { on: true }) + tick("y", { on: true }))
    all()[0].checked = false
    await serve(tick("y", { on: true }) + tick("x", { on: true }))
    expect(says()).toBe("y=1 x=")
  })

  it("a box of a list goes by its value", async () => {
    const boxes = (...values) => values.map((value) => tick("ids[]", { value })).join("")

    await start(boxes("5", "6"))
    all()[0].checked = true
    await serve(boxes("4", "5", "6"))
    expect(ticks()).toEqual([false, true, false])
    await serve(boxes("4", "6"))
    expect(ticks()).toEqual([false, false])
  })

  it("a choice goes by the value it names, where an option comes before it", async () => {
    await start(list("x") + radios("y") + lists("z"))
    all()[0].value = "b"
    all()[2].checked = true
    all().at(-1).options[1].selected = true
    const more = ["n", "a", "b", "c"]
    await serve(list("x", more) + radios("y", more) + lists("z", more))
    expect(says()).toBe("x=b y=b z=b")
  })

  it("is let go where the field no longer offers it", async () => {
    await start(list("x", ["a", "b"]) + radios("y", ["a", "b"], "a"))
    all()[0].value = "b"
    all()[2].checked = true
    await serve(list("x", ["a", "c"]) + radios("y", ["a", "c"], "a"))
    expect(says()).toBe("x=a y=a")
  })

  it("each option of a select that takes several is a choice of its own", async () => {
    await start(lists("n") + lists("x", ["a", "b", "c"], ["a"]))
    all()[1].options[0].selected = false
    all()[1].options[1].selected = true
    await serve(lists("x", ["a", "b", "c"], ["a", "c"]))
    expect(says()).toBe("x=b+c")
  })

  it("a select left with nothing chosen stays so", async () => {
    await start(list("x") + list("y"))
    all()[0].selectedIndex = -1
    await serve(list("y") + list("x"))
    expect(says()).toBe("y=a x=")
  })

  it("goes by the form's action and by the nearest id around it", async () => {
    const form = (action) => `<form action="${action}">${tick("done")}</form>`

    await start(form("/1") + form("/2"))
    all()[0].checked = true
    await serve(form("/2") + form("/1"))
    expect(ticks()).toEqual([false, true])
    await serve(form("/2") + form("/3"))
    expect(ticks()).toEqual([false, false])
  })

  it("a control with an id is left to the morph, and a select with one still goes by its values", async () => {
    await start('<input type="checkbox" id="t" name="a"><select id="s" name="b"><option>a</option><option>b</option></select>')
    all()[0].checked = true
    all()[1].value = "b"
    await serve('<input type="checkbox" id="t" name="c"><select id="s" name="b"><option>n</option><option>a</option><option>b</option></select>')
    expect(says()).toBe("c=on b=b")
  })

  describe("in rows that post under one name", () => {
    it("goes with the words of its row, their links and their hidden inputs", async () => {
      const pages = [
        (name) => row(name), (name) => row(`<a href="/${name}">Open</a>`),
        (name) => row("Row", `<input type="hidden" name="rows[][id]" value="${name}">`)
      ]
      for (const page of pages) {
        await start(page("one") + page("two"))
        all()[0].checked = true
        await serve(page("two") + page("one"))
        expect(ticks()).toEqual([false, true])
        await serve(page("nil") + page("two") + page("one"))
        expect(ticks()).toEqual([false, false, true])
        await serve(page("two") + page("three"))
        expect(ticks()).toEqual([false, false])
      }
    })

    it("goes with its words from a row that stood alone, and to one", async () => {
      await start(row("one"))
      all()[0].checked = true
      await serve(row("nil") + row("one"))
      expect(ticks()).toEqual([false, true])
      await serve(row("one"))
      expect(ticks()).toEqual([true])
      await serve(row("two"))
      expect(ticks()).toEqual([false])
    })

    it("a name that counts places does not say which row it is", async () => {
      const counted = (...words) => words.map((word, index) => row(word).replace("rows[]", `rows[${index}]`)).join("")

      await start(counted("one", "two"))
      all()[0].checked = true
      await serve(counted("nil", "one", "two"))
      expect(ticks()).toEqual([false, true, false])
    })

    it("stays at its place among rows with the same words while there are as many, and is let go otherwise", async () => {
      await start(row("") + row(""))
      all()[1].checked = true
      await serve(row("") + row(""))
      expect(ticks()).toEqual([false, true])
      await serve(row("") + row("") + row(""))
      expect(ticks()).toEqual([false, false, false])
    })

    it("what is drawn in a row since is not among its words", async () => {
      const page = (...names) => names.map((name) => row(name, "<output>1</output><textarea name='t'></textarea>")).join("")

      await start(page("one", "two"))
      all()[0].checked = true
      document.querySelector("output").textContent = "2"
      await serve(page("two", "one"))
      expect(ticks()).toEqual([false, true])
    })

    it("a box with no name goes by its words too", async () => {
      const nameless = (...words) => words.map((word) => `<li><label><input type="checkbox"><span>${word}</span></label></li>`).join("")

      await start(nameless("one", "two"))
      all()[0].checked = true
      await serve(nameless("two", "one"))
      expect(ticks()).toEqual([false, true])
    })
  })

  it("takes the focus along, and lets go of one whose field is gone", async () => {
    await start(tick("x") + radios("y"))
    all()[0].focus()
    await serve(tick("n") + tick("x") + radios("y"))
    expect(document.activeElement).toBe(document.querySelector("[name=x]"))

    await serve(tick("n") + radios("y"))
    expect(document.activeElement).toBe(document.body)

    all()[2].focus()
    await serve(radios("y"))
    expect(document.activeElement).toBe(all()[1])
  })

  it("keeps the focus in a box nothing tells from the others", async () => {
    await start(row("") + row(""))
    all()[0].focus()
    await serve(row("") + row("") + row(""))
    expect(document.activeElement).toBe(all()[0])
  })

  it("is let go with a part of the page that is another's now", async () => {
    await start(`<div>${tick("x")}</div>`)
    all()[0].checked = true
    document.querySelector("main").addEventListener("turbo:before-morph-element", () => letGoOfTyped(document.querySelector("div")), { once: true })
    await serve(`<div>${tick("x")}</div>`)
    expect(ticks()).toEqual([false])
  })

  it("a choice the morph does not reach is left as it is", async () => {
    await start(row("one") + row("two"))
    all()[0].checked = true
    document.querySelector("main").addEventListener("turbo:before-morph-element", (event) => event.preventDefault())
    await serve(row("nil") + row("one") + row("two"))
    expect(ticks()).toEqual([true, false])
  })

  it("a day picked and picked back in a calendar is the server's", async () => {
    const calendar = (mode, attributes) => `<div data-controller="poetry--core--calendar" data-poetry--core--calendar-mode-value="${mode}"
      ${Object.entries(attributes).map(([name, value]) =>
        `data-poetry--core--calendar-${name}-value="${value}"`).join(" ")}>
        <input type="hidden" name="x"></div>`
    const single = (selected, served) => calendar("single", { month: "2026-06-01", selected, ...(served && { served }) })
    const range = (start, end, served) => calendar("range", { month: "2026-06-01", "range-start": start, "range-end": end, ...(served && { served }) })
    const moving = async (html) => {
      const said = []
      await start(html)
      document.querySelector("main").addEventListener("turbo:before-morph-element", ({ target }) => {
        if (target.matches("[data-controller]")) said.push(isChoiceMoving(target))
      })
      await serve(html)
      return said
    }

    expect(await moving(single("2026-06-10", "2026-06-10"))).toEqual([false])
    expect(await moving(single("2026-06-20", "2026-06-10"))).toEqual([true])
    expect(await moving(range("2026-06-05", "2026-06-10", "2026-06-05/2026-06-10"))).toEqual([false])
    expect(await moving(range("2026-06-05", "", "2026-06-05/2026-06-10"))).toEqual([true])
  })

  it("answers for nothing outside a morph", async () => {
    await start(tick("x"))
    all()[0].checked = true
    expect(isChoiceMoving(all()[0])).toBe(false)
    expect(broughtTo(all()[0])).toBeUndefined()
  })

  it("the option a select was rendered with is its last selected, or the first it can show", () => {
    const read = (html) => {
      document.body.innerHTML = html
      return servedOption(document.querySelector("select"))?.value
    }

    expect(read(`<select>${options(["a", "b"], ["b"])}</select>`)).toBe("b")
    expect(read('<select><option disabled value="a"><option value="b"></select>')).toBe("b")
    expect(read('<select size="2"><option value="a"></select>')).toBeUndefined()
  })
})
