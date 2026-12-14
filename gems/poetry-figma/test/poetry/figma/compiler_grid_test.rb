# frozen_string_literal: true

require "test_helper"
require_relative "compiler_facts"

# A CSS grid as a Figma grid: each child in the cell Chrome placed it in, set
# where it sits in that cell; a column that hugs only filling children keeps
# their widths; a lone row in a box of fixed height fills it.
class CompilerGridTest < Minitest::Test
  include FigmaFixtures
  include CompilerFacts

  def compile(root)
    compiler.variant(root)
  end

  # A grid at (10, 5), its tracks 8 px apart.
  def grid(columns, rows, kids, rect: {}, style: {}, declared: {})
    el("div", { "x" => 10, "y" => 5, "w" => 208, "h" => 48 }.merge(rect),
       style: { "display" => "grid", "gridTemplateColumns" => columns, "gridTemplateRows" => rows,
                "columnGap" => "8px", "rowGap" => "8px" }.merge(style), declared: declared, children: kids)
  end

  # A child at (x, y) from the grid's corner.
  def cell(x, y, w = 100, h = 20, tag: "div", **extra)
    el(tag, { "x" => 10 + x, "y" => 5 + y, "w" => w, "h" => h }, **extra)
  end

  def place(x, y, w = 100, h = 20, columns: "100px 100px", style: {})
    compile(grid(columns, "20px 20px", [cell(x, y, w, h)], style: style))["children"].first["grid"]
  end

  def test_a_grid_of_one_column_is_a_stack_its_children_fill
    tree = compile(grid("200px", "20px", [cell(0, 0, 200)], style: { "columnGap" => "normal" }))

    assert_equal "VERTICAL", tree.dig("layout", "mode")
    assert_equal "FILL", tree["children"].first.dig("sizing", "h")
  end

  def test_each_child_takes_the_cell_it_sits_in
    tree = compile(grid("100px 100px", "20px 20px", [cell(0, 0), cell(108, 0), cell(0, 28), cell(108, 28)]))
    cells = tree["children"].map { |node| node["grid"].values_at("row", "column") }

    assert_equal [[0, 0], [0, 1], [1, 0], [1, 1]], cells
    assert_equal({ "row" => 0, "column" => 0, "rowSpan" => 1, "columnSpan" => 1 }, tree["children"].first["grid"])
  end

  def test_a_child_reaching_into_the_gap_spans_one_cell_and_one_across_both_spans_two
    assert_equal({ "row" => 0, "column" => 0, "rowSpan" => 1, "columnSpan" => 1 }, place(0, 0, 103, 23))
    assert_equal 2, place(0, 0, 208)["columnSpan"]
  end

  def test_a_child_in_the_middle_of_its_cell_is_centred_give_or_take_a_pixel
    assert_equal "CENTER", place(40, 0, 20)["hAlign"]
    assert_equal "CENTER", place(41, 0, 20)["hAlign"]
    assert_equal "CENTER", place(108, 34, 100, 10)["vAlign"]
  end

  def test_a_child_at_the_end_of_its_cell_is_set_there_give_or_take_a_pixel
    assert_equal "MAX", place(188, 0, 20)["hAlign"]
    assert_equal "MAX", place(187, 0, 20)["hAlign"]
    assert_equal "MAX", place(188, 0, 20, columns: "120px 80px")["hAlign"]
  end

  def test_a_child_at_the_start_of_its_cell_or_a_pixel_short_of_filling_it_is_not_aligned
    assert_equal({ "row" => 0, "column" => 0, "rowSpan" => 1, "columnSpan" => 1 }, place(0, 0, 60, 10))
    assert_nil place(0, 0, 99)["hAlign"]
  end

  def test_a_child_spanning_two_columns_is_centred_across_both_and_the_gap
    assert_equal({ "row" => 0, "column" => 0, "rowSpan" => 1, "columnSpan" => 2, "hAlign" => "CENTER" },
                 place(54, 0))
  end

  # Cells are measured inside the grid's border.
  def test_a_bordered_grids_cells_start_inside_its_border
    root = grid("100px 100px", "20px 20px", [cell(42, 2, 20)], style: bordered("2px"))

    assert_equal "CENTER", compile(root)["children"].first.dig("grid", "hAlign")
  end

  def sizes(kids, declared: { "grid-template-columns" => "auto 1fr" })
    compile(grid("100px 100px", "20px 20px", kids, declared: declared))["children"].map do |node|
      node.dig("sizing", "h")
    end
  end

  def test_a_hugging_column_of_filling_children_keeps_their_widths
    assert_equal %w[FIXED FILL], sizes([cell(0, 0), cell(108, 0)])
  end

  def test_a_layer_out_of_the_flow_or_hidden_in_the_column_does_not_count
    floating = cell(0, 28, 20, style: { "position" => "absolute" })
    hidden = cell(0, 28, 50, hidden: true, declared: { "width" => "50px" })

    assert_equal %w[FIXED FIXED], sizes([cell(0, 0), floating])
    assert_equal %w[FIXED FIXED], sizes([cell(0, 0), hidden])
  end

  def test_a_child_spanning_out_of_the_column_or_one_of_a_fixed_width_leaves_the_others_filling
    assert_equal %w[FIXED FILL], sizes([cell(0, 0), cell(0, 28, 208)])
    assert_equal %w[FILL FIXED], sizes([cell(0, 0), cell(0, 28, 50, declared: { "width" => "50px" })])
  end

  def lone_row(kids, declared: { "min-height" => "44px" })
    compile(grid("100px 100px", "44px", kids, rect: { "h" => 44 }, declared: declared)).dig("layout", "grid", "rows")
  end

  def test_a_lone_row_in_a_box_of_fixed_height_fills_it
    assert_equal [{ "type" => "FLEX", "value" => 1 }], lone_row([cell(0, 12, 100, 20), cell(108, 0, 100, 43.5)])
  end

  def test_a_layer_out_of_the_flow_or_hidden_does_not_hold_the_row_to_its_height
    floating = cell(108, 0, 20, 50, style: { "position" => "absolute" })
    hidden = cell(108, 0, 100, 50, hidden: true)

    assert_equal [{ "type" => "FLEX", "value" => 1 }], lone_row([cell(0, 12), floating])
    assert_equal [{ "type" => "FLEX", "value" => 1 }], lone_row([cell(0, 12), hidden])
  end

  def test_a_lone_row_as_tall_as_a_child_or_holding_none_or_in_a_hugging_box_hugs
    hug = [{ "type" => "HUG" }]

    assert_equal hug, lone_row([cell(0, 12), cell(108, 0, 100, 44)])
    assert_equal hug, lone_row([cell(0, 12, 20, 20, style: { "position" => "absolute" })])
    assert_equal hug, lone_row([cell(0, 12)], declared: {})
  end

  def test_a_grid_of_two_rows_keeps_them_hugging
    kids = [cell(0, 0, 100, 10), cell(0, 28, 100, 10)]
    root = grid("100px 100px", "20px 20px", kids, declared: { "min-height" => "48px" })

    assert_equal [{ "type" => "HUG" }, { "type" => "HUG" }], compile(root).dig("layout", "grid", "rows")
  end
end
