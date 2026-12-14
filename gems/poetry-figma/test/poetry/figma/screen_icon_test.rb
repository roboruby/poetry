# frozen_string_literal: true

require "test_helper"
require_relative "screen_facts"

# An instance's icons (ScreenCompiler#place_component): the page's icon
# goes into the swap property whose layer draws one, on its own side of the
# text when a boolean shows it.
class ScreenIconTest < Minitest::Test
  include ScreenFacts

  def icon_layer(swap, toggle = nil)
    extra = toggle ? { "toggle" => toggle, "visible" => false } : {}
    { "type" => "ICON", "name" => "icon", "icon" => "plus", "swap" => swap }.merge(extra)
  end

  def link(swaps, *icons)
    tree = layer("FRAME", "link", children: icons + [text_layer("label", "Label")])
    library_entry("link", tree, code: { "texts" => { "Label" => { "to" => "content" } }, "swaps" => swaps })
  end

  def placed(library, element)
    compiler = screen_compiler_of(library)
    [instances(compiler.screen(page(element))).first, compiler.misses]
  end

  # A link reading "Next" with a chevron after it.
  def trailing(*before)
    part("link", [0, 0, 80, 20], before + [words("Next", [0, 0, 40, 20]), svg("plus", [48, 2, 16, 16])])
  end

  def test_an_icon_without_a_layer_to_take_it_is_more_than_the_label_holds
    found, misses = placed(link({ "Icon" => { "name" => "leading" } }), trailing)

    assert_nil found
    assert_equal ["Link: Label holds more than text in this page (a svg)"], misses
  end

  def test_an_icon_a_boolean_shows_goes_to_its_own_side
    swaps = { "Start" => { "name" => "leading" }, "End" => { "name" => "trailing" } }
    found, = placed(link(swaps, icon_layer("Start", "Show start"), icon_layer("End", "Show end")), trailing)

    assert_equal({ "End" => "icon/plus" }, found["swaps"])
    assert_equal({ "Show end" => true }, found["toggles"])
  end

  def test_an_icon_goes_to_one_property_only
    swaps = { "Start" => { "name" => "trailing" }, "End" => { "name" => "trailing" } }
    found, = placed(link(swaps, icon_layer("Start", "Show start"), icon_layer("End", "Show end")), trailing)

    assert_equal({ "Start" => "icon/plus" }, found["swaps"])
    assert_equal({ "Show start" => true }, found["toggles"])
  end

  def test_an_icon_always_shown_takes_no_boolean
    found, = placed(link({ "Icon" => { "name" => "trailing" } }, icon_layer("Icon")), trailing)

    assert_equal({ "Icon" => "icon/plus" }, found["swaps"])
    refute found.key?("toggles")
  end

  # An icon the main draws for itself (no property swaps it) is no layer for the page's icon to go to.
  def test_an_icon_no_property_swaps_takes_no_page_icon
    drawn = { "type" => "ICON", "name" => "icon/plus", "icon" => "plus" }
    found, misses = placed(link({ "Icon" => { "name" => "trailing" } }, drawn), trailing)

    assert_nil found
    assert_equal ["Link: Label holds more than text in this page (a svg)"], misses
  end
end
