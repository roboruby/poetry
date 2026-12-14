# frozen_string_literal: true

require "test_helper"
require_relative "layout_facts"

# How a row places what it holds (see real_layout_test): the layer that sets a hugging row's height ends it; a
# column centred in it whose end is a text is placed through its own height; any other layer that is not a text
# is placed where the row is; a text alone keeps its box. Lines of 19.5 px unless said; Chrome draws a box at
# 5.5 from 6.
class LayoutRowTest < Minitest::Test
  include LayoutFacts

  INK = { "color" => "rgb(10, 10, 10)" }.freeze
  WRAP = ROW.merge("flexWrap" => "wrap", "columnGap" => "12px", "rowGap" => "12px").freeze
  CENTRED = ROW.merge("alignItems" => "center").freeze
  FORTY = { "height" => "40px" }.freeze

  def box(top, height = 10, x: 0, w: 100, **)
    el("div", { "x" => x, "y" => top, "w" => w, "h" => height }, colors: filled, **)
  end

  def line_at(name, top, line = 19.5, x: 0)
    label(name, { "x" => x, "y" => top }, line, colors: filled.transform_values { "rgba(0, 0, 0, 0)" }.merge(INK))
  end

  def caps(tree, name)
    found = find(tree) { it["characters"] == name }
    found.slice("maxHeight", "minHeight")
  end

  def find(node, &)
    return node if yield(node)

    Array(node["children"]).each do |kid|
      found = find(kid, &)
      return found if found
    end
    nil
  end

  # A column at 5.5, 29 px tall: a box of 9.5, then a line that is its end.
  def ending_in_a_line(name, x: 0)
    el("div", { "x" => x, "y" => 5.5, "w" => 100, "h" => 29 }, style: COLUMN,
                                                               children: [box(5.5, 9.5, x: x), line_at(name, 15, x: x)])
  end

  def fixed_row(*kids, style: CENTRED, height: 40)
    compile(el("div", { "w" => 200, "h" => height }, style: style, declared: { "height" => "#{height}px" },
                                                     children: kids))
  end

  # A row that does not wrap is one line: a box set below a label does not hold it.
  def test_a_row_that_does_not_wrap_is_one_line
    below = box(19.75, x: 70, style: { "alignSelf" => "flex-end" })

    assert_equal({}, caps(fixed_row(line_at("Name", 0), below, style: ROW, height: 29.75), "Name"))
  end

  # A wrapping row hands on where its last line sits: a Meter's track at 31.5 is drawn at 32, so the label after
  # the Meter is held from half a pixel down to the box after it, drawn where it was measured.
  def test_a_wrapping_row_hands_on_where_its_last_line_sits
    meter = el("div", { "w" => 448, "h" => 39.5 }, style: WRAP, children: [line_at("Used", 0), box(31.5, 8, w: 448)])
    tree = compile(el("div", { "w" => 448, "h" => 69 }, style: COLUMN,
                                                        children: [meter, line_at("Note", 39.5), box(59)]))

    assert_in_delta 19.0, caps(tree, "Note")["maxHeight"], 0.001
  end

  # A column centred in a fixed row whose end is a text moves by half what its height does: its top drawn half a
  # pixel low, its line gives back a pixel. Two columns of one height are each placed so.
  def test_a_column_centred_in_a_fixed_row_is_placed_through_its_height
    assert_in_delta 18.5, caps(fixed_row(ending_in_a_line("Name")), "Name")["maxHeight"], 0.001

    both = fixed_row(ending_in_a_line("One"), ending_in_a_line("Two", x: 100))

    assert_equal([18.5, 18.5], %w[One Two].map { caps(both, it)["maxHeight"] })
  end

  # Not when the row packs from its start, nor when the column ends in a box: then its line is held to land that
  # box, where it was measured.
  def test_only_a_centred_column_ending_in_a_text_is_placed_through_its_height
    padded = ROW.merge("paddingTop" => "5.5px", "alignItems" => "flex-start")
    closed = el("div", { "y" => 5.5, "w" => 100, "h" => 29 }, style: COLUMN,
                                                              children: [line_at("Shut", 5.5), box(25, 9.5)])

    assert_equal({}, caps(fixed_row(ending_in_a_line("Name"), style: padded), "Name"))
    assert_in_delta 19.5, caps(fixed_row(closed), "Shut")["maxHeight"], 0.001
  end

  # A text centred in a fixed row, alone or as a row's tallest, is no column: it keeps its box.
  def test_a_centred_text_or_row_keeps_its_box
    inner = el("div", { "y" => 10.5, "w" => 100, "h" => 19 }, style: ROW, children: [line_at("Inner", 10.5, 19)])

    assert_equal({}, caps(fixed_row(line_at("Alone", 10.5, 19)), "Alone"))
    assert_equal({}, caps(fixed_row(inner), "Inner"))
  end

  # A row that hugs is centred on its tallest layer: two columns of one height set it together, and neither is
  # placed through its height. Nor is a layer beside the tallest: it keeps the box of its last text.
  def test_in_a_hugging_row_only_the_tallest_is_placed_through_its_height
    pair = el("div", { "y" => 10.5, "w" => 200, "h" => 29 }, style: CENTRED,
                                                             children: [shifted("One", 0), shifted("Two", 100)])
    tree = compile(el("div", { "w" => 200, "h" => 39.5 }, style: COLUMN.merge("paddingTop" => "10.5px"),
                                                          children: [pair]))
    beside = el("div", { "x" => 100, "w" => 100, "h" => 29.5 }, style: COLUMN,
                                                                children: [box(0, x: 100), line_at("Last", 10, x: 100)])
    tall = compile(el("div", { "w" => 200, "h" => 40 }, style: ROW, children: [box(0, 40), beside]))

    assert_equal([{}, {}], %w[One Two].map { caps(tree, it) })
    assert_equal({}, caps(tall, "Last"))
  end

  # A centred column whose end is a wrapping row: the row hands up no open text, and the column is left as it is.
  def test_a_centred_column_ending_in_a_wrapping_row_is_left_as_it_is
    tags = el("div", { "y" => 15, "w" => 100, "h" => 19.5 }, style: WRAP, children: [line_at("Tag", 15)])
    column = el("div", { "y" => 5.5, "w" => 100, "h" => 29 }, style: COLUMN, children: [box(5.5, 9.5), tags])

    assert_in_delta 19.5, caps(fixed_row(column), "Tag")["maxHeight"], 0.001
  end

  # A column in a fixed row is placed where the row is: its label held to land the box under it (19.75, drawn at
  # 20). A drawn card whose margin's spacer moves its label is closed against the row, not its own edge
  # (52.25, drawn at 52).
  def test_a_column_in_a_fixed_row_is_placed_where_the_row_is
    column = el("div", { "w" => 100, "h" => 29.75 }, style: COLUMN, children: [line_at("Label", 0), box(19.75)])
    card = el("div", { "w" => 100, "h" => 52.25 }, style: COLUMN.merge("paddingBottom" => "0.25px"), colors: filled,
                                                   children: [box(0), box(14), line_at("Card", 32.5)])
    carded = fixed_row(card, style: ROW.merge("alignItems" => "flex-start"), height: 60)

    assert_in_delta 19.75, caps(fixed_row(column, style: ROW), "Label")["maxHeight"], 0.001
    assert_in_delta 1.0, find(carded) { it["name"] == "spacer" }["h"], 0.001
    assert_in_delta 19.0, caps(carded, "Card")["maxHeight"], 0.001
  end

  # Texts tied for a wrapping row's height are not handed up: the box after the row does not hold them.
  def test_tied_texts_of_a_wrapping_row_are_not_handed_up
    tags = el("div", { "w" => 200, "h" => 19.5 }, style: WRAP, children: [line_at("One", 0), line_at("Two", 0, x: 72)])
    tree = compile(el("div", { "w" => 200, "h" => 29.75 }, style: COLUMN, children: [tags, box(19.75)]))

    assert_equal([19.5, 19.5], %w[One Two].map { caps(tree, it)["maxHeight"] })
  end

  # A hugging row is set by its tallest layer, a text by its line, not its glyphs (a 17 px box beside a 19.5 px
  # line), or by texts tied for its height (a 10 px box beside them): the row hands them up, and the box after
  # it holds them. A line a hundredth shorter than another, or a box a hundredth shorter than the line, ties
  # with no text: nothing is handed up.
  def test_a_hugging_row_is_set_by_its_tallest_text_or_texts_tied_for_it
    after = lambda do |*kids|
      row = el("div", { "w" => 200, "h" => 19.5 }, style: ROW.merge("alignItems" => "flex-start"), children: kids)
      compile(el("div", { "w" => 200, "h" => 29.75 }, style: COLUMN, children: [row, box(19.75)]))
    end
    glyphs = after.call(line_at("Line", 0), box(0, 17, x: 72))
    tied = after.call(line_at("One", 0), line_at("Two", 0, x: 60), box(0, 10, x: 130, w: 20))
    near = after.call(line_at("Even", 0), line_at("Less", 0, 19.49, x: 72))
    boxed = after.call(line_at("Boxed", 0), box(0, 19.49, x: 72))

    assert_in_delta 19.75, caps(glyphs, "Line")["maxHeight"], 0.001
    assert_equal([19.75, 19.75], %w[One Two].map { caps(tied, it)["maxHeight"] })
    held = [caps(near, "Even"), caps(near, "Less"), caps(boxed, "Boxed")]

    assert_equal([19.5, 19.49, 19.5], held.map { it["maxHeight"] })
  end

  private

  def shifted(name, x)
    kids = [box(10.5, 9.5, x: x), line_at(name, 20, x: x)]
    el("div", { "x" => x, "y" => 10.5, "w" => 100, "h" => 29 }, style: COLUMN, children: kids)
  end
end
