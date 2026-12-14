# frozen_string_literal: true

require "test_helper"
require_relative "compiler_facts"

# Where an absolute child sits in its parent becomes its constraints: the end
# it is nearer to, or centred, on each axis. One at the top left, or reaching
# outside its parent, is pinned to nothing.
class CompilerPinnedTest < Minitest::Test
  include FigmaFixtures
  include CompilerFacts

  # The parent: 100 by 60 at (20, 10), so a child 20 square has 80 and 40 to share around it.
  def pin(x, y, w = 20, h = 20)
    kid = el("span", { "x" => x, "y" => y, "w" => w, "h" => h }, style: { "position" => "absolute" })
    flowing = el("div", { "x" => 20, "y" => 10 })
    root = el("div", { "x" => 20, "y" => 10, "w" => 100, "h" => 60 }, children: [flowing, kid])
    compiler.variant(root)["children"].last["constraints"]
  end

  def test_each_axis_is_pinned_to_the_end_it_is_nearer
    assert_equal({ "h" => "MIN", "v" => "MAX" }, pin(50, 50))
    assert_equal({ "h" => "MAX", "v" => "MIN" }, pin(100, 15))
    assert_equal({ "h" => "MAX", "v" => "MAX" }, pin(100, 50))
  end

  def test_a_child_at_the_top_left_is_pinned_to_nothing
    assert_nil pin(25, 15)
  end

  def test_a_child_reaching_outside_its_parent_on_either_side_is_pinned_to_nothing
    assert_nil pin(10, 50)
    assert_nil pin(110, 50)
    assert_nil pin(100, 70)
  end

  def test_half_a_pixel_outside_is_still_inside
    assert_equal({ "h" => "MIN", "v" => "MAX" }, pin(19.5, 50))
    assert_equal({ "h" => "MAX", "v" => "MAX" }, pin(100.5, 50))
  end

  # Centred: off the start by more than half a pixel, and as far from either end, give or take a pixel.
  def test_a_child_as_far_from_both_ends_is_centred
    assert_equal({ "h" => "CENTER", "v" => "MAX" }, pin(60.5, 50))
    assert_equal({ "h" => "MIN", "v" => "MAX" }, pin(20.5, 50, 99))
  end

  def test_a_child_as_wide_as_its_parent_is_pinned_to_its_start
    assert_equal({ "h" => "MIN", "v" => "MAX" }, pin(20, 50, 100))
  end
end
