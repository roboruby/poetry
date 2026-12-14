# frozen_string_literal: true

require "test_helper"
require_relative "screen_facts"

# The root's look where the page restyles a component (ScreenCompiler's
# overrides): what the page draws in place of the main's fill, border,
# shadow and corners, and nothing where the main draws the same.
class ScreenLookTest < Minitest::Test
  include ScreenFacts

  def overrides(tree, element)
    found = instances(screen_compiler_of(library_entry("separator", tree)).screen(page(element))).first
    found["overrides"]
  end

  def rounded(pixels, declared = nil)
    corners = %w[TopLeft TopRight BottomRight BottomLeft].to_h { |corner| ["border#{corner}Radius", "#{pixels}px"] }
    sides = %w[top-left top-right bottom-right bottom-left]
    declared = declared ? sides.to_h { |side| ["border-#{side}-radius", declared] } : {}
    part("separator", [0, 0, 100, 10], style: corners, declared: declared)
  end

  def corners(value) = { "tl" => value, "tr" => value, "br" => value, "bl" => value }

  def test_a_plain_page_takes_away_the_mains_look
    tree = layer("FRAME", "separator", fills: [{ "r" => 1, "g" => 0, "b" => 0, "opacity" => 1 }],
                                       strokes: [{ "r" => 0, "g" => 0, "b" => 0, "opacity" => 1 }],
                                       strokeWeights: corners(1).transform_keys { |key| key[0] },
                                       effects: [{ "type" => "DROP_SHADOW" }], radius: corners(4))

    assert_equal({ "fills" => [], "strokes" => [], "strokeWeights" => { "t" => 0, "r" => 0, "b" => 0, "l" => 0 },
                   "effects" => [], "radius" => corners(0) }, overrides(tree, part("separator", [0, 0, 100, 1])))
  end

  def test_a_page_drawing_its_own_look_carries_it
    element = part("separator", [0, 0, 100, 10],
                   style: { "borderTopWidth" => "1px", "boxShadow" => "rgba(0, 0, 0, 0.1) 0px 1px 2px 0px" })
    element["colors"] = element["colors"].merge("backgroundColor" => "oklch(0.145 0 0)")
    found = overrides(layer("FRAME", "separator"), element)

    assert_equal [{ "r" => 0.039388, "g" => 0.039388, "b" => 0.039388, "opacity" => 1.0 }], found["fills"]
    assert_equal [{ "r" => 0.898161, "g" => 0.898161, "b" => 0.898161, "opacity" => 1.0 }], found["strokes"]
    assert_equal({ "t" => 1.0, "r" => 0.0, "b" => 0.0, "l" => 0.0 }, found["strokeWeights"])
    assert_equal([0.1], found["effects"].map { |effect| effect.dig("color", "a") })
  end

  # Corners the page rounds its own way, bound to the theme's radius where it declares it.
  def test_a_page_rounding_its_corners_carries_them
    assert_equal({ "radius" => corners(8.0) }, overrides(layer("FRAME", "separator"), rounded(8)))
    assert_equal({ "radius" => corners(10.0), "radiusVars" => corners("radius") },
                 overrides(layer("FRAME", "separator"), rounded(10, "var(--radius)")))
  end

  def test_a_page_drawing_the_mains_look_to_rounding_carries_none
    assert_nil overrides(layer("FRAME", "separator", radius: corners(8.004)), rounded(8))
  end
end
