# frozen_string_literal: true

require "test_helper"
require_relative "layout_facts"

# Where a layer after a line is placed: where Chrome draws its first text, when its top is no box Chrome
# draws (that text found through what it holds, past blank runs and hidden layers), or by its top when it
# is an instance or a box; and which frames draw a box, so that a line ends on their edge.
class LayoutPlacedTest < Minitest::Test
  include LayoutFacts

  INK = { "color" => "rgb(10, 10, 10)" }.freeze

  def ink
    filled.transform_values { "rgba(0, 0, 0, 0)" }.merge(INK)
  end

  def body(y = 19.75, **extra)
    label("Body", { "y" => y }, 20, colors: ink, **extra)
  end

  def said(y, **extra)
    label("Sounds good", { "y" => y }, 19.5, colors: ink, **extra)
  end

  def holder(*kids, **extra)
    el("div", { "y" => 19.5, "w" => 200, "h" => 20.25 }, children: kids, **extra)
  end

  # The cap of a title over this layer: held to 19.75 to land a text drawn at 20 (measured at 19.75), or
  # left at its line when the layer is placed by its top at 19.5, drawn at 20.
  def title_over(layer)
    title = label("Title", { "y" => 0 }, 19.5, colors: ink)
    column = el("div", { "w" => 200, "h" => 60 }, style: LayoutFacts::COLUMN, children: [title, layer])
    compile(column).dig("children", 0)["maxHeight"]
  end

  # --- the first text -----------------------------------------------------

  def test_a_frame_is_placed_by_the_first_text_it_holds
    assert_in_delta 19.75, title_over(holder(body))
  end

  # Its top a text's box, not drawn: the text inside it, at 19.75, places it.
  def test_a_frame_whose_top_is_a_text_box_is_placed_by_the_text
    top = el("span", { "y" => 19.5, "w" => 60, "h" => 20 }, style: { "lineHeight" => "20px" }, colors: ink,
                                                            children: [words("Top", { "y" => 19.75 })])

    assert_in_delta 19.75, title_over(holder(top))
  end

  # A text of two lines has no line to carry: it is placed by where its first is drawn.
  def test_a_text_of_two_lines_is_placed_by_its_first
    two = el("p", { "y" => 19.5, "w" => 200, "h" => 40 }, style: { "lineHeight" => "20px" }, colors: ink,
                                                          children: [words("Two lines", { "y" => 19.75, "h" => 35 },
                                                                           lines: 2)])

    assert_in_delta 19.75, title_over(two)
  end

  # A paragraph of runs across its width, its box at 19.5: the text is no box, its first run places it.
  def test_a_paragraph_is_placed_by_its_first_run_not_its_box
    run = words("text", { "x" => 40, "y" => 19.75 })
    link = el("a", { "x" => 40, "y" => 19.75, "w" => 30, "h" => 15 }, style: { "display" => "inline" }, colors: ink,
                                                                      children: [run])
    rich = el("p", { "y" => 19.5, "w" => 200, "h" => 20 }, style: { "lineHeight" => "20px" }, colors: ink,
                                                           children: [words("Rich", { "y" => 19.75, "w" => 36 }), link])

    assert_in_delta 19.75, title_over(rich)
  end

  # A run of spaces only (kept under white-space: pre) draws no text.
  def test_blank_runs_are_passed_over
    blank = words("  ", { "y" => 19.5, "w" => 10 })

    assert_in_delta 19.75, title_over(holder(blank, body, style: { "whiteSpace" => "pre" }))
  end

  # A closed panel read open, or a layer kept in place but not drawn, shows no text.
  def test_hidden_layers_are_passed_over
    assert_in_delta 19.75, title_over(holder(body(19.5, hidden: true), body))
    assert_in_delta 19.75, title_over(holder(body(19.5, invisible: true), body))
  end

  # A frame with no text is placed by its top; so is an instance, whose box its main draws.
  def test_a_frame_without_text_or_an_instance_is_placed_by_its_top
    icon = el("svg", { "y" => 19.5, "w" => 16, "h" => 16 }, svg: facts.dig("cells", "icons|icon=plus", "svg"))
    button = el("button", { "y" => 19.5, "w" => 80, "h" => 36 }, attrs: { "data-component" => "button" },
                                                                 children: [words("Go", { "y" => 27.75 })])

    assert_nil title_over(holder(icon))
    assert_nil title_over(button)
  end

  # A layer before the text that holds none is passed over.
  def test_a_layer_without_text_before_the_first_is_passed_over
    icon = el("svg", { "y" => 19.5, "w" => 16, "h" => 16 }, svg: facts.dig("cells", "icons|icon=plus", "svg"))

    assert_in_delta 19.75, title_over(holder(icon, body))
  end

  # A component's content gathered into its Content slot, a frame the compiler made: placed by the first text of
  # what it shows, past a hidden layer and one with no text.
  def test_a_slot_the_compiler_made_is_placed_by_the_first_text_it_shows
    mark = { "data-figma-content" => "" }
    gone = label("Gone", { "y" => 19.5 }, 19.5, colors: ink, hidden: true, attrs: mark)
    icon = el("svg", { "y" => 19.5, "w" => 16, "h" => 16 }, svg: facts.dig("cells", "icons|icon=plus", "svg"))
    plain = el("div", { "y" => 19.5, "w" => 200, "h" => 16 }, attrs: mark, children: [icon])
    shown = label("Body", { "y" => 35.75 }, 19.5, colors: ink, attrs: mark)
    title = label("Title", { "y" => 0 }, 19.5, colors: ink)
    root = el("div", { "w" => 200, "h" => 60 }, style: LayoutFacts::COLUMN, children: [title, gone, plain, shown])
    tree = compiler.variant(root, roles: { "content:root" => { content: "Content" } })

    assert_equal(%w[span Content], tree["children"].map { |kid| kid["name"] })
    assert_in_delta 19.75, tree.dig("children", 0, "maxHeight")
    bare = el("div", { "w" => 200, "h" => 60 }, style: LayoutFacts::COLUMN, children: [title, plain])

    assert_nil compiler.variant(bare, roles: { "content:root" => { content: "Content" } }).dig("children", 0,
                                                                                               "maxHeight")
  end

  # A column centred in a row the line before it lands: placed by its first text, asked again for the row.
  def test_a_column_centred_in_a_row_is_placed_by_its_first_text
    name = label("Name", { "y" => 29.75 }, 19.5, colors: ink)
    column = el("div", { "y" => 29.5, "w" => 100, "h" => 20 }, style: LayoutFacts::COLUMN, children: [name])
    low = el("div", { "x" => 100, "y" => 29.5, "w" => 20, "h" => 30 }, colors: filled)
    tall = el("div", { "x" => 100, "y" => 19.5, "w" => 20, "h" => 40 },
              style: LayoutFacts::COLUMN.merge("justifyContent" => "flex-end"), declared: { "height" => "40px" },
              children: [low])
    row = el("div", { "y" => 19.5, "w" => 120, "h" => 40 }, style: LayoutFacts::ROW.merge("alignItems" => "center"),
                                                            children: [column, tall])
    title = label("Title", { "y" => 0 }, 19.5, colors: ink)
    tree = compile(el("div", { "w" => 200, "h" => 59.5 }, style: LayoutFacts::COLUMN, children: [title, row]))

    assert_in_delta 19.75, tree.dig("children", 0, "maxHeight")
    assert_in_delta 19.5, tree.dig("children", 1, "children", 0, "children", 0, "maxHeight")
  end

  # A drawn box 0.01 px under a column's top is not at its top: the column is placed by its text (at 10.25).
  def test_a_box_a_hundredth_under_the_top_is_not_the_top
    box = el("div", { "y" => 0.01, "w" => 100, "h" => 10 }, colors: filled)
    name = label("Name", { "y" => 10.25 }, 19.5, colors: ink)
    column = el("div", { "w" => 100, "h" => 29.75 }, style: LayoutFacts::COLUMN, children: [box, name])
    tall = el("div", { "x" => 100, "w" => 20, "h" => 40 }, colors: filled)
    row = el("div", { "w" => 120, "h" => 40 }, style: LayoutFacts::ROW.merge("alignItems" => "center"),
                                               children: [tall, column])

    assert_nil compile(row).dig("children", 1, "children", 1, "maxHeight")
  end

  # --- drawn boxes --------------------------------------------------------

  BORDER = %w[Top Right Bottom Left].to_h { |side| ["border#{side}Width", "1px"] }
                                    .merge(%w[Top Right Bottom Left].to_h { |side| ["border#{side}Style", "solid"] })

  # A Bubble's line ends on the bubble's edge (28.75, drawn at 29) when the bubble draws a box, and on the
  # panel's otherwise (see layout_settle_test).
  def bubble_line(style: {}, colors: ink, before: [])
    bubble = el("div", { "y" => 8, "w" => 200, "h" => 20.75 }, style: LayoutFacts::COLUMN.merge(style),
                                                               colors: colors, children: before + [said(10)])
    panel = el("div", { "w" => 200, "h" => 37 },
               style: LayoutFacts::COLUMN.merge("paddingTop" => "8px", "paddingBottom" => "8.25px"), colors: filled,
               children: [bubble])
    compile(panel).dig("children", 0, "children").last["maxHeight"]
  end

  def test_a_box_is_drawn_by_a_fill_or_a_visible_border
    red = %w[Top Right Bottom Left].to_h { |side| ["border#{side}Color", "rgb(255, 0, 0)"] }

    assert_in_delta 19.75, bubble_line(colors: filled)
    assert_in_delta 19.75, bubble_line(style: BORDER, colors: ink.merge(red))
    assert_in_delta 19.5, bubble_line(style: BORDER)
    assert_in_delta 19.5, bubble_line
  end

  # A background inset by the border is drawn by its own layer, laid behind the rest.
  def test_a_box_is_drawn_by_its_background_layer
    assert_in_delta 19.75,
                    bubble_line(style: BORDER.merge("backgroundClip" => "padding-box"), colors: filled.merge(INK))
  end

  # What it holds in its flow, a strip or a text laid over it, is no box of its own.
  def test_what_a_frame_holds_draws_no_box_of_its_own
    strip = el("div", { "y" => 8, "w" => 200, "h" => 2 }, colors: filled)
    over = said(8, style: { "position" => "absolute" })

    assert_in_delta 19.5, bubble_line(before: [strip])
    assert_in_delta 19.5, bubble_line(before: [over])
  end
end
