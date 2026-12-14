# frozen_string_literal: true

require "test_helper"
require_relative "compiler_facts"

# A wrapping row Chrome laid on one line, filled to within a pixel: Figma draws
# each hugging text a whole pixel wide, so the row widens by what that takes,
# and each box it fills with it, up to the first that is fixed.
class CompilerRoundingTest < Minitest::Test
  include FigmaFixtures
  include CompilerFacts

  WRAP = { "flexWrap" => "wrap", "columnGap" => "4px", "rowGap" => "4px", "paddingLeft" => "8px",
           "paddingRight" => "8px" }.freeze

  # Tags of these widths 4 px apart from x 8, on one line unless a y is given; inside the 16 px of padding,
  # 31.6, 32.3 and 31.6 leave 0.5 px of a 120 px row, where Figma's whole pixels take 1.5.
  def row(widths, width: 120, height: 24, style: {}, extra: [])
    x = 8.0
    tags = widths.map do |tag, y|
      words("tag", { "x" => x, "y" => y || 0, "w" => tag }).tap { x += tag + 4 }
    end
    flex({ "w" => width, "h" => height }, tags + extra, style: WRAP.merge(style))
  end

  def width(root)
    compiler.variant(root)["w"]
  end

  def test_a_row_filled_to_within_a_pixel_widens_by_what_its_texts_round_up_past_the_room
    assert_in_delta 121.0, width(row([31.6, 32.3, 31.6]))
  end

  def test_a_row_with_room_for_its_rounding_or_that_does_not_wrap_keeps_its_width
    assert_equal 140, width(row([31.6, 32.3, 31.6], width: 140))
    assert_equal 120, width(row([31.6, 32.3, 31.6], style: { "flexWrap" => "nowrap" }))
    assert_equal 120, width(row([31.6, 32.3, 31.6], style: { "flexDirection" => "column" }))
  end

  def test_a_layer_out_of_the_flow_or_hidden_takes_none_of_the_row
    floating = el("span", { "x" => 100, "w" => 20 }, style: { "position" => "absolute" })
    hidden = el("span", { "x" => 100, "w" => 20 }, hidden: true)

    assert_in_delta 121.0, width(row([31.6, 32.3, 31.6], extra: [floating]))
    assert_in_delta 121.0, width(row([31.6, 32.3, 31.6], extra: [hidden]))
  end

  # One tag cannot wrap, and a row already on two lines has wrapped.
  def test_a_lone_tag_or_a_row_on_two_lines_keeps_its_width
    assert_in_delta 119.8, width(row([103.6], width: 119.8))
    assert_equal 119, width(row([[50.6, 0], [50.6, 28]], width: 119, height: 52))
  end

  # Tabular figures keep Chrome's width (a fixed text): Figma draws them as measured.
  def test_texts_of_a_fixed_width_take_no_rounding
    assert_equal 120, width(row([31.6, 32.3, 31.6], style: { "fontVariantNumeric" => "tabular-nums" }))
  end

  def test_the_box_the_row_fills_widens_with_it_up_to_the_first_fixed_one
    fixed = el("div", { "w" => 120, "h" => 24 }, declared: { "width" => "120px" }, children: [row([31.6, 32.3, 31.6])])
    tree = compiler.variant(el("div", { "w" => 140, "h" => 24 }, children: [fixed]))
    held = tree["children"].first

    assert_equal([140, 121.0, 121.0], [tree, held, held["children"].first].map { |node| node["w"] })
  end
end
