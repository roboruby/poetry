# frozen_string_literal: true

require "test_helper"
require_relative "layout_facts"

# A one-line text on a fractional line keeps its cap (maxHeight, its line's own height) only where its
# height moves another layer: before another in a column, the last of a column that centres or ends its
# stack, or the tallest layer but a text in a row that hugs, up to the component's own edge. Elsewhere
# Figma's rounded box moves nothing, and the cap goes.
class LayoutCapsTest < Minitest::Test
  include LayoutFacts

  FIXED = { "height" => "80px" }.freeze

  def caps(node)
    node["children"].reject { |kid| kid["name"] == "spacer" }.map { |kid| kid["maxHeight"] }
  end

  # A row that hugs: a text shorter than a box beside it moves nothing, one taller than every box does
  # (texts taller than it set the row's height by their own lines, and do not count).
  def test_a_text_in_a_row_that_hugs_keeps_its_cap_only_above_every_box
    beside = lambda do |height, *others|
      kids = [label("Name", { "w" => 60 }, 19.5)] + others
      caps(compile(el("div", { "w" => 300, "h" => height }, style: LayoutFacts::ROW, children: kids))).first
    end
    taller = label("Title", { "x" => 80 }, 24, glyphs: 22)

    assert_in_delta 19.5, beside.call(24, taller, el("div", { "x" => 160, "w" => 20, "h" => 17 }, colors: filled))
    assert_nil beside.call(20, el("div", { "x" => 80, "w" => 20, "h" => 20 }, colors: filled))
  end

  # A column that hugs in a row hands its height to the row: its last text keeps its cap when the
  # column is the row's tallest box, though a text beside it is taller.
  def test_a_column_that_hugs_in_a_row_passes_its_height_up
    column = el("div", { "w" => 60, "h" => 20 }, style: LayoutFacts::COLUMN, children: [label("Name", {}, 19.5)])
    kids = [column, label("Title", { "x" => 80 }, 24, glyphs: 22),
            el("div", { "x" => 160, "w" => 20, "h" => 10 }, colors: filled)]
    row = el("div", { "w" => 300, "h" => 24 }, style: LayoutFacts::ROW.merge("alignItems" => "flex-start"),
                                               children: kids)

    assert_in_delta 19.5, compile(row).dig("children", 0, "children", 0, "maxHeight")
  end

  # A row that wraps moves its next line by each line's height: every text in it keeps its cap.
  def test_a_text_in_a_wrapping_row_keeps_its_cap
    kids = [label("Name", {}, 19.5), el("div", { "x" => 80, "w" => 20, "h" => 24 }, colors: filled)]
    row = el("div", { "w" => 300, "h" => 24 }, style: LayoutFacts::ROW.merge("flexWrap" => "wrap"), children: kids)

    assert_in_delta 19.5, compile(row).dig("children", 0, "maxHeight")
  end

  # A fixed column that centres its stack moves every layer by the height of each: all keep their caps,
  # but a hidden layer out of the flow, which moves nothing.
  def test_a_fixed_column_that_centres_its_stack_keeps_every_cap_but_one_out_of_the_flow
    aside = label("Hint", {}, 19.5, style: { "position" => "absolute" }, invisible: true)
    kids = [aside, label("First", { "y" => 20 }, 19.5), label("Second", { "y" => 40 }, 19.5)]
    column = el("div", { "w" => 200, "h" => 80 }, style: LayoutFacts::COLUMN.merge("justifyContent" => "center"),
                                                  declared: FIXED, children: kids)

    assert_equal([nil, 19.5, 19.5], compile(column)["children"].map { |kid| kid["maxHeight"] })
  end

  # The last text of a fixed column that stacks from its top moves nothing below it, whatever follows
  # it out of the flow or hidden.
  def test_the_last_text_of_a_fixed_column_from_its_top_drops_its_cap
    after = [nil, el("div", { "y" => 40, "w" => 20, "h" => 10 }, style: { "position" => "absolute" }, colors: filled),
             el("div", { "y" => 20, "w" => 20, "h" => 10 }, colors: filled, invisible: true)]
    drops = after.map do |other|
      kids = [label("Name", {}, 19.5), other].compact
      compile(el("div", { "w" => 200, "h" => 80 }, style: LayoutFacts::COLUMN, declared: FIXED, children: kids))
        .dig("children", 0, "maxHeight")
    end

    assert_equal [nil, nil, nil], drops
  end

  # A column that hugs its text hands its height to the column it sits in, where a box follows it.
  def test_a_column_that_hugs_passes_its_height_to_its_parent
    start = LayoutFacts::COLUMN.merge("alignSelf" => "flex-start")
    inner = el("div", { "y" => 20, "w" => 60, "h" => 19.5 }, style: start,
                                                             children: [label("Name", { "y" => 20 }, 19.5)])
    kids = [inner, el("div", { "y" => 40, "w" => 20, "h" => 10 }, colors: filled)]
    outer = el("div", { "w" => 200, "h" => 80 }, style: LayoutFacts::COLUMN.merge("justifyContent" => "center"),
                                                 declared: FIXED, children: kids)

    assert_in_delta 19.5, compile(outer).dig("children", 0, "children", 0, "maxHeight")
  end

  # Two lines on a fractional line in a grid's cell: the cell's row is the grid's, and the cap goes.
  def test_lines_in_a_grid_cell_drop_their_cap
    tracks = { "display" => "grid", "gridTemplateColumns" => "100px 100px", "gridTemplateRows" => "38.5px" }
    text = el("p", { "w" => 100, "h" => 38.5 }, style: { "lineHeight" => "19.25px" },
                                                children: [words("Two lines", { "w" => 90, "h" => 34 }, lines: 2)])
    other = el("div", { "x" => 100, "w" => 100, "h" => 38.5 }, colors: filled)
    grid = el("div", { "w" => 200, "h" => 38.5 }, style: tracks, children: [text, other])

    assert_nil compile(grid).dig("children", 0, "maxHeight")
  end
end
