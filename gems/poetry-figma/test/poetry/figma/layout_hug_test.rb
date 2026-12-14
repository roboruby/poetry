# frozen_string_literal: true

require "test_helper"
require_relative "layout_facts"

# The spacing that draws a hugging text's character before its last closer, so Figma rounds its width down to
# Chrome's whole pixel: on top of the spacing that character has already, whether its own, its span's or a
# tabular figure's. Only the hugging texts of a row that packs and does not wrap, at any depth, and not the
# last layer of its flow.
class LayoutHugTest < Minitest::Test
  include LayoutFacts

  PLAIN = { "fontSize" => "14px", "fontWeight" => "400", "lineHeight" => "20px", "letterSpacing" => "normal",
            "display" => "inline" }.freeze

  def run_of(text, **extra)
    words(text, { "w" => 10 * text.length, "h" => 20 }).merge(extra.transform_keys(&:to_s))
  end

  # The spacing of one character.
  def spaced(at, value)
    { "start" => at, "end" => at + 1, "letterSpacing" => value }
  end

  def span(text, **style)
    el("span", { "w" => 10, "h" => 20 }, style: PLAIN.merge(style.transform_keys(&:to_s)), children: [run_of(text)])
  end

  # The ranges of a text this wide, ahead of another in a row: its own runs, or a paragraph of spans.
  def ranges(width, *parts, style: {})
    kids = parts.map { |part| part.is_a?(String) ? run_of(part) : part }
    # A text of one run is as wide as Chrome measured that run.
    kids = [kids[0].merge("rect" => kids[0]["rect"].merge("w" => width))] if kids.one? && kids[0]["kind"] == "text"
    text = el("p", { "w" => width, "h" => 20 }, style: PLAIN.merge("display" => "block").merge(style), children: kids)
    after = el("span", { "x" => width + 8, "w" => 30, "h" => 20 }, children: [run_of("0.4s")])
    compile(el("div", { "w" => width + 38, "h" => 20 }, style: LayoutFacts::ROW, children: [text, after]))
      .dig("children", 0, "ranges")
  end

  # Half a pixel past a whole one is Figma's to round up; a single character has none before its last.
  def test_half_a_pixel_or_one_character_is_left_alone
    assert_nil ranges(40.5, "abcd")
    assert_nil ranges(10.25, "a")
  end

  # The text's own spacing is the start: 0.5 px, less the quarter pixel and the margin.
  def test_the_texts_own_tracking_is_the_base
    assert_equal [spaced(2, 0.19)], ranges(40.25, "abcd", style: { "letterSpacing" => "0.5px" })
  end

  # A tabular figure's spacing on that character is changed in place, not doubled.
  def test_a_figures_spacing_on_the_character_is_changed_in_place
    assert_equal [spaced(2, -0.11), spaced(3, 0.2)], ranges(40.25, run_of("ab12", figures: [[3, 0.4]]))
  end

  # Spacing on other characters is theirs: before it, or on the character just before.
  def test_spacing_on_other_characters_is_left_as_it_is
    assert_equal [spaced(0, 0.4), spaced(2, -0.31)], ranges(40.25, run_of("1abc", figures: [[0, 0.4]]))
    assert_equal [spaced(0, 0.2), spaced(1, 0.2), spaced(2, -0.31)], ranges(40.25, run_of("a1bc", figures: [[1, 0.4]]))
  end

  # Spacing after it, an inline box's padding after the last character, is the last character's.
  def test_spacing_after_the_character_is_the_next_ones
    boxed = el("code", { "w" => 10, "h" => 20 }, style: PLAIN.merge("paddingRight" => "2px"), children: [run_of("d")])

    assert_equal([spaced(3, 2.0), spaced(2, -0.31)],
                 ranges(40.25, "abc", boxed).reject { |range| range.key?("style") })
  end

  # The character's span sets its spacing (its style's tracking), not a span before or after it.
  def test_the_characters_span_sets_its_spacing
    tracked = span("c", fontWeight: "700", letterSpacing: "1px")
    later = span("d", fontWeight: "600")
    trim = ->(list) { list.find { |range| range.key?("letterSpacing") } }

    assert_equal(spaced(2, 0.69), trim.call(ranges(40.25, "ab", tracked, later)))
    assert_equal(spaced(2, -0.31),
                 trim.call(ranges(40.25, "a", span("b", fontWeight: "700", letterSpacing: "1px"), "cd")))
  end

  # Which texts are trimmed: "trim" for a text given the spacing, "-" for one left alone.
  def trimmed(node)
    node["children"].map do |kid|
      if kid["type"] == "TEXT"
        kid["ranges"] ? "trim" : "-"
      else
        kid["type"]
      end
    end
  end

  # A paragraph of four characters 40.25 px wide at x, in this style.
  def para(x, style: {})
    run = run_of("abcd").tap { it["rect"].merge!("x" => x, "w" => 40.25) }
    el("p", { "x" => x, "w" => 40.25, "h" => 20 }, style: PLAIN.merge("display" => "block").merge(style),
                                                   children: [run])
  end

  def row_of(*kids, style: {})
    el("div", { "w" => 200, "h" => 20 }, style: LayoutFacts::ROW.merge(style), children: kids)
  end

  # In a row, the texts before its last layer in the flow: a layer laid over it or hidden is not the last.
  def test_the_last_layer_of_the_flow_is_left_alone
    over = el("div", { "x" => 150, "w" => 10, "h" => 10 }, style: { "position" => "absolute" }, colors: filled)
    hidden = el("div", { "x" => 96, "w" => 10, "h" => 10 }, colors: filled, hidden: true)

    assert_equal([%w[trim - FRAME]] * 2, [over, hidden].map { trimmed(compile(row_of(para(0), para(48), it))) })
  end

  # A column, a row that wraps and a text of fixed width (tabular figures) are left alone; a row inside a
  # column is trimmed as one at the root.
  def test_only_hugging_texts_of_a_packed_row_that_does_not_wrap_are_trimmed
    column = el("div", { "w" => 200, "h" => 40 }, style: LayoutFacts::COLUMN.merge("alignItems" => "flex-start"),
                                                  children: [para(0), para(0).tap { it["rect"]["y"] = 20 }])
    wrapping = row_of(para(0), para(48), style: { "flexWrap" => "wrap", "columnGap" => "8px" })
    tabular = row_of(para(0, style: { "fontVariantNumeric" => "tabular-nums" }), para(48))
    nested = el("div", { "w" => 200, "h" => 20 }, style: LayoutFacts::COLUMN, children: [row_of(para(0), para(48))])

    assert_equal([%w[- -]] * 3, [column, wrapping, tabular].map { trimmed(compile(it)) })
    assert_equal %w[trim -], trimmed(compile(nested)["children"].first)
  end
end
