# frozen_string_literal: true

require "test_helper"
require_relative "compiler_facts"

# A child Chrome drew off its place in the flow leaves the flow, drawn where it
# is: a lone child moved by a translation (a switch's thumb), or a sticky one
# drawn over an earlier sibling.
class CompilerDisplacedTest < Minitest::Test
  include FigmaFixtures
  include CompilerFacts

  MOVE = { "translate" => "12px" }.freeze

  def absolute(kids)
    tree = compiler.variant(el("div", { "w" => 100, "h" => 60 }, children: kids))
    tree["children"].to_h { |node| [node["name"], node["absolute"] == true] }
  end

  def test_a_lone_child_moved_by_a_translation_leaves_the_flow
    assert_equal({ "i" => true }, absolute([el("i", style: MOVE)]))
    assert_equal({ "i" => true }, absolute([el("i", style: { "transform" => "matrix(1, 0, 0, 1, 12, 0)" })]))
  end

  # Beside a text or a layer already out of the flow it is still alone.
  def test_a_text_or_an_absolute_sibling_leaves_a_translated_child_alone
    assert_equal({ "text" => false, "i" => true }, absolute([words("Hi"), el("i", { "y" => 24 }, style: MOVE)]))
    assert_equal({ "i" => true, "b" => true },
                 absolute([el("i", style: MOVE), el("b", { "w" => 10 }, style: { "position" => "absolute" })]))
  end

  def test_a_translated_child_among_siblings_stays_in_the_flow
    assert_equal({ "a" => false, "i" => false }, absolute([el("a"), el("i", { "y" => 20 }, style: MOVE)]))
  end

  def test_no_move_or_half_a_pixel_is_no_translation
    assert_equal({ "i" => false }, absolute([el("i", style: { "transform" => "matrix(1, 0, 0, 1, 0, 0)" })]))
    assert_equal({ "i" => false }, absolute([el("i", style: { "translate" => "0.5px" })]))
  end

  # Only an earlier box in the flow is drawn over: not a text, not a layer out of the flow.
  def test_a_sticky_child_over_a_text_or_an_absolute_layer_stays_in_the_flow
    sticky = el("i", { "x" => 10, "w" => 50 }, style: { "position" => "sticky" })

    assert_equal({ "text" => false, "i" => false }, absolute([words("Hi", { "w" => 40 }), sticky]))
    assert_equal({ "b" => true, "i" => false },
                 absolute([el("b", { "w" => 50 }, style: { "position" => "absolute" }), sticky]))
  end
end
