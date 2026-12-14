# frozen_string_literal: true

require "test_helper"
require_relative "compiler_facts"

# A background clipped to the padding box stops at the border in Chrome: it is
# drawn by a layer inset by the border, under the box's children, its corners
# the border's inner ones; the box keeps a fill only for a focus ring.
class CompilerBackgroundTest < Minitest::Test
  include FigmaFixtures
  include CompilerFacts

  RED = { "backgroundColor" => "rgb(255, 0, 0)" }.freeze
  CORNERS = %w[TopLeft TopRight BottomRight BottomLeft].to_h { |corner| ["border#{corner}Radius", "8px"] }.freeze
  NONE = %w[Top Right Bottom Left].to_h { |side| ["border#{side}Width", "0px"] }.freeze
  CLIPPED = { "backgroundClip" => "padding-box" }.freeze
  PRIMARY = "color-mix(in oklab, var(--primary) 1%, transparent)"

  def button(style = {}, colors: RED, declared: {})
    el("button", { "w" => 100, "h" => 40 }, style: bordered("2px").merge(CLIPPED, style),
                                            colors: colors, declared: declared,
                                            children: [words("Go", { "x" => 30, "y" => 8 })])
  end

  def test_a_padding_box_background_is_a_layer_inside_the_border_under_the_children
    tree = compiler.variant(button(CORNERS))
    back = tree["children"].first

    assert_empty tree["fills"]
    assert_equal %w[background text], names(tree)
    assert_equal [2.0, 2.0, 96.0, 36.0, false, true], back.values_at("x", "y", "w", "h", "clips", "absolute")
    assert_equal [{ "r" => 1.0, "g" => 0.0, "b" => 0.0, "opacity" => 1.0 }], back["fills"]
    assert_equal({ "tl" => 6.0, "tr" => 6.0, "br" => 6.0, "bl" => 6.0 }, back["radius"])
  end

  # A corner's inner radius is short of its outer one by the wider of the two borders that meet there.
  def test_each_corner_gives_way_to_the_wider_of_its_borders
    back = compiler.variant(button(CORNERS.merge("borderLeftWidth" => "4px")))["children"].first

    assert_equal({ "tl" => 4.0, "tr" => 6.0, "br" => 6.0, "bl" => 4.0 }, back["radius"])
  end

  def test_a_square_box_draws_a_square_background
    refute compiler.variant(button)["children"].first.key?("radius")
  end

  def test_a_border_on_one_side_insets_the_background_on_that_side
    tree = compiler.variant(button(NONE.merge("borderBottomWidth" => "2px")))

    assert_equal [0.0, 0.0, 100.0, 38.0], tree["children"].first.values_at("x", "y", "w", "h")
  end

  def test_a_box_with_no_border_keeps_its_own_fill
    tree = compiler.variant(button(NONE))

    assert_equal %w[text], names(tree)
    assert_equal [{ "r" => 1.0, "g" => 0.0, "b" => 0.0, "opacity" => 1.0 }], tree["fills"]
  end

  def test_a_focus_ring_keeps_a_one_percent_fill_on_the_box_and_a_plain_shadow_none
    ring = compiler.variant(button({ "boxShadow" => "rgb(0, 0, 0) 0px 0px 0px 3px" }))
    shadow = compiler.variant(button({ "boxShadow" => "rgb(0, 0, 0) 0px 1px 2px 0px" }))

    assert_equal [{ "r" => 1.0, "g" => 1.0, "b" => 1.0, "opacity" => 0.01 }], ring["fills"]
    assert_equal %w[background text], names(ring)
    assert_empty shadow["fills"]
  end

  # The 1% fill a focus ring needs is no background; a token at 1% is one.
  def test_a_one_percent_fill_is_a_background_only_when_it_is_a_token
    unbound = compiler.variant(button(colors: { "backgroundColor" => "rgba(255, 0, 0, 0.01)" }))
    bound = compiler.variant(button(colors: { "backgroundColor" => "rgba(23, 23, 23, 0.01)" },
                                    declared: { "background-color" => PRIMARY }))

    assert_equal %w[text], names(unbound)
    assert_equal ["primary", 0.01], bound["children"].first["fills"].first.values_at("var", "opacity")
  end
end
