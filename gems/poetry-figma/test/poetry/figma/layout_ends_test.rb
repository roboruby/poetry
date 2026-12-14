# frozen_string_literal: true

require "test_helper"
require_relative "layout_facts"

# The spacers and ends a column places its layers by (see layout_column_test): the spacer the compiler made just
# before a layer, past what is out of the flow or hidden; a last layer placed after its spacer only when its end
# stays open (a text, a row a text sets, texts tied for a row); and an end closed where its container is.
# Boxes 10 px tall; gaps of 4 then 8.5 make a spacer of 0.5, and a box at 32.5 is drawn from 33.
class LayoutEndsTest < Minitest::Test
  include LayoutFacts

  INK = { "color" => "rgb(10, 10, 10)" }.freeze
  BLOCK = { "display" => "block" }.freeze
  START = ROW.merge("alignItems" => "flex-start").freeze

  def box(top, height = 10, **)
    el("div", { "y" => top, "w" => 100, "h" => height }, colors: filled, **)
  end

  def line_at(name, top, line = 19.5, x: 0, **)
    label(name, { "x" => x, "y" => top }, line, colors: filled.transform_values { "rgba(0, 0, 0, 0)" }.merge(INK), **)
  end

  def column(height, *kids, style: COLUMN, top: 0)
    el("div", { "y" => top, "w" => 100, "h" => height }, style: style, children: kids)
  end

  def find(node, &)
    return node if yield(node)

    Array(node["children"]).each do |kid|
      found = find(kid, &)
      return found if found
    end
    nil
  end

  def spacer(tree)
    find(tree) { it["name"] == "spacer" }["h"]
  end

  def max_height(tree, name)
    find(tree) { it["characters"] == name }["maxHeight"]
  end

  # A layer out of the flow (a badge laid over the column) or hidden (an icon the capture filled in) between the
  # spacer and the box after it: the spacer is still the one before the box, and takes its half pixel.
  def test_a_spacer_is_found_past_layers_out_of_the_flow_or_hidden
    over = el("div", { "x" => 50, "y" => 20, "w" => 10, "h" => 10 }, style: { "position" => "absolute" },
                                                                     colors: filled)
    hidden = box(24, 0, hidden: true)
    stack = ->(layer, style) { compile(column(56.5, box(0), box(14), layer, box(32.5), box(46.5), style: style)) }

    assert_in_delta 1.0, spacer(stack.call(over, BLOCK.merge("position" => "relative"))), 0.001
    assert_in_delta 1.0, spacer(stack.call(hidden, BLOCK)), 0.001
  end

  # Only a spacer the compiler made takes the difference: an empty box of the page's own, or a box its author
  # named "spacer", keeps the size Chrome gave it.
  def test_only_a_spacer_the_compiler_made_takes_the_difference
    empty = el("div", { "y" => 10, "w" => 100, "h" => 4.25 })
    named = box(10, 4.25, attrs: { "data-slot" => "spacer" })
    sizes = [empty, named].map do |layer|
      tree = compile(column(34.25, box(0), layer, box(14.25), box(24.25), style: BLOCK))
      tree.dig("children", 1, "h")
    end

    assert_equal [4.25, 4.25], sizes
  end

  # A last layer whose end stays open (a row a text sets, texts tied for a row) is placed after its spacer:
  # the spacer takes its half pixel, and its text is closed against the column. A box, a column of fixed
  # height or a grid ends where it ends: the spacer keeps its size.
  def test_a_last_layer_is_placed_after_its_spacer_when_its_end_stays_open
    last = ->(layer) { compile(column(52, box(0), box(14), layer)) }
    lone = el("div", { "y" => 32.5, "w" => 100, "h" => 19.5 }, style: START, children: [line_at("Lone", 32.5)])
    tied = el("div", { "y" => 32.5, "w" => 200, "h" => 19.5 }, style: START,
                                                               children: [line_at("One", 32.5),
                                                                          line_at("Two", 32.5, x: 72)])
    fixed = el("div", { "y" => 32.5, "w" => 100, "h" => 19.5 }, style: COLUMN, declared: { "height" => "19.5px" },
                                                                children: [line_at("Fixed", 32.5)])
    tracks = { "display" => "grid", "gridTemplateColumns" => "100px 100px", "gridTemplateRows" => "19.5px" }
    grid = el("div", { "y" => 32.5, "w" => 200, "h" => 19.5 }, style: tracks, children: [line_at("Cell", 32.5)])

    assert_equal [1.0, 19.0], [spacer(last.call(lone)), max_height(last.call(lone), "Lone")]
    assert_equal [1.0, 19.0, 19.0], [spacer(last.call(tied))] + %w[One Two].map { max_height(last.call(tied), it) }
    assert_equal([0.5, 0.5, 0.5], [box(32.5), fixed, grid].map { spacer(last.call(it)) })
  end

  # A column whose last layer's first text is drawn a thousandth of a pixel below where it was measured moves
  # its label by that much: in a fixed row its end is closed against the row, the label held to its line.
  def test_an_end_moved_a_thousandth_is_closed
    inner = column(19.5, line_at("Moved", 31.999), top: 31.999)
    row = el("div", { "w" => 200, "h" => 60 }, style: START, declared: { "height" => "60px" },
                                               children: [column(51.499, box(0), box(14), inner)])

    assert_in_delta 19.5, max_height(compile(row), "Moved"), 0.001
  end

  # A column of fixed height closes its own end and hands up none: the box after it moves nothing.
  def test_a_column_of_fixed_height_closes_its_own_end
    fixed = el("div", { "w" => 100, "h" => 52 }, style: COLUMN, declared: { "height" => "52px" },
                                                 children: [box(0), box(14), line_at("Inside", 32.5)])

    assert_in_delta 19.0, max_height(compile(column(62, fixed, box(52))), "Inside"), 0.001
  end

  # An instance of fixed height keeps its own: it is not held to land the box after it.
  def test_an_instance_of_fixed_height_is_not_held
    button = el("button", { "w" => 80, "h" => 20.5 }, attrs: { "data-component" => "button" },
                                                      declared: { "height" => "20.5px" },
                                                      children: [words("Go", { "y" => 2 })])
    tree = compile(column(31.25, button, box(20.75)))

    assert_equal [nil, nil], tree.dig("children", 0).values_at("maxHeight", "minHeight")
  end

  # Where Chrome draws a layer is measured from the component's top, 100.25 down the page: the box under the
  # label is 19.75 below it, drawn from 20.
  def test_positions_are_measured_from_the_components_top
    tree = compile(column(29.75, line_at("Label", 100.25), box(120), top: 100.25))

    assert_in_delta 19.75, max_height(tree, "Label"), 0.001
  end

  # A text of tabular figures keeps Chrome's width, so its box is fixed: it is not held.
  def test_a_text_of_tabular_figures_is_not_held
    figures = line_at("1,024", 0, style: { "fontVariantNumeric" => "tabular-nums" })

    assert_in_delta 19.5, max_height(compile(column(29.75, figures, box(19.75))), "1,024"), 0.001
  end
end
