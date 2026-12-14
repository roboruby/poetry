# frozen_string_literal: true

require "test_helper"
require_relative "compiler_facts"

# A list item's bullet is a text out of auto layout, hugging, in its token's
# color found by value; and every layer is traced to the fact it was built from.
class CompilerMarkerTest < Minitest::Test
  include FigmaFixtures
  include CompilerFacts

  LINE = { "lineHeight" => "22.75px" }.freeze

  def list(color)
    bullet = { "text" => "•", "color" => color, "style" => STYLE.merge(LINE),
               "rect" => { "x" => 6, "y" => 2, "w" => 5.6, "h" => 22.75 } }
    fits = words("It fits", { "x" => 30.4, "w" => 50, "h" => 22.75 })
    item = el("li", { "x" => 24, "w" => 376, "h" => 22.75 }, style: LINE.merge("display" => "list-item"),
                                                             marker: bullet, children: [fits])
    el("ul", { "w" => 400, "h" => 22.75 }, style: { "paddingLeft" => "24px" }, children: [item])
  end

  def marker(color = "rgb(10, 10, 10)")
    compiler.variant(list(color))["children"].find { |node| node["name"] == "::marker" }
  end

  def test_a_bullet_hugs_with_no_cap_on_its_fractional_line
    bullet = marker

    assert_equal({ "h" => "HUG", "v" => "HUG" }, bullet["sizing"])
    refute bullet.key?("maxHeight")
    refute bullet.key?("minHeight")
  end

  def test_a_bullet_in_a_tokens_color_is_bound_to_it_by_value
    assert_equal %w[muted-foreground value], marker("oklch(0.545 0 0)")["fills"].first.values_at("var", "matched")
  end

  def test_every_built_layer_is_traced_by_its_path_and_a_spacer_is_not
    inner = el("span", { "h" => 10 })
    root = el("div", { "w" => 100, "h" => 84 }, children: [el("div", children: [inner]), el("div", { "y" => 28 }),
                                                           el("div", { "y" => 64 })])
    figma = compiler
    tree = figma.variant(root)

    assert_equal %w[div div div spacer div], names(tree).unshift(tree["name"])
    assert_equal ["", "0", "0/0", "1", "3"], figma.origins.keys
    assert_same inner, figma.origins["0/0"]
  end
end
