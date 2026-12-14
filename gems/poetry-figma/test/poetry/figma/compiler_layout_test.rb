# frozen_string_literal: true

require "test_helper"
require_relative "compiler_facts"

# The auto layout each kind of box gets: a flex box's gaps along and across
# its direction, a table row that stretches its boxes, a table cell aligned as
# vertical-align says; and what a part holds or is (an optional icon, a nested
# component, a panel the viewport places).
class CompilerLayoutTest < Minitest::Test
  include FigmaFixtures
  include CompilerFacts

  GAPS = { "rowGap" => "8px", "columnGap" => "20px" }.freeze
  RED = { "backgroundColor" => "rgb(255, 0, 0)" }.freeze

  def gaps(direction, wrap: false)
    style = GAPS.merge("display" => "flex", "flexDirection" => direction)
    style["flexWrap"] = "wrap" if wrap
    kids = [el("i", { "w" => 10, "h" => 10 }), el("i", { "x" => 30, "y" => 18, "w" => 10, "h" => 10 })]
    layout = compiler.variant(el("div", { "w" => 100, "h" => 100 }, style: style, children: kids))["layout"]
    [layout.dig("gap", "value"), layout.dig("crossGap", "value")]
  end

  def test_a_flex_row_spaces_by_its_column_gap_and_its_lines_by_its_row_gap
    assert_equal [20.0, nil], gaps("row")
    assert_equal [20.0, 8.0], gaps("row", wrap: true)
  end

  def test_a_flex_column_spaces_by_its_row_gap_and_its_lines_by_its_column_gap
    assert_equal [8.0, nil], gaps("column")
    assert_equal [8.0, 20.0], gaps("column", wrap: true)
  end

  def test_a_table_rows_boxes_fill_its_height
    kids = [0, 50].map { |x| el("div", { "x" => x, "w" => 50, "h" => 40 }, colors: RED) }
    tree = compiler.variant(el("tr", { "w" => 100, "h" => 40 }, style: { "display" => "table-row" }, children: kids))

    assert_equal(%w[FILL FILL], tree["children"].map { |kid| kid.dig("sizing", "v") })
  end

  def cell(align, kids)
    style = { "display" => "table-cell" }
    style["verticalAlign"] = align if align
    compiler.variant(el("td", { "w" => 100, "h" => 40 }, style: style, children: kids))["layout"]
  end

  def chips
    chip = { "display" => "inline-block" }
    [el("a", { "w" => 20, "h" => 20 }, style: chip), el("a", { "x" => 28, "w" => 20, "h" => 20 }, style: chip)]
  end

  # Inline boxes across a row keep their baseline unless the cell says where they sit.
  def test_a_cell_sets_a_row_of_inline_boxes_across_and_a_stack_down
    rows = [nil, "top", "middle", "bottom"].map { cell(it, chips)["counter"] }
    stacks = %w[top middle bottom].map { cell(it, [el("div", { "h" => 10 })])["primary"] }

    assert_equal %w[BASELINE BASELINE CENTER MAX], rows
    assert_equal %w[MIN CENTER MAX], stacks
  end

  def part(kid)
    slot = el("span", { "w" => 16, "h" => 16 }, attrs: { "data-slot" => "icon-slot" }, children: [kid])
    compiler.variant(el("div", { "w" => 100, "h" => 16 }, children: [slot]))["children"].first
  end

  def test_a_part_holding_only_an_optional_icon_is_hidden_behind_a_toggle
    svg = '<svg viewBox="0 0 24 24"><path d="M0 0"/></svg>'
    shown = part(el("svg", { "w" => 16, "h" => 16 }, attrs: { "data-figma-optional" => "leading" }, svg: svg))

    assert_equal [false, "Leading icon"], shown.values_at("visible", "toggle")
  end

  def test_a_part_holding_another_element_marked_optional_stays_shown
    shown = part(el("span", { "w" => 16, "h" => 16 }, attrs: { "data-figma-optional" => "leading" }))

    refute shown.key?("visible")
    refute shown.key?("toggle")
  end

  # Icons are drawn, never instances, even where the plan builds a component of that name.
  def test_an_icon_marked_as_a_component_stays_layers
    figma = Poetry::Figma::Compiler.new(colors: {}, spacing: 4.0, radius: 10.0,
                                        components: %w[poetry/ui/badge poetry/ui/icon])
    icon = el("span", { "w" => 16, "h" => 16 }, attrs: { "data-component" => "icon" }, colors: RED)
    tree = figma.variant(el("div", { "w" => 100, "h" => 16 }, children: [icon]), self_path: "poetry/ui/badge")

    assert_equal "FRAME", tree["children"].first["type"]
    assert_empty figma.warnings
  end

  def panel(style)
    kids = [words("Title", { "y" => 0.5, "h" => 22.75 }), el("div", { "y" => 31, "h" => 10 }, colors: RED)]
    style = style.merge("lineHeight" => "22.75px")
    root = el("div", { "y" => 0.5, "w" => 100, "h" => 40.5 }, style: style, children: kids)
    compiler.variant(root)["children"].first
  end

  # A text is held so the layer after it lands where Chrome drew it; a panel the viewport places
  # sits wherever the page puts it, so its texts keep their own lines.
  def test_a_fixed_panels_texts_are_not_held_to_where_chrome_drew_the_next_layer
    assert_equal [nil, 23.25], panel({}).values_at("maxHeight", "minHeight")
    assert_equal [22.75, nil], panel("position" => "fixed").values_at("maxHeight", "minHeight")
  end
end
