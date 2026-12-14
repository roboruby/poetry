# frozen_string_literal: true

require "test_helper"
require_relative "compiler_facts"

# A block box as a Figma stack: the gap measured between the boxes in its flow,
# a row where its children are inline boxes, and the column centred or set
# right where every child sits so.
class CompilerBlockTest < Minitest::Test
  include FigmaFixtures
  include CompilerFacts

  def compile(root)
    @compiler = compiler
    @compiler.variant(root)
  end

  def column(children, width: 200, style: {})
    el("div", { "w" => width, "h" => 200 }, style: style, children: children)
  end

  def test_a_badge_out_of_the_flow_takes_no_part_in_the_gap
    badge = el("span", { "x" => 180, "w" => 20, "h" => 10 }, style: { "position" => "absolute" })
    tree = compile(column([el("div"), badge, el("div", { "y" => 40 })]))

    assert_equal({ "value" => 20 }, tree.dig("layout", "gap"))
    refute_includes names(tree), "spacer"
  end

  def test_texts_between_boxes_space_the_column_where_the_boxes_alone_would_not
    kids = [el("div"), words("one", { "y" => 40 }), el("div", { "y" => 84 }), words("two", { "y" => 124 }),
            el("div", { "y" => 168 })]
    tree = compile(column(kids))

    assert_equal({ "value" => 20.0 }, tree.dig("layout", "gap"))
    refute_includes names(tree), "spacer"
    refute(@compiler.warnings.any? { |warning| warning.include?("uneven") })
  end

  # Chrome draws the second box at 64, right under the first and its gap: the spacer for the 30 px before the
  # third goes after the second, counting the text as a layer of the stack. It sat after the first.
  def test_a_text_before_unevenly_spaced_boxes_puts_each_spacer_before_the_box_it_spaces
    kids = [words("Intro"), el("div", { "y" => 34 }), el("div", { "y" => 64 }), el("div", { "y" => 114 })]
    tree = compile(el("div", { "w" => 200, "h" => 134 }, children: kids))

    assert_equal({ "value" => 10.0 }, tree.dig("layout", "gap"))
    assert_equal [:layer, :layer, :layer, 10.0, :layer], stack(tree)
  end

  # Among texts the layers keep the order they are written in, the one their spaces were measured in: a box
  # pulled 4 px above the one before it (-mt-6) stays after it, the gap -24 and the 58 px spacer landing each
  # where Chrome draws it.
  def test_a_box_pulled_above_the_one_before_it_stays_after_it_among_texts
    pulled = el("div", { "x" => 50, "y" => 30 }, attrs: { "data-slot" => "pulled" }, style: { "marginTop" => "-24px" })
    tree = compile(el("div", { "w" => 200, "h" => 54 }, children: [words("Intro"), el("div", { "y" => 34 }), pulled]))

    assert_equal %w[text spacer div pulled], names(tree)
    assert_equal [:layer, 58.0, :layer, :layer], stack(tree)
    assert_equal({ "value" => -24.0 }, tree.dig("layout", "gap"))
  end

  def test_boxes_spaced_evenly_are_spaced_by_the_gap_alone
    tree = compile(column([el("div"), el("div", { "y" => 30 }), el("div", { "y" => 60 })]))

    assert_equal({ "value" => 10 }, tree.dig("layout", "gap"))
    assert_equal %i[layer layer layer], stack(tree)
    assert_empty @compiler.warnings
  end

  def test_uneven_spacing_is_named_by_the_slot_or_else_the_tag
    kids = [el("div"), el("div", { "y" => 30 }), el("div", { "y" => 80 })]
    compile(column(kids, style: {}).merge("attrs" => { "data-slot" => "list" }))

    assert_includes @compiler.warnings, "list: uneven spacing between children: the smallest is the gap, " \
                                        "the rest are spacer layers"
    compile(column(kids))

    assert_includes @compiler.warnings, "div: uneven spacing between children: the smallest is the gap, " \
                                        "the rest are spacer layers"
  end

  def test_a_gap_is_kept_to_the_hundredth
    tree = compile(column([el("div"), el("div", { "y" => 30.126 })]))

    assert_equal({ "value" => 10.13 }, tree.dig("layout", "gap"))
  end

  def test_a_lone_box_stacks_with_no_gap
    assert_equal({ "value" => 0 }, compile(column([el("div", { "y" => 10 })])).dig("layout", "gap"))
  end

  def test_a_box_and_a_link_below_it_stack
    link = el("a", { "y" => 20, "w" => 40 }, style: { "display" => "inline-flex" })

    assert_equal "VERTICAL", compile(column([el("div", { "w" => 200 }), link])).dig("layout", "mode")
  end

  # Its end margins become spacers only in a block of boxes alone; here the block keeps its height.
  def test_a_margin_below_a_box_after_a_text_is_kept_by_the_blocks_height
    box = el("div", { "y" => 28 }, style: { "marginTop" => "4px", "marginBottom" => "20px" })
    tree = compile(el("div", { "w" => 200, "h" => 68 }, children: [words("Intro"), box]))

    assert_equal %i[layer layer], stack(tree)
    assert_equal "FIXED", tree.dig("sizing", "v")
  end

  def test_a_column_of_text_runs_alone_is_not_centred
    tree = compile(column([words("one", { "x" => 80 }), words("two", { "x" => 80, "y" => 24 })]))

    assert_equal "MIN", tree.dig("layout", "counter")
  end

  def test_a_column_centres_only_when_every_box_is_centred
    centred = el("div", { "x" => 50, "w" => 100 })

    assert_equal "CENTER", compile(column([centred])).dig("layout", "counter")
    assert_equal "MIN", compile(column([centred, el("div", { "y" => 20, "w" => 200 })])).dig("layout", "counter")
  end

  def test_a_box_centred_in_a_padded_column_centres_it
    padded = { "paddingLeft" => "16px", "paddingRight" => "16px" }

    assert_equal "CENTER", compile(column([el("div", { "x" => 66, "w" => 100 })], width: 232, style: padded))
      .dig("layout", "counter")
  end

  def test_a_box_a_pixel_off_centre_or_half_a_pixel_in_is_not_centred
    assert_equal "MIN", compile(column([el("div", { "x" => 50, "w" => 101 })])).dig("layout", "counter")
    assert_equal "MIN", compile(column([el("div", { "x" => 0.5, "w" => 199 })])).dig("layout", "counter")
  end

  def test_a_right_aligned_block_sets_its_inline_box_against_its_right_edge
    link = el("a", { "x" => 150, "y" => 24, "w" => 50 }, style: { "display" => "inline-flex" })
    right = { "textAlign" => "right" }

    text, line = compile(column([words("Total", { "x" => 160 }), link], style: right))["children"]

    # Its lines are set as Chrome set them: the text across the block, aligned right, and the line holding the
    # link a row across the block that sets it at its right.
    assert_equal [%w[RIGHT FILL], %w[MAX FILL]],
                 [[text["align"], text.dig("sizing", "h")], [line.dig("layout", "primary"), line.dig("sizing", "h")]]
    assert_equal "MAX", compile(column([link], style: { "textAlign" => "end" })).dig("layout", "counter")
  end

  def test_an_inline_box_at_the_right_of_a_left_aligned_block_is_not_set_right
    link = el("a", { "x" => 150, "w" => 50 }, style: { "display" => "inline-flex" })

    assert_equal "MIN", compile(column([link])).dig("layout", "counter")
  end

  def test_a_right_aligned_block_sets_right_only_inline_boxes_against_its_edge
    right = { "textAlign" => "right" }
    link = el("a", { "x" => 150, "y" => 20, "w" => 50 }, style: { "display" => "inline-flex" })
    pushed = el("div", { "x" => 150, "w" => 50 })

    assert_equal "MIN", compile(column([el("div"), link], style: right)).dig("layout", "counter")
    assert_equal "MIN", compile(column([pushed], style: right)).dig("layout", "counter")
    assert_equal "MIN",
                 compile(column([words("one"), words("two", { "y" => 24 })], style: right)).dig("layout", "counter")
  end

  def test_an_inline_box_held_off_the_right_edge_or_across_the_content_is_not_set_right
    right = { "textAlign" => "right", "paddingLeft" => "16px", "paddingRight" => "16px" }
    across = el("a", { "x" => 16, "w" => 200 }, style: { "display" => "inline-flex" })
    held = el("a", { "x" => 146, "w" => 50 }, style: { "display" => "inline-flex", "marginRight" => "20px" })

    assert_equal "MIN", compile(column([across], width: 232, style: right)).dig("layout", "counter")
    assert_equal "MIN", compile(column([held], width: 232, style: right)).dig("layout", "counter")
  end

  def test_an_inline_box_set_right_lies_within_half_a_pixel_of_the_edge
    right = { "textAlign" => "right" }
    short = el("a", { "x" => 150, "w" => 49.5 }, style: { "display" => "inline-flex" })
    flush = el("a", { "x" => 0.5, "w" => 199.5 }, style: { "display" => "inline-flex" })

    assert_equal "MIN", compile(column([short], style: right)).dig("layout", "counter")
    assert_equal "MIN", compile(column([flush], style: right)).dig("layout", "counter")
  end

  def test_an_inline_box_centred_within_a_pixel_in_a_right_aligned_block_stays_centred
    link = el("a", { "x" => 1, "w" => 198.8 }, style: { "display" => "inline-flex" })

    assert_equal "CENTER", compile(column([link], style: { "textAlign" => "right" })).dig("layout", "counter")
  end
end
