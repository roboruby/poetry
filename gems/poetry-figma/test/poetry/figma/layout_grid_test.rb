# frozen_string_literal: true

require "test_helper"
require_relative "layout_facts"

# A grid whose rows hug (see real_layout_test's Field): each row from the second starts where Chrome draws the
# first text at its top (the topmost, if more than one), the row above fixed as much taller or shorter, and the
# last row gives back what the others took. Each cell is placed with its row. Two 200 px columns, 12 px gaps,
# lines of 19.5 px unless said.
class LayoutGridTest < Minitest::Test
  include LayoutFacts

  INK = { "color" => "rgb(10, 10, 10)" }.freeze

  def box(top, height = 10, x: 0, w: 100)
    el("div", { "x" => x, "y" => top, "w" => w, "h" => height }, colors: filled)
  end

  def line_at(name, top, line = 19.5, x: 0)
    label(name, { "x" => x, "y" => top }, line, colors: filled.transform_values { "rgba(0, 0, 0, 0)" }.merge(INK))
  end

  def grid(rows, *kids, top: 0)
    tracks = { "display" => "grid", "gridTemplateColumns" => "200px 200px",
               "gridTemplateRows" => rows.map { "#{it}px" }.join(" "), "columnGap" => "12px", "rowGap" => "12px" }
    el("div", { "y" => top, "w" => 412, "h" => rows.sum + (12 * (rows.length - 1)) }, style: tracks, children: kids)
  end

  def rows(root)
    find(compile(root)) { it.dig("layout", "grid") }.dig("layout", "grid", "rows").map { it["value"] || it["type"] }
  end

  def max_height(root, name)
    find(compile(root)) { it["characters"] == name }["maxHeight"]
  end

  def find(node, &)
    return node if yield(node)

    Array(node["children"]).each do |kid|
      found = find(kid, &)
      return found if found
    end
    nil
  end

  # Rows at 31.5 (drawn at 32) and at 63: the first row half a pixel taller, the second as much shorter, the
  # last as it was. A row with no text at its top moves as the row above it: the last row gives the half back.
  def test_each_row_starts_where_chrome_draws_its_first_text
    assert_equal [20.0, 19.0, "HUG"], rows(grid([19.5, 19.5, 21], line_at("A", 0), line_at("B", 31.5),
                                                line_at("C", 63, 21)))
    assert_equal [20.0, "HUG", 20.5], rows(grid([19.5, 19.5, 21], line_at("A", 0), line_at("B", 31.5), box(63, 21)))
  end

  # The topmost text of the row sets it: a label at 31.5 beside a padded cell whose text is at 33.25.
  def test_the_topmost_text_of_a_row_sets_it
    cell = el("div", { "x" => 212, "y" => 31.5, "w" => 200, "h" => 19.5 }, style: ROW.merge("paddingTop" => "1.75px"),
                                                                           children: [line_at("Low", 33.25, 17.75)])

    assert_equal [20.0, 19.0], rows(grid([19.5, 19.5], line_at("A", 0), line_at("B", 31.5), cell))
  end

  # A cell spanning rows (a Field's input) does not start the row it starts in: with no other text at the
  # second row's top, the rows keep hugging.
  def test_a_cell_spanning_rows_starts_none
    tall = el("div", { "x" => 212, "y" => 31.5, "w" => 200, "h" => 51 }, style: COLUMN,
                                                                         children: [line_at("Span", 31.5, x: 212),
                                                                                    box(51, x: 212)])

    assert_equal %w[HUG HUG HUG], rows(grid([19.5, 19.5, 19.5], line_at("A", 0), tall, line_at("C", 63)))
  end

  # A thousandth is no move: the rows keep hugging.
  def test_a_thousandth_of_a_pixel_moves_no_row
    assert_equal %w[HUG HUG], rows(grid([20.001, 21], line_at("A", 0, 20.001), line_at("B", 32.001, 21)))
  end

  # A grid placed a quarter up (after a column whose spacer moved the layers after it) starts its rows from
  # there: its second row at 75.75, drawn at 76, is half a pixel from where the grid sits.
  def test_rows_start_from_where_the_grid_was_placed
    quarter = el("div", { "w" => 412, "h" => 44.25 }, children: [box(0), box(10), box(24.25), box(34.25)])
    after = grid([19.5, 21], line_at("A", 44.25), line_at("B", 75.75, 21), top: 44.25)

    assert_equal [20.0, 20.5], rows(el("div", { "w" => 412, "h" => 97.25 }, style: COLUMN, children: [quarter, after]))
  end

  # A cell at the top of a row moves with it (half a pixel down): its label is held from there to the box under
  # it (51.25, drawn at 51). A cell centred in its row does not: its label is held from where the grid is.
  def test_a_cell_at_the_top_of_a_row_moves_with_it
    cell = el("div", { "y" => 31.5, "w" => 200, "h" => 29.75 }, style: COLUMN,
                                                                children: [line_at("Name", 31.5), box(51.25, w: 200)])
    mid = [line_at("Mid", 36.25, x: 212), box(55.75, x: 212, w: 200)]
    centred = el("div", { "x" => 212, "y" => 36.25, "w" => 200, "h" => 29.75 }, style: COLUMN, children: mid)

    assert_in_delta 18.75, max_height(grid([19.5, 29.75], line_at("A", 0), cell), "Name"), 0.001
    assert_in_delta 19.75, max_height(grid([19.5, 39.25], line_at("A", 0), line_at("B", 31.5), centred), "Mid"),
                    0.001
  end

  # A cell's end nothing in the grid follows: a label in a row cell keeps its box, and a drawn card's label,
  # moved by its margin's spacer, is closed against the grid, not the card's edge (52.25, drawn at 52).
  def test_a_cells_open_end_is_closed_against_the_grid
    row_cell = el("div", { "w" => 200, "h" => 19.5 }, style: ROW, children: [line_at("Kept", 0)])
    card = el("div", { "w" => 200, "h" => 52.25 }, style: COLUMN.merge("paddingBottom" => "0.25px"), colors: filled,
                                                   children: [box(0), box(14), line_at("Card", 32.5)])

    shifted = el("div", { "y" => 31.5, "w" => 200, "h" => 19.5 }, style: ROW, children: [line_at("Below", 31.5)])

    assert_nil max_height(grid([19.5, 21], row_cell, line_at("B", 31.5, 21)), "Kept")
    assert_nil max_height(grid([19.5, 19.5], line_at("A", 0), shifted), "Below")
    assert_in_delta 19.0, max_height(grid([52.25, 21], card, line_at("B", 64.25, 21)), "Card"), 0.001
  end

  # A cell places its layers by their edges, not their first texts: a label is held to land the column under it
  # at 19.75 (drawn at 20), not that column's text at 24.5.
  def test_a_cell_places_its_layers_by_their_edges
    lower = el("div", { "y" => 19.75, "w" => 200, "h" => 24.25 }, style: COLUMN.merge("paddingTop" => "4.75px"),
                                                                  children: [line_at("Lower", 24.5)])
    cell = el("div", { "w" => 200, "h" => 44 }, style: COLUMN, children: [line_at("Name", 0), lower])

    assert_in_delta 19.75, max_height(grid([44, 21], cell, line_at("B", 56, 21)), "Name"), 0.001
  end
end
