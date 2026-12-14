# frozen_string_literal: true

require "test_helper"
require_relative "screen_facts"

# What the compiler reports placed (ScreenCompiler#placed): a component once
# for each instance in the screen, not again for a pass that was undone.
class ScreenPlacedTest < Minitest::Test
  include ScreenFacts

  def button
    library_entry("button", layer("FRAME", "button", children: [text_layer("label", "Label")]),
                  code: { "texts" => { "Label" => { "to" => "content" } } })
  end

  def holder(*layers) = library_entry("holder", layer("FRAME", "holder", children: layers))

  def trigger = part("button", [0, 20, 60, 20], [words("Open", [0, 20, 40, 20])], slot: "trigger")

  def placed(library, *kids)
    compiler = screen_compiler_of(*library)
    compiler.screen(page(part("holder", [0, 0, 100, 40], kids)))
    compiler.placed
  end

  # The holder misses, drawing a text of its own: its button, placed while it was tried, is placed once, as layers'.
  def test_a_component_held_by_one_that_misses_is_placed_once
    library = [holder(layer("INSTANCE", "trigger", "component" => "poetry/ui/button")), button]

    assert_equal ["Button"], placed(library, words("Extra", [0, 0, 40, 20]), trigger)
  end

  # The holder carries its own text as an override, found by compiling it as its own variant: that pass places nothing.
  def test_a_component_compiled_as_its_own_variant_places_nothing
    held = layer("INSTANCE", "trigger", "component" => "poetry/ui/button")
    library = [holder(layer("TEXT", "text", characters: "A"), held), button]

    assert_equal %w[Button Holder], placed(library, words("B", [0, 0, 40, 20]), trigger)
  end
end
