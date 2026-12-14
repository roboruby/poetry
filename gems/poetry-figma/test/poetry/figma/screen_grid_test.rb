# frozen_string_literal: true

require "test_helper"
require_relative "screen_facts"

# How a page's grid sizes its cells (ScreenCompiler#sizing): a grid that
# stretches its items gives each its row's height, kept fixed; a cell or a
# grid that aligns them otherwise lets them hug.
class ScreenGridTest < Minitest::Test
  include ScreenFacts

  # A cell of two lines, which stays a frame of its own.
  def cell(x, height, style = {})
    el("div", [x, 0, 100, height], [el("p", [x, 0, 100, 10], [words("One", [x, 0, 30, 10])]),
                                    el("p", [x, 10, 100, 10], [words("Two", [x, 10, 30, 10])])], style: style)
  end

  def cells(grid_style = {}, cell_style = {})
    grid = el("div", [0, 0, 200, 40], [cell(0, 40, cell_style), cell(100, 20)],
              style: { "display" => "grid", "gridTemplateColumns" => "100px 100px",
                       "gridTemplateRows" => "40px" }.merge(grid_style),
              declared: { "grid-template-columns" => "repeat(2, minmax(0, 1fr))" })
    tree = screen_compiler_of.screen(page(grid))
    tree["children"].first["children"].map { |cell| cell["sizing"]["v"] }
  end

  def test_a_stretching_grid_keeps_its_cells_at_their_rows_height
    assert_equal %w[FIXED FIXED], cells
    assert_equal %w[FIXED FIXED], cells("alignItems" => "stretch")
  end

  def test_a_cell_aligned_its_own_way_hugs
    assert_equal %w[HUG FIXED], cells({}, "alignSelf" => "start")
  end

  def test_a_grid_aligning_its_cells_lets_them_hug
    assert_equal %w[HUG HUG], cells("alignItems" => "start")
  end

  def test_a_column_lets_its_children_hug
    column = el("div", [0, 0, 200, 40], [cell(0, 20)])

    assert_equal "HUG", screen_compiler_of.screen(page(column)).dig("children", 0, "children", 0, "sizing", "v")
  end
end
