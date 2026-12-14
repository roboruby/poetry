# frozen_string_literal: true

require "test_helper"
require_relative "compiler_facts"

# A paragraph of text and inline elements is one text: its words joined as
# Chrome spaced them, its lines counted from its height, and each inline
# element's look a range over its characters.
class CompilerRichTextTest < Minitest::Test
  include FigmaFixtures
  include CompilerFacts

  RED = { "r" => 1.0, "g" => 0.0, "b" => 0.0, "opacity" => 1.0 }.freeze

  def compile(root)
    @compiler = compiler
    @compiler.variant(root)
  end

  def paragraph(kids, style: {}, rect: {}, **extra)
    el("p", { "w" => 200, "h" => 24 }.merge(rect), style: style, children: kids, **extra)
  end

  def link(text, style: {}, **extra)
    el("a", { "x" => 60, "w" => 30 }, style: { "display" => "inline" }.merge(style),
                                      children: [words(text, { "x" => 60, "w" => 30 })], **extra)
  end

  def test_words_are_joined_by_the_space_chrome_drew_before_or_after_them
    after = paragraph([words("Read", spaceAfter: true), link("docs")])
    before = paragraph([words("Read"), link("docs").tap { |a| a["children"].first["spaceBefore"] = true }])
    first = paragraph([words("Read", spaceBefore: true), link("docs")])

    assert_equal "Read docs", compile(after)["characters"]
    assert_equal "Read docs", compile(before)["characters"]
    assert_equal "Readdocs", compile(first)["characters"]
  end

  def test_its_lines_are_its_height_over_its_line_height_rounded
    one = compile(paragraph([words("Read "), link("docs")], style: { "lineHeight" => "24px" }))
    two = compile(paragraph([words("Read "), link("docs")], style: { "lineHeight" => "24px" }, rect: { "h" => 48 }))
    normal = compile(paragraph([words("Read "), link("docs")], style: { "lineHeight" => "normal" }))

    assert_equal({ "h" => "HUG", "v" => "HUG", "wrap" => false }, one["sizing"])
    assert_equal({ "h" => "FIXED", "v" => "HUG", "wrap" => true }, two["sizing"])
    assert_equal({ "h" => "HUG", "v" => "HUG", "wrap" => false }, normal["sizing"])
  end

  # Chrome's box is in layout units: two lines of 22.75 px measured 45.48 are still two lines.
  def test_a_height_just_short_of_whole_lines_counts_them_whole
    leading = { "lineHeight" => "22.75px" }
    tree = compile(paragraph([words("Read "), link("docs", style: leading)], style: leading, rect: { "h" => 45.48 }))

    assert_equal({ "h" => "FIXED", "v" => "HUG", "wrap" => true }, tree["sizing"])
    assert_in_delta 45.5, tree["maxHeight"]
  end

  def test_a_text_in_a_contents_span_wears_the_spans_look
    bold = el("span", style: { "display" => "contents", "fontWeight" => "700" }, children: [words("Bold")])
    tree = compile(paragraph([bold, words(" plain"), link("docs")]))

    assert_equal [{ "start" => 0, "end" => 4, "style" => "text-base/bold" }], tree["ranges"]
  end

  # An anchor (an empty link a heading's id lands on) holds no characters to set apart.
  def test_an_empty_inline_element_at_the_end_adds_nothing
    anchor = el("a", { "x" => 80, "w" => 0, "h" => 0 }, style: { "display" => "inline" }, attrs: { "id" => "more" })
    tree = compile(paragraph([words("Read more"), anchor]))

    assert_equal "Read more", tree["characters"]
    refute tree.key?("ranges")
  end

  def test_the_paragraphs_own_words_take_no_range_nor_a_second_warning
    tree = compile(paragraph([words("Read "), link("docs")], declared: { "color" => "var(--color-primary)" },
                                                             colors: { "color" => "rgb(1, 2, 3)" }))

    assert_equal ["p: color names primary but Chrome drew another color; left unbound"], @compiler.warnings
    assert_equal([5], tree["ranges"].map { |range| range["start"] })
  end

  def test_a_link_on_a_normal_line_is_named_by_its_size_alone
    tree = compile(paragraph([words("Read "), link("docs", style: { "lineHeight" => "normal", "fontSize" => "14px" })]))

    assert_equal [{ "start" => 5, "end" => 9, "style" => "text-sm/regular" }], tree["ranges"]
  end

  def test_an_inline_element_like_the_paragraph_or_drawn_in_no_color_takes_no_range
    same = compile(paragraph([words("Read "), link("docs")]))
    clear = compile(paragraph([words("Read "), link("docs", colors: { "color" => "rgba(0, 0, 0, 0)" })]))

    refute same.key?("ranges")
    refute clear.key?("ranges")
  end

  def test_an_underlined_link_with_the_plain_underline_carries_only_its_decoration
    tree = compile(paragraph([words("Read "), link("docs", style: { "textDecorationLine" => "underline" })]))

    assert_equal [{ "start" => 5, "end" => 9, "decoration" => "UNDERLINE" }], tree["ranges"]
  end

  def test_tabular_figures_are_spaced_half_before_and_half_after
    tree = compile(paragraph([words("Page 1", figures: [[5, 1.0]]), link("docs")]))

    assert_equal [{ "start" => 4, "end" => 5, "letterSpacing" => 0.5 },
                  { "start" => 5, "end" => 6, "letterSpacing" => 0.5 }], tree["ranges"]
  end

  # A range in another style can make the line taller than the paragraph's: then nothing caps it.
  def test_a_fractional_line_is_capped_unless_a_range_changes_the_style
    leading = { "lineHeight" => "22.75px" }
    line = lambda do |*links|
      compile(paragraph([words("Read "), *links], style: leading, rect: { "h" => 22.75 }))["maxHeight"]
    end
    red = link("docs", style: leading, colors: { "color" => "rgb(255, 0, 0)" })
    bold = link("bold", style: leading.merge("fontWeight" => "700"))

    assert_in_delta 22.75, line.call(red)
    assert_nil line.call(bold)
    assert_nil line.call(red, bold)
  end

  def code(text, style = {})
    el("code", { "x" => 60, "w" => 30 }, style: { "display" => "inline" }.merge(style),
                                         children: [words(text, { "x" => 60, "w" => 30 })])
  end

  def spacing(tree)
    tree["ranges"].select { |range| range["letterSpacing"] }.map { |range| range.values_at("start", "letterSpacing") }
  end

  PADDED = { "paddingLeft" => "4px", "paddingRight" => "4px" }.freeze

  # A box's padding is spacing after the character before it and after its last, on top of that character's own.
  def test_an_inline_boxs_padding_is_spacing_around_its_text
    tree = compile(paragraph([words("See", spaceAfter: true), code("x", PADDED.merge("letterSpacing" => "1px"))]))

    assert_equal [[3, 4.0], [4, 5.0]], spacing(tree)
  end

  def test_a_box_that_starts_the_text_has_nowhere_to_put_its_left_padding
    tree = compile(paragraph([code("x", PADDED), words("y", spaceBefore: true)]))

    assert_equal [[0, 4.0]], spacing(tree)
  end

  # The space between a styled word and the box after it is the paragraph's own character.
  def test_the_space_before_a_box_wears_the_paragraphs_spacing
    bold = el("b", { "w" => 40 }, style: { "display" => "inline", "letterSpacing" => "2px" },
                                  children: [words("Bold", spaceAfter: true)])
    tree = compile(paragraph([words("See", spaceAfter: true), bold, code("x", PADDED)]))

    assert_equal [[8, 4.0], [9, 4.0]], spacing(tree)
  end

  def test_spacing_runs_in_the_order_of_the_characters
    figures = words("of 3", spaceBefore: true, figures: [[3, 1.0]])
    tree = compile(paragraph([code("x", "paddingRight" => "4px"), figures]))

    assert_equal [[0, 4.0], [4, 0.5], [5, 0.5]], spacing(tree)
  end

  def test_a_hundredth_of_a_pixel_of_spacing_is_kept
    tree = compile(el("p", { "w" => 40, "h" => 24 }, children: [words("a1", figures: [[1, 0.02]])]))

    assert_equal [[0, 0.01], [1, 0.01]], spacing(tree)
  end
end
