# frozen_string_literal: true

require "test_helper"
require_relative "layout_facts"

# How each layer sizes on each axis, as CSS sized its element: hugging, filling its parent or fixed,
# in a row, a column, a grid's cell and at the root.
class LayoutSizingTest < Minitest::Test
  include LayoutFacts

  GROW = { "flexGrow" => "1" }.freeze

  def box(rect, style: {}, declared: {})
    el("div", { "w" => 100, "h" => 40 }.merge(rect), style: style, declared: declared, colors: filled)
  end

  # The sizing of a compiled root and of each of its layers, "h/v".
  def sizes(root)
    tree = compile(root)
    [tree, *tree["children"].reject { |kid| kid["name"] == "spacer" }].map do |node|
      node["sizing"].values_at("h", "v").join("/")
    end
  end

  def row(kids, style: {}, declared: {}, w: 200)
    el("div", { "w" => w, "h" => 40 }, style: LayoutFacts::ROW.merge(style), declared: declared, children: kids)
  end

  def column(kids, style: {}, declared: {}, h: 40)
    el("div", { "w" => 200, "h" => h }, style: LayoutFacts::COLUMN.merge(style), declared: declared, children: kids)
  end

  # Children that all grow in a row that hugs them: CSS ignores the growth, and they keep their size.
  # In a row of its own width they share it; one that grows beside one that does not takes the rest.
  def test_growing_children_fill_a_row_unless_all_grow_in_one_that_hugs
    pair = [box({}, style: GROW), box({ "x" => 100 }, style: GROW)]
    inline = { "display" => "inline-flex" }

    assert_equal %w[HUG/FIXED HUG/FILL HUG/FILL],
                 sizes(row(pair, style: inline, declared: { "height" => "40px" }))
    assert_equal %w[FIXED/HUG FILL/FIXED FILL/FIXED], sizes(row(pair))
    one = [box({}, style: GROW), box({ "x" => 100 }, declared: { "width" => "100px" })]

    assert_equal %w[HUG/HUG FILL/FIXED FIXED/FIXED], sizes(row(one, style: inline))
    assert_equal %w[FIXED/HUG FILL/FIXED HUG/FIXED], sizes(row([box({}, style: GROW), box({ "x" => 100 })]))
  end

  # Down a column that hugs its height, children that all grow keep theirs; beside one that does not, one
  # that grows fills the column's height.
  def test_growing_children_fill_a_column_unless_all_grow_in_one_that_hugs
    pair = [box({ "w" => 200, "h" => 20 }, style: GROW), box({ "y" => 20, "w" => 200, "h" => 20 }, style: GROW)]

    assert_equal %w[FIXED/HUG FILL/HUG FILL/HUG], sizes(column(pair))
    one = [box({ "w" => 200, "h" => 60 }, style: GROW), box({ "y" => 60, "w" => 200, "h" => 20 })]

    assert_equal %w[FIXED/FIXED FILL/FILL FILL/HUG], sizes(column(one, declared: { "height" => "80px" }, h: 80))
  end

  # In a row: a declared width or min-width is fixed, a full width fills (and takes a line of its own,
  # fixed, in a row that wraps); a declared height is fixed, and a row that stretches fills the rest's,
  # but one that places itself.
  def test_a_rows_children_size_as_declared
    kids = [box({ "w" => 120 }, declared: { "width" => "120px" }),
            box({ "x" => 120, "w" => 30 }, declared: { "min-width" => "30px" }),
            box({ "x" => 150, "w" => 50 }, declared: { "width" => "100%" }),
            box({ "x" => 200, "w" => 10, "h" => 20 }, declared: { "height" => "20px" }),
            box({ "x" => 210, "w" => 10 }, style: { "alignSelf" => "flex-start" })]

    assert_equal %w[FIXED/HUG FIXED/FILL FIXED/FILL FILL/FILL HUG/FIXED HUG/HUG], sizes(row(kids, w: 220))
    wrapping = row([box({ "w" => 200 }, declared: { "width" => "100%" })], style: { "flexWrap" => "wrap" })

    assert_equal %w[FIXED/HUG FIXED/FIXED], sizes(wrapping)
  end

  # In a column: a declared width or min-width is fixed, an aspect ratio keeps its height, an inline box in
  # a block keeps its line's, and only a column that stretches fills a child's width, unless declared full.
  def test_a_columns_children_size_as_declared
    kids = [box({ "w" => 120 }, declared: { "width" => "120px" }),
            box({ "y" => 40, "w" => 30 }, declared: { "min-width" => "30px" }),
            box({ "y" => 80, "w" => 40 }, style: { "aspectRatio" => "1 / 1" })]

    assert_equal %w[FIXED/HUG FIXED/HUG FIXED/HUG FILL/FIXED], sizes(column(kids, h: 120))
    centred = [box({ "w" => 50 }), box({ "y" => 40, "w" => 200 }, declared: { "width" => "100%" })]

    assert_equal %w[FIXED/HUG HUG/HUG FILL/HUG], sizes(column(centred, style: { "alignItems" => "center" }, h: 80))
    chip = box({ "w" => 50, "h" => 24 }, style: { "display" => "inline-block", "paddingLeft" => "4px" })

    assert_equal %w[FIXED/HUG HUG/FIXED], sizes(el("div", { "w" => 200, "h" => 24 }, children: [chip]))
  end

  # In a grid's cell: a declared width is fixed, a fitted box hugs, the rest fill; a declared height is
  # fixed, the rest hug.
  def test_a_grid_cells_children_size_as_declared
    tracks = { "display" => "grid", "gridTemplateColumns" => "100px 100px 100px", "gridTemplateRows" => "40px" }
    kids = [box({ "w" => 80, "h" => 20 }, declared: { "width" => "80px" }),
            box({ "x" => 100, "w" => 50, "h" => 20 }, declared: { "width" => "fit-content" }),
            box({ "x" => 200, "h" => 40 }, declared: { "height" => "40px" })]

    assert_equal %w[FIXED/HUG FIXED/HUG HUG/HUG FILL/FIXED],
                 sizes(el("div", { "w" => 300, "h" => 40 }, style: tracks, children: kids))
  end

  # The root: an inline one hugs its width unless a width is declared, a full width included; a table
  # cell compiled alone hugs its height, as any root does.
  def test_a_root_hugs_its_width_only_when_inline_and_free
    inline = { "display" => "inline-flex" }
    kids = [box({ "w" => 50 })]

    assert_equal "HUG/HUG", sizes(row(kids, style: inline)).first
    assert_equal "FIXED/HUG", sizes(row(kids, style: inline, declared: { "width" => "120px" })).first
    assert_equal "FIXED/HUG", sizes(row(kids, style: inline, declared: { "width" => "100%" })).first
    cell = el("td", { "w" => 200, "h" => 40 }, style: { "display" => "table-cell" }, children: [box({ "w" => 200 })])

    assert_equal "FIXED/HUG", sizes(cell).first
  end

  # Facts as the walker reports them, before their declarations are merged in: sized by what Chrome
  # computed. A nested component reported with no style at all is still placed as an instance.
  def test_facts_without_declarations_or_style_are_sized_by_what_chrome_drew
    bare = box({ "w" => 200 }).except("declared")
    button = { "kind" => "element", "id" => 1, "tag" => "button", "attrs" => { "data-component" => "button" },
               "rect" => { "x" => 0, "y" => 40, "w" => 80, "h" => 36 }, "children" => [] }
    built = compile(column([bare, button], h: 76))["children"]

    assert_equal([%w[FILL HUG], %w[HUG HUG]], built.map { |node| node["sizing"].values_at("h", "v") })
    assert_equal "INSTANCE", built.last["type"]
  end
end
