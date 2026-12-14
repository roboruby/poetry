# frozen_string_literal: true

require "test_helper"
require_relative "compiler_facts"

# The space between and around a stack's children as Chrome measured it:
# the smallest distance becomes the gap and the rest spacer layers, a first
# or last child's margin a spacer at the stack's end, and a root taller than
# what it holds keeps Chrome's height.
class CompilerSpacingTest < Minitest::Test
  include FigmaFixtures
  include CompilerFacts

  GAP = { "rowGap" => "8px", "columnGap" => "8px" }.freeze
  STEP = { "row-gap" => "calc(var(--spacing) * 2)", "column-gap" => "calc(var(--spacing) * 2)" }.freeze

  def compile(root)
    @compiler = compiler
    @compiler.variant(root)
  end

  # Boxes 20 tall down a flex column 8 apart (declared as spacing/2), each starting at one of these y.
  def column(*tops, direction: "column", style: {}, extra: [])
    kids = tops.map { |y| el("div", { "y" => y }) }
    flex({ "w" => 100, "h" => tops.last + 20 }, kids + extra, direction: direction, style: GAP.merge(style),
                                                              declared: STEP)
  end

  def spacer(height, width = 1)
    { "type" => "FRAME", "name" => "spacer", "x" => 0, "y" => 0, "w" => width, "h" => height,
      "sizing" => { "h" => "FIXED", "v" => "FIXED" }, "fills" => [], "clips" => false,
      "layout" => { "mode" => "VERTICAL", "padding" => { "t" => 0, "r" => 0, "b" => 0, "l" => 0 } }, "children" => [] }
  end

  def test_a_wider_distance_is_the_gap_and_a_spacer_of_the_rest
    tree = compile(column(0, 28, 76))

    assert_equal({ "value" => 8.0, "var" => "spacing/2" }, tree.dig("layout", "gap"))
    assert_equal [:layer, :layer, 12.0, :layer], stack(tree)
    assert_equal spacer(12.0), tree["children"][2]
  end

  def test_a_spacer_across_a_row_is_as_wide_as_the_rest
    kids = [0, 28, 76].map { |x| el("div", { "x" => x, "w" => 20 }) }
    tree = compile(flex({ "w" => 96, "h" => 20 }, kids, style: GAP, declared: STEP))

    assert_equal spacer(1, 12.0).merge("h" => 1), tree["children"][2]
  end

  def test_a_distance_wider_by_less_than_the_gap_makes_every_space_a_spacer
    tree = compile(column(0, 28, 60))

    assert_equal({ "value" => 0 }, tree.dig("layout", "gap"))
    assert_equal [:layer, 8.0, :layer, 12.0, :layer], stack(tree)
  end

  def test_a_distance_wider_by_the_gap_less_half_a_pixel_takes_the_least_spacer
    assert_equal [:layer, :layer, 0.01, :layer], stack(compile(column(0, 28, 63.5)))
  end

  def test_a_block_half_a_pixel_wider_apart_makes_no_spacer
    kids = [0, 28, 56.5].map { |y| el("div", { "y" => y }) }
    tree = compile(el("div", { "w" => 100, "h" => 76.5 }, children: kids))

    assert_equal %i[layer layer layer], stack(tree)
    assert_equal({ "value" => 8 }, tree.dig("layout", "gap"))
  end

  def test_a_layer_out_of_the_flow_takes_no_spacer_and_moves_none
    badge = el("span", { "x" => 90, "w" => 10, "h" => 10 }, style: { "position" => "absolute" })
    kids = [el("div"), badge, el("div", { "y" => 28 }), el("div", { "y" => 76 })]
    tree = compile(flex({ "w" => 100, "h" => 96 }, kids, direction: "column", style: GAP, declared: STEP))

    assert_equal %w[div span div spacer div], names(tree)
  end

  def test_a_reversed_column_makes_no_spacers
    assert_equal %i[layer layer layer], stack(compile(column(76, 28, 0, direction: "column-reverse")))
  end

  def test_the_gap_stays_where_every_distance_is_within_half_a_pixel_of_it
    assert_equal({ "value" => 8.0, "var" => "spacing/2" }, compile(column(0, 28.5)).dig("layout", "gap"))
  end

  def test_the_smallest_distance_keeps_the_gaps_binding_only_within_half_a_pixel_of_it
    assert_equal({ "value" => 8.3, "var" => "spacing/2" }, compile(column(0, 28.3, 68.3)).dig("layout", "gap"))
    assert_equal({ "value" => 8.5, "var" => "spacing/2" }, compile(column(0, 28.5, 68.5)).dig("layout", "gap"))
    assert_equal({ "value" => 12.0 }, compile(column(0, 32, 84)).dig("layout", "gap"))
  end

  def test_margins_between_children_are_named_by_the_slot_or_else_the_tag
    compile(column(0, 28, 76).merge("attrs" => { "data-slot" => "menu" }))

    assert_equal ["menu: margins change the spacing between children: spacer layers"], @compiler.warnings
    compile(column(0, 28, 76))

    assert_equal ["div: margins change the spacing between children: spacer layers"], @compiler.warnings
  end

  # A text run down a column is its lines: half-leading above its glyphs comes off its top, floored.
  def test_a_text_run_is_measured_by_its_lines_down_a_column_and_by_its_box_across_a_row
    narrow = flex({ "w" => 40, "h" => 24 }, [words("a", { "w" => 10 }), el("i", { "x" => 14, "w" => 16 })])

    assert_in_delta 4.0, compile(narrow).dig("layout", "gap", "value")
    glyphs = flex({ "w" => 100, "h" => 60 }, [words("Title", { "y" => 3, "h" => 17 }), el("div", { "y" => 40 })],
                  direction: "column")

    assert_in_delta 16.0, compile(glyphs).dig("layout", "gap", "value")
  end

  def test_a_text_run_is_measured_on_its_owners_line_and_all_its_lines
    owner = el("span", style: { "display" => "contents", "lineHeight" => "40px" },
                       children: [words("Title", { "y" => 11, "h" => 17 })])
    owned = flex({ "w" => 100, "h" => 70 }, [owner, el("div", { "y" => 50 })], direction: "column")
    two = flex({ "w" => 100, "h" => 70 }, [words("Two lines", { "y" => 3, "h" => 41 }, lines: 2),
                                           el("div", { "y" => 58 })], direction: "column")

    assert_in_delta 10.0, compile(owned).dig("layout", "gap", "value")
    assert_in_delta 10.0, compile(two).dig("layout", "gap", "value")
  end

  def test_a_text_run_taller_than_its_line_or_with_no_line_height_is_its_box
    tall = flex({ "w" => 100, "h" => 60 }, [words("Tall", { "h" => 30 }), el("div", { "y" => 40 })],
                direction: "column")
    normal = flex({ "w" => 100, "h" => 60 }, [words("Normal", { "h" => 18 }), el("div", { "y" => 40 })],
                  direction: "column", style: { "lineHeight" => "normal" })

    assert_in_delta 10.0, compile(tall).dig("layout", "gap", "value")
    assert_in_delta 22.0, compile(normal).dig("layout", "gap", "value")
  end

  def test_every_space_of_a_block_is_kept_to_the_hundredth
    kids = [0, 28.123, 60.123].map { |y| el("div", { "y" => y }) }

    assert_equal [:layer, 8.12, :layer, 12.0, :layer], stack(compile(el("div", { "w" => 100, "h" => 80.123 },
                                                                        children: kids)))
  end

  # A hidden child (a closed panel, read open) takes no room, and a margin's spacer stays where it is.
  def test_a_first_childs_margin_is_a_spacer_at_the_top_of_a_column
    first = el("div", { "y" => 16 }, style: { "marginTop" => "16px" })
    tree = compile(flex({ "w" => 100, "h" => 64 }, [first, el("div", { "y" => 44 })], direction: "column",
                                                                                      style: GAP, declared: STEP))

    assert_equal [8.0, :layer, :layer], stack(tree)
    assert_equal spacer(8.0), tree["children"].first
  end

  def test_a_margin_no_wider_than_the_gap_makes_no_spacer_at_the_end
    [4, 8.5].each do |margin|
      first = el("div", { "y" => margin }, style: { "marginTop" => "#{margin}px", "marginBottom" => "#{margin}px" })
      box = flex({ "w" => 100, "h" => (margin * 2) + 48 }, [first, el("div", { "y" => margin + 28 })],
                 direction: "column", style: GAP.merge("paddingBottom" => "0px"), declared: STEP)
      last = box["children"].last
      last["style"] = last["style"].merge("marginBottom" => "#{margin}px")

      assert_equal %i[layer layer], stack(compile(box)), margin
    end
  end

  def test_only_a_column_set_from_its_start_keeps_its_end_margins
    first = { "marginTop" => "16px" }
    [{ "justifyContent" => "center" }, { "flexWrap" => "wrap" }, { "flexDirection" => "column-reverse" }].each do |look|
      box = flex({ "w" => 100, "h" => 64 }, [el("div", { "y" => 16 }, style: first), el("div", { "y" => 44 })],
                 direction: "column", style: GAP.merge(look))

      assert_equal %i[layer layer], stack(compile(box)), look
    end
  end

  def test_a_column_holding_a_text_run_or_only_a_layer_out_of_the_flow_keeps_no_end_margins
    last = el("div", { "y" => 32 }, style: { "marginBottom" => "12px" })
    boxed = flex({ "w" => 100, "h" => 64 }, [words("Title"), last], direction: "column", style: GAP)
    lone = flex({ "w" => 100, "h" => 20 }, [el("div", style: { "position" => "absolute", "marginTop" => "8px" })],
                direction: "column")

    assert_equal %i[layer layer], stack(compile(boxed))
    assert_equal [:layer], stack(compile(lone))
  end

  def test_a_row_keeps_no_end_margins
    kids = [el("div", { "y" => 16, "w" => 40 }, style: { "marginTop" => "16px" }),
            el("div", { "x" => 48, "y" => 16, "w" => 40 })]
    tree = compile(flex({ "w" => 100, "h" => 36 }, kids, style: GAP.merge("alignItems" => "flex-start")))

    assert_equal %w[div div], names(tree)
  end

  # Overlapping children make the gap negative: a half-pixel margin is still no spacer.
  def test_half_a_pixel_of_margin_is_no_spacer
    first = el("div", { "y" => 0.5 }, style: { "marginTop" => "0.5px" })
    tree = compile(flex({ "w" => 100, "h" => 36.5 }, [first, el("div", { "y" => 16.5 })], direction: "column"))

    assert_equal %i[layer layer], stack(tree)
  end

  # An inline box sits on its line: all the space above or below it counts, inside a border and padding.
  def test_an_inline_box_keeps_the_space_its_line_leaves_above_and_below_it
    box = el("a", { "x" => 9, "y" => 13, "w" => 40 }, style: { "display" => "inline-flex" })
    line = el("p", { "w" => 120, "h" => 46 }, style: bordered.merge("paddingTop" => "8px", "paddingLeft" => "8px",
                                                                    "paddingBottom" => "8px"),
                                              children: [box])

    assert_equal [4.0, :layer, 4.0], stack(compile(line))
  end

  def test_a_plain_inline_box_is_measured_by_its_margins_not_its_line
    span = el("span", { "y" => 4, "w" => 40 }, style: { "display" => "inline" })
    block = el("div", { "w" => 120, "h" => 44 }, children: [span, el("div", { "y" => 24 })])

    assert_equal %i[layer layer], stack(compile(block))
  end

  # A cell set middle or bottom places its inline box itself; one set to the top, or a block, leaves its line.
  def test_an_inline_box_on_its_line_in_a_block_or_a_cell_set_to_the_top
    box = el("a", { "y" => 4, "w" => 40 }, style: { "display" => "inline-flex" })
    middle = el("div", { "w" => 120, "h" => 24 }, style: { "verticalAlign" => "middle" }, children: [box])
    top = el("td", { "w" => 120, "h" => 24 }, style: { "display" => "table-cell", "verticalAlign" => "top" },
                                              children: [box])

    assert_equal [4.0, :layer], stack(compile(middle))
    assert_equal [4.0, :layer], stack(compile(top))
  end

  def test_a_root_taller_than_what_it_holds_keeps_its_height
    taller = column(0, 28, 56).tap { |root| root["rect"]["h"] = 79 }
    row = flex({ "w" => 100, "h" => 40 }, [el("div", { "w" => 40 }), el("div", { "x" => 48, "w" => 40 })])

    assert_equal "FIXED", compile(taller).dig("sizing", "v")
    assert_equal "FIXED", compile(row).dig("sizing", "v")
  end

  def test_a_root_as_tall_as_what_it_holds_with_its_padding_and_border_hugs
    exact = column(0, 28, 56)
    within = column(0, 28, 56).tap { |root| root["rect"]["h"] = 78 }
    row = flex({ "w" => 100, "h" => 40 }, [el("div", { "w" => 40 }), el("div", { "x" => 48, "w" => 40, "h" => 40 })])
    framed = el("div", { "w" => 100, "h" => 40 }, style: bordered("2px").merge("paddingTop" => "8px",
                                                                               "paddingBottom" => "8px"),
                                                  children: [el("div", { "y" => 10 })])
    text = flex({ "w" => 100, "h" => 52 }, [words("Title", { "y" => 3, "h" => 17 }), el("div", { "y" => 32 })],
                direction: "column", style: GAP)

    [exact, within, row, framed, text].each { |root| assert_equal "HUG", compile(root).dig("sizing", "v") }
  end
end
