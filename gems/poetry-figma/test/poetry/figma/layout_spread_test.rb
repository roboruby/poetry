# frozen_string_literal: true

require "test_helper"
require_relative "layout_facts"

# Which wrapping rows Figma spreads apart (see real_layout_test's Meter): only a row that wraps and packs from its
# start, every line of it set from end to end of its content box, and some line spread wider than its gap.
class LayoutSpreadTest < Minitest::Test
  include LayoutFacts

  WRAP = LayoutFacts::ROW.merge("flexWrap" => "wrap", "columnGap" => "12px", "rowGap" => "12px").freeze

  # A box at x, this wide, on line y (20 px a line, 12 apart).
  def piece(x, w, line = 0)
    el("span", { "x" => x, "y" => line * 32, "w" => w, "h" => 20 }, colors: filled)
  end

  # The primary alignment of a row of these pieces, 448 px wide unless padded.
  def primary(*pieces, style: WRAP, declared: {})
    compile(el("div", { "w" => 448, "h" => 52 }, style: style, declared: declared, children: pieces))
      .dig("layout", "primary")
  end

  # Meter's label at the start, its value at the end, its track on a line of its own.
  def meter(value_w = 29.52, start: 0, room: 448)
    [piece(start, 89.23), piece(start + room - value_w, value_w), piece(start, room, 1)]
  end

  def test_a_row_set_end_to_end_is_spread
    assert_equal "SPACE_BETWEEN", primary(*meter)
    assert_equal "SPACE_BETWEEN", primary(piece(0, 89.23), piece(418.48, 29.52))
  end

  # A layer half a pixel from where the spread would put it is set there all the same.
  def test_a_layer_within_half_a_pixel_of_its_place_is_spread
    assert_equal "SPACE_BETWEEN", primary(piece(0.5, 89.23), piece(418.48, 29.52))
  end

  # Three layers set end to end share the line's spare room between their two gaps.
  def test_three_layers_set_end_to_end_share_the_room_between_them
    assert_equal "SPACE_BETWEEN", primary(piece(0, 100), piece(174, 100), piece(348, 100))
  end

  # A row that does not wrap, packs from its end or is a column (here of fixed height, which a spread would not
  # pack back) keeps its alignment.
  def test_only_a_row_that_wraps_from_its_start_is_spread
    column = [piece(0, 100), piece(0, 100, 1), piece(348, 100)]

    assert_equal "MIN", primary(*meter, style: LayoutFacts::ROW)
    assert_equal "MAX", primary(*meter, style: WRAP.merge("justifyContent" => "flex-end"))
    assert_equal "MIN",
                 primary(*column, style: WRAP.merge("flexDirection" => "column"), declared: { "height" => "52px" })
  end

  # A badge laid over the row is no part of its lines.
  def test_a_layer_out_of_the_flow_is_no_part_of_its_lines
    badge = el("span", { "x" => 200, "w" => 20, "h" => 20 }, style: { "position" => "absolute" }, colors: filled)

    assert_equal "SPACE_BETWEEN", primary(*meter, badge)
  end

  # Its lines run between its padding.
  def test_the_lines_run_between_its_padding
    padded = WRAP.merge("paddingLeft" => "8px", "paddingRight" => "4px")

    assert_equal "SPACE_BETWEEN", primary(*meter(start: 8, room: 436), style: padded)
  end

  # A layer starts a new line when it sits at or left of where the one before it starts, within half a pixel: a
  # line's first box at 0.25, under one at 0, starts a line; one half a pixel right of the box before it does not.
  def test_a_line_starts_where_a_layer_sits_back_at_the_start
    assert_equal "SPACE_BETWEEN", primary(piece(0, 448), piece(0.25, 89.23, 1), piece(418.48, 29.52, 1))
    assert_equal "MIN", primary(piece(0, 0), piece(0.5, 89.23), piece(418.48, 29.52))
  end

  # Set end to end but no wider than its gap and half a pixel (12.5 here): packed as it is. Lines of one layer
  # each are never wider.
  def test_a_row_no_wider_than_its_gap_is_not_spread
    assert_equal "MIN", primary(piece(0, 89.23), piece(101.23, 346.77))
    assert_equal "MIN", primary(piece(0, 90), piece(102.5, 345.5))
    assert_equal "MIN", primary(piece(0, 200), piece(0, 300, 1))
  end
end
