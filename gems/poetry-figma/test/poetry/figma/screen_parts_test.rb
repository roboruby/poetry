# frozen_string_literal: true

require "test_helper"
require_relative "screen_facts"

# Which of a page component's parts its properties take (ScreenCompiler's
# slot_part, parts_used) and what a text property refuses to hold
# (structured?, inner): the reason a component is kept as layers names the
# first structure it found.
class ScreenPartsTest < Minitest::Test
  include ScreenFacts

  def compiled(library, element)
    compiler = screen_compiler_of(library)
    [instances(compiler.screen(page(element))).first, compiler.misses]
  end

  def button
    library_entry("button", layer("FRAME", "button", children: [text_layer("label", "Label")]),
                  code: { "texts" => { "Label" => { "to" => "content" } } })
  end

  def label_holding(*kids) = compiled(button, part("button", [0, 0, 80, 20], kids + [words("Save", [40, 0, 30, 20])]))

  # The first structure, however deep markup that is not one holds it.
  def test_the_reason_names_the_structure_inside_plain_markup
    found, misses = label_holding(el("span", [0, 0, 30, 20], [el("div", [0, 0, 20, 20], [words("A", [0, 0, 8, 20])])]))

    assert_nil found
    assert_equal ["Button: Label holds more than text in this page (a div)"], misses
  end

  # A component the library does not have is structure whatever its tag (a keyboard key in a label).
  def test_a_component_in_a_label_is_structure
    key = el("kbd", [0, 0, 20, 20], [words("S", [4, 0, 8, 20])], attrs: { "data-component" => "kbd" })

    assert_equal ["Button: Label holds more than text in this page (a kbd)"], label_holding(key).last
  end

  def card(slot_layer, code)
    library_entry("card", layer("FRAME", "card", children: [slot_layer]), code: { "slots" => code })
  end

  def footer
    el("div", [0, 20, 100, 20], [el("p", [0, 20, 100, 20], [words("Total", [0, 20, 30, 20])])],
       attrs: { "data-slot" => "card-footer" })
  end

  # A named slot's part is the part of that name, whatever the main calls its layer.
  def test_a_named_slot_takes_its_named_part
    named = card(layer("FRAME", "footer", "slot" => "Footer"), "Footer" => { "to" => "slot", "name" => "footer" })
    found, = compiled(named, part("card", [0, 0, 100, 40], [footer]))

    assert_equal ["Footer"], found["slots"].keys
    refute found.key?("empty")
  end

  # Content with no layer of its own in the main is the component's content part.
  def test_content_without_a_layer_takes_the_content_part
    content = el("div", [0, 0, 100, 20], [el("p", [0, 0, 100, 20], [words("Body", [0, 0, 30, 20])])],
                 attrs: { "data-slot" => "card-content" })
    found, = compiled(card(layer("FRAME", "frame"), "Content" => { "to" => "content" }),
                      part("card", [0, 0, 100, 40], [content]))

    assert_equal ["Content"], found["slots"].keys
  end

  # Items sitting in the component itself are its items only: a heading beside them is content outside its properties.
  def test_items_in_the_root_are_the_items_only
    list = library_entry("list", layer("FRAME", "list", children: [layer("FRAME", "list-items", "slot" => "Items")]),
                         code: { "slots" => { "Items" => { "to" => "items", "item" => "list-item" } } })
    item = lambda do |y|
      el("div", [0, y, 100, 20], [el("p", [0, y, 100, 20], [words("Row", [0, y, 30, 20])])],
         attrs: { "data-slot" => "list-item" })
    end
    heading = el("h2", [0, 0, 100, 20], [words("Recent", [0, 0, 50, 20])])
    found, = compiled(list, part("list", [0, 0, 100, 60], [item.call(0), item.call(20)]))
    _, misses = compiled(list, part("list", [0, 0, 100, 60], [heading, item.call(20), item.call(40)]))

    assert_equal 2, found["slots"]["Items"].length
    assert_equal ["List: draws content outside its properties (text \"Recent\")"], misses
  end
end
