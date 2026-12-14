# frozen_string_literal: true

require "test_helper"
require_relative "screen_facts"

# What an instance's text properties carry from the page (ScreenCompiler):
# the text, an icon-only control's accessible name, and the page's own color
# and type where they differ from the main's layer (textFills, textLooks).
class ScreenTextTest < Minitest::Test
  include ScreenFacts

  # The fixture's type, as the compiler names its style: 16 px, semibold, a 16 px line.
  STYLE = "text-base/semibold/leading-none"

  def badge(label = {}, hint: { "to" => "content" })
    tree = layer("FRAME", "badge", children: [text_layer("label", "Label", **label.transform_keys(&:to_sym))])
    library_entry("badge", tree, code: { "texts" => { "Label" => hint } })
  end

  def instance_of(library, element)
    compiler = screen_compiler_of(library)
    found = instances(compiler.screen(page(element)))

    assert_equal 1, found.length, compiler.misses.inspect
    found.first
  end

  def labelled(text, style: {}, attrs: {})
    children = text ? [words(text, [4, 0, 30, 20])] : []
    part("badge", [0, 0, 60, 20], children, style: style, attrs: attrs)
  end

  # An icon-only control draws no text: its accessible name is its content text's.
  def test_an_icon_only_control_carries_its_accessible_name
    named = { "aria-label" => "Close" }

    assert_equal({ "Label" => "Close" }, instance_of(badge, labelled(nil, attrs: named))["texts"])
    assert_equal({ "Label" => "X" }, instance_of(badge, labelled("X", attrs: named))["texts"])
    assert_equal({ "Label" => "" }, instance_of(badge, labelled(nil))["texts"])
  end

  def test_an_accessible_name_is_no_named_parts_text
    span = el("span", [4, 0, 30, 20], attrs: { "data-slot" => "badge-label" })
    element = part("badge", [0, 0, 60, 20], [span], attrs: { "aria-label" => "Close" })

    assert_equal({ "Label" => "" }, instance_of(badge(hint: { "to" => "slot", "name" => "label" }), element)["texts"])
  end

  # The page's text color where the main's layer has another, and none where they match.
  def test_a_text_drawn_in_its_mains_color_carries_no_fills
    fills = instance_of(badge, labelled("New"))["textFills"]
    same = instance_of(badge({ "fills" => fills["label"] }), labelled("New"))

    assert_equal 1, fills["label"].length
    assert_equal %w[b g opacity r], fills["label"].first.keys.sort
    refute same.key?("textFills")
  end

  # A padded part is a frame around its text: the text inside it is the one compared.
  def test_a_text_inside_a_padded_part_carries_its_fills
    padded = labelled("New", style: { "paddingLeft" => "4px", "paddingRight" => "4px" })

    assert_equal ["label"], instance_of(badge, padded)["textFills"].keys
  end

  def test_a_control_drawing_no_text_carries_no_fills
    colored = [{ "r" => 1.0, "g" => 0.0, "b" => 0.0, "opacity" => 1.0 }]

    refute instance_of(badge({ "fills" => colored }),
                       labelled(nil, attrs: { "aria-label" => "Close" })).key?("textFills")
  end

  # How the page sets a text against the main's layer.
  def look(page_style = {}, **layer)
    instance_of(badge({ "style" => STYLE }.merge(layer.transform_keys(&:to_s))),
                labelled("New", style: page_style))["textLooks"]&.fetch("label")
  end

  def test_a_text_set_in_its_mains_style_carries_no_look
    assert_nil look
    assert_equal({ "style" => STYLE }, look(style: "text-sm/regular"))
  end

  def test_a_texts_case_is_carried_where_it_differs
    upper = { "textTransform" => "uppercase" }

    assert_equal({ "case" => "UPPER" }, look(upper, style: "#{STYLE}/uppercase"))
    assert_equal({ "case" => "ORIGINAL" }, look(case: "UPPER"))
    assert_nil look(upper, style: "#{STYLE}/uppercase", case: "UPPER")
    assert_nil look(case: "ORIGINAL")
  end

  # A main's underline drawn as a layer of its own ("lined") is its text's.
  def test_a_texts_decoration_is_carried_where_it_differs
    underline = { "textDecorationLine" => "underline" }

    assert_equal({ "decoration" => "UNDERLINE" }, look(underline))
    assert_equal({ "decoration" => "NONE" }, look(decoration: "UNDERLINE"))
    assert_equal({ "decoration" => "NONE" }, look(lined: "UNDERLINE"))
    assert_nil look(underline, lined: "UNDERLINE")
    assert_nil look(underline, decoration: "UNDERLINE")
  end

  # An underline drawn its own way (an offset) is carried where the main's is drawn otherwise; a line through is no
  # underline.
  def test_an_underlines_look_is_carried_where_it_differs
    offset = { "textDecorationLine" => "underline", "textUnderlineOffset" => "4px" }
    struck = { "textDecorationLine" => "line-through", "textDecorationThickness" => "2px" }

    assert_equal({ "decoration" => "UNDERLINE", "underline" => { "offset" => 4.0 } }, look(offset))
    assert_nil look(offset, decoration: "UNDERLINE", underline: { "offset" => 4.0 })
    assert_nil look(struck, decoration: "STRIKETHROUGH")
    assert_nil look({ "textDecorationLine" => "underline" }, decoration: "UNDERLINE", underline: { "offset" => 4.0 })
  end
end
