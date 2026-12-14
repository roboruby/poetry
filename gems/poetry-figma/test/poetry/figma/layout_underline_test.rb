# frozen_string_literal: true

require "test_helper"
require_relative "layout_facts"

# Where an underline drawn as a layer of its own starts (see real_layout_test): where Figma's auto layout sets
# its text, which a layer hidden in Figma does not push. In a row packed from its start, the hidden layers
# before it; centred in a fixed row, half what they take before it less after it; packed to the end of a fixed
# row, what they take after it. In a column, or a frame with no layout, where Chrome drew it.
class LayoutUnderlineTest < Minitest::Test
  include LayoutFacts

  def hidden(w, **extra)
    { "type" => "FRAME", "name" => "icon", "x" => 0, "w" => w, "visible" => false }.merge(extra)
  end

  # The x of the line under a label at 45 between these layers, in a frame of this sizing and layout.
  def line_x(before, after = [], width: "FIXED", primary: "MIN", mode: "HORIZONTAL", layout: true)
    variants = [nil, "UNDERLINE"].map do |drawn|
      label = { "type" => "TEXT", "name" => "label", "x" => 45, "y" => 12, "w" => 108, "h" => 15,
                "property" => "Label", "decoration" => drawn }.compact
      frame = { "type" => "FRAME", "sizing" => { "h" => width, "v" => "FIXED" },
                "children" => before + [label] + after }
      frame["layout"] = { "mode" => mode, "primary" => primary, "gap" => { "value" => 6 } } if layout
      { "props" => {}, "tree" => frame }
    end
    compiler.underline_layers(variants)
    variants.last.dig("tree", "children").last["x"]
  end

  def test_in_a_row_from_its_start_the_hidden_layers_before_the_text_move_it
    shown = { "type" => "FRAME", "name" => "dot", "x" => 0, "w" => 10 }

    assert_in_delta 25, line_x([hidden(14), shown], [hidden(30)])
    assert_in_delta 25, line_x([hidden(14), hidden(30, "absolute" => true)])
  end

  def test_centred_in_a_fixed_row_it_moves_by_half_the_difference
    assert_in_delta 53, line_x([hidden(14)], [hidden(30)], primary: "CENTER")
  end

  def test_at_the_end_of_a_fixed_row_the_hidden_layers_after_it_move_it
    assert_in_delta 81, line_x([hidden(14)], [hidden(30)], primary: "MAX")
  end

  # A row that hugs has no room to centre or pack in: from its start.
  def test_in_a_row_that_hugs_only_the_layers_before_it_move_it
    assert_in_delta 25, line_x([hidden(14)], [hidden(30)], width: "HUG", primary: "CENTER")
    assert_in_delta 25, line_x([hidden(14)], [hidden(30)], width: "HUG", primary: "MAX")
  end

  def test_in_a_column_or_a_frame_with_no_layout_it_stays_where_chrome_drew_it
    assert_in_delta 45, line_x([hidden(14)], mode: "VERTICAL")
    assert_in_delta 45, line_x([hidden(14)], layout: false)
  end
end
