# frozen_string_literal: true

# The morph state gate's last paths (rake test:morph_state), on a page of
# their own (/mgate/choices): the controls that draw a choice in several
# places and post it through a hidden control, and a table whose rows a
# person ticks. The picks cookie (a, b or c) is what the server has
# chosen; the rows cookie names the rows it renders, in their order.
#
# What a control shows, its marks, its aria, the value on its root and
# what it posts are one choice. It is the person's while it differs from
# what the server rendered last, and the server's otherwise; a reset gives
# the server's last. A tick stays with its own row. None of it sends an
# event an app would take for the person's.
class PoetryMorphChoices
  # What each control says, as one text: its value when all it is made of
  # agree, else each part with what it says.
  READ = <<~JS
    (() => {
      const posted = new FormData(document.getElementById("gate-choices"))
      const root = (name) => document.getElementById("gate-" + name)
      const agree = (parts) => {
        const said = Object.entries(parts).map(([name, value]) => [name, [value ?? ""].flat().join()])
        return new Set(said.map(([, value]) => value)).size === 1 ? said[0][1] : said.map((pair) => pair.join("=")).join(" ")
      }
      const values = (elements) => [...elements].map((element) => element.dataset.value)
      const posts = (name) => posted.getAll(name).concat(posted.getAll(name + "[]")).filter(Boolean)
      const day = (iso) => iso ? String(Number(iso.slice(-2))) : ""
      const days = (scope, selector) => [...scope.querySelectorAll(selector)].map((element) => day(element.dataset.date))

      const radio = root("radio")
      const listed = (name, kind) => {
        const control = root(name).closest(`[data-controller~="poetry--core--${kind}"]`)
        const chips = control.querySelector("[data-slot=combobox-chips]")
        const shown = control.querySelector(`[data-slot=${kind}-value]`)?.textContent.trim()
        const held = control.getAttribute(`data-poetry--core--${kind}-value-value`)
        const items = (state) => values(control.querySelectorAll(`[data-slot=${kind}-item]${state}`)).sort()
        return agree({
          shown: chips ? values(chips.querySelectorAll("[data-slot=combobox-chip]")).sort() : shown === "None" ? "" : shown.split(", ").sort(),
          aria: items("[aria-selected=true]"), marked: items("[data-selected]"),
          held: held.startsWith("[") ? JSON.parse(held).sort() : held, posts: posts(name).sort()
        })
      }
      // What a list loaded as one types shows and posts: the item of what
      // was picked goes with the list, its words do not.
      const loaded = (name) => {
        const control = root(name).closest("[data-controller~='poetry--core--combobox']")
        const chips = [...control.querySelectorAll("[data-slot=combobox-chip]")].map((chip) => chip.textContent.trim())
        const held = control.getAttribute("data-poetry--core--combobox-value-value")
        const shown = control.querySelector("[data-slot=combobox-value]")?.textContent.trim() ?? chips.sort().join()
        return shown + ": " + agree({ held: held.startsWith("[") ? JSON.parse(held).sort() : held, posts: posts(name).sort() })
      }
      const slider = (name) => {
        const control = root(name)
        const thumbs = [...control.querySelectorAll("[role=slider]")]
        const drawn = ["--slider-start", "--slider-end"].map((edge) => parseFloat(control.style.getPropertyValue(edge)))
        return agree({
          shown: control.querySelector("output").textContent.split("–").map((words) => parseInt(words)),
          aria: thumbs.map((thumb) => thumb.getAttribute("aria-valuenow")), drawn: thumbs.length > 1 ? drawn : drawn[1],
          held: JSON.parse(control.getAttribute("data-poetry--core--slider-value-value")), posts: posts(name)
        })
      }
      const calendar = (scope, name) => ({
        marked: days(scope, "[data-date][data-selected]"), aria: days(scope, "[aria-selected=true] [data-date]"),
        posts: posts(name).map(day)
      })
      const picker = root("picker")
      const typed = root("typed")
      const named = (text) => (text.match(/ (\\d+),/) || [])[1]
      const toggles = root("toggles")
      const number = root("number")

      const rows = [...document.querySelectorAll("#gate-rows tbody tr")]
      const box = (row) => row.querySelector("[data-slot=data-table-select-row]")
      const names = (test) => rows.filter(test).map((row) => row.cells[1].textContent.trim())
      const bar = document.querySelector("#gate-rows [data-slot=action-bar]")
      return {
        radio: agree({
          aria: values(radio.querySelectorAll("[aria-checked=true]")), marked: values(radio.querySelectorAll("[role=radio][data-checked]")),
          drawn: [...radio.querySelectorAll("[data-slot=radio-group-indicator]:not([hidden])")].map((dot) => dot.closest("[role=radio]").dataset.value),
          stop: values(radio.querySelectorAll("[tabindex='0']")), held: radio.getAttribute("data-poetry--core--radio-group-value-value"),
          posts: posts("radio")
        }),
        select: listed("select", "select"), selects: listed("selects", "select"),
        combobox: listed("combobox", "combobox"), comboboxes: listed("comboboxes", "combobox"),
        loaded: loaded("loaded"), loadeds: loaded("loadeds"),
        slider: slider("slider"), range: slider("range"),
        number: agree({ shown: number.value, posts: "$" + Number(posted.get("number")).toFixed(2) }),
        calendar: agree(calendar(root("calendar"), "calendar")),
        dates: agree({
          marked: [...days(root("dates"), "[data-range-start]"), ...days(root("dates"), "[data-range-end]")],
          posts: [day(posted.get("dates[start]")), day(posted.get("dates[end]"))]
        }),
        picker: agree({ label: named(picker.querySelector("[data-poetry--core--date-picker-target=label]").textContent), ...calendar(picker, "picker") }),
        typed: agree({ text: named(typed.querySelector("input[type=text]").value), ...calendar(typed, "typed") }),
        toggles: agree({ marked: values(toggles.querySelectorAll("[data-pressed]")), aria: values(toggles.querySelectorAll("[aria-checked=true]")) }),
        rows: agree({
          aria: names((row) => box(row).getAttribute("aria-checked") === "true"), marked: names((row) => box(row).hasAttribute("data-checked")),
          row: names((row) => row.getAttribute("aria-selected") === "true"),
          posts: new FormData(document.getElementById("gate-rows-form")).getAll("selected_ids[]")
        }),
        all: document.querySelector("#gate-rows [data-slot=data-table-select-all]").getAttribute("aria-checked"),
        bar: bar.hidden ? "" : bar.textContent.trim()
      }
    })()
  JS

  # Counts the morphs, and keeps the name of every event of a control.
  WATCH = <<~JS
    window.__mgateMorphs = 0; window.__mgateHeard = []
    document.addEventListener("turbo:morph", () => { window.__mgateMorphs += 1 })
    const controls = ["radio-group", "select", "combobox", "slider", "number-field", "calendar", "toggle-group", "checkbox"]
    for (const type of ["input", "change", "poetry:slider:commit", "poetry:number-field:commit",
                        "poetry:data-table:selection-change", ...controls.map((name) => `poetry:${name}:change`)]) {
      document.addEventListener(type, () => window.__mgateHeard.push(type))
    }
  JS

  # A person's presses: `value` (a, b or c) in every control that takes
  # one, and `value` pressed in those that take several.
  PRESS = <<~JS
    (value) => {
      const root = (name) => document.getElementById("gate-" + name)
      const date = { a: "2026-06-10", b: "2026-06-20", c: "2026-06-30" }[value]
      const press = (control, slot) => control.querySelector(`[data-slot=${slot}][data-value='${value}']`).click()
      const key = (thumb, name, times) => {
        for (let count = 0; count < times; count += 1) thumb.dispatchEvent(new KeyboardEvent("keydown", { key: name, bubbles: true }))
      }
      const amount = { a: 10, b: 20, c: 30 }[value]
      const slide = (thumb, to) => {
        const steps = to - Number(thumb.getAttribute("aria-valuenow"))
        key(thumb, steps < 0 ? "ArrowLeft" : "ArrowRight", Math.abs(steps))
      }

      press(root("radio"), "radio-group-item")
      for (const [name, kind] of [["select", "select"], ["selects", "select"], ["combobox", "combobox"], ["comboboxes", "combobox"]]) {
        press(root(name).closest(`[data-controller~="poetry--core--${kind}"]`), kind + "-item")
      }
      slide(root("slider").querySelector("[role=slider]"), amount)
      slide(root("range").querySelectorAll("[role=slider]")[0], amount)
      const number = root("number")
      number.value = String(amount)
      number.dispatchEvent(new Event("input", { bubbles: true }))
      number.dispatchEvent(new Event("blur"))
      for (const name of ["calendar", "picker"]) root(name).querySelector(`[data-date='${date}']`).click()
      const typed = root("typed").querySelector("input[type=text]")
      typed.value = `June ${amount}, 2026`
      typed.dispatchEvent(new Event("input", { bubbles: true }))
      press(root("toggles"), "toggle-group-item")
    }
  JS

  # The controls whose items carry the letter itself.
  LETTERED = %w[radio select selects combobox comboboxes toggles].freeze

  # Options the server answered a person's typing with, in the two lists
  # that load and in one that does not: each an item and its native
  # option.
  LOAD = <<~JS
    for (const name of ["loaded", "loadeds", "combobox"]) {
      const control = document.getElementById("gate-" + name).closest("[data-controller~='poetry--core--combobox']")
      const item = control.querySelector("[data-slot=combobox-item][data-value=b]")
      const answer = item.cloneNode(true)
      answer.id = `gate-${name}-answer`
      answer.dataset.value = "z"
      answer.querySelector("[data-slot=combobox-item-text]").textContent = "Zed"
      item.after(answer)
      control.querySelector("select").append(new Option("Zed", "z"))
    }
  JS

  # What each control says when the server has chosen a, b or c.
  RENDERED = { "a" => 10, "b" => 20, "c" => 30 }.to_h do |value, amount|
    day = amount.to_s
    one = LETTERED.to_h { |name| [name, value] }
    [value, one.merge("slider" => day, "range" => "#{amount},#{amount + 50}", "number" => "$#{amount}.00",
                      "calendar" => day, "dates" => "#{amount - 5},#{amount}", "picker" => day, "typed" => day)]
  end.freeze

  def initialize(session)
    @session = session
    @failures = []
  end

  # @return [Array<String>] what went wrong, a line for each step
  def failures
    untouched
    kept
    changed_back
    agreed
    loaded
    ticks
    ticked_row_gone
    @failures
  ensure
    @session.execute_script("document.cookie = 'picks=a; path=/'; document.cookie = 'rows=; path=/'")
  end

  private

  def untouched
    %w[a b c].permutation(2) do |from, to|
      start(from)
      serve(to)
      expect("untouched, #{from} to #{to}", RENDERED[to])
    end
  end

  # The person takes b where the server has a: b joins a where a control
  # takes several, and the range's low thumb moves alone.
  def kept
    mine = RENDERED["b"].merge("selects" => "a,b", "comboboxes" => "a,b", "range" => "20,60", "dates" => "5,10")
    start("a")
    press("b")
    expect("as the person left it", mine)
    serve("a")
    expect("the person's, the server says the same again", mine)
    serve("a")
    expect("the person's, the server says the same once more", mine)
    # The dates no one touched are the server's, and so is each value of a
    # list the person left alone.
    serve("c")
    expect("the person's, the server says another",
           mine.merge("selects" => "b,c", "comboboxes" => "b,c", "dates" => "25,30"))
    reset
    # A toggle group posts nothing, so a reset does not reach it.
    expect("the person's, the server says another, then a reset", RENDERED["c"].merge("toggles" => "b"))
  end

  # A toggle group a person has touched is theirs until a full render, so
  # what is asked of it is one item, whichever it is.
  def changed_back
    start("a")
    press("b")
    # Pressed again, b leaves the lists; a joins none, being there.
    @session.execute_script("(#{PRESS})('a')")
    %w[selects comboboxes].each { |name| lists_back_to_a(name) }
    expect("changed and changed back", RENDERED["a"].merge("range" => "10,60"))
    serve("b")
    expect("changed and changed back, then the server's", RENDERED["b"].merge("toggles" => "a"))
  end

  def lists_back_to_a(name)
    @session.execute_script(<<~JS)
      const control = document.getElementById("gate-#{name}").closest("[data-poetry--core--select-value-value], [data-poetry--core--combobox-value-value]")
      for (const value of ["b", "a"]) control.querySelector(`[role=option][data-value='${value}']`).click()
    JS
  end

  def agreed
    start("a")
    press("b")
    serve("b")
    # a, taken out by the server, was never the person's to keep.
    expect("the server came to agree", RENDERED["b"].except("range"))
    serve("c")
    expect("the server came to agree, then says another", RENDERED["c"].except("range").merge("toggles" => "b"))
  end

  # A render lists none of what was loaded, which says nothing of whether
  # it is still offered; a list that is all on the page does say so.
  def loaded
    start("a")
    @session.execute_script(LOAD)
    settle
    @session.execute_script("for (const answer of document.querySelectorAll('[id$=-answer]')) answer.click()")
    settle
    expect("a loaded option picked", { "loaded" => "Zed: z", "loadeds" => "Zed,a: a,z" })
    serve("a")
    expect("a loaded option, the server says the same again",
           { "loaded" => "Zed: z", "loadeds" => "Zed,a: a,z", "combobox" => "a" })
    serve("c")
    expect("a loaded option, the server says another",
           { "loaded" => "Zed: z", "loadeds" => "Zed,c: c,z", "combobox" => "c" })
    reset
    expect("a loaded option, then a reset", { "loaded" => "c: c", "loadeds" => "c: c" })
    serve("b")
    expect("a loaded option, a reset, then the server's", { "loaded" => "b: b", "loadeds" => "b: b" })
  end

  # A tick goes where its row goes, whatever the render does around it.
  def ticks
    start("a")
    tick("two")
    ticked = { "rows" => "two", "all" => "mixed", "bar" => "1 selected" }
    expect("a row ticked", ticked)
    ["one.two.three", "zero.one.two.three", "three.two.zero", "two.three"].each do |rows|
      serve("a", rows: rows)
      expect("a row ticked, the server says #{rows}", ticked)
    end
    serve("a", rows: "two")
    expect("the ticked row alone", ticked.merge("all" => "true"))
    serve("a", rows: "one.two")
    tick("two")
    expect("the tick taken back", { "rows" => "", "all" => "false", "bar" => "" })
  end

  # The render takes a ticked row away: the selection did change, and the
  # bar that counts it is told.
  def ticked_row_gone
    start("a")
    tick("one", "two")
    serve("a", rows: "two.three", heard: ["poetry:data-table:selection-change"])
    expect("one ticked row of two gone", { "rows" => "two", "all" => "mixed", "bar" => "1 selected" })
    serve("a", rows: "three", heard: ["poetry:data-table:selection-change"])
    expect("the last ticked row gone", { "rows" => "", "all" => "false", "bar" => "" })
    serve("a", rows: "two.three")
    expect("the row back", { "rows" => "", "all" => "false", "bar" => "" })
  end

  def start(value)
    cookies(value, "one.two.three")
    @session.visit("/mgate/choices")
    raise "choices path: the page never booted" unless @session.has_css?("html[data-poetry-ready]", wait: 10)

    @session.execute_script(WATCH)
    @step = "arrived with #{value}"
    expect(@step, RENDERED[value].merge("rows" => "", "all" => "false", "bar" => ""))
  end

  def serve(value, rows: "one.two.three", heard: [])
    cookies(value, rows)
    @session.execute_script("window.__mgateHeard = []; window.__mgateMorphs = 0; Turbo.session.refresh(location.href)")
    Timeout.timeout(10) { sleep 0.05 until @session.evaluate_script("window.__mgateMorphs") == 1 }
    settle
    told = @session.evaluate_script("window.__mgateHeard")
    return if told == heard

    @failures << "choices path: a render of #{value} with #{rows} sent #{told.inspect}, not #{heard.inspect}"
  end

  def press(value) = @session.execute_script("(#{PRESS})(#{value.to_json})").then { settle }

  def reset
    @session.execute_script("document.getElementById('gate-choices').reset()")
    settle
  end

  def tick(*names)
    names.each do |name|
      @session.find("#gate-rows tbody tr", text: /\A#{name}\z/).find("[data-slot=data-table-select-row]").click
    end
  end

  def cookies(picks, rows)
    @session.execute_script("document.cookie = 'picks=#{picks}; path=/'; document.cookie = 'rows=#{rows}; path=/'")
  end

  # Two frames: a reset is answered one frame after it.
  def settle
    @session.evaluate_async_script("requestAnimationFrame(() => requestAnimationFrame(() => arguments[0]()))")
  end

  def expect(step, wanted)
    found = @session.evaluate_script(READ)
    wrong = wanted.reject { |name, state| found[name] == state }
    return if wrong.empty?

    said = wrong.map { |name, state| "#{name} is #{found[name].inspect}, not #{state.inspect}" }
    @failures << "choices path: #{step}: #{said.join("; ")}"
  end
end
