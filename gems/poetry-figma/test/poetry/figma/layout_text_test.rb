# frozen_string_literal: true

require "test_helper"
require_relative "layout_facts"

# A text's own look: its line drawn under or through it, its fill, the width tabular figures keep, the side a
# hugging line takes, and the cap a fractional line gets only when the text does not wrap.
class LayoutTextTest < Minitest::Test
  include LayoutFacts

  CLEAR = "rgba(0, 0, 0, 0)"

  def ink
    filled.transform_values { CLEAR }.merge("color" => "rgb(10, 10, 10)")
  end

  # --- its decoration and fill ----------------------------------------------

  # An input's text has no element around it to draw a line through it: its own underline is its own, in its
  # color, so with no look of its own.
  def test_an_inputs_own_underline_is_drawn_with_no_look_of_its_own
    look = { "fontSize" => "14px", "lineHeight" => "20px", "textDecorationLine" => "underline" }
    input = el("input", { "w" => 200, "h" => 20 }, style: look, colors: ink, input: { "value" => "Go" })
    text = compile(el("div", { "w" => 200, "h" => 20 }, children: [input])).dig("children", 0, "children", 0)

    assert_equal "UNDERLINE", text["decoration"]
    refute text.key?("underline")
  end

  # A text drawn in no color has no fill.
  def test_a_text_drawn_in_no_color_has_no_fill
    assert_empty compile(label("Clear", {}, 20))["fills"]
  end

  # --- tabular figures --------------------------------------------------------

  # One line of figures keeps Chrome's width, fixed: then it is no hugging line, and keeps its own side in a row
  # that centres what it holds. Two lines wrap, and keep hugging.
  def test_tabular_figures_fix_one_line_and_leave_lines_that_wrap
    tabular = { "fontVariantNumeric" => "tabular-nums", "lineHeight" => "20px" }
    one = el("span", { "x" => 70, "w" => 60, "h" => 20 }, style: tabular, colors: ink,
                                                          children: [words("1 of 3", { "x" => 70 })])
    row = el("div", { "w" => 200, "h" => 20 }, style: LayoutFacts::ROW.merge("justifyContent" => "center"),
                                               declared: { "width" => "200px" }, children: [one])
    two = el("p", { "w" => 60, "h" => 40 }, style: tabular, colors: ink,
                                            children: [words("1 of 3", { "h" => 35 }, lines: 2)])
    column = el("div", { "w" => 200, "h" => 60 }, style: LayoutFacts::COLUMN.merge("alignItems" => "flex-start"),
                                                  children: [two, el("div", { "y" => 40, "w" => 20 }, colors: filled)])

    assert_equal(%w[FIXED LEFT], compile(row).dig("children", 0).then do |text|
      [text.dig("sizing", "h"), text["align"]]
    end)
    assert_equal "HUG", compile(column).dig("children", 0, "sizing", "h")
  end

  # --- its side ---------------------------------------------------------------

  # Two lines in a column that centres them: they wrap in their box, which keeps their own side.
  def test_lines_that_wrap_keep_their_own_side
    said = words("Two lines", { "x" => 70, "h" => 35 }, lines: 2)
    two = el("p", { "x" => 70, "w" => 60, "h" => 40 }, style: { "lineHeight" => "20px" }, colors: ink, children: [said])
    box = el("div", { "x" => 90, "y" => 40, "w" => 20 }, colors: filled)
    column = el("div", { "w" => 200, "h" => 60 }, style: LayoutFacts::COLUMN.merge("alignItems" => "center"),
                                                  children: [two, box])

    assert_equal "LEFT", compile(column).dig("children", 0, "align")
  end

  # --- its cap ----------------------------------------------------------------

  # A centred line across a column wraps in its box: it gets no cap, though a layer follows it.
  def test_a_line_that_wraps_gets_no_cap
    centred = label("Title", {}, 19.5, colors: ink, style: { "textAlign" => "center" })
    column = el("div", { "w" => 200, "h" => 39.5 }, style: LayoutFacts::COLUMN,
                                                    children: [centred, el("div", { "y" => 19.5 }, colors: filled)])

    assert_equal [{ "h" => "FILL", "v" => "HUG", "wrap" => true }, nil],
                 compile(column).dig("children", 0).values_at("sizing", "maxHeight")
  end
end
