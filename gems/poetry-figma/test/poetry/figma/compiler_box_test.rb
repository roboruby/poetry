# frozen_string_literal: true

require "test_helper"
require_relative "compiler_facts"

# The frame every element draws: its size bound to the spacing it was declared
# in, its look (shadow, opacity, clipping), and a sticky child drawn over an
# earlier sibling taken out of the flow where Chrome drew it.
class CompilerBoxTest < Minitest::Test
  include FigmaFixtures
  include CompilerFacts

  RING = "rgb(0, 0, 0) 0px 0px 0px 3px"

  def compile(root)
    @compiler = compiler
    @compiler.variant(root)
  end

  def test_a_size_declared_in_spacing_steps_is_bound_to_the_spacing_variable
    root = el("div", { "w" => 40, "h" => 40 }, declared: { "width" => "calc(var(--spacing) * 10)",
                                                           "height" => "calc(var(--spacing) * 10)" })

    assert_equal({ "w" => "spacing/10", "h" => "spacing/10" }, compile(root)["vars"])
  end

  def test_a_background_image_is_named_in_a_warning
    compile(el("div", style: { "backgroundImage" => "linear-gradient(red, blue)" }))

    assert_equal ["div: a background image is not translated (linear-gradient(red, blue))"], @compiler.warnings
    compile(el("div"))

    assert_empty @compiler.warnings
  end

  def test_a_plain_box_has_no_effects_and_no_opacity_and_does_not_clip
    tree = compile(el("div"))

    refute tree.key?("effects")
    refute tree.key?("opacity")
    refute tree["clips"]
  end

  def test_a_translucent_box_keeps_its_opacity
    assert_in_delta 0.5, compile(el("div", style: { "opacity" => "0.5" }))["opacity"]
  end

  def test_a_box_that_hides_or_scrolls_its_overflow_on_either_axis_clips
    assert compile(el("div", style: { "overflowX" => "hidden" }))["clips"]
    assert compile(el("div", style: { "overflowY" => "auto" }))["clips"]
  end

  # Figma draws a spread only on a frame that clips and has a fill.
  def test_a_focus_ring_clips_its_box_and_gives_it_a_fill_only_if_it_has_none
    bare = compile(el("div", style: { "boxShadow" => RING }))
    filled = compile(el("div", style: { "boxShadow" => RING }, colors: { "backgroundColor" => "rgb(255, 0, 0)" }))

    assert bare["clips"]
    assert_equal [{ "r" => 1.0, "g" => 1.0, "b" => 1.0, "opacity" => 0.01 }], bare["fills"]
    assert_equal [{ "r" => 1.0, "g" => 0.0, "b" => 0.0, "opacity" => 1.0 }], filled["fills"]
  end

  # A sticky child at (x, y), 100 by 20, after a box at the origin of the same size.
  def displaced?(x, y)
    sticky = el("aside", { "x" => x, "y" => y }, style: { "position" => "sticky" })
    tree = compile(el("div", { "w" => 400, "h" => 200 }, children: [el("div"), sticky]))
    tree["children"].find { |node| node["name"] == "aside" }["absolute"] == true
  end

  def test_a_sticky_child_drawn_over_an_earlier_sibling_is_out_of_the_flow
    assert displaced?(50, 0)
    assert displaced?(-50, 10)
  end

  def test_a_sticky_child_overlapping_by_a_pixel_or_less_stays_in_the_flow
    refute displaced?(99, 0)
    refute displaced?(-99, 0)
    refute displaced?(0, 19)
    refute displaced?(0, -19)
  end

  def test_a_sticky_child_beside_or_below_an_earlier_sibling_stays_in_the_flow
    refute displaced?(200, 0)
    refute displaced?(50, 100)
  end
end
