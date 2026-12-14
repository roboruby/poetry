# frozen_string_literal: true

require "test_helper"
require_relative "layout_facts"

# Which frames place their texts: a column that hugs or stacks from its top holds each open text box to land
# what follows it; one that centres its stack in a fixed height, wraps, or a grid of rows that does not hug,
# leaves its texts as they are; a frame that does not hug ends what it holds at its own place; a panel laid
# over the rest keeps its height; and a drawn box ends on the whole pixel Chrome draws its edge on.
class LayoutSettleTest < Minitest::Test
  include LayoutFacts

  def line(name, y)
    label(name, { "y" => y }, 19.5)
  end

  def box(y, h = 20)
    el("div", { "y" => y, "w" => 200, "h" => h }, colors: filled)
  end

  def caps(nodes)
    nodes.map { |node| node.slice("maxHeight", "minHeight") }
  end

  # A title, then a box measured at 19.75 and drawn at 20: held to 19.75 it lands the box there.
  def title_over_box(style, declared: {})
    column = el("div", { "w" => 200, "h" => 39.75 }, style: LayoutFacts::COLUMN.merge(style), declared: declared,
                                                     children: [line("Title", 0), box(19.75)])
    compile(column).dig("children", 0).slice("maxHeight", "minHeight")
  end

  def test_a_column_that_hugs_holds_its_text_to_land_the_box_after_it_even_when_it_centres
    assert_equal({ "maxHeight" => 19.75 }, title_over_box({ "justifyContent" => "center" }))
  end

  def test_a_fixed_column_that_centres_or_a_column_that_wraps_leaves_its_texts
    assert_equal({ "maxHeight" => 19.5 }, title_over_box({ "justifyContent" => "center" },
                                                         declared: { "height" => "80px" }))
    assert_equal({ "maxHeight" => 19.5 }, title_over_box({ "flexWrap" => "wrap" }))
  end

  # A Field's grid (see real_layout_test): rows that hug are fixed to land the description where Chrome
  # draws it; in a grid of fixed height they keep hugging.
  def test_a_grid_of_fixed_height_keeps_its_rows
    tracks = { "display" => "grid", "gridTemplateColumns" => "18px 418px", "gridTemplateRows" => "19.5px 21px",
               "columnGap" => "12px", "rowGap" => "12px" }
    label = el("label", { "x" => 30, "w" => 120, "h" => 19.5 }, style: { "lineHeight" => "19.5px" },
                                                                children: [words("Email", { "x" => 30, "y" => 1 })])
    check = el("div", { "y" => 0.75, "w" => 18, "h" => 18 }, declared: { "height" => "18px" }, colors: filled)
    description = el("p", { "x" => 30, "y" => 31.5, "w" => 418, "h" => 21 }, style: { "lineHeight" => "21px" },
                                                                             children: [words("Sent", { "y" => 33.5 })])
    field = el("div", { "w" => 448, "h" => 52.5 }, style: tracks, declared: { "height" => "52.5px" },
                                                   children: [label, check, description])

    assert_equal [{ "type" => "HUG" }, { "type" => "HUG" }], compile(field).dig("layout", "grid", "rows")
  end

  # A row in a grid of one row: the row's line is not held (nothing follows it), and the grid's row moves
  # nothing, so its cap goes.
  def test_a_text_in_a_grid_of_one_row_is_left_as_it_is
    tracks = { "display" => "grid", "gridTemplateColumns" => "100px 100px", "gridTemplateRows" => "20px" }
    row = el("div", { "w" => 100, "h" => 20 }, style: LayoutFacts::ROW, children: [line("Name", 0)])
    grid = el("div", { "w" => 200, "h" => 20 }, style: tracks,
                                                children: [row, el("div", { "x" => 100, "w" => 100 }, colors: filled)])

    assert_equal({}, compile(grid).dig("children", 0, "children", 0).slice("maxHeight", "minHeight"))
  end

  # A drawn column in a fixed column that centres it: its first line held to land the second (at 29.5,
  # drawn at 30), and its second given back the half pixel, against the column it sits in, not its own
  # edge (49.25, drawn at 49).
  def test_a_column_in_a_centred_column_ends_where_it_was_placed
    inner = el("div", { "y" => 10, "w" => 200, "h" => 39.25 }, style: LayoutFacts::COLUMN, colors: filled,
                                                               children: [line("First", 10), line("Second", 29.5)])
    outer = el("div", { "w" => 200, "h" => 120 }, style: LayoutFacts::COLUMN.merge("justifyContent" => "center"),
                                                  declared: { "height" => "120px" }, children: [inner])

    assert_equal [{}, { "maxHeight" => 19.0 }], caps(compile(outer).dig("children", 0, "children"))
  end

  # Inside a centred column a layer is placed by its top, a box after it or not: the line before a column
  # at 29.5 (drawn at 30) keeps Figma's 20 px box, though the column's own first line is at 30.25.
  def test_a_layer_in_a_centred_column_is_placed_by_its_top
    after = el("div", { "y" => 29.5, "w" => 200, "h" => 20 }, style: LayoutFacts::COLUMN,
                                                              children: [line("Detail", 30.25)])
    inner = el("div", { "y" => 10, "w" => 200, "h" => 39.5 }, style: LayoutFacts::COLUMN,
                                                              children: [line("First", 10), after])
    outer = el("div", { "w" => 200, "h" => 120 }, style: LayoutFacts::COLUMN.merge("justifyContent" => "center"),
                                                  declared: { "height" => "120px" }, children: [inner])

    assert_equal({}, compile(outer).dig("children", 0, "children", 0).slice("maxHeight", "minHeight"))
  end

  # A Popover's panel laid over the rest keeps its height: its line is held to itself, not to the panel's
  # edge (80.25, drawn at 80).
  def test_a_panel_laid_over_the_rest_keeps_its_line
    panel = el("div", { "y" => 50, "w" => 200, "h" => 30.25 },
               style: LayoutFacts::COLUMN.merge("position" => "absolute", "paddingTop" => "2.25px"),
               colors: filled, children: [line("Menu", 52.25)])
    root = el("div", { "w" => 200, "h" => 40 }, style: LayoutFacts::COLUMN, children: [box(0, 40), panel])

    assert_equal({ "maxHeight" => 19.5 }, compile(root).dig("children", 1, "children", 0).slice("maxHeight"))
  end

  # A fixed column hands nothing up: the box after it is no reason to hold its line, and its own last line
  # ends where it was placed. A column centred in a fixed height or a grid that places nothing ends nothing.
  def test_a_column_that_does_not_hug_ends_what_it_holds
    fixed = el("div", { "w" => 200, "h" => 40 }, style: LayoutFacts::COLUMN, declared: { "height" => "40px" },
                                                 children: [line("Title", 0)])
    column = compile(el("div", { "w" => 200, "h" => 60 }, style: LayoutFacts::COLUMN, children: [fixed, box(40)]))

    assert_equal({}, column.dig("children", 0, "children", 0).slice("maxHeight", "minHeight"))
    two = el("div", { "w" => 200, "h" => 80 }, style: LayoutFacts::COLUMN, declared: { "height" => "80px" },
                                               children: [line("First", 0), line("Second", 19.5)])

    assert_equal [{}, { "maxHeight" => 19.0 }], caps(compile(two)["children"])
    centred = el("div", { "w" => 200, "h" => 40 }, style: LayoutFacts::COLUMN.merge("justifyContent" => "center"),
                                                   declared: { "height" => "40px" }, children: [line("Title", 10)])
    stack = compile(el("div", { "w" => 200, "h" => 60 }, style: LayoutFacts::COLUMN, children: [centred, box(40)]))

    assert_equal({ "maxHeight" => 19.5 }, stack.dig("children", 0, "children", 0).slice("maxHeight"))
  end

  # A drawn column ending a fixed one: its last line given back to where it was placed (19 px), not landed
  # on its own edge (58.75, drawn at 59).
  def test_a_drawn_column_ending_a_fixed_column_ends_where_it_was_placed
    inner = el("div", { "y" => 19.5, "w" => 200, "h" => 39.25 }, style: LayoutFacts::COLUMN, colors: filled,
                                                                 children: [line("First", 19.5), line("Second", 39.5)])
    outer = el("div", { "w" => 200, "h" => 80 }, style: LayoutFacts::COLUMN, declared: { "height" => "80px" },
                                                 children: [line("Title", 0), inner])

    assert_equal [{ "maxHeight" => 19.5 }, { "maxHeight" => 19.0 }],
                 caps(compile(outer).dig("children", 1, "children"))
  end

  # A Bubble in a drawn panel with more padding below: the line ends on the bubble's edge (28.75, drawn
  # at 29), the innermost drawn box around it, not the panel's (37, a whole pixel).
  def test_a_line_ends_on_the_edge_of_the_innermost_drawn_box_around_it
    bubble = el("div", { "y" => 8, "w" => 200, "h" => 20.75 }, style: LayoutFacts::COLUMN, colors: filled,
                                                               children: [line("Sounds good", 10)])
    panel = el("div", { "w" => 200, "h" => 37 },
               style: LayoutFacts::COLUMN.merge("paddingTop" => "8px", "paddingBottom" => "8.25px"), colors: filled,
               children: [bubble])

    assert_equal({ "maxHeight" => 19.75 }, compile(panel).dig("children", 0, "children", 0).slice("maxHeight"))
  end

  # A drawn column holding one line: its edge (19.5 down, drawn at 20) is read from the component's top, so
  # wherever the page puts the component its line keeps Figma's box. Read twice, it was capped at 19.25 at
  # a top of 100.25 and at 19.5 at 100.5.
  def test_a_drawn_box_ends_alike_wherever_the_component_sits
    held = [0, 100.25, 100.5].map do |top|
      column = el("div", { "y" => top, "w" => 100, "h" => 19.5 }, style: LayoutFacts::COLUMN, colors: filled,
                                                                  children: [line("Title", top)])
      compile(column).dig("children", 0).slice("maxHeight", "minHeight")
    end

    assert_equal [{}, {}, {}], held
  end
end
