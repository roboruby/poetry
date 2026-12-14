# frozen_string_literal: true

require "test_helper"
require_relative "compiler_facts"

# Children that fill or grow in a parent that hugs them: Figma would collapse
# them, so they keep what Chrome gave them.
class CompilerFillingTest < Minitest::Test
  include FigmaFixtures
  include CompilerFacts

  GROW = { "flexGrow" => "1" }.freeze

  def sizes(root)
    compiler.variant(root)["children"].to_h { |node| [node["name"], node.dig("sizing", "h")] }
  end

  def hugging_row(kids)
    flex({ "w" => 100, "h" => 20 }, kids, style: { "display" => "inline-flex" })
  end

  # In a row that hugs them, CSS ignores growth when every item grows; with one of definite size it shares.
  def test_items_that_all_grow_in_a_hugging_row_hug_and_one_beside_a_fixed_item_fills
    both = hugging_row([el("a", { "w" => 50 }, style: GROW), el("b", { "x" => 50, "w" => 50 }, style: GROW)])
    one = hugging_row([el("a", { "w" => 50 }, style: GROW), el("b", { "x" => 50, "w" => 50 })])

    assert_equal({ "a" => "HUG", "b" => "HUG" }, sizes(both))
    assert_equal({ "a" => "FILL", "b" => "HUG" }, sizes(one))
  end

  def test_a_text_or_a_layer_out_of_the_flow_is_not_an_item_that_fails_to_grow
    text = hugging_row([words("Hi", { "w" => 20 }), el("a", { "x" => 20, "w" => 40 }, style: GROW),
                        el("b", { "x" => 60, "w" => 40 }, style: GROW)])
    floating = hugging_row([el("a", { "w" => 50 }, style: GROW), el("b", { "x" => 50, "w" => 50 }, style: GROW),
                            el("i", { "w" => 10 }, style: { "position" => "absolute" })])

    assert_equal({ "text" => "HUG", "a" => "HUG", "b" => "HUG" }, sizes(text))
    assert_equal({ "a" => "HUG", "b" => "HUG", "i" => "HUG" }, sizes(floating))
  end

  # With no item in the flow nothing grows for all of them: a growing absolute layer keeps its width.
  def test_a_growing_layer_out_of_the_flow_alone_keeps_its_width
    floating = el("i", { "w" => 10 }, style: GROW.merge("position" => "absolute"))

    assert_equal({ "i" => "FIXED" }, sizes(hugging_row([floating])))
  end

  def hugging_block(*extra)
    el("div", { "w" => 100, "h" => 60 }, style: { "display" => "inline-block" },
                                         children: [el("a"), el("b", { "y" => 20 }), *extra])
  end

  def test_children_filling_a_box_that_hugs_them_keep_their_width
    assert_equal({ "a" => "FIXED", "b" => "FIXED" }, sizes(hugging_block))
  end

  def test_a_layer_out_of_the_flow_or_hidden_does_not_keep_the_others_filling
    floating = el("i", { "w" => 10 }, style: { "position" => "absolute" })
    hidden = el("i", { "w" => 10 }, hidden: true, declared: { "width" => "10px" })

    assert_equal({ "a" => "FIXED", "b" => "FIXED", "i" => "FIXED" }, sizes(hugging_block(floating)))
    assert_equal({ "a" => "FIXED", "b" => "FIXED", "i" => "FIXED" }, sizes(hugging_block(hidden)))
  end
end
