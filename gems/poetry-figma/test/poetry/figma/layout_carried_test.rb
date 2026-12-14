# frozen_string_literal: true

require "test_helper"
require_relative "layout_facts"

# Where a column lands the layer after an open text box: at the line Chrome draws for a text, or for the one
# text a row that hugs it carries (every other layer of the row shorter than its line), else at the layer's
# own top. A title 19.5 px tall over a row whose name is measured at 21.25 and drawn at 21: held a quarter
# pixel short (19.25), it lands the name there; landing the row's top (19.5, drawn at 20), it keeps Figma's
# 20 px box and is not held.
class LayoutCarriedTest < Minitest::Test
  include LayoutFacts

  def name_at(y, line: 16, glyphs: 15, **)
    label("Name", { "y" => y }, line, glyphs: glyphs, **)
  end

  # The title's cap over a row of these layers, a box after the row.
  def title_over(kids, style: LayoutFacts::ROW.merge("alignItems" => "center"), declared: {})
    title = label("Title", {}, 19.5)
    holder = el("div", { "y" => 19.5, "w" => 200, "h" => 20 }, style: style, declared: declared, children: kids)
    after = el("div", { "y" => 39.5, "w" => 200, "h" => 20 }, colors: filled)
    column = el("div", { "w" => 200, "h" => 59.5 }, style: LayoutFacts::COLUMN, children: [title, holder, after])
    compile(column).dig("children", 0, "maxHeight")
  end

  def small_box(height)
    el("div", { "x" => 100, "y" => 21, "w" => 16, "h" => height }, colors: filled)
  end

  def test_a_row_carrying_one_text_lands_at_that_texts_line
    assert_in_delta 19.25, title_over([name_at(21.25)])
    assert_in_delta 19.25, title_over([name_at(21.25), small_box(10)])
    # Its glyphs as tall as its line: the row is still the text's.
    assert_in_delta 19.25, title_over([name_at(21.25, glyphs: 16)])
  end

  def test_a_row_with_a_box_as_tall_as_its_line_lands_at_its_top
    assert_nil title_over([name_at(21.25), small_box(24)])
    assert_nil title_over([name_at(21.25), small_box(16)])
    assert_nil title_over([name_at(21.25), small_box(15.99)])
  end

  def test_a_row_of_fixed_height_lands_at_its_top
    assert_nil title_over([name_at(21.25)], declared: { "height" => "20px" })
  end

  # What a row holds out of its flow, hidden or laid over it, is not a text it carries.
  def test_a_row_carries_its_one_text_in_the_flow
    hidden = label("Hint", { "x" => 70, "y" => 21.25 }, 16, invisible: true)
    over = label("Badge", { "x" => 140, "y" => 21.25 }, 16, style: { "position" => "absolute" })

    assert_in_delta 19.25, title_over([hidden, name_at(21.25)])
    assert_in_delta 19.25, title_over([over, name_at(21.25)])
  end

  # Two texts, or one with no line of its own to hold (line-height: normal), are not carried.
  def test_a_row_of_two_texts_or_of_one_without_a_line_lands_at_its_top
    assert_nil title_over([name_at(21.25), label("Time", { "x" => 100, "y" => 21.25 }, 16)])
    loose = el("span", { "y" => 21.25, "w" => 60, "h" => 15 }, style: { "lineHeight" => "normal" },
                                                               children: [words("Name", { "y" => 21.25 })])

    assert_nil title_over([loose])
  end

  # A column is no row: it carries no text, and lands at its top.
  def test_a_column_after_the_text_lands_at_its_top
    assert_nil title_over([name_at(21.25)], style: LayoutFacts::COLUMN)
  end

  # Bare runs of a column (a Sheet's body): each lands at its own line, not the column's first. One of
  # two lines is no box to hold, and the run before it lands at the column's first line.
  def test_a_bare_run_lands_at_its_own_line
    column = lambda do |second|
      runs = [words("First", {}), second]
      compile(el("div", { "w" => 200, "h" => 39 }, style: LayoutFacts::COLUMN.merge("lineHeight" => "19.5px"),
                                                   children: runs))["children"]
    end

    assert_nil column.call(words("Second", { "y" => 19.5 })).dig(0, "maxHeight")
    assert_in_delta 19.5, column.call(words("Second", { "y" => 19.5, "h" => 34 }, lines: 2)).dig(0, "maxHeight")
  end
end
