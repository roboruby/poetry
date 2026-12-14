# frozen_string_literal: true

require "test_helper"
require_relative "layout_facts"

# A grid's tracks and gaps as Chrome computed them, and the cell each layer takes: the track it starts in (one
# starting past the middle of a gap is the next track's), and the tracks it spans, no more than the grid has.
class LayoutTrackTest < Minitest::Test
  include LayoutFacts

  # Two columns of 100 px, 4 px apart; rows 10 px apart.
  GRID = { "display" => "grid", "gridTemplateColumns" => "100px 100px", "rowGap" => "10px",
           "columnGap" => "4px" }.freeze

  def cell(x, y, height = 20)
    el("div", { "x" => x, "y" => y, "w" => 96, "h" => height }, colors: filled)
  end

  def grid(rows, *cells, height: 50)
    compile(el("div", { "w" => 200, "h" => height }, style: GRID.merge("gridTemplateRows" => rows), children: cells))
  end

  def places(tree)
    tree["children"].map { |kid| kid["grid"].values_at("row", "column", "rowSpan") }
  end

  # A grid with columns and nothing in it has no rows; its gaps are each axis's own.
  def test_an_empty_grid_has_no_rows_and_each_axis_its_own_gap
    empty = grid("none").dig("layout", "grid")

    assert_equal [[], []], empty.values_at("rows", "rowSizes")
    assert_equal [{ "value" => 4.0 }, { "value" => 10.0 }], empty.values_at("columnGap", "rowGap")
  end

  # A layer starting halfway through the gap between two rows is the second row's.
  def test_a_layer_halfway_through_a_gap_starts_the_next_track
    assert_equal [[0, 0, 1], [1, 1, 1]], places(grid("20px 20px", cell(0, 0), cell(104, 25, 15)))
  end

  # A layer running past the grid's last row spans that row alone.
  def test_a_layer_past_the_last_row_spans_it_alone
    assert_equal [[0, 0, 1], [1, 1, 1]], places(grid("20px 20px", cell(0, 0), cell(104, 30, 30), height: 60))
  end
end
