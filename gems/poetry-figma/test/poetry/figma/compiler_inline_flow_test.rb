# frozen_string_literal: true

require "test_helper"
require_relative "compiler_facts"

# Inline boxes in a block (chips, tags) flow along lines: a row whose gap is the
# smallest space between neighbours on a line, wrapping when they took more than
# one line, with the space between lines as its cross gap.
class CompilerInlineFlowTest < Minitest::Test
  include FigmaFixtures
  include CompilerFacts

  def chip(x, y, w = 30, h = 20)
    el("span", { "x" => x, "y" => y, "w" => w, "h" => h }, style: { "display" => "inline-block" })
  end

  def flow(chips, height = 20)
    compiler.variant(el("div", { "w" => 200, "h" => height }, children: chips))["layout"]
  end

  def test_a_line_of_boxes_is_a_row_spaced_to_the_hundredth
    layout = flow([chip(0, 0), chip(38.333, 0)])

    assert_equal "HORIZONTAL", layout["mode"]
    assert_equal({ "value" => 8.33 }, layout["gap"])
    refute layout.key?("wrap")
  end

  # Lines are measured from their first box: a smaller box set lower on the line does not count.
  def test_boxes_over_three_lines_wrap_at_the_smallest_spaces_between_neighbours_and_between_lines
    first = [chip(0, 0), chip(38, 2, 30, 16)]
    second = [chip(0, 28.333), chip(42, 30.333, 30, 16)]
    layout = flow(first + second + [chip(0, 60.333)], 80.333)

    assert_equal({ "value" => 8 }, layout["gap"])
    assert layout["wrap"]
    assert_equal({ "value" => 8.33 }, layout["crossGap"])
  end

  def test_one_box_a_line_wraps_with_no_gap
    layout = flow([chip(0, 0), chip(0, 28)], 48)

    assert_equal({ "value" => 0 }, layout["gap"])
    assert_equal({ "value" => 8 }, layout["crossGap"])
  end

  # Two boxes are on one line while their tops are less than half the shorter one apart.
  def test_a_box_half_the_shorter_ones_height_lower_starts_a_line
    assert flow([chip(0, 0), chip(38, 10)], 30)["wrap"]
    assert flow([chip(0, 0), chip(38, 15, 30, 40)], 55)["wrap"]
    refute flow([chip(0, 0), chip(38, 9.9)], 30).key?("wrap")
  end

  def test_lines_that_overlap_have_no_cross_gap
    assert_equal({ "value" => 0 }, flow([chip(0, 0), chip(38, 15, 30, 40)], 55)["crossGap"])
  end

  # The row a block's line items are gathered into, a layer of its own (Matt's "Inline comes back inline").
  def row(children, height = 24)
    tree = compiler.variant(el("p", { "w" => 200, "h" => height }, children: children))

    assert_equal "::inline", names(tree).first
    tree["children"].first
  end

  # A line of text with boxes in it (a label and its tags), as Chrome draws it: a row of the run and the
  # boxes, spaced by the space between them, that wraps as the line would. It had been a column with a gap
  # of -22, each box under the text.
  def test_a_line_of_text_with_boxes_in_it_is_a_row
    line = row([words("Tags:"), chip(44, 2), chip(78, 2)])

    assert_equal({ "mode" => "HORIZONTAL", "primary" => "MIN", "counter" => "BASELINE", "gap" => { "value" => 4 },
                   "wrap" => true, "crossGap" => { "value" => 0 } }, line["layout"].except("padding"))
    assert_equal(%w[TEXT FRAME FRAME], line["children"].map { |child| child["type"] })
  end

  # One box is enough, and so is an icon between two runs; a space wider than the rest is a spacer, in a row
  # that does not wrap.
  def test_a_line_of_text_with_one_box_or_an_icon_in_it_is_a_row
    icon = el("svg", { "x" => 50, "y" => 4, "w" => 16, "h" => 16 }, style: { "display" => "inline" },
                                                                    svg: "<svg></svg>")
    sentence = row([words("Press"), icon, words("to go", { "x" => 70 })])

    assert_equal "HORIZONTAL", row([words("Status"), chip(44, 2)])["layout"]["mode"]
    assert_equal [:layer, 2.0, :layer, :layer], stack(sentence, "w")
    assert_equal({ "value" => 4 }, sentence.dig("layout", "gap"))
    refute sentence.dig("layout", "wrap")
  end

  # A badge set out of the flow (absolute, at the corner) is no part of the line: it stays beside the row.
  def test_a_box_out_of_the_flow_takes_no_part_in_a_line_of_text
    corner = el("span", { "x" => 190, "y" => -6, "w" => 10, "h" => 10 }, style: { "position" => "absolute" })

    assert_equal "HORIZONTAL", row([words("Tags:"), chip(44, 2), corner])["layout"]["mode"]
  end

  # A box holding a run of text alone stays a column, in which the run wraps as Chrome's does.
  def test_a_box_holding_only_a_line_of_text_is_no_row
    padded = el("div", { "w" => 200, "h" => 40 }, style: { "paddingTop" => "8px", "paddingLeft" => "8px" },
                                                  children: [words("Hello", { "x" => 8, "y" => 8 })])

    assert_equal "VERTICAL", compiler.variant(padded).dig("layout", "mode")
  end

  # Over two lines they are no row: a label above its tags, or a sentence over two lines with a tag on its
  # first. Each line would need a row of its own, as Figma cannot break a text around a box.
  # Each line is set as Chrome set it: the text, then its chips a row of their own; a sentence broken beside a
  # chip, in a capture that did not read each line's text, as Chrome drew it.
  # An inline-block is no block, so its run between two links is not one text (#inline_run?), and with no box
  # among them no row of line items is made. The links are not laid out as a row of their own either: its
  # gap would be the run between them.
  def test_two_links_in_an_inline_block_with_a_run_between_are_no_row_of_links
    link = lambda do |x, text|
      el("a", { "x" => x, "y" => 0, "w" => 40, "h" => 20 },
         style: { "display" => "inline" }, children: [words(text, { "x" => x, "w" => 40, "h" => 20 })])
    end
    run = words("and", { "x" => 44, "w" => 26, "h" => 20 }, "spaceBefore" => true, "spaceAfter" => true)
    held = [link.call(0, "Terms"), run, link.call(74, "Privacy")]
    span = el("span", { "w" => 200, "h" => 20 }, style: { "display" => "inline-block" }, children: held)

    refute_equal "HORIZONTAL", compiler.variant(span).dig("layout", "mode")
  end

  def test_text_and_boxes_over_two_lines_are_no_row
    above = compiler.variant(el("div", { "w" => 200, "h" => 46 }, children: [words("Tags"), chip(0, 26),
                                                                             chip(38, 26)]))
    around = flow([words("A sentence over two lines", { "w" => 200, "h" => 48 }, "lines" => 2), chip(150, 2)], 48)

    assert_equal ["VERTICAL", %w[text ::line]], [above.dig("layout", "mode"), names(above)]
    assert_equal "NONE", around["mode"]
  end
end
