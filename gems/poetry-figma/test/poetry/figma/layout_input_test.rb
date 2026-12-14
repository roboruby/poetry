# frozen_string_literal: true

require "test_helper"
require_relative "layout_facts"

# An input as a frame holding the text it shows: its value, else its placeholder in the placeholder's color;
# that text as wide as the input's content box, filling it on one line; the input kept at Chrome's height
# when its line does not fit; the text set lower, as Chrome draws a single-line text input's baseline; and the
# property the text is, by the input's kind.
class LayoutInputTest < Minitest::Test
  include LayoutFacts

  LOOK = { "fontSize" => "14px", "lineHeight" => "20px", "paddingTop" => "4px", "paddingBottom" => "4px" }.freeze

  def field(rect = {}, style: {}, input: { "value" => "", "placeholder" => "Search" }, tag: "input", **extra)
    el(tag, { "w" => 200, "h" => 32 }.merge(rect), style: LOOK.merge(style), input: input, **extra)
  end

  # The input's frame, alone in a box (a row of it when said).
  def framed(input, style: {}, roles: {})
    box = el("div", { "y" => input.dig("rect", "y"), "w" => 200, "h" => input.dig("rect", "h") }, style: style,
                                                                                                  children: [input])
    compiler.variant(box, roles: roles)["children"].first
  end

  def shown(input, **)
    framed(input, **)["children"].first
  end

  # --- the frame ----------------------------------------------------------

  def test_an_input_is_named_by_its_slot_and_lays_its_text_in_a_row
    plain = framed(field)

    assert_equal %w[input search], [plain["name"], framed(field(attrs: { "data-slot" => "search" }))["name"]]
    assert_equal %w[HORIZONTAL MIN CENTER], plain["layout"].values_at("mode", "primary", "counter")
  end

  # Nothing to show, or no facts of a value at all: an empty frame.
  def test_an_input_showing_nothing_holds_no_text
    assert_empty framed(field(input: { "value" => "", "placeholder" => "" }))["children"]
    assert_empty framed(field.except("input"))["children"]
  end

  # --- the text -----------------------------------------------------------

  # A value is shown in the input's own color; with none, the placeholder in its color.
  def test_an_input_shows_its_value_else_its_placeholder_in_its_color
    looks = filled.transform_values { "rgba(0, 0, 0, 0)" }.merge("color" => "rgb(0, 0, 0)")
    typed = shown(field(input: { "value" => "inv", "placeholder" => "Filter", "placeholderColor" => "rgb(255, 0, 0)" },
                        colors: looks))
    empty = shown(field(input: { "value" => "", "placeholder" => "Filter", "placeholderColor" => "rgb(255, 0, 0)" },
                        colors: looks))

    assert_equal([["inv", 0.0], ["Filter", 1.0]], [typed, empty].map do |text|
      [text["characters"], text.dig("fills", 0, "r")]
    end)
  end

  # The placeholder keeps the input's other declarations: its size named by its token.
  def test_a_placeholder_keeps_the_inputs_declarations
    assert_match %r{\Atext-base/}, shown(field(declared: { "font-size" => "var(--text-base)" }))["style"]
    assert_equal "Search", shown(field.except("declared"))["characters"]
  end

  # As wide as the input's content box, filling it on one line.
  def test_an_inputs_text_fills_its_content_box_on_one_line
    text = shown(field(style: { "paddingLeft" => "12px", "paddingRight" => "8px" }))

    assert_equal [180.0, { "h" => "FILL", "v" => "HUG", "wrap" => false }], text.values_at("w", "sizing")
  end

  # --- its height -----------------------------------------------------------

  # Its line half a pixel past its content box still fits: the input hugs it. Grown down a column of fixed
  # height, the input fills it, whatever its line.
  def test_an_input_hugs_a_line_within_half_a_pixel_of_its_content_box
    quarter = { "paddingTop" => "0.25px", "paddingBottom" => "0.25px" }

    assert_equal "HUG", framed(field({ "h" => 20 }, style: quarter)).dig("sizing", "v")
    grown = field({ "h" => 17 }, style: { "flexGrow" => "1" })
    column = el("div", { "w" => 200, "h" => 17 }, style: LayoutFacts::COLUMN, declared: { "height" => "17px" },
                                                  children: [grown])

    assert_equal "FILL", compile(column).dig("children", 0, "sizing", "v")
  end

  # --- its baseline ---------------------------------------------------------

  # Inter 12 on 16, in an input 16 px tall that hugs it: Chrome's baseline and Figma's land together, so the
  # text is not set lower; in one of fixed height, at 15.99 (its line a hundredth past its content box), it is.
  def test_only_a_fixed_input_sets_its_text_lower
    small = { "fontSize" => "12px", "lineHeight" => "16px", "paddingTop" => "0px", "paddingBottom" => "0px" }

    assert_nil shown(field({ "h" => 16 }, style: small))["minHeight"]
    assert_in_delta 18.0, shown(field({ "y" => 0.01, "h" => 15.99 }, style: small,
                                                                     declared: { "height" => "15.99px" }))["minHeight"]
  end

  # A line of a fractional height has its cap while the input is built, which sets it: it is not set lower.
  def test_a_text_with_a_capped_line_is_not_set_lower
    assert_nil shown(field(style: { "fontSize" => "12px", "lineHeight" => "19.5px" }))["minHeight"]
  end

  # Chrome's line of 19.996 px is Figma's 20: the input's room is measured by Chrome's.
  def test_the_drop_is_measured_on_chromes_line
    assert_in_delta 22.0, shown(field(style: { "fontSize" => "12px", "lineHeight" => "19.996px" }))["minHeight"]
  end

  # A text input of no type is a text input; a text area, a select or a radio is not.
  def test_only_a_text_input_is_set_lower
    assert_in_delta 22.0, shown(field)["minHeight"]
    assert_in_delta 22.0, shown(field(attrs: { "type" => "search" }))["minHeight"]
    assert_nil shown(field(tag: "textarea"))["minHeight"]
    assert_nil shown(field(attrs: { "type" => "radio" }))["minHeight"]
  end

  # In Inter however its family is quoted; in a line of normal height, nothing is measured.
  def test_only_inter_on_a_set_line_is_set_lower
    assert_in_delta 22.0, shown(field(style: { "fontFamily" => "\"Inter\", sans-serif" }))["minHeight"]
    assert_nil shown(field(style: { "lineHeight" => "normal" }))["minHeight"]
  end

  # Its content box shorter than its line (Sera's Combobox search, 17 px under a 20 px line): not set lower.
  # Exactly its line, it is.
  def test_an_input_shorter_than_its_line_is_not_set_lower
    assert_nil shown(field({ "h" => 17 }, style: { "paddingTop" => "0px", "paddingBottom" => "0px" }))["minHeight"]
    assert_in_delta 22.0, shown(field({ "h" => 28 }))["minHeight"]
  end

  # Where its padding sets its line: a padding of a fraction, top or bottom, or its line a pixel shorter than
  # its content box, moves Chrome's baseline against Figma's.
  def test_the_drop_follows_the_inputs_padding_and_room
    drops = [[32, 4.5, 4, 14, 20, 0], [32, 4.5, 4, 12, 16, 0.25], [32, 4.25, 4.25, 14, 20, 0], [32, 4, 4, 14, 21, 0],
             [28, 4, 4, 14, 21, 0]].map do |h, top, bottom, size, line, y|
      look = { "fontSize" => "#{size}px", "lineHeight" => "#{line}px", "paddingTop" => "#{top}px",
               "paddingBottom" => "#{bottom}px" }
      shown(field({ "y" => y, "h" => h }, style: look))["minHeight"]
    end

    assert_equal [22.0, nil, 22.0, 23.0, nil], drops
  end

  # --- its property ---------------------------------------------------------

  # An input's text is its Placeholder property; a select's, its Value.
  def test_an_inputs_text_is_its_placeholder_a_selects_its_value
    roles = { "placeholder" => { text: "Placeholder" }, "value" => { text: "Value" } }
    select = field(tag: "select", input: { "value" => "Ruby" })
    texts = [shown(field, roles: roles), shown(select, roles: roles)]

    assert_equal(%w[Placeholder Value], texts.map { |text| text["property"] })
    assert_nil shown(field)["property"]
  end
end
