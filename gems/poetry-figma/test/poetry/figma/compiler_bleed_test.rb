# frozen_string_literal: true

require "test_helper"
require_relative "compiler_facts"

# Children that reach past their parent's content box by negative margins,
# which Figma does not have: the padding on that side gives way, what it cannot
# give puts a fixed cell's one child where Chrome drew it, and a child held in
# from its sides by margins is wrapped in a frame padded by them.
class CompilerBleedTest < Minitest::Test
  include FigmaFixtures
  include CompilerFacts

  STEP = "calc(var(--spacing) * 4)"

  def compile(root)
    compiler.variant(root)
  end

  def padding(root)
    compile(root).dig("layout", "padding")
  end

  # A header cell 120 wide, padded 8 on its sides, in its row: the cell is fixed on both axes.
  def cell(children)
    th = el("th", { "w" => 120, "h" => 40 }, style: { "display" => "table-cell", "paddingLeft" => "8px",
                                                      "paddingRight" => "8px" }, children: children)
    compile(el("tr", { "w" => 120, "h" => 40 }, style: { "display" => "table-row" }, children: [th]))["children"].first
  end

  def test_a_cells_one_child_bleeding_past_its_padding_is_placed_where_chrome_drew_it
    held = cell([el("div", { "x" => -4, "y" => 10, "w" => 116 })])
    child = held["children"].first

    assert_equal [0.0, true, { "h" => "FIXED", "v" => "HUG" }],
                 [held.dig("layout", "padding", "l"), child["absolute"], child["sizing"]]
  end

  def test_a_cells_child_bleeding_within_the_padding_or_half_a_pixel_past_it_stays_in_the_flow
    within = cell([el("div", { "x" => 4, "y" => 10, "w" => 108 })])
    half = cell([el("div", { "x" => -0.5, "y" => 10, "w" => 112.5 })])

    assert_equal [4.0, nil], [within.dig("layout", "padding", "l"), within["children"].first["absolute"]]
    assert_equal [0.0, nil], [half.dig("layout", "padding", "l"), half["children"].first["absolute"]]
  end

  def test_two_children_bleeding_alike_stay_in_the_flow
    held = cell([el("div", { "x" => -4, "w" => 116 }), el("div", { "x" => -4, "y" => 20, "w" => 116 })])

    assert_equal([nil, nil], held["children"].map { |child| child["absolute"] })
  end

  def test_a_bleeding_child_of_a_box_that_hugs_its_height_stays_in_the_flow
    box = el("div", { "w" => 120, "h" => 20 }, style: { "paddingLeft" => "8px" },
                                               children: [el("div", { "x" => -4, "w" => 124 })])

    assert_nil compile(box)["children"].first["absolute"]
  end

  # A pre padded 16 on its left, holding lines that start at these x.
  def pre(*lefts, margin: "-12px", declared: {})
    lines = lefts.each_with_index.map do |x, index|
      el("div", { "x" => x, "y" => index * 20, "w" => 200 - x }, style: { "marginLeft" => margin })
    end
    el("pre", { "w" => 216, "h" => lefts.length * 20 }, style: { "paddingLeft" => "16px", "paddingRight" => "16px" },
                                                        declared: declared, children: lines)
  end

  def test_lines_bleeding_alike_take_the_padding_as_far_as_the_least_of_them
    assert_in_delta 4.0, padding(pre(4, 3.6))["l"]
  end

  def test_lines_bleeding_unequally_or_half_a_pixel_keep_the_padding
    assert_in_delta 16.0, padding(pre(4, 12))["l"]
    assert_in_delta 16.0, padding(pre(4, 3.5))["l"]
    assert_in_delta 16.0, padding(pre(15.5, 15.5))["l"]
    assert_in_delta 16.0, padding(pre(15.8, 15.4, 15.8))["l"]
  end

  def test_lines_inside_the_content_keep_the_padding_and_its_binding
    sides = { "padding-left" => STEP, "padding-right" => STEP }
    held = { "t" => 0.0, "r" => 16.0, "b" => 0.0, "l" => 16.0, "vars" => { "l" => "spacing/4", "r" => "spacing/4" } }

    assert_equal held, padding(pre(16, 20, margin: "0px", declared: sides))
  end

  # Code Block: a code box with no padding of its own, its lines -mx-3, in a pre padded 12.
  def code_block(lines, code: {}, extra: [])
    code = el("code", { "x" => 12, "w" => 424, "h" => 46 }, style: code, children: lines + extra)
    el("pre", { "w" => 448, "h" => 46 }, style: { "paddingLeft" => "12px", "paddingRight" => "12px" },
                                         children: [code])
  end

  def line(y, x: 0, width: 448, look: {})
    el("span", { "x" => x, "y" => y, "w" => width, "h" => 23 },
       style: { "marginLeft" => "-12px", "marginRight" => "-12px" }.merge(look))
  end

  def test_lines_bleeding_through_a_code_box_reach_past_it_to_the_closest_edge
    assert_equal [0.0, 0.0], padding(code_block([line(0), line(23)])).values_at("l", "r")
    assert_equal([0.0, 0.6], padding(code_block([line(0, width: 447.4), line(23, x: 0.4, width: 446.6)]))
      .values_at("l", "r").map { |side| side.round(2) })
  end

  def test_what_sits_out_of_the_flow_or_runs_as_text_in_the_code_box_takes_no_part
    copy = el("button", { "x" => 400, "w" => 24 }, style: { "position" => "absolute" })

    assert_equal [0.0, 0.0], padding(code_block([line(0), line(23)], extra: [copy])).values_at("l", "r")
    assert_equal [0.0, 0.0], padding(code_block([line(0), line(23)], extra: [words("$", { "x" => 12 })]))
      .values_at("l", "r")
  end

  def test_a_code_box_with_padding_or_a_border_of_its_own_holds_its_lines
    framed = { "borderLeftWidth" => "1px", "borderLeftStyle" => "solid", "borderRightWidth" => "1px",
               "borderRightStyle" => "solid" }

    assert_equal [12.0, 12.0], padding(code_block([line(0, x: 4, width: 440), line(23, x: 4, width: 440)],
                                                  code: { "paddingLeft" => "4px", "paddingRight" => "4px" }))
      .values_at("l", "r")
    assert_equal [12.0, 12.0], padding(code_block([line(0), line(23)], code: framed)).values_at("l", "r")
  end

  def test_lines_reaching_unequally_or_not_all_by_a_margin_reach_no_further_than_the_code_box
    assert_equal [12.0, 12.0], padding(code_block([line(0), line(23, x: 4, width: 440)])).values_at("l", "r")
    assert_equal [12.0, 12.0], padding(code_block([line(0), line(23, x: 0.5, width: 447)])).values_at("l", "r")
    assert_equal [12.0, 12.0], padding(code_block([line(0), line(23, look: { "marginLeft" => "0px",
                                                                             "marginRight" => "0px" })]))
      .values_at("l", "r")
  end

  # Lines pushed past the code box's other edge (a relative offset) do not move the side they do not reach.
  def test_lines_pushed_past_the_far_edge_reach_only_on_their_own_side
    left = { "paddingLeft" => "4px" }
    pushed = [line(0, x: -300, width: 100), line(23, x: -300, width: 100)]

    assert_in_delta 12.0, padding(code_block(pushed, code: left))["l"]
    right = { "paddingRight" => "4px" }
    beyond = [line(0, x: 500, width: 100), line(23, x: 500, width: 100)]

    assert_in_delta 12.0, padding(code_block(beyond, code: right))["r"]
  end

  # A tag 62 wide at x 10, padded 8: its first child (an icon, -ml-1) or its last (a remove button,
  # -mr-0.5) reaches into the padding.
  def tag(kids, style: {}, declared: {})
    flex({ "x" => 10, "w" => 62, "h" => 22 }, kids, style: { "paddingLeft" => "8px", "paddingRight" => "8px",
                                                             "alignItems" => "center" }.merge(style),
                                                    declared: declared)
  end

  def icon(x, look = { "marginLeft" => "-4px" })
    el("svg", { "x" => x, "w" => 12, "h" => 12 }, style: look)
  end

  def label(x)
    el("span", { "x" => x, "w" => 30, "h" => 16 })
  end

  def test_a_rows_first_child_with_a_negative_margin_takes_the_padding_on_its_left
    assert_equal [4.0, 8.0], padding(tag([icon(14), label(30)])).values_at("l", "r")
  end

  def test_a_wrapping_or_reversed_row_keeps_its_padding
    wrapping = tag([icon(14), label(30)], style: { "flexWrap" => "wrap" })
    reversed = tag([icon(14)], style: { "flexDirection" => "row-reverse" })

    assert_equal [8.0, 8.0], padding(wrapping).values_at("l", "r")
    assert_equal [8.0, 8.0], padding(reversed).values_at("l", "r")
  end

  def test_a_dot_out_of_the_flow_after_the_row_leaves_its_first_child_first
    dot = el("span", { "x" => 0, "w" => 4, "h" => 4 }, style: { "position" => "absolute" })

    assert_in_delta 4.0, padding(tag([dot, icon(14), label(30)]))["l"]
  end

  def test_a_row_within_its_padding_keeps_it_and_its_binding
    sides = { "padding-left" => "calc(var(--spacing) * 2)", "padding-right" => "calc(var(--spacing) * 2)" }

    assert_equal({ "t" => 0.0, "r" => 8.0, "b" => 0.0, "l" => 8.0,
                   "vars" => { "l" => "spacing/2", "r" => "spacing/2" } },
                 padding(tag([icon(18, {}), label(34)], declared: sides)))
  end

  def test_a_negative_margin_takes_padding_only_past_the_content_of_the_row
    centred = tag([icon(20), label(36)], style: { "justifyContent" => "center" })
    overflowing = tag([icon(14, {}), label(30)])
    half = tag([icon(17.5, { "marginLeft" => "-0.5px" }), label(30)])

    assert_in_delta 8.0, padding(centred)["l"]
    assert_in_delta 8.0, padding(overflowing)["l"]
    assert_in_delta 8.0, padding(half)["l"]
  end

  def test_a_columns_first_child_moved_left_by_its_margin_takes_no_padding
    moved = el("div", { "x" => 0, "w" => 168 }, style: { "marginLeft" => "-16px" })
    column = flex({ "w" => 200, "h" => 40 }, [moved, el("div", { "x" => 16, "y" => 20, "w" => 168 })],
                  direction: "column", style: { "paddingLeft" => "16px", "paddingRight" => "16px" })

    assert_equal [16.0, 16.0], padding(column).values_at("l", "r")
  end

  def test_a_footer_reaching_part_way_into_the_padding_below_takes_that_much
    footer = el("footer", { "y" => 36, "h" => 48 }, style: { "marginBottom" => "-8px" })
    ends = { "paddingTop" => "16px", "paddingBottom" => "16px" }
    box = flex({ "w" => 100, "h" => 92 }, [el("div", { "y" => 16 }), footer], direction: "column", style: ends)

    assert_in_delta 8.0, padding(box)["b"]
  end

  # Command's search field, held 4 px in from the left and 8 from the right of its column.
  def search(field, list: el("div", { "y" => 36, "w" => 200, "h" => 100 }), style: {})
    compile(flex({ "w" => 200, "h" => 136 }, [field, list], direction: "column", style: style))["children"]
  end

  def field(x = 4, width = 188, look = { "marginLeft" => "4px", "marginRight" => "8px" })
    el("div", { "x" => x, "w" => width, "h" => 36 }, style: look)
  end

  def test_a_child_held_in_from_its_sides_by_margins_is_wrapped_in_a_frame_padded_by_them
    wrapped = search(field).first
    frame = { "type" => "FRAME", "name" => "margin", "x" => 0.0, "y" => 0.0, "w" => 200.0, "h" => 36,
              "sizing" => { "h" => "FILL", "v" => "HUG" }, "fills" => [], "clips" => false,
              "layout" => { "mode" => "VERTICAL", "primary" => "MIN", "counter" => "MIN", "gap" => { "value" => 0 },
                            "padding" => { "t" => 0, "r" => 8.0, "b" => 0, "l" => 4.0 } } }

    assert_equal frame, wrapped.except("children")
    assert_equal [4.0, "div"], wrapped["children"].first.values_at("x", "name")
  end

  def test_a_growing_child_held_in_by_margins_grows_in_its_frame
    grown = field.merge("style" => field["style"].merge("flexGrow" => "1"))

    sizing = search(grown, list: el("div", { "y" => 36, "w" => 200, "h" => 0 })).first["sizing"]

    assert_equal({ "h" => "FILL", "v" => "FILL" }, sizing)
  end

  def test_a_child_held_in_on_its_right_alone_is_wrapped_too
    assert_equal [0, 8.0], search(field(0, 192, { "marginRight" => "8px" })).first.dig("layout", "padding")
                                                                            .values_at("l", "r")
  end

  def test_a_child_that_does_not_fill_its_column_or_is_held_in_half_a_pixel_is_not_wrapped
    hugging = search(field, style: { "alignItems" => "flex-start" })
    left = search(field(0.5, 199.5, { "marginLeft" => "0.5px" }))
    right = search(field(0, 199.5, { "marginRight" => "0.5px" }))

    assert_equal([%w[div div], %w[div div], %w[div div]],
                 [hugging, left, right].map { |kids| kids.map { |kid| kid["name"] } })
  end

  # Chrome drops the right margin of a box too wide for it, and a relative offset moves a box off its margin.
  def test_a_margin_counts_only_as_far_as_chrome_drew_the_child_from_the_edge
    overwide = search(field(4, 196, { "marginLeft" => "4px", "marginRight" => "4px" })).first
    padded = { "paddingLeft" => "16px", "paddingRight" => "16px" }
    moved = search(field(16, 168, { "marginLeft" => "4px" }), list: el("div", { "x" => 16, "y" => 36, "w" => 168 }),
                                                              style: padded).first

    assert_equal [4.0, 0.0], overwide.dig("layout", "padding").values_at("l", "r")
    assert_equal "div", moved["name"]
  end
end
