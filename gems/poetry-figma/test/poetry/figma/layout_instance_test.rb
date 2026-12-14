# frozen_string_literal: true

require "test_helper"
require_relative "layout_facts"

# Whether a Poetry component inside another becomes an instance of its main: only where it renders as its
# main does, at its height (within 2 px) and in its background and border, its variant read off its root.
class LayoutInstanceTest < Minitest::Test
  include LayoutFacts

  CLEAR = "rgba(0, 0, 0, 0)"
  SIZES = { "variant=default, size=sm" => [80.0, 32.0, [CLEAR, CLEAR]],
            "variant=outline, size=default" => [90.0, 40.0] }.freeze

  def button(height, variant: "default", size: "sm", colors: nil)
    attrs = { "data-component" => "button", "data-variant" => variant, "data-size" => size }
    el("button", { "w" => 80, "h" => height }, attrs: attrs, **(colors ? { colors: colors } : {}))
  end

  # What the button became in a card, and the warnings the compile gave.
  def placed(button, sizes: SIZES, components: { "poetry/ui/button" => %w[variant size] })
    built = compiler_with(components: components, component_sizes: { "poetry/ui/button" => sizes })
    node = built.variant(el("div", { "w" => 200, "h" => 60 }, children: [button]))["children"].first
    [node["type"], built.warnings.grep(/renders unlike/).length]
  end

  def test_a_component_at_its_mains_height_and_look_is_an_instance
    assert_equal ["INSTANCE", 0], placed(button(32))
    # Within 2 px of it, rounding apart.
    assert_equal ["INSTANCE", 0], placed(button(34))
  end

  def test_a_component_taller_than_its_main_stays_as_layers_and_says_so
    assert_equal ["FRAME", 1], placed(button(35))
  end

  def test_a_component_in_another_background_or_border_stays_as_layers
    assert_equal ["FRAME", 1], placed(button(32, colors: filled))
    border = el("i", {})["colors"].merge("borderTopColor" => "rgb(255, 0, 0)")

    assert_equal ["FRAME", 1], placed(button(32, colors: border))
  end

  # The variant is read off the root's data attributes: an outline button is measured against the outline
  # main (40 px, and no look to match), not the first one listed.
  def test_a_component_is_measured_against_its_own_variant
    assert_equal ["INSTANCE", 0], placed(button(40, variant: "outline", size: "default", colors: filled))
    assert_equal ["FRAME", 1], placed(button(32, variant: "outline", size: "default"))
  end

  # A variant the sizes do not list is measured against the first one listed.
  def test_a_variant_the_sizes_lack_is_measured_against_the_first
    assert_equal ["INSTANCE", 0], placed(button(32, variant: "ghost"))
    assert_equal ["FRAME", 1], placed(button(40, variant: "ghost"))
  end

  # No sizes for the component, or none for any variant: nothing to measure it against, an instance.
  def test_a_component_with_nothing_to_measure_against_is_an_instance
    assert_equal ["INSTANCE", 0], placed(button(60), sizes: {})
    built = compiler_with(components: { "poetry/ui/button" => %w[variant size] }, component_sizes: {})

    assert_equal "INSTANCE", built.variant(el("div", { "w" => 200, "h" => 60 }, children: [button(60)]))
                                  .dig("children", 0, "type")
  end

  # Components named without their axes: each has one size, "default".
  def test_a_component_without_axes_is_measured_against_its_default
    sizes = { "other" => [80.0, 50.0], "default" => [80.0, 32.0] }
    components = %w[poetry/ui/button]

    assert_equal ["INSTANCE", 0], placed(button(32), sizes: sizes, components: components)
    assert_equal ["FRAME", 1], placed(button(50), sizes: sizes, components: components)
  end
end
