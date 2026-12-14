# frozen_string_literal: true

require "test_helper"
require_relative "compiler_facts"

# Inline boxes in a block (chips, tags) flow along lines: a row whose gap is the
# smallest space between neighbours on a line, wrapping when they took more than
# one line, with the space between lines as its cross gap.
class CompilerInlineFlowTest < Minitest::Test
  include FigmaFixtures
  include CompilerFacts

  def chip(x, y, w = 30, h = 20)
    el("span", { "x" => x, "y" => y, "w" => w, "h" => h }, style: { "display" => "inline-block" })
  end

  def flow(chips, height = 20)
    compiler.variant(el("div", { "w" => 200, "h" => height }, children: chips))["layout"]
  end

  def test_a_line_of_boxes_is_a_row_spaced_to_the_hundredth
    layout = flow([chip(0, 0), chip(38.333, 0)])

    assert_equal "HORIZONTAL", layout["mode"]
    assert_equal({ "value" => 8.33 }, layout["gap"])
    refute layout.key?("wrap")
  end

  # Lines are measured from their first box: a smaller box set lower on the line does not count.
  def test_boxes_over_three_lines_wrap_at_the_smallest_spaces_between_neighbours_and_between_lines
    first = [chip(0, 0), chip(38, 2, 30, 16)]
    second = [chip(0, 28.333), chip(42, 30.333, 30, 16)]
    layout = flow(first + second + [chip(0, 60.333)], 80.333)

    assert_equal({ "value" => 8 }, layout["gap"])
    assert layout["wrap"]
    assert_equal({ "value" => 8.33 }, layout["crossGap"])
  end

  def test_one_box_a_line_wraps_with_no_gap
    layout = flow([chip(0, 0), chip(0, 28)], 48)

    assert_equal({ "value" => 0 }, layout["gap"])
    assert_equal({ "value" => 8 }, layout["crossGap"])
  end

  # Two boxes are on one line while their tops are less than half the shorter one apart.
  def test_a_box_half_the_shorter_ones_height_lower_starts_a_line
    assert flow([chip(0, 0), chip(38, 10)], 30)["wrap"]
    assert flow([chip(0, 0), chip(38, 15, 30, 40)], 55)["wrap"]
    refute flow([chip(0, 0), chip(38, 9.9)], 30).key?("wrap")
  end

  def test_lines_that_overlap_have_no_cross_gap
    assert_equal({ "value" => 0 }, flow([chip(0, 0), chip(38, 15, 30, 40)], 55)["crossGap"])
  end
end
