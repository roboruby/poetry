# frozen_string_literal: true

require "test_helper"

class BlockLayoutTest < Minitest::Test
  include FigmaFixtures

  # A plain block box from the fixture's card content, at a given rect.
  def box(rect, children = [], declared = {})
    base = JSON.parse(JSON.generate(facts.dig("cells", "card|default", "children", 1)))
    base.merge("rect" => rect, "children" => children, "attrs" => {}, "declared" => declared,
               "style" => base["style"].merge("display" => "block", "paddingTop" => "0px", "paddingRight" => "0px",
                                              "paddingBottom" => "0px", "paddingLeft" => "0px"),
               "colors" => base["colors"].transform_values { "rgba(0, 0, 0, 0)" })
  end

  def column
    rows = [box({ "x" => 100, "y" => 0, "w" => 200, "h" => 20 }),
            box({ "x" => 100, "y" => 68, "w" => 200, "h" => 20 }),
            box({ "x" => 100, "y" => 112, "w" => 200, "h" => 20 })]
    inner = box({ "x" => 100, "y" => 0, "w" => 200, "h" => 132 }, rows, { "max-width" => "200px" })
    box({ "x" => 0, "y" => 0, "w" => 400, "h" => 132 }, [inner])
  end

  def test_a_spacer_is_the_extra_space_less_one_gap
    inner = compiler.variant(column)["children"].first

    assert_equal 24, inner.dig("layout", "gap", "value")
    sizes = inner["children"].map { |node| node["name"] == "spacer" ? node["h"] : :row }

    assert_equal [:row, 0.01, :row, :row], sizes
  end

  def test_a_capped_centered_column_keeps_its_width_and_is_centered
    tree = compiler.variant(column)

    assert_equal "CENTER", tree.dig("layout", "counter")
    assert_equal "FIXED", tree.dig("children", 0, "sizing", "h")
  end
end
