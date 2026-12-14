# frozen_string_literal: true

require "test_helper"
require_relative "layout_facts"

# Where an underline drawn as a layer of its own starts (see real_layout_test): where Figma's auto layout sets
# its text, which a layer hidden in Figma does not push. In a row packed from its start, the hidden layers
# before it; centred in a fixed row, half what they take before it less after it; packed to the end of a fixed
# row, what they take after it. In a column, or a frame with no layout, where Chrome drew it. Only the texts
# bound to one property in a frame of the set's own are weighed, and the line is drawn in its own color and
# thickness, or a pixel in its text's.
class LayoutUnderlineTest < Minitest::Test
  include LayoutFacts

  INK = { "r" => 0.1, "g" => 0.1, "b" => 0.1, "opacity" => 1.0 }.freeze

  # A label bound to Label (or another property, or none), underlined as said.
  def label(drawn, property: "Label", underline: nil)
    { "type" => "TEXT", "name" => "label", "x" => 45, "y" => 12, "w" => 108, "h" => 15, "property" => property,
      "decoration" => drawn, "underline" => underline, "fills" => [INK.dup] }.compact
  end

  def frame(*kids, type: "FRAME", property: nil)
    { "type" => type, "sizing" => { "h" => "FIXED", "v" => "FIXED" }, "children" => kids,
      "property" => property }.compact
  end

  # The variants' trees once the set's underlines are settled.
  def settled(*trees)
    variants = trees.map { |tree| { "props" => {}, "tree" => tree } }
    compiler.underline_layers(variants).map { |variant| variant["tree"] }
  end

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

  # Texts bound to no property, a frame that carries one (a slot), and an instance's own texts (its main's
  # set decides theirs) are not weighed: each keeps its underline.
  def test_only_texts_bound_to_a_property_in_the_sets_own_frames_are_weighed
    unbound = settled(frame(label("UNDERLINE", property: nil), label(nil, property: nil)),
                      frame(label(nil, property: nil)))
    slot = settled(frame(frame(property: "Label"), label("UNDERLINE")))
    instance = settled(frame(frame(label("UNDERLINE"), type: "INSTANCE")), frame(label(nil)))

    assert_equal(["UNDERLINE"] * 3, [unbound.first.dig("children", 0), slot.first.dig("children", 1),
                                     instance.first.dig("children", 0, "children", 0)].map { it["decoration"] })
    assert_equal([2, 2, 1], [unbound, slot, instance].map { it.first["children"].length })
  end

  # A variant that is a bound text and nothing else has no frame to draw a line in: it keeps its own.
  def test_a_text_that_is_the_whole_variant_keeps_its_underline
    alone = settled(label("UNDERLINE"), label(nil))

    assert_equal(["UNDERLINE", nil], alone.map { it["decoration"] })
  end

  # The line in its own color and thickness, set its offset below the text's top (the text has no style here,
  # so no ascent); else a pixel in a copy of the text's fill, a pixel below; never clipping.
  def test_the_line_is_drawn_in_its_own_look_or_its_texts
    look = { "thickness" => 2.0, "offset" => 3.0, "color" => { "r" => 0.5, "g" => 0.5, "b" => 0.5, "opacity" => 1.0 } }
    own = settled(frame(label("UNDERLINE", underline: look)), frame(label(nil))).first["children"]
    plain = settled(frame(label("UNDERLINE")), frame(label(nil))).first["children"]

    assert_equal([[15.0, 2.0, [look["color"]], false], [13.0, 1, [INK], false]],
                 [own.last, plain.last].map { it.values_at("y", "h", "fills", "clips") })
    refute_same plain.first.dig("fills", 0), plain.last.dig("fills", 0)
  end
end
