# frozen_string_literal: true

require "test_helper"
require_relative "compiler_facts"

# Text runs and inline boxes in a block whose lines break between whole items (a label above its tags, a label
# whose tags wrap): one wrapping row on the baseline, spaced by one space, in a layer of its own ("::inline")
# that the writer joins back into one paragraph. The facts are Chrome's (the probe page of the multi-line
# design, Inter at 14 px on 20 px lines, a Badge 22 px tall).
class CompilerInlineRowTest < Minitest::Test
  include FigmaFixtures
  include CompilerFacts

  TEXT_SM = { "fontSize" => "14px", "lineHeight" => "20px" }.freeze

  # A run of text on a line of Inter at 14 px, its glyphs 17 px tall.
  def text_at(text, x, y, w, **extra)
    words(text, { "x" => x, "y" => y, "w" => w, "h" => 17 }, **extra)
  end

  def inline(tag, rect, children)
    el(tag, rect, style: TEXT_SM.merge("display" => "inline"), children: children)
  end

  def badge(x, y, w, h = 22)
    el("span", { "x" => x, "y" => y, "w" => w, "h" => h }, style: { "display" => "inline-flex" })
  end

  def block(width, height, children, style: {}, colors: {})
    compiler.variant(el("div", { "w" => width, "h" => height }, style: TEXT_SM.merge(style), colors: colors,
                                                                children: children))
  end

  # The block's one layer, the row of its line items.
  def row(tree)
    assert_equal %w[::inline], names(tree)
    tree["children"].first
  end

  def types(node)
    node["children"].map { |child| child["type"] }
  end

  # "Topics this gem is filed under" fills its line, so its tags start the next: had a column of a gap of -22.
  def test_a_label_alone_above_its_tags_is_one_wrapping_row
    tree = block(200, 42, [words("Topics this gem is filed under", { "y" => 1, "w" => 193.48, "h" => 17 },
                                 "spaceAfter" => true),
                           badge(0, 20, 44.98), badge(48.92, 20, 62.91), badge(115.77, 20, 45.8)])
    inline = row(tree)

    assert_equal "VERTICAL", tree.dig("layout", "mode")
    assert_equal({ "mode" => "HORIZONTAL", "primary" => "MIN", "counter" => "BASELINE", "gap" => { "value" => 3.94 },
                   "wrap" => true, "crossGap" => { "value" => 0 } }, inline["layout"].except("padding"))
    assert_equal({ "h" => "FILL", "v" => "HUG" }, inline["sizing"])
    assert_equal %w[TEXT FRAME FRAME FRAME], types(inline)
    # Its space hangs at the line's end, outside Chrome's box: it keeps its width.
    assert_equal ["Topics this gem is filed under", 193.48], inline["children"].first.values_at("characters", "w")
  end

  # A label and two tags on the first line, two more on the second: the label's space becomes the row's gap,
  # measured between two tags, and the label is that much narrower.
  def test_a_label_and_its_tags_over_two_lines_are_a_row_spaced_by_one_space
    tree = block(200, 44, [words("Filed under", { "y" => 1, "w" => 77.97, "h" => 17 }, "spaceAfter" => true),
                           badge(77.97, 0, 44.98), badge(126.89, 0, 62.91), badge(0, 22, 114.05),
                           badge(117.98, 22, 29.64)])
    inline = row(tree)

    assert inline.dig("layout", "wrap")
    assert_equal({ "value" => 3.93 }, inline.dig("layout", "gap"))
    assert_equal({ "value" => 0 }, inline.dig("layout", "crossGap"))
    assert_equal ["Filed under", 74.04], inline["children"].first.values_at("characters", "w")
  end

  # Found on the way to the design: a label's space lay inside its run ("Filed under " is 77.97 wide), the
  # text held the trimmed characters, Chrome draws 74.03 wide, and the first tag sat 3.94 px left of Chrome's.
  def test_the_first_tag_after_a_label_sits_where_chrome_drew_it
    tree = block(300, 22, [words("Filed under", { "y" => 1, "w" => 77.97, "h" => 17 }, "spaceAfter" => true),
                           badge(77.97, 0, 44.98), badge(126.89, 0, 62.91)])
    label, tag = row(tree)["children"]

    assert_in_delta tag["x"], label["x"] + label["w"] + row(tree).dig("layout", "gap", "value"), 0.001
    refute(row(tree)["children"].any? { |child| child["name"] == "spacer" })
  end

  # With no space measured between two boxes, a label keeps its space as a character, and the row no gap.
  def test_a_label_and_one_tag_keep_the_space_in_the_label
    inline = row(block(300, 22, [words("Status", { "y" => 1, "w" => 44.86, "h" => 17 }, "spaceAfter" => true),
                                 badge(44.86, 0, 50)]))

    assert_equal "Status ", inline["children"].first["characters"]
    assert_equal({ "value" => 0 }, inline.dig("layout", "gap"))
    assert inline.dig("layout", "wrap")
  end

  # A space a run begins with after a box on its line is its own, and one at the start of a line is not drawn.
  def test_a_run_after_a_box_keeps_its_leading_space_where_chrome_draws_it
    icon = el("svg", { "x" => 66.2, "y" => 3.19, "w" => 16, "h" => 16 }, style: { "display" => "inline" }, svg: "")
    texts = row(block(300, 20, [text_at("Press the", 0, 1, 66.2, "spaceAfter" => true), icon,
                                text_at("button", 82.2, 1, 46.4, "spaceBefore" => true)]))["children"].values_at(0, 2)

    assert_equal(["Press the ", " button"], texts.map { |text| text["characters"] })
  end

  # Lines are found by how far items overlap, not by their tops: a 36 px button beside 17 px text is on its line.
  def test_a_tall_button_beside_a_line_of_text_is_on_that_line
    button = el("button", { "x" => 120, "y" => 0, "w" => 80, "h" => 36 }, style: { "display" => "inline-flex" })
    inline = row(block(300, 36, [words("Save your changes", { "y" => 9.5, "w" => 120, "h" => 17 },
                                       "spaceAfter" => true), button]))

    assert_equal %w[TEXT FRAME], types(inline)
  end

  # Where a wrap by width would not break where Chrome did (a <br> after the label), the row would draw another
  # picture: it is not made, and each line is set as Chrome set it, the line holding the tags a row of its own.
  def test_a_line_broken_before_the_width_runs_out_is_no_wrapping_row
    tree = block(200, 42, [words("Filed under", { "y" => 1, "w" => 74.03, "h" => 17 }), badge(0, 20, 44.98),
                           badge(48.92, 20, 62.91)])

    assert_equal %w[text ::line], names(tree)
  end

  # Wider in Figma than in Chrome (a text that hugs is drawn a whole pixel wide), the tags would not fit: no row.
  def test_a_line_figma_draws_too_wide_to_hold_is_no_wrapping_row
    tree = block(124, 44, [words("Filed under", { "y" => 1, "w" => 77.97, "h" => 17 }, "spaceAfter" => true),
                           badge(77.97, 0, 44.98), badge(0, 22, 62.91)])

    assert_equal %w[::line ::line], names(tree)
  end

  # Narrower in Figma (a text followed on its line is drawn to its whole pixels, 74 for 74.45), the tag Chrome
  # put on the next line would come up beside the others: no row.
  def test_a_line_figma_draws_too_narrow_to_break_is_no_wrapping_row
    tree = block(200, 44, [words("Filed under", { "y" => 1, "w" => 78.39, "h" => 17 }, "spaceAfter" => true),
                           badge(78.39, 0, 44.98), badge(127.31, 0, 20), badge(0, 22, 49)])

    assert_equal %w[::line ::line], names(tree)
  end

  # Tags a different space apart on a line, over two lines: no one gap would wrap them where Chrome did.
  def test_items_spaced_unevenly_over_two_lines_are_no_wrapping_row
    tree = block(200, 44, [words("Filed under", { "y" => 1, "w" => 77.97, "h" => 17 }, "spaceAfter" => true),
                           badge(77.97, 0, 44.98), badge(130.89, 0, 50), badge(0, 22, 49)])

    assert_equal %w[::line ::line], names(tree)
  end

  # A link Chrome broke across lines (its words on two, its box the union of both) breaks as a run does: no
  # wrapping row holds it, though its box overlaps the tag after it.
  def test_a_text_element_broken_across_lines_is_no_wrapping_row
    em = inline("em", { "y" => 21, "w" => 30, "h" => 17 }, [text_at("full", 0, 21, 30)])
    link = inline("a", { "y" => 1, "w" => 200, "h" => 37 }, [text_at("Read the", 140, 1, 60), em])

    assert_equal %w[text ::line], names(block(200, 42, [link, badge(34, 20, 50)]))
  end

  # Lines Chrome drew right to left (Hebrew, Arabic) would run the other way in Figma's row: no row, and the
  # block keeps Chrome's places.
  def test_items_drawn_right_to_left_are_no_row
    rtl = { "direction" => "rtl", "textAlign" => "right" }
    items = block(200, 22, [text_at("שלום", 160, 1, 40), badge(100, 0, 56)], style: rtl)
    link = inline("a", { "x" => 60, "y" => 1, "w" => 140, "h" => 17 },
                  [text_at("עולם", 160, 1, 40), text_at("טוב", 120, 1, 36)])
    runs = block(200, 22, [badge(0, 0, 56), link], style: rtl)

    assert_equal(%w[NONE NONE], [items, runs].map { |tree| tree.dig("layout", "mode") })
  end

  # A label and its tags on one line in a centred block.
  def test_a_centred_block_centres_its_row
    tree = block(300, 22, [words("Filed under", { "x" => 46.04, "y" => 1, "w" => 77.97, "h" => 17 },
                                 "spaceAfter" => true), badge(124.01, 0, 44.98), badge(172.93, 0, 81.03)],
                 style: { "textAlign" => "center" })

    assert_equal "CENTER", row(tree).dig("layout", "primary")
  end

  # The row draws nothing of the block's box, and its runs are set in the block's font and color, or in the font
  # of a display: contents span that holds them (a label slot).
  def test_the_row_draws_no_box_and_its_runs_keep_their_font
    label = el("span", { "w" => 0, "h" => 0 }, style: TEXT_SM.merge("display" => "contents", "fontWeight" => "600"),
                                               attrs: { "data-slot" => "label" },
                                               children: [text_at("Status", 0, 1, 44.86)])
    tree = block(300, 22, [label, badge(48.8, 0, 50), text_at("today", 102.74, 1, 37)],
                 style: { "paddingLeft" => "8px", "fontWeight" => "400" },
                 colors: { "backgroundColor" => "rgb(255, 0, 0)", "color" => "rgb(0, 0, 255)" })
    inline = row(tree)
    first, _, last = inline["children"]

    assert_equal [[], { "t" => 0, "r" => 0, "b" => 0, "l" => 0 }], [inline["fills"], inline.dig("layout", "padding")]
    assert_equal ["label", "text-sm/semibold"], first.values_at("name", "style")
    assert_equal "text-sm/regular", last["style"]
    assert_equal({ "r" => 0.0, "g" => 0.0, "b" => 1.0, "opacity" => 1.0 }, last.dig("fills", 0))
  end

  # A badge pinned to the corner is drawn where Chrome put it, outside the row.
  def test_a_box_out_of_the_flow_stays_beside_the_row
    corner = el("span", { "x" => 190, "y" => -6, "w" => 10, "h" => 10 }, style: { "position" => "absolute" })
    tree = block(200, 22, [words("Tags:", { "y" => 1, "w" => 40, "h" => 17 }), badge(44, 0, 40), corner])

    assert_equal %w[::inline span], names(tree)
    assert tree["children"].last["absolute"]
    assert_equal %w[TEXT FRAME], types(tree["children"].first)
  end
end
