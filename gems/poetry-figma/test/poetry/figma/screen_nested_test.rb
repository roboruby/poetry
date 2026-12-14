# frozen_string_literal: true

require "test_helper"
require_relative "screen_facts"

# The components a main holds (ScreenCompiler's place_nested): each of the
# page's goes to the main's layer for its component, the one named for its
# part when there is one, else the first not yet taken.
class ScreenNestedTest < Minitest::Test
  include ScreenFacts

  def held(*names, component: "poetry/ui/button")
    names.map { |name| layer("INSTANCE", name, "component" => component) }
  end

  def pager(*layers)
    library_entry("pager", layer("FRAME", "pager", children: layers))
  end

  def button
    library_entry("button", layer("FRAME", "button", children: [text_layer("label", "Label")]),
                  code: { "texts" => { "Label" => { "to" => "content" } } })
  end

  def badge
    library_entry("badge", layer("FRAME", "badge", children: [text_layer("label", "Label")]),
                  code: { "texts" => { "Label" => { "to" => "content" } } })
  end

  def page_button(text, slot: "button", component: "button", x: 0)
    part(component, [x, 0, 40, 20], [words(text, [x, 0, 30, 20])], slot: slot)
  end

  def nested(library, *kids)
    compiler = screen_compiler_of(*library)
    found = instances(compiler.screen(page(part("pager", [0, 0, 200, 20], kids)))).first
    found && found["nested"].to_h { |name, content| [name, content.dig("texts", "Label")] }
  end

  def test_a_part_goes_to_the_layer_named_for_it
    assert_equal({ "next" => "Next" },
                 nested([pager(*held("previous", "next")), button], page_button("Next", slot: "next")))
  end

  def test_an_unnamed_part_goes_to_the_first_layer_not_taken
    found = nested([pager(*held("previous", "next")), button], page_button("Back"), page_button("On", x: 50))

    assert_equal({ "previous" => "Back", "next" => "On" }, found)
  end

  def test_a_part_goes_only_to_a_layer_of_its_component
    library = [pager(*held("close"), *held("status", component: "poetry/ui/badge")), button, badge]

    assert_equal({ "status" => "New" }, nested(library, page_button("New", component: "badge")))
  end

  # A held component that does not fit its own instance is kept as layers, and so is what holds it.
  def test_a_held_component_that_misses_keeps_its_holder_as_layers
    compiler = screen_compiler_of(pager(*held("next")), button)
    trigger = part("button", [0, 0, 40, 20], [el("div", [0, 0, 30, 20], [words("A", [0, 0, 8, 20])])])
    compiler.screen(page(part("pager", [0, 0, 200, 20], [trigger])))

    assert_equal ["Pager: draws content outside its properties (text \"A\")",
                  "Button: Label holds more than text in this page (a div)"], compiler.misses
    assert_empty compiler.placed
  end
end
