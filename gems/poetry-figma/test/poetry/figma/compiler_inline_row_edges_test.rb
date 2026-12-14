# frozen_string_literal: true

require "test_helper"
require_relative "compiler_facts"

# The edges of a block's row of line items (see CompilerInlineRowTest): which blocks and items make one, the
# space between its items and the half-pixel and half-a-font thresholds it is measured with, the checks that
# Figma's wrapping breaks its lines where Chrome did, and the space between its lines. Inter at 14 px on 20 px
# lines, as Chrome draws it.
class CompilerInlineRowEdgesTest < Minitest::Test
  include FigmaFixtures
  include CompilerFacts

  TEXT_SM = { "fontSize" => "14px", "lineHeight" => "20px" }.freeze

  # A run of text on a line of Inter at 14 px, its glyphs 17 px tall.
  def text_at(text, x, y, w, **extra)
    words(text, { "x" => x, "y" => y, "w" => w, "h" => 17 }, **extra)
  end

  def badge(x, y, w, h = 22, children: [])
    el("span", { "x" => x, "y" => y, "w" => w, "h" => h }, style: { "display" => "inline-flex" }, children: children)
  end

  def inline(tag, rect, children)
    el(tag, rect, style: TEXT_SM.merge("display" => "inline"), children: children)
  end

  def icon(x, y, **extra)
    el("svg", { "x" => x, "y" => y, "w" => 16, "h" => 16 }, style: { "display" => "inline" }, svg: "", **extra)
  end

  def block(width, height, children, style: {})
    @compiler = compiler
    @compiler.variant(el("div", { "w" => width, "h" => height }, style: TEXT_SM.merge(style), children: children))
  end

  # The block's one layer, the row of its line items.
  def row(tree)
    assert_equal %w[::inline], names(tree)
    tree["children"].first
  end

  def types(node)
    node["children"].map { |child| child["type"] }
  end

  # "Tags: " and two tags, the second this far from the first.
  def tags_apart(space)
    row(block(300, 22, [text_at("Tags:", 0, 1, 40, "spaceAfter" => true), badge(40, 0, 50),
                        badge(90 + space, 0, 50)]))
  end

  # --- which blocks and items make a row --------------------------------------------------------------------

  # A flex row places its items itself, whatever display its facts give them.
  def test_a_flex_row_lays_out_its_items_itself
    tree = block(300, 22, [text_at("Status", 0, 1, 44.86, "spaceAfter" => true), badge(44.86, 0, 50)],
                 style: { "display" => "flex" })

    refute_includes names(tree), "::inline"
  end

  # A box the walker read but the page does not show stays out of the row, beside it.
  def test_a_hidden_box_stays_out_of_the_row
    tree = block(300, 22, [text_at("Status", 0, 1, 44.86, "spaceAfter" => true), badge(44.86, 0, 50),
                           badge(100, 0, 40).merge("hidden" => true)])

    assert_equal %w[::inline span], names(tree)
    assert_equal %w[TEXT FRAME], types(tree["children"].first)
  end

  # A block box among the inline ones starts a line of its own: the block's lines are not one row.
  def test_a_block_box_among_the_items_makes_no_row
    tree = block(200, 42, [text_at("Tags", 0, 1, 34.44, "spaceAfter" => true), badge(34.44, 0, 40),
                           el("div", { "y" => 22, "w" => 200, "h" => 20 })])

    assert_empty names(tree) & %w[::inline ::line]
  end

  # A button whose own label takes two lines is one box on the line: its label's lines are not the block's.
  def test_a_box_whose_own_label_wraps_is_on_its_line
    label = words("Save all changes", { "x" => 128, "y" => 2, "w" => 60, "h" => 36 }, "lines" => 2)
    button = el("button", { "x" => 120, "y" => 0, "w" => 76, "h" => 40 }, style: { "display" => "inline-flex" },
                                                                          children: [label])
    inline = row(block(200, 40, [text_at("Ready when you are", 0, 11.5, 120, "spaceAfter" => true), button]))

    assert_equal %w[TEXT FRAME], types(inline)
  end

  # The row stands where its first item did among the block's layers, before a badge pinned to the corner that
  # comes after it in the page.
  def test_the_row_stands_where_its_first_item_did
    corner = el("span", { "x" => 190, "y" => -6, "w" => 10, "h" => 10 }, style: { "position" => "absolute" })
    tree = block(200, 22, [text_at("Tags:", 0, 1, 40), corner, badge(44, 0, 40)])

    assert_equal %w[::inline span], names(tree)
  end

  # An empty inline element (an icon font's <i>) holds no text: it is a box on its line, as an icon is. (In a
  # block, text and inline elements alone are one text; an inline-block's lines are a row.)
  def test_an_empty_inline_element_is_a_box_on_its_line
    glyph = el("i", { "x" => 66.2, "y" => 3, "w" => 16, "h" => 16 }, style: TEXT_SM.merge("display" => "inline"))
    inline = row(block(300, 20, [text_at("Press the", 0, 1, 66.2, "spaceAfter" => true), glyph,
                                 text_at("button", 82.2, 1, 46.4, "spaceBefore" => true)],
                       style: { "display" => "inline-block" }))

    assert_equal %w[TEXT FRAME TEXT], types(inline)
  end

  # An icon its component may hide is part of a sentence here: the row is no part, and shows.
  def test_an_optional_icon_in_a_sentence_leaves_the_row_shown
    inline = row(block(300, 20, [text_at("Press the", 0, 1, 66.2, "spaceAfter" => true),
                                 icon(66.2, 3.19, attrs: { "data-figma-optional" => "leading" }),
                                 text_at("button", 82.2, 1, 46.4, "spaceBefore" => true)]))

    assert_equal [nil, nil], inline.values_at("visible", "toggle")
  end

  # A link Chrome broke across lines, then a run and a tag on its second line: one line by its box, but broken.
  def test_a_link_broken_across_lines_before_a_run_and_a_tag_makes_no_row
    link = inline("a", { "y" => 1, "w" => 200, "h" => 37 }, [text_at("Read the", 140, 1, 60),
                                                             text_at("guide", 0, 21, 36)])
    tree = block(200, 42, [link, text_at("for", 36, 21, 25, "spaceBefore" => true), badge(64.94, 20, 40)])

    refute_includes names(tree), "::inline"
  end

  # A run Chrome broke across lines, its box the union of both, overlaps the tag after it as one line would.
  def test_a_run_broken_across_lines_before_a_tag_makes_no_row
    run = words("Orders ship within two working days", { "y" => 1, "w" => 200, "h" => 37 }, "lines" => 2)

    refute_includes names(block(200, 42, [run, badge(50, 20, 40)])), "::inline"
  end

  # Broken when any of its runs is, not only when all are.
  def test_a_link_one_of_whose_runs_is_broken_makes_no_row
    broken = words("Read the full", { "y" => 1, "w" => 200, "h" => 37 }, "lines" => 2)
    emphasis = inline("em", { "x" => 50, "y" => 21, "w" => 40, "h" => 17 }, [text_at("guide", 50, 21, 40)])
    link = inline("a", { "y" => 1, "w" => 200, "h" => 37 }, [broken, emphasis])

    refute_includes names(block(200, 42, [link, badge(94, 20, 40)])), "::inline"
  end

  # --- reading order ------------------------------------------------------------------------------------------

  # A tag moved up past the line before it (position: relative) is out of reading order: no row.
  def test_a_box_drawn_above_the_line_before_it_makes_no_row
    tree = block(200, 42, [text_at("Order shipped", 0, 21, 150, "spaceAfter" => true), badge(50, -8, 100)])

    refute_includes names(tree), "::inline"
  end

  # One line in order and the next drawn right to left: no row.
  def test_a_second_line_drawn_right_to_left_makes_no_row
    tree = block(200, 44, [text_at("Tags", 0, 1, 40, "spaceAfter" => true), badge(40, 0, 100),
                           badge(100, 22, 90), badge(0, 22, 60)])

    refute_includes names(tree), "::inline"
  end

  # An empty box (no width) where the tag after it starts: which comes first, Chrome's places cannot say.
  def test_two_items_at_one_place_on_a_line_make_no_row
    empty = el("span", { "x" => 40, "y" => 0, "w" => 0, "h" => 22 }, style: { "display" => "inline-block" })
    tree = block(200, 22, [text_at("Tags:", 0, 1, 40), empty, badge(40, 0, 50)])

    refute_includes names(tree), "::inline"
  end

  # Items that overlap by just half the shorter are on two lines, which Figma's wrapping would put on one.
  def test_items_overlapping_by_half_the_shorter_are_on_two_lines
    tree = block(200, 32, [words("Tags", { "y" => 0, "w" => 40, "h" => 20 }), badge(44, 10, 50)])

    refute_includes names(tree), "::inline"
  end

  # --- the spaces between items -------------------------------------------------------------------------------

  # A box ends its line, a run starts the next with the space at the break: that space hangs at the line's end,
  # outside both boxes, so the run keeps Chrome's width.
  def test_a_run_after_a_line_break_keeps_its_width
    inline = row(block(128, 61, [text_at("Press the keys", 0, 1, 96.53, "spaceAfter" => true),
                                 badge(0, 21, 28, 20), badge(31.94, 21, 28, 20),
                                 text_at("anywhere.", 0, 42, 68.39, "spaceBefore" => true)]))

    assert_equal ["anywhere.", 68.39], inline["children"].last.values_at("characters", "w")
  end

  # Two keys a space apart, then a run that begins with its space: the keys' space is the row's gap, and comes
  # off the run's box.
  def test_a_run_after_two_keys_on_its_line_loses_the_space_the_gap_draws
    inline = row(block(200, 20, [badge(0, 0, 28, 20), badge(31.94, 0, 28, 20),
                                 text_at("to open", 59.94, 1, 53.94, "spaceBefore" => true)]))

    assert_equal({ "value" => 3.94 }, inline.dig("layout", "gap"))
    assert_equal ["to open", 63.88, 50.0], inline["children"].last.values_at("characters", "x", "w")
  end

  # A word between two keys has a space on either side: both come off its box.
  def test_a_word_between_two_keys_loses_both_spaces
    inline = row(block(200, 20, [badge(0, 0, 28, 20), badge(31.94, 0, 28, 20),
                                 text_at("then", 59.94, 1, 37.88, "spaceBefore" => true, "spaceAfter" => true),
                                 badge(97.82, 0, 28, 20)]))

    assert_equal ["then", 63.88, 30.0], inline["children"][2].values_at("characters", "x", "w")
  end

  # "Status " then " today" in a strong: CSS draws one space, the first run's.
  def test_a_space_after_a_run_ending_with_one_is_not_drawn_twice
    strong = inline("strong", { "x" => 44.86, "y" => 1, "w" => 40, "h" => 17 },
                    [text_at("today", 44.86, 1, 40, "spaceBefore" => true)])
    inline = row(block(300, 22, [text_at("Status", 0, 1, 44.86, "spaceAfter" => true), strong,
                                 badge(84.86, 0, 50)]))

    assert_equal(["Status ", "today"], inline["children"].first(2).map { |child| child["characters"] })
  end

  # A strong's last run ends with the space before the tag: the strong's text keeps it.
  def test_a_strong_ending_with_a_space_keeps_it
    strong = inline("strong", { "x" => 44.86, "y" => 1, "w" => 40, "h" => 17 },
                    [text_at("today", 44.86, 1, 40, "spaceAfter" => true)])
    inline = row(block(300, 22, [text_at("Status", 0, 1, 44.86, "spaceAfter" => true), strong,
                                 badge(84.86, 0, 50)]))

    assert_equal "today ", inline["children"][1]["characters"]
  end

  # A link after a tag begins with a space and ends a space before the next tag: the gap is that space, and comes
  # off the link's start, not its end.
  def test_a_link_beginning_with_a_space_loses_it_to_the_gap
    link = inline("a", { "x" => 40, "y" => 1, "w" => 71.88, "h" => 17 },
                  [text_at("read more", 40, 1, 71.88, "spaceBefore" => true)])
    inline = row(block(300, 22, [badge(0, 0, 40), link, badge(115.82, 0, 40)]))

    assert_equal({ "value" => 3.94 }, inline.dig("layout", "gap"))
    assert_equal ["read more", 43.94, 67.94], inline["children"][1].values_at("characters", "x", "w")
  end

  # A link whose first run begins with a space and whose last does not end with one: its edges are its runs'.
  def test_a_links_edges_are_its_first_and_last_runs
    link = inline("a", { "x" => 40, "y" => 1, "w" => 71.88, "h" => 17 },
                  [text_at("read", 40, 1, 37.88, "spaceBefore" => true, "spaceAfter" => true),
                   inline("em", { "x" => 77.88, "y" => 1, "w" => 34, "h" => 17 }, [text_at("more", 77.88, 1, 34)])])
    inline = row(block(300, 22, [badge(0, 0, 40), link, badge(115.82, 0, 40)]))

    assert_equal({ "value" => 3.94 }, inline.dig("layout", "gap"))
    assert_equal [43.94, 67.94], inline["children"][1].values_at("x", "w")
  end

  # A tag's template writes its label between line breaks: those spaces are the tag's own, not the line's.
  def test_a_tags_own_spaces_are_not_the_lines
    label = text_at("New", 82, 3, 30, "spaceBefore" => true, "spaceAfter" => true)
    inline = row(block(300, 22, [text_at("Filed under", 0, 1, 77.97, "spaceAfter" => true),
                                 badge(77.97, 0, 44.98, children: [label]), badge(126.89, 0, 62.91)]))

    assert_equal({ "value" => 3.94 }, inline.dig("layout", "gap"))
    assert_equal "New", inline.dig("children", 1, "children", 0, "characters")
  end

  # A quarter pixel between two tags is no space; half a pixel is not one either, and still within half a
  # pixel of none, so the row wraps.
  def test_half_a_pixel_or_less_between_items_is_no_space
    assert_equal [{ "value" => 0 }, true], tags_apart(0.25)["layout"].values_at("gap", "wrap")
    assert_equal [{ "value" => 0 }, true], tags_apart(0.5)["layout"].values_at("gap", "wrap")
  end

  # Up to half the font size (7 px at 14 px) is a space; further is a margin, and the label keeps its own.
  def test_a_space_is_at_most_half_the_font_size
    margin = tags_apart(11.94)

    assert_equal({ "value" => 7.0 }, tags_apart(7)["layout"]["gap"])
    assert_equal [{ "value" => 0 }, "Tags: "], [margin.dig("layout", "gap"), margin["children"].first["characters"]]
  end

  # Tags 3.94 then 11.94 apart, after a label with its space: no one gap, so the label keeps its space.
  def test_uneven_spaces_leave_a_label_its_space
    inline = row(block(300, 22, [text_at("Tags:", 0, 1, 40, "spaceAfter" => true), badge(40, 0, 50),
                                 badge(93.94, 0, 50), badge(155.88, 0, 50)]))

    assert_equal "Tags: ", inline["children"].first["characters"]
  end

  # Items 3.94, 3.94 and 11.94 apart on one line: a row that does not wrap, its gap the least of them.
  def test_uneven_spaces_on_one_line_give_the_least_as_the_gap
    inline = row(block(300, 22, [text_at("Tags:", 0, 1, 36.06), badge(40, 0, 50), badge(93.94, 0, 50),
                                 badge(155.88, 0, 50)]))

    assert_equal({ "value" => 3.94 }, inline.dig("layout", "gap"))
    refute inline.dig("layout", "wrap")
  end

  # A line wider than its block (white-space: nowrap) does not wrap, and keeps its one space as the gap.
  def test_a_line_wider_than_its_block_keeps_its_gap
    inline = row(block(100, 22, [text_at("Tags:", 0, 1, 40, "spaceAfter" => true), badge(40, 0, 50),
                                 badge(93.94, 0, 50)], style: { "whiteSpace" => "nowrap" }))

    assert_equal({ "value" => 3.94 }, inline.dig("layout", "gap"))
    refute inline.dig("layout", "wrap")
    assert_empty @compiler.warnings
  end

  # Tags a margin apart (12 px, more than a space) are spaced by the least of their margins: no spacer is
  # wanted, and no margin is reported.
  def test_items_a_margin_apart_are_spaced_by_the_least_margin
    inline = row(block(300, 22, [text_at("Tags:", 0, 1, 36.06), badge(48, 0, 50), badge(110.1, 0, 50)]))

    assert_equal({ "value" => 11.94 }, inline.dig("layout", "gap"))
    assert_equal %i[layer layer layer], stack(inline, "w")
    assert_empty @compiler.warnings
  end

  # The row's runs are the block's: a color the block names but Chrome did not draw is reported against the
  # block, by its slot.
  def test_a_rows_runs_are_reported_against_their_block
    @compiler = compiler
    hint = el("p", { "w" => 300, "h" => 22 }, style: TEXT_SM, declared: { "color" => "var(--muted-foreground)" },
                                              colors: { "color" => "rgb(1, 2, 3)" }, attrs: { "data-slot" => "hint" },
                                              children: [text_at("Status", 0, 1, 44.86, "spaceAfter" => true),
                                                         badge(44.86, 0, 50)])

    row(@compiler.variant(hint))

    assert_equal ["hint: color names muted-foreground but Chrome drew another color; left unbound"],
                 @compiler.warnings
  end

  # A block of a declared height holds its row, which hugs its items.
  def test_a_row_hugs_in_a_block_of_a_declared_height
    tree = compiler.variant(el("div", { "w" => 300, "h" => 48 }, style: TEXT_SM, declared: { "height" => "48px" },
                                                                 children: [text_at("Status", 0, 1, 44.86,
                                                                                    "spaceAfter" => true),
                                                                            badge(44.86, 0, 50)]))

    assert_equal({ "h" => "FILL", "v" => "HUG" }, row(tree)["sizing"])
  end

  # --- Figma's wrapping ---------------------------------------------------------------------------------------

  # A text that hugs is drawn up to the next whole pixel (96 and 100 here): a line that comes to its width
  # exactly, or a hundredth past, still holds in Figma.
  def test_a_line_figma_draws_to_its_width_or_a_hundredth_past_wraps_as_chromes
    exact = row(block(200, 22, [text_at("Shipping", 0, 1, 95.9), badge(99.9, 0, 99.9)]))
    past = row(block(200, 22, [text_at("Shipping", 0, 1, 95), badge(99.01, 0, 99.5)]))

    assert_equal([true, true], [exact, past].map { |inline| inline.dig("layout", "wrap") })
  end

  # Each item takes its width and a gap after the one before: a 12 px tag Chrome put on the next line does not
  # fit beside the others.
  def test_figmas_wrap_counts_a_gap_before_each_item
    inline = row(block(200, 44, [text_at("Filed under", 0, 1, 77.97, "spaceAfter" => true),
                                 badge(77.97, 0, 44.98), badge(126.89, 0, 62.91), badge(0, 22, 12)]))

    assert inline.dig("layout", "wrap")
  end

  # Figma draws a box as wide as Chrome does: only a text is drawn to its whole pixels, so three tags of 30.9
  # leave no room for a 22 px one.
  # A line Chrome filled to the pixel: Figma draws its text a whole pixel wider and would break the line, so its
  # row does not wrap.
  def test_a_line_filled_to_the_pixel_is_a_row_that_does_not_wrap
    inline = row(block(200, 22, [text_at("Shipping", 0, 1, 100), badge(100, 0, 100)]))

    assert_nil inline.dig("layout", "wrap")
  end

  def test_figmas_wrap_keeps_a_boxs_width
    tags = [40, 74.84, 109.68, 144.52].map { |x| badge(x, 0, 30.9) }
    inline = row(block(200, 44, [text_at("Tags:", 0, 1, 40, "spaceAfter" => true), *tags, badge(0, 22, 22)]))

    assert inline.dig("layout", "wrap")
  end

  # A text at the end of its line is not drawn narrower: a 31.8 px tag still does not fit after it.
  def test_figmas_wrap_keeps_the_width_of_a_text_ending_its_line
    inline = row(block(200, 44, [badge(0, 0, 100), text_at("under", 100, 1, 64.84, "spaceBefore" => true),
                                 badge(0, 22, 31.8), badge(35.74, 22, 40)]))

    assert inline.dig("layout", "wrap")
  end

  # The row is drawn in the block's content box, inside its border and padding, and wraps at its width.
  def test_a_padded_bordered_block_holds_its_row_in_its_content_box
    padded = bordered.merge("paddingTop" => "8px", "paddingRight" => "16px", "paddingBottom" => "8px",
                            "paddingLeft" => "16px")
    tree = block(234, 60, [text_at("Topics this gem is under", 17, 10, 160, "spaceAfter" => true),
                           badge(17, 29, 44.98), badge(65.92, 29, 62.91)], style: padded)

    assert_equal [17.0, 9.0, 200.0, 42.0], row(tree).values_at("x", "y", "w", "h")
  end

  # Lines Chrome filled near its width, one with a little more room than the gap: the row is set from its
  # start, as a block's lines are, not spread end to end.
  def test_a_rows_lines_are_never_spread_end_to_end
    inline = row(block(200, 44, [text_at("Shipping", 0, 1, 95.46), badge(99.86, 0, 99.94),
                                 badge(0, 22, 95.9), badge(99.84, 22, 99.94)]))

    assert_equal "MIN", inline.dig("layout", "primary")
  end

  # A text followed on its line in a wrapping row is drawn to its whole pixel, as in a row that does not wrap;
  # one that ends its line is not, as nothing after it moves.
  def test_a_text_followed_on_its_line_is_drawn_to_its_whole_pixel
    pushes = row(block(200, 44, [text_at("Filed under", 0, 1, 77.97, "spaceAfter" => true), badge(77.97, 0, 44.98),
                                 badge(126.89, 0, 62.91), badge(0, 22, 114.05), badge(117.98, 22, 29.64)]))
    ends = row(block(200, 42, [text_at("Topics this gem is filed under", 0, 1, 193.48, "spaceAfter" => true),
                               badge(0, 20, 44.98), badge(48.92, 20, 62.91)]))

    assert(pushes["children"].first["ranges"].any? { |range| range["letterSpacing"] })
    assert_empty ends["children"].first["ranges"].to_a
  end

  # --- the space between lines --------------------------------------------------------------------------------

  # From the bottom of one line to the top of the next: a text's line is its line-height (a link's too), a box's
  # its own box (an icon's 16 px, not a line); the least of them, to the hundredth.
  def test_the_space_between_lines_is_the_least_between_their_layers
    tags = [text_at("Filed under", 0, 1, 77.97, "spaceAfter" => true), badge(77.97, 0.2, 44.98, 21.9),
            badge(126.89, 0.2, 62.91, 21.9)]
    link = inline("a", { "x" => 0, "y" => 25.3, "w" => 30, "h" => 17 }, [text_at("docs", 0, 25.3, 30)])
    inline = row(block(200, 70, [*tags, link, badge(33.94, 25.3, 150), icon(0, 52.5)]))

    assert_equal({ "value" => 2.2 }, inline.dig("layout", "crossGap"))
  end
end
