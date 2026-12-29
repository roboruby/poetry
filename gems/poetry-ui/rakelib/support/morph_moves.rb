# frozen_string_literal: true

require_relative "morph_order_page"
require_relative "morph_orders"

# The morph state gate's choices with no id (rake test:morph_state), on the
# page of the fields a person types in (/mgate/orders): native controls and
# Poetry's own, in the order the order cookie names. A morph pairs them by
# their place, or builds them anew where a component made its ids up.
#
# What is chosen in one is in that one alone after every render: what it
# shows, its aria and what it posts are one choice, with the focus. It goes
# when its field goes, never shows up in another, and no render tells an
# app of a change. Rows that post under one name are told apart by their
# words; where they have none, a choice stays while as many are rendered
# and is let go otherwise.
class PoetryMorphMoves
  # What each field shows and posts, by its name: one text where the two
  # are the same. And the name of the one that has focus.
  READ = <<~JS
    (() => {
      const said = {}
      const values = (elements) => [...elements].map((element) => element.dataset.value ?? element.value).join()
      const posts = (root) => [...root.querySelectorAll("[name]")].flatMap((control) => {
        if (control.type === "checkbox" || control.type === "radio") return control.checked ? [control.value] : []
        if (control instanceof HTMLSelectElement) return [...control.selectedOptions].map((option) => option.value)
        return control.type === "hidden" && control.value === "0" ? [] : [control.value]
      }).filter(Boolean).join()
      const shows = (root) => {
        const on = root.querySelectorAll("[role=checkbox][aria-checked=true], [role=switch][aria-checked=true]").length
        const text = root.querySelector("[data-slot=select-value], [data-slot=combobox-value]")?.textContent.trim()
        const chips = root.querySelector("[data-slot=combobox-chips]")?.querySelectorAll("[data-slot=combobox-chip]")
        const slider = [...root.querySelectorAll("[role=slider]")].map((thumb) => thumb.getAttribute("aria-valuenow"))
        const parts = [
          ...[...root.querySelectorAll("input[type=checkbox]:not([aria-hidden])")].filter((box) => box.checked).map(() => "1"),
          ...Array(on).fill("1"), text === "None" ? "" : text, chips && values(chips), slider.join(),
          values(root.querySelectorAll("[role=radio][aria-checked=true], [data-slot=tag-group-tag][aria-selected=true]")),
          [...root.querySelectorAll("[aria-selected=true] [data-date]")].map((day) => day.dataset.date).join()
        ]
        return parts.filter(Boolean).join()
      }
      for (const root of document.querySelectorAll("[data-gate-field]")) {
        const native = !root.querySelector("[data-slot]")
        const shown = native ? posts(root) : shows(root)
        said[root.dataset.gateField] = shown === posts(root) ? shown : `${shown} = ${posts(root)}`
      }
      said.focus = document.activeElement.closest("[data-gate-field]")?.dataset.gateField ?? ""
      return said
    })()
  JS

  # A person's press in a field.
  CHOOSE = <<~JS
    const [name, kind] = arguments
    const root = document.querySelector(`[data-gate-field="${name}"]`)
    const told = (control) => { for (const type of ["input", "change"]) control.dispatchEvent(new Event(type, { bubbles: true })) }
    const click = (selector) => { const stop = root.querySelector(selector); stop.focus(); stop.click() }
    const step = () => {
      root.querySelector("[role=slider]").focus()
      root.querySelector("[role=slider]").dispatchEvent(new KeyboardEvent("keydown", { key: "ArrowRight", bubbles: true }))
    }
    const native = (write) => { const control = root.querySelector("select, input"); control.focus(); write(control); told(control) }
    const presses = {
      tick: () => click("input"), pick: () => click("input[value=b]"),
      list: () => native((select) => { select.value = "b" }), lists: () => native((select) => { select.options[1].selected = true }),
      level: () => native((range) => { range.value = 40 }), box: () => click("button"), switch: () => click("button"),
      group: () => click("[data-value=b]"), select: () => click("[data-slot=select-item][data-value=b]"),
      combo: () => click("[data-slot=combobox-item][data-value=b]"), slider: step, span: step,
      tags: () => click("[data-slot=tag-group-tag][data-value=b]"), day: () => click("[data-date='2026-06-20']"),
      chore: () => {
        click("input"); click("[role=switch]"); click("[data-slot=select-item][data-value=b]"); step()
      }
    }
    Object.assign(presses, { selects: presses.select, combos: presses.combo, loaded: presses.combo, picker: presses.day, blank: presses.chore })
    presses[kind]()
  JS

  # What is chosen in each kind, and what is in one no one has touched.
  KINDS = {
    "tick" => ["1", ""], "pick" => ["b", ""], "list" => %w[b a], "lists" => ["b", ""], "level" => %w[40 10],
    "box" => ["1", ""], "switch" => ["1", ""], "group" => ["b", ""], "select" => ["b", ""], "selects" => ["b", ""],
    "combo" => ["b", ""], "combos" => ["b", ""], "loaded" => ["b", ""], "slider" => %w[11 10],
    "span" => %w[11,60 10,60],
    "tags" => ["b", ""], "day" => ["2026-06-20", ""], "picker" => ["2026-06-20", ""], "chore" => ["1,1,b,11", "10"]
  }.freeze

  # The kinds whose focus is in the field itself once a press is done: a
  # day and a tag are parts of one, and a list gives its focus back.
  FOCUSED = %w[tick pick list lists level box switch group slider span chore].freeze

  # A frame and a stream say on their own when a morph sets out and is
  # done: a field put in and two that change places show it.
  MOVED = PoetryMorphOrders::PAGES.values_at(1, 2).freeze

  # @param session [Capybara::Session]
  def initialize(session)
    @session = session
    @page = PoetryMorphOrderPage.new(session)
    @failures = []
  end

  # @return [Array<String>] what went wrong, a line for each step
  def failures
    PoetryMorphOrderPage::RENDERS.each_key do |part|
      pages = part == "page" ? PoetryMorphOrders::PAGES : MOVED
      KINDS.each_key { |kind| pages.each { |from, to| moved(part, kind, from, to) } }
      alike(part)
    end
    @failures
  ensure
    @page.leave
  end

  private

  def moved(part, kind, from, to)
    chosen, untouched = KINDS.fetch(kind)
    own = "#{kind}1"
    names = to.map { |number| kind + number }

    @page.start(from.map { |number| kind + number }, part)
    choose(own, kind)
    step = "the #{part}, #{kind}, #{from.join} to #{to.join}"
    expect("#{step}, before", { own => chosen })
    serve(step, names)
    wanted = names.to_h { |name| [name, name == own ? chosen : untouched] }
    wanted["focus"] = names.include?(own) ? own : "" if FOCUSED.include?(kind)
    expect(step, wanted)
  end

  # Rows nothing tells apart.
  def alike(part)
    chosen, untouched = KINDS.fetch("chore")
    says = { %w[blank1 blank2] => [untouched, chosen], %w[blank0 blank1 blank2] => [untouched] * 3,
             %w[blank2] => [untouched] }
    says.each do |to, wanted|
      @page.start(%w[blank1 blank2], part)
      choose("blank2", "blank")
      step = "the #{part}, rows nothing tells apart, #{to.size} of them"
      serve(step, to)
      expect(step, to.zip(wanted).to_h)
    end
  end

  def choose(name, kind)
    @session.execute_script(CHOOSE, name, kind)
    @page.settle
  end

  def serve(step, names)
    told = @page.serve(names)
    @failures << "moves path: #{step}: the render sent #{told.inspect}" if told.any?
  end

  def expect(step, wanted)
    found = @session.evaluate_script(READ)
    wrong = wanted.reject { |name, state| found[name] == state }
    return if wrong.empty?

    said = wrong.map { |name, state| "#{name} is #{found[name].inspect}, not #{state.inspect}" }
    @failures << "moves path: #{step}: #{said.join("; ")}"
  end
end
