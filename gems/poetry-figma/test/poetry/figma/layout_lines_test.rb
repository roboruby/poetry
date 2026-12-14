# frozen_string_literal: true

require "test_helper"
require_relative "layout_facts"

# The lines of a wrapping row (see real_layout_test's Meter): a layer that starts at or below where the one
# before it ends, within a hundredth, starts a line. A line whose one-line texts are taller than the rest of it
# holds its tallest text as tall as lands the next line where Chrome draws it, and the next line is placed
# there. Lines of 19.5 px with 15 px glyphs unless said; 448 px boxes, each a line of its own.
class LayoutLinesTest < Minitest::Test
  include LayoutFacts

  INK = { "color" => "rgb(10, 10, 10)" }.freeze
  WRAP = ROW.merge("flexWrap" => "wrap", "columnGap" => "12px", "rowGap" => "12px").freeze

  def box(top, height = 10, x: 0, w: 448)
    el("div", { "x" => x, "y" => top, "w" => w, "h" => height }, colors: filled)
  end

  def line_at(name, top, line = 19.5, x: 0, **)
    label(name, { "x" => x, "y" => top }, line, colors: filled.transform_values { "rgba(0, 0, 0, 0)" }.merge(INK), **)
  end

  def wrapping(height, *kids, style: WRAP)
    el("div", { "w" => 448, "h" => height }, style: style, children: kids)
  end

  # The caps of the texts of a compiled tree, by name.
  def caps(tree, out = {})
    out[tree["characters"]] = tree.slice("maxHeight", "minHeight") if tree["type"] == "TEXT"
    Array(tree["children"]).each { caps(it, out) }
    out
  end

  def max_heights(root)
    caps(compile(root)).transform_values { it["maxHeight"] }
  end

  # Rows that touch: a box at 19.25 under a 19.25 px line starts a line, and so does one a hundredth higher.
  # The line is held as tall as lands the box where Chrome draws it (19, 19.01).
  def test_a_layer_where_the_one_before_it_ends_starts_a_line
    tight = WRAP.merge("rowGap" => "0px")
    at = ->(top) { wrapping(29.25, line_at("Name", 0, 19.25, glyphs: 19.25), box(top), style: tight) }

    assert_equal({ "Name" => 19.0 }, max_heights(at.call(19.25)))
    assert_equal({ "Name" => 19.01 }, max_heights(at.call(19.24)))
  end

  # A badge beside the text, shorter than its line and a box that hugs its own text, is not one of the line's
  # one-line texts: the label still sets the line.
  def test_a_shorter_layer_beside_the_text_leaves_it_the_line
    badge = el("div", { "x" => 72, "w" => 40, "h" => 16 }, style: ROW, colors: filled,
                                                           children: [words("New", { "x" => 72, "h" => 16 })])
    row = wrapping(41.75, line_at("Name", 0), badge, box(31.75), style: WRAP.merge("alignItems" => "flex-start"))

    assert_in_delta 19.75, max_heights(row)["Name"], 0.001
  end

  # The tallest line is held; a shorter one keeps its box, and so does one a hundredth shorter.
  def test_only_the_tallest_text_of_a_line_is_held
    assert_equal({ "Short" => 19.5, "Tall" => 23.75 },
                 max_heights(wrapping(46.25, line_at("Short", 0), line_at("Tall", 0, 24, x: 72), box(36.25))))
    assert_equal({ "Near" => 19.49, "Tall" => 19.75 },
                 max_heights(wrapping(41.75, line_at("Near", 0, 19.49), line_at("Tall", 0, x: 72), box(31.75))))
  end

  # A box as tall as the line (or a hundredth shorter) sets it as much as the text does: nothing is held. A
  # text's glyphs as tall as its line are no layer beside it.
  def test_a_line_as_tall_as_another_layer_is_not_held
    beside = ->(height) { wrapping(41.75, line_at("Name", 0), box(0, height, x: 72, w: 100), box(31.75)) }

    assert_equal({ "Name" => 19.5 }, max_heights(beside.call(19.5)))
    assert_equal({ "Name" => 19.5 }, max_heights(beside.call(19.49)))
    assert_equal({ "Name" => 19.75 }, max_heights(wrapping(41.75, line_at("Name", 0, glyphs: 19.5), box(31.75))))
  end

  # What the row hands on, seen in the label after it, held from there to the box after it (drawn where it was
  # measured): a line of no text hands on where the row was placed; a line held to land the next hands on
  # where Chrome draws that line (a quarter up).
  def test_the_row_hands_on_where_its_last_line_was_placed
    after = lambda do |row|
      el("div", { "w" => 448, "h" => 71.75 }, style: COLUMN, children: [row, line_at("After", 42.25), box(61.75)])
    end
    boxes = wrapping(42.25, box(0, 20), box(32.25))
    held = wrapping(42.25, line_at("Name", 0), box(32.25))

    assert_equal({ "After" => 19.75 }, max_heights(after.call(boxes)))
    assert_equal({ "Name" => 19.25, "After" => nil }, max_heights(after.call(held)))
  end
end
