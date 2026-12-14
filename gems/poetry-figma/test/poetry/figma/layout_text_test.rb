# frozen_string_literal: true

require "test_helper"
require_relative "layout_facts"

# A text's own look: its line drawn under or through it (its own, or carried from the box around it), its fill,
# how it sizes, the width tabular figures keep, the side a hugging line takes, and the cap a fractional line
# gets only when the text does not wrap.
class LayoutTextTest < Minitest::Test
  include LayoutFacts

  CLEAR = "rgba(0, 0, 0, 0)"

  def ink
    filled.transform_values { CLEAR }.merge("color" => "rgb(10, 10, 10)")
  end

  UNDERLINED = { "textDecorationLine" => "underline", "textDecorationColor" => "rgb(10, 10, 10)" }.freeze

  # A span of some words on lines of 20 px, in this style.
  def span(style = {}, x: 0, lines: 1)
    run = words("Some words", { "x" => x, "h" => (20 * lines) - 5 }, lines: lines)
    el("span", { "x" => x, "w" => 60, "h" => 20 * lines }, style: { "lineHeight" => "20px" }.merge(style),
                                                           colors: ink, children: [run])
  end

  # An underlined span's text in this look, drawn in this color: its decoration and its line's look.
  def lined(look, color = "rgb(10, 10, 10)")
    label = el("span", { "w" => 60, "h" => 20 }, style: { "lineHeight" => "20px" }.merge(UNDERLINED).merge(look),
                                                 colors: ink.merge("color" => color),
                                                 children: [words("Link", { "h" => 15 })])
    compile(el("div", { "w" => 100, "h" => 20 }, children: [label]))["children"].first.slice("decoration", "underline")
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

  # A line's look, where it is not drawn as its text: a color of its own (one Chrome cannot compare, as a
  # display-p3 text's, counts as its own), an underline's offset (not a line-through's), a thickness. A line in
  # the text's color at auto offset and thickness has none.
  def test_a_lines_look_is_what_differs_from_its_text
    muted = { "textDecorationColor" => "rgb(120, 120, 120)" }
    gray = { "r" => 0.470588, "g" => 0.470588, "b" => 0.470588, "opacity" => 1.0 }
    looks = [lined(muted), lined(muted, "color(display-p3 1 0 0)")].map { it["underline"] }

    assert_equal [{ "color" => gray }] * 2, looks
    assert_equal({ "offset" => 4.0, "thickness" => 1.5 },
                 lined({ "textUnderlineOffset" => "4px", "textDecorationThickness" => "1.5px" })["underline"])
    assert_equal [{ "thickness" => 2.0 }, "STRIKETHROUGH"],
                 lined({ "textDecorationLine" => "line-through", "textUnderlineOffset" => "4px",
                         "textDecorationThickness" => "2px" }).values_at("underline", "decoration")
    refute lined({ "textUnderlineOffset" => "auto", "textDecorationThickness" => "auto" }).key?("underline")
  end

  # A link's underline is carried into the box that holds its text, but not into an inline block's content
  # or a box out of the flow; a box with no line of its own carries none.
  def test_a_line_is_carried_to_the_in_flow_content_of_its_box
    link = lambda do |*kids|
      el("a", { "w" => 100, "h" => 20 }, style: LayoutFacts::ROW.merge(UNDERLINED), colors: ink, children: kids)
    end
    lines = ->(root) { compile(root)["children"].map { it["decoration"] } }

    assert_equal ["UNDERLINE", nil], lines.call(link.call(span, span({ "position" => "absolute" })))
    assert_equal [nil], lines.call(link.call(span({ "display" => "inline-block" })))
    assert_equal [nil], lines.call(el("div", { "w" => 100, "h" => 20 }, style: LayoutFacts::ROW, children: [span]))
  end

  # --- its sizing -------------------------------------------------------------

  # A text in a grid cell fills it and wraps; two lines in a row keep Chrome's width.
  def test_a_text_fills_a_grid_cell_and_two_lines_in_a_row_keep_their_width
    grid = { "display" => "grid", "gridTemplateColumns" => "100px 100px", "gridTemplateRows" => "20px",
             "rowGap" => "0px", "columnGap" => "0px" }
    cells = compile(el("div", { "w" => 200, "h" => 20 }, style: grid, children: [span, span(x: 100)]))
    two = [span(lines: 2), el("div", { "x" => 60, "w" => 20 }, colors: filled)]
    row = el("div", { "w" => 200, "h" => 40 }, style: LayoutFacts::ROW.merge("alignItems" => "flex-start"),
                                               children: two)

    assert_equal([{ "h" => "FILL", "v" => "HUG", "wrap" => true }] * 2, cells["children"].map { it["sizing"] })
    assert_equal({ "h" => "FIXED", "v" => "HUG", "wrap" => true }, compile(row).dig("children", 0, "sizing"))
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

  # A hugging line alone in a column that hugs it has no room to centre in: it starts at the column's side.
  # Beside another layer, or alone in a column of its own width, it takes the side the column centres it on.
  def test_a_hugging_line_alone_in_a_hugging_column_keeps_to_its_start
    centred = LayoutFacts::COLUMN.merge("alignItems" => "center")
    hugging = lambda do |*kids|
      column = el("div", { "w" => 60, "h" => 40 }, style: centred, children: kids)
      compile(el("div", { "w" => 200, "h" => 40 }, style: LayoutFacts::ROW.merge("alignItems" => "flex-start"),
                                                   children: [column])).dig("children", 0, "children", 0, "align")
    end
    wide = el("div", { "w" => 200, "h" => 20 }, style: centred, declared: { "width" => "200px" },
                                                children: [span(x: 70)])

    assert_equal "LEFT", hugging.call(span)
    assert_equal "CENTER", hugging.call(span, el("div", { "x" => 20, "y" => 20, "w" => 20 }, colors: filled))
    assert_equal "CENTER", compile(wide).dig("children", 0, "align")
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
