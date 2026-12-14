# frozen_string_literal: true

require "test_helper"
require_relative "layout_facts"

# How a column places its layers after a margin's spacer (see real_layout_test): the spacer takes how far
# Chrome draws the layer after it from where it was measured, counted from where the layers before it left the
# column. Boxes 10 px tall; Chrome draws a box at 32.25 from 32 and one at 32.5 from 33.
class LayoutColumnTest < Minitest::Test
  include LayoutFacts

  INK = { "color" => "rgb(10, 10, 10)" }.freeze

  def box(top, height = 10)
    el("div", { "y" => top, "w" => 100, "h" => height }, colors: filled)
  end

  def line_at(top, **)
    label("Text", { "y" => top }, 19.5, colors: filled.transform_values { "rgba(0, 0, 0, 0)" }.merge(INK), **)
  end

  def column(height, *kids, style: COLUMN)
    compile(el("div", { "w" => 100, "h" => height }, style: style, children: kids))
  end

  def spacers(tree)
    tree["children"].select { it["name"] == "spacer" }.map { it["h"] }
  end

  # Gaps of 4 then 8.25, so 4 px apart and a spacer of the 0.25 over: four 10 px boxes, the third a quarter
  # down, that spacer under a column ending where it was measured.
  def quarter_down
    el("div", { "w" => 100, "h" => 44.25 }, children: [box(0), box(10), box(24.25), box(34.25)])
  end

  def test_a_spacer_takes_where_chrome_draws_the_layer_after_it
    assert_equal [4.0], spacers(compile(quarter_down))
  end

  # The column above leaves the layers after it a quarter up; the box after the next spacer is drawn half a
  # pixel down, so the spacer grows by three quarters.
  def test_a_spacer_counts_from_where_the_layers_before_it_left_the_column
    tree = column(90.5, quarter_down, box(48.25), box(66.5), box(80.5))

    assert_equal [1.0], spacers(tree)
  end

  # A text after that column is held from where it left it: its box stays its line rounded up, 20 px, and the
  # box after it lands where Chrome draws it.
  def test_a_text_after_a_column_that_moved_is_held_from_where_it_left_it
    tree = column(70, quarter_down, line_at(44.25), box(63.75))

    assert_equal [nil, nil], tree.dig("children", 1).values_at("maxHeight", "minHeight")
  end

  # A spacer that would go below nothing (gaps of 4 and 7.75 make one of 0.01, and the box after it is drawn a
  # quarter up) keeps its size.
  def test_a_spacer_never_shrinks_below_nothing
    tree = compile(el("div", { "w" => 100, "h" => 56.25 }, children: [box(0), box(14, 10.5), box(32.25), box(46.25)]))

    assert_equal [0.01], spacers(tree)
  end

  # The last layer is placed where Chrome draws it too when its box stays open: a text, its box closed by
  # the cap.
  def test_a_last_text_whose_box_stays_open_is_placed_after_its_spacer
    tree = column(52, box(0), box(14), line_at(32.5))

    assert_equal [1.0], spacers(tree)
    assert_in_delta 19.0, tree["children"].last["maxHeight"], 0.001
  end

  # The spacer of a first layer's top margin is the column's edge: it keeps its size, and the text is held.
  def test_a_first_layers_margin_keeps_its_size
    tree = column(37.75, line_at(8.25, style: { "marginTop" => "8.25px" }), box(27.75))

    assert_equal [8.25], spacers(tree)
    assert_in_delta 19.75, tree.dig("children", 1, "maxHeight"), 0.001
  end

  # An instance that hugs what it holds is held when a layer follows it; last in its column, it is not, so it
  # keeps its height wherever the layer after the column lands.
  def test_an_instance_last_in_its_column_is_not_held
    button = el("button", { "y" => 10, "w" => 80, "h" => 20.5 }, attrs: { "data-component" => "button" },
                                                                 children: [words("Go", { "y" => 12 })])
    inner = el("div", { "w" => 100, "h" => 30.5 }, style: COLUMN, children: [box(0), button])
    tree = column(50, inner, box(30.75))

    assert_equal [nil, nil], tree.dig("children", 0, "children", 1).values_at("maxHeight", "minHeight")
  end
end
