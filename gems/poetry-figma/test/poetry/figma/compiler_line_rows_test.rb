# frozen_string_literal: true

require "test_helper"
require_relative "compiler_facts"

# A block whose text Chrome broke across lines beside a box (a sentence citing its sources, a key in a sentence):
# each line holding a box is a row of its own, "::line", that does not wrap, its text between two boxes one text
# with its spaces as characters; each stretch of lines with no box is one text that wraps as Chrome's did
# (Matt's "Option B", decision 61). Where its lines cannot be trusted the block is frozen as Chrome drew it. The
# facts are Chrome's (the probe page of the multi-line design, Inter at 14 px).
class CompilerLineRowsTest < Minitest::Test
  include FigmaFixtures
  include CompilerFacts

  TEXT_SM = { "fontSize" => "14px", "lineHeight" => "20px" }.freeze
  LEADING_7 = { "fontSize" => "14px", "lineHeight" => "28px" }.freeze

  # A run of text on one line, its glyphs 17 px tall.
  def text_at(text, x, y, w, **extra)
    words(text, { "x" => x, "y" => y, "w" => w, "h" => 17 }, **extra)
  end

  # A run Chrome broke across lines: the text each line holds and each line's box (x, y, w), as the walker reads
  # them beside a box.
  def broken(text, pieces, lines, **extra)
    rects = lines.map { |x, y, w| { "x" => x, "y" => y, "w" => w, "h" => 17 } }
    union = { "x" => rects.map { |r| r["x"] }.min, "y" => rects.first["y"],
              "w" => rects.map { |r| r["x"] + r["w"] }.max - rects.map { |r| r["x"] }.min,
              "h" => rects.last["y"] + 17 - rects.first["y"] }
    words(text, union, "lines" => pieces.length, "pieces" => pieces, "lineRects" => rects, **extra)
  end

  def box(tag, x, y, w = 21.92, h = 22)
    el(tag, { "x" => x, "y" => y, "w" => w, "h" => h }, style: { "display" => "inline-flex" })
  end

  def strong(children, rect)
    el("strong", rect, style: TEXT_SM.merge("display" => "inline", "fontWeight" => "600"), children: children)
  end

  def block(width, height, children, style: TEXT_SM, **extra)
    @compiler = compiler
    @compiler.variant(el("p", { "w" => width, "h" => height }, style: style, children: children, **extra))
  end

  def characters(node)
    node["children"].select { |child| child["type"] == "TEXT" }.map { |child| child["characters"] }
  end

  def types(node)
    node["children"].map { |child| child["name"] == "spacer" ? "spacer" : child["type"] }
  end

  # "Orders ship within two working days [1], and a / refund is issued within five [2]. ORD-1041 is past / the
  # first of those [1]." at 340 px: had been a column with a gap of -26, its broken runs drawn from the left edge.
  def citations
    block(340, 84, [text_at("Orders ship within", 0, 5, 124, "spaceBefore" => true, "spaceAfter" => true),
                    strong([text_at("two working days", 124, 5, 119.13)], { "x" => 124, "y" => 5, "w" => 119.13 }),
                    box("a", 247.06, 4),
                    broken(", and a refund is issued within five", [", and a ", "refund is issued within five "],
                           [[268.98, 5, 44.47], [0, 33, 180.23]], "spaceAfter" => true),
                    box("a", 180.23, 32),
                    broken(". ORD-1041 is past the first of those", [". ORD-1041 is past ", "the first of those "],
                           [[202.16, 33, 121.88], [0, 61, 114.17]], "spaceAfter" => true),
                    box("a", 114.17, 60), text_at(".", 136.09, 61, 3.86, "spaceAfter" => true)], style: LEADING_7)
  end

  def test_a_sentence_broken_beside_citations_is_a_row_per_line
    tree = citations

    assert_equal "VERTICAL", tree.dig("layout", "mode")
    assert_equal %w[::line ::line ::line], names(tree)
    tree["children"].each do |line|
      assert_equal({ "mode" => "HORIZONTAL", "primary" => "MIN", "counter" => "BASELINE", "gap" => { "value" => 0 } },
                   line["layout"].except("padding"))
    end
    assert_equal([["Orders ship within two working days", ", and a "],
                  ["refund is issued within five ", ". ORD-1041 is past "], ["the first of those ", "."]],
                 tree["children"].map { |line| characters(line) })
    # The space Chrome drew between the strong and the citation, a whitespace the walker drops, is a spacer.
    assert_equal %w[TEXT spacer FRAME TEXT], types(tree["children"].first)
    assert_equal([[0.0, 28.0], [28.0, 28.0], [56.0, 28.0]], tree["children"].map { |line| line.values_at("y", "h") })
    # The text before the citation spans its runs: the strong's box ends it.
    assert_equal [0.0, 243.13], tree["children"].first["children"].first.values_at("x", "w")
  end

  # The whitespace the paragraph starts with is not drawn, and hangs at no line's end.
  def test_the_space_the_block_starts_with_is_not_drawn
    tree = citations

    assert_equal "Orders ship within two working days", characters(tree["children"].first).first
    assert_equal ["the first of those ", "."], characters(tree["children"].last)
  end

  # The whitespace before the paragraph's end is not drawn (the last run's "spaceAfter"): its last line does not
  # end with a space.
  def test_the_last_line_does_not_end_with_the_space_before_the_blocks_end
    assert_equal ["the first of those ", "."], characters(citations["children"].last)
  end

  # The text between two boxes is one text, joined as a paragraph's runs are: the strong is a range of it.
  def test_a_lines_text_keeps_a_strong_as_a_range
    text = citations["children"].first["children"].first

    assert_includes text["ranges"], { "start" => 19, "end" => 35, "style" => "text-sm/semibold" }
  end

  # A strong Chrome broke across lines beside a badge is in the style of the strong on both lines.
  def test_a_strong_broken_across_lines_keeps_its_style_in_both_pieces
    bold = strong([broken("two working days", ["two ", "working days"], [[149.13, 1, 25.36], [0, 23, 90.31]])],
                  { "x" => 0, "y" => 1, "w" => 174.48, "h" => 39 })
    tree = block(200, 42, [text_at("Shipping", 0, 1, 61.58, "spaceAfter" => true), box("span", 61.58, 0, 43.91),
                           text_at("takes", 105.48, 1, 43.64, "spaceBefore" => true, "spaceAfter" => true), bold,
                           text_at("from now.", 90.31, 23, 68.91, "spaceBefore" => true)])
    line, rest = tree["children"]

    assert_equal %w[::line text], names(tree)
    assert_equal ["Shipping ", " takes two "], characters(line)
    assert_includes line["children"].last["ranges"], { "start" => 7, "end" => 11, "style" => "text-sm/semibold" }
    assert_equal ["working days from now.", [{ "start" => 0, "end" => 12, "style" => "text-sm/semibold" }]],
                 rest.values_at("characters", "ranges")
  end

  # A space at a break after a strong that ends its line hangs there: the strong's text ends with it, and the
  # next line does not start with it.
  def test_a_space_at_a_break_hangs_at_the_end_of_the_line_before
    bold = strong([text_at("two working days", 105.48, 1, 90.31)], { "x" => 105.48, "y" => 1, "w" => 90.31 })
    run = broken("from now and then", [" from now ", "and then"], [[0, 23, 68.91], [0, 43, 55]], "spaceBefore" => true)
    tree = block(200, 62, [text_at("Shipping", 0, 1, 61.58, "spaceAfter" => true), box("span", 61.58, 0, 43.91),
                           bold, run])
    line, rest = tree["children"]

    assert_equal ["Shipping ", "two working days "], characters(line)
    assert_equal "from now and then", rest["characters"]
  end

  # Lines with no box after a line with an icon are one text, which wraps as Chrome's did.
  def test_an_icon_on_the_first_line_then_three_lines_give_a_row_and_one_wrapping_text
    icon = el("svg", { "x" => 66.2, "y" => 3.19, "w" => 16, "h" => 16 }, style: { "display" => "inline" }, svg: "")
    run = broken("button in the toolbar to add a row to the table, then save it and close the dialog when done.",
                 [" button in the toolbar to ", "add a row to the table, then ", "save it and close the dialog ",
                  "when done."], [[82.2, 1, 156.55], [0, 21, 190.4], [0, 41, 201.2], [0, 61, 70.1]],
                 "spaceBefore" => true)
    tree = block(260, 80, [text_at("Press the", 0, 1, 66.2, "spaceAfter" => true), icon, run])
    line, rest = tree["children"]

    assert_equal %w[::line text], names(tree)
    assert_equal %w[TEXT ICON TEXT], types(line)
    assert_equal ["Press the ", " button in the toolbar to "], characters(line)
    assert_equal "add a row to the table, then save it and close the dialog when done.", rest["characters"]
    assert_equal({ "h" => "FILL", "v" => "HUG", "wrap" => true }, rest["sizing"])
  end

  def test_lines_with_no_box_between_two_lines_with_one_give_a_row_a_text_and_a_row
    run = broken("for the whole story of how orders ship and when", [" for the whole story of ", "how orders ship and ",
                                                                     "when "], [[53.96, 1, 140.3], [0, 21, 128.4],
                                                                                [0, 41, 38.5]], "spaceBefore" => true)
    tree = block(200, 62, [text_at("See", 0, 1, 29.14, "spaceAfter" => true), box("a", 29.14, 0, 24.82),
                           run, box("a", 38.5, 40), text_at("too.", 60.42, 41, 27.4, "spaceBefore" => true)])

    assert_equal %w[::line text ::line], names(tree)
    assert_equal ["See ", " for the whole story of "], characters(tree["children"][0])
    assert_equal "how orders ship and ", tree["children"][1]["characters"]
    assert_equal ["when ", " too."], characters(tree["children"][2])
  end

  # Two keys Chrome set a space apart, the space a whitespace between them the walker drops: a spacer.
  def test_two_boxes_a_space_apart_have_a_spacer_between_them
    run = broken("anywhere to open the command menu.", [" anywhere to ", "open the command menu."],
                 [[100.53, 1, 85.78], [0, 22, 172.52]], "spaceBefore" => true)
    tree = block(220, 41, [text_at("Press", 0, 1, 40.59, "spaceAfter" => true), box("kbd", 40.59, 1, 28, 20),
                           box("kbd", 72.53, 1, 28, 20), run])

    assert_equal %w[::line text], names(tree)
    assert_equal [:layer, :layer, 3.94, :layer, :layer], stack(tree["children"].first, "w")
    assert_equal "open the command menu.", tree["children"].last["characters"]
    # The row measures its own spaces: no margins are taken to make them.
    assert_empty @compiler.warnings
  end

  # A box that ends a line, the run after it broken over the next three: the space between them hangs at the
  # box's line's end, outside the run's first line. It stays there, a text of one space, so the paragraph written
  # back keeps it, and the run's first line does not start with it.
  def test_a_box_that_ends_a_line_keeps_the_space_after_it_on_its_line
    run = broken("anywhere to open the command menu.", [" anywhere to open ", "the command ", "menu."],
                 [[0, 42, 119], [0, 62, 90.91], [0, 82, 40.52]], "spaceBefore" => true)
    tree = block(128, 101, [text_at("Press the keys", 0, 1, 96.53, "spaceAfter" => true), box("kbd", 0, 21, 28, 20),
                            box("kbd", 31.94, 21, 28, 20), run])
    first, line, last = tree["children"]

    assert_equal %w[text ::line text], names(tree)
    assert_equal "Press the keys ", first["characters"]
    assert_equal %w[FRAME spacer FRAME TEXT], types(line)
    assert_equal [" "], characters(line)
    assert_in_delta(59.94, line["children"].last["x"])
    assert_equal "anywhere to open the command menu.", last["characters"]
  end

  # A space CSS collapsed into the space before it is not drawn twice: a strong ending with a space, the run
  # after it starting with one.
  def test_a_space_after_a_space_on_a_line_is_not_drawn
    bold = strong([text_at("today", 40, 1, 40, "spaceBefore" => true, "spaceAfter" => true)],
                  { "x" => 40, "y" => 1, "w" => 40 })
    run = broken("at noon and then later", [" at noon ", "and then later"], [[105.92, 1, 60], [0, 21, 90]],
                 "spaceBefore" => true)
    tree = block(200, 41, [text_at("Ships", 0, 1, 36, "spaceAfter" => true), bold, box("a", 84, 0), run])

    assert_equal ["Ships today ", " at noon "], characters(tree["children"].first)
  end

  # A space collapsed on a line after a line ending with a box stays on its own line: the box's line gains none.
  def test_a_space_collapsed_after_a_line_break_stays_on_its_line
    br = el("br", { "x" => 68, "y" => 1, "w" => 0, "h" => 17 }, style: { "display" => "inline" })
    bold = strong([text_at("go", 33.94, 22, 16, "spaceBefore" => true)], { "x" => 33.94, "y" => 22, "w" => 16 })
    tree = block(300, 42, [text_at("Press", 0, 1, 40, "spaceAfter" => true), box("kbd", 40, 1, 28, 20), br,
                           text_at("then", 0, 22, 30, "spaceAfter" => true), bold])
    line, rest = tree["children"]

    assert_equal ["Press "], characters(line)
    assert_equal "then go", rest["characters"]
  end

  # A run in a strong in a link, broken beside a box: each piece is held by a copy of the link holding a copy
  # of the strong, so it keeps the strong's weight.
  def test_a_strong_in_a_link_broken_across_lines_keeps_its_weight
    bold = strong([broken("two working days", ["two ", "working days"], [[149.13, 1, 25.36], [0, 23, 90.31]])],
                  { "x" => 0, "y" => 1, "w" => 174.48, "h" => 39 })
    link = el("a", { "x" => 0, "y" => 1, "w" => 174.48, "h" => 39 },
              style: TEXT_SM.merge("display" => "inline"), children: [bold])
    tree = block(200, 42, [text_at("Shipping", 0, 1, 61.58, "spaceAfter" => true), box("span", 61.58, 0, 43.91),
                           text_at("takes", 105.48, 1, 43.64, "spaceBefore" => true, "spaceAfter" => true), link,
                           text_at("from now.", 90.31, 23, 68.91, "spaceBefore" => true)])
    line, rest = tree["children"]

    assert_includes line["children"].last["ranges"], { "start" => 7, "end" => 11, "style" => "text-sm/semibold" }
    assert_equal [{ "start" => 0, "end" => 12, "style" => "text-sm/semibold" }], rest["ranges"]
  end

  # A space at a break after a strong that ends its line with one: not drawn twice.
  def test_a_space_at_a_break_after_a_space_is_not_drawn_twice
    bold = strong([text_at("two working days", 105.48, 1, 90.31, "spaceAfter" => true)],
                  { "x" => 105.48, "y" => 1, "w" => 90.31 })
    run = broken("from now and then", [" from now ", "and then"], [[0, 23, 68.91], [0, 43, 55]], "spaceBefore" => true)
    tree = block(200, 62, [text_at("Shipping", 0, 1, 61.58, "spaceAfter" => true), box("span", 61.58, 0, 43.91),
                           bold, run])

    assert_equal ["Shipping ", "two working days "], characters(tree["children"].first)
  end

  # A line break draws nothing: the text before it is no row, the line after it is.
  def test_a_line_break_draws_nothing_among_the_lines
    br = el("br", { "x" => 74.03, "y" => 1, "w" => 0, "h" => 17 }, style: { "display" => "inline" })
    run = broken("then more words here", [" then more ", "words here"], [[110, 21, 80], [0, 41, 70]],
                 "spaceBefore" => true)
    tree = block(200, 62, [text_at("Filed under", 0, 1, 74.03), br, box("span", 0, 20, 44.98),
                           box("span", 48.92, 20, 62.91), run])

    assert_equal %w[text ::line text], names(tree)
    assert_equal %w[FRAME spacer FRAME TEXT], types(tree["children"][1])
  end

  # Lines set in a padded block span its content box.
  def test_the_lines_of_a_padded_block_span_its_content_box
    icon = el("svg", { "x" => 74.2, "y" => 7.19, "w" => 16, "h" => 16 }, style: { "display" => "inline" }, svg: "")
    run = broken("button in the toolbar to add a row", [" button in the toolbar to ", "add a row"],
                 [[90.2, 5, 156.55], [8, 25, 60]], "spaceBefore" => true)
    padded = TEXT_SM.merge("paddingLeft" => "8px", "paddingRight" => "8px", "paddingTop" => "4px",
                           "paddingBottom" => "4px")
    tree = block(276, 48, [text_at("Press the", 8, 5, 66.2, "spaceAfter" => true), icon, run], style: padded)

    assert_equal([[8.0, 260.0], [8.0, 260.0]], tree["children"].map { |child| child.values_at("x", "w") })
  end

  # A broken run's tabular figures count from its start, which no line's text does: its pieces have none.
  def test_the_pieces_of_a_run_have_no_figures
    icon = el("svg", { "x" => 66.2, "y" => 3.19, "w" => 16, "h" => 16 }, style: { "display" => "inline" }, svg: "")
    run = broken("button 1 of 3 in the toolbar", [" button 1 of 3 ", "in the toolbar"], [[82.2, 1, 120], [0, 21, 90]],
                 "spaceBefore" => true, "figures" => [[7, 1.6]])
    tree = block(260, 41, [text_at("Press the", 0, 1, 66.2, "spaceAfter" => true), icon, run])

    pieces = [tree["children"].first["children"].last, tree["children"].last]

    assert_equal([" button 1 of 3 ", "in the toolbar"], pieces.map { |piece| piece["characters"] })
    assert_equal([nil, nil], pieces.map { |piece| piece["ranges"] })
  end

  # robo_home's centred sentence with its code on the next line: no space between two items on a line to measure,
  # so no wrapping row; the text and a centred row, as Chrome draws them.
  def test_centred_text_gives_centred_rows
    code = el("code", { "x" => 84.67, "y" => 21, "w" => 250.64, "h" => 20 }, style: { "display" => "inline-block" })
    tree = block(420, 41, [text_at("This is the public homepage.", 116, 1, 188, "spaceAfter" => true), code],
                 style: TEXT_SM.merge("textAlign" => "center"))

    assert_equal %w[text ::line], names(tree)
    assert_equal ["This is the public homepage. ", "CENTER"], tree["children"].first.values_at("characters", "align")
    assert_equal "CENTER", tree["children"].last.dig("layout", "primary")
  end

  # Right to left, a row would run the wrong way: the block keeps Chrome's places, and the compiler says so.
  def test_right_to_left_text_is_frozen_with_a_warning
    run = broken("שלום עולם טוב מאוד", ["שלום עולם ", "טוב מאוד"], [[0, 1, 120], [80, 21, 120]])
    tree = block(200, 41, [box("a", 160, 0, 40), run], style: TEXT_SM.merge("direction" => "rtl"))

    assert_equal "NONE", tree.dig("layout", "mode")
    assert_equal([["a", 160.0, 0.0], ["text", 0.0, 1.0], ["text", 80.0, 21.0]],
                 tree["children"].map { |child| child.values_at("name", "x", "y") })
    assert_includes @compiler.warnings, "p: its lines are kept where Chrome drew them (right-to-left text)"
  end

  # A capture from before the walker read each line's text cannot split a run: frozen, with a word to recapture.
  def test_a_capture_without_each_lines_text_is_frozen_with_a_warning
    run = broken(", and a refund", [", and a ", "refund"], [[268.98, 5, 44.47], [0, 33, 40]]).except("pieces")
    tree = block(340, 56, [text_at("Orders", 0, 5, 240, "spaceAfter" => true), box("a", 247.06, 4), run],
                 style: LEADING_7)

    assert_equal "NONE", tree.dig("layout", "mode")
    assert_includes @compiler.warnings,
                    "p: its lines are kept where Chrome drew them (a run without each line's text: recapture)"
  end

  # Words right to left in a left-to-right paragraph: Chrome draws them out of reading order, which no row can.
  def test_lines_out_of_reading_order_are_frozen
    run = broken("then more words", ["then more ", "words"], [[100, 1, 90], [0, 21, 40]])
    tree = block(200, 41, [text_at("שלום", 60, 1, 36, "spaceAfter" => true), box("a", 0, 0, 56), run])

    assert_equal "NONE", tree.dig("layout", "mode")
    assert_includes @compiler.warnings, "p: its lines are kept where Chrome drew them (lines out of reading order)"
  end

  # A run whose lines the capture read wrongly (fewer texts than lines): frozen, the run kept whole.
  def test_a_run_whose_lines_do_not_match_its_text_is_frozen_whole
    run = broken(", and a refund", [", and a ", "refund"], [[268.98, 5, 44.47], [0, 33, 40]])
    tree = block(340, 56, [text_at("Orders", 0, 5, 240, "spaceAfter" => true), box("a", 247.06, 4),
                           run.merge("pieces" => [", and a refund"])], style: LEADING_7)

    assert_equal([["text", 0.0], ["a", 247.06], ["text", 0.0]],
                 tree["children"].map { |child| child.values_at("name", "x") })
    assert_includes @compiler.warnings,
                    "p: its lines are kept where Chrome drew them (a run whose lines do not match its text)"
  end

  # The run without each line's text may be inside a strong.
  def test_a_strong_without_each_lines_text_is_frozen
    run = broken("two working days", ["two ", "working days"], [[149.13, 1, 25.36], [0, 23, 90.31]]).except("pieces")
    tree = block(200, 42, [text_at("Shipping", 0, 1, 61.58, "spaceAfter" => true), box("span", 61.58, 0, 43.91),
                           strong([run], { "y" => 1, "w" => 174.48, "h" => 39 })])

    assert_equal "NONE", tree.dig("layout", "mode")
    assert_includes @compiler.warnings,
                    "p: its lines are kept where Chrome drew them (a run without each line's text: recapture)"
  end

  # A float beside one line of text and a box: frozen too.
  def test_a_float_beside_one_line_freezes_the_block
    float = el("img", { "w" => 40, "h" => 40 }, style: { "display" => "block", "float" => "left" })
    tree = block(200, 40, [float, text_at("Text", 44, 1, 30, "spaceAfter" => true), box("a", 78, 0)])

    assert_equal "NONE", tree.dig("layout", "mode")
  end

  # Text wraps around a float: no row can say so.
  def test_a_float_freezes_the_block
    float = el("img", { "w" => 40, "h" => 40 }, style: { "display" => "block", "float" => "left" })
    run = broken("beside a picture", ["beside a ", "picture"], [[44, 1, 60], [44, 21, 50]])
    br = el("br", { "x" => 104, "y" => 21, "w" => 0, "h" => 17 }, style: { "display" => "inline" })
    tree = block(200, 42, [float, text_at("Text", 104, 1, 30, "spaceAfter" => true), box("a", 138, 0), run, br],
                 attrs: { "data-slot" => "note" })

    assert_equal "NONE", tree.dig("layout", "mode")
    refute_includes names(tree), "br"
    assert_includes @compiler.warnings, "note: its lines are kept where Chrome drew them (a float)"
  end
end
