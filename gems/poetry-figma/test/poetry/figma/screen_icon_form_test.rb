# frozen_string_literal: true

require "test_helper"
require_relative "screen_facts"

# An icon form holding text and no icon (a pager's page number), as an
# instance (ScreenCompiler's icon_form_text): its hidden text shown and its
# shown icon hidden, by the booleans the library gave them; anything else
# keeps the main's booleans.
class ScreenIconFormTest < Minitest::Test
  include ScreenFacts

  LABEL = { "texts" => { "Label" => { "to" => "content" } } }.freeze

  def toggled(type, toggle, visible: true, **extra)
    node = if type == "TEXT" then { "type" => "TEXT", "name" => toggle.downcase, "characters" => "1" }
           else { "type" => "ICON", "name" => "icon", "icon" => "plus" }
           end
    node.merge("toggle" => toggle, **extra.transform_keys(&:to_s)).merge(visible ? {} : { "visible" => false })
  end

  def text = toggled("TEXT", "Text", visible: false, property: "Label")
  def icon(**extra) = toggled("ICON", "Icon", **extra)

  def placed(layers, kids, code: LABEL, attrs: {})
    link = library_entry("pagination_link", layer("FRAME", "pagination-link", children: layers), code: code)
    compiler = screen_compiler_of(link)
    found = instances(compiler.screen(page(part("pagination_link", [0, 0, 40, 40], kids, attrs: attrs)))).first

    refute_nil found, compiler.misses.inspect
    found
  end

  def number = words("2", [16, 10, 8, 20])

  def test_an_icon_form_holding_text_shows_its_text_and_hides_its_icon
    assert_equal({ "Text" => true, "Icon" => false }, placed([icon, text], [number])["toggles"])
  end

  def test_an_icon_form_without_an_icon_shows_its_text
    assert_equal({ "Text" => true }, placed([text], [number])["toggles"])
  end

  # The text a boolean hides and the icon one shows: not a caption shown already, nor an icon hidden already.
  def test_the_hidden_text_and_the_shown_icon_are_the_ones_switched
    layers = [toggled("TEXT", "Caption"), toggled("ICON", "Start", visible: false), text, icon]

    assert_equal({ "Text" => true, "Icon" => false }, placed(layers, [number])["toggles"])
  end

  def test_an_icon_form_drawing_its_icon_keeps_its_booleans
    found = placed([icon(swap: "Icon"), text], [svg("plus", [0, 12, 16, 16]), words("Next", [20, 10, 20, 20])],
                   code: LABEL.merge("swaps" => { "Icon" => { "name" => "leading" } }))

    assert_equal({ "Icon" => "icon/plus" }, found["swaps"])
    refute found.key?("toggles")
  end

  def test_an_icon_form_drawing_no_text_keeps_its_booleans
    found = placed([icon, text], [], attrs: { "aria-label" => "More pages" })

    assert_equal({ "Label" => "More pages" }, found["texts"])
    refute found.key?("toggles")
  end

  def test_an_icon_form_whose_text_no_text_property_carries_keeps_its_booleans
    content = layer("FRAME", "pagination-link-content", "slot" => "Content")
    part = el("div", [0, 0, 40, 40], [number], attrs: { "data-slot" => "pagination-link-content" })
    found = placed([icon, text, content], [part], code: { "slots" => { "Content" => { "to" => "content" } } })

    assert_equal ["Content"], found["slots"].keys
    refute found.key?("toggles")
  end
end
