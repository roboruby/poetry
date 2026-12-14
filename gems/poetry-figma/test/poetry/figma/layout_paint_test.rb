# frozen_string_literal: true

require "test_helper"
require_relative "layout_facts"

# How a color Chrome drew becomes a paint: bound to the token its declaration names when the token's value is
# what Chrome drew (currentcolor names what the color declaration names), else left unbound with a warning; and,
# for the colors no declaration traces (an input's placeholder), bound to the one token whose value it is.
class LayoutPaintTest < Minitest::Test
  include LayoutFacts

  # The fixture theme's muted-foreground, the one token of that value.
  MUTED = "oklch(0.545 0 0)"
  LINED = { "borderTopWidth" => "1px", "borderTopStyle" => "solid", "borderRightStyle" => "none",
            "borderBottomStyle" => "none", "borderLeftStyle" => "none" }.freeze

  def drawn(declared: {}, colors: {}, style: {}, attrs: {})
    built = compiler
    tree = built.variant(el("div", { "w" => 100, "h" => 20 }, style: style, declared: declared, attrs: attrs,
                                                              colors: filled.merge(colors)))
    [tree, built.warnings]
  end

  # The paint of an input's placeholder in this color, declared as said.
  def placeholder(color, declared = {})
    input = el("input", { "w" => 200, "h" => 20 }, style: { "fontSize" => "14px", "lineHeight" => "20px" },
                                                   declared: declared,
                                                   input: { "value" => "", "placeholder" => "Search",
                                                            "placeholderColor" => color })
    compile(el("div", { "w" => 200, "h" => 20 }, children: [input])).dig("children", 0, "children", 0, "fills")
  end

  def test_a_declared_token_drawn_as_its_value_is_bound
    tree, warnings = drawn(declared: { "background-color" => "var(--muted-foreground)" },
                           colors: { "backgroundColor" => MUTED })

    assert_equal "muted-foreground", tree.dig("fills", 0, "var")
    assert_empty warnings
  end

  # A border in currentcolor takes the token the color declaration names.
  def test_currentcolor_binds_the_token_its_color_names
    tree, = drawn(declared: { "border-top-color" => "currentcolor", "color" => "var(--muted-foreground)" },
                  colors: { "borderTopColor" => MUTED }, style: LINED)

    assert_equal "muted-foreground", tree.dig("strokes", 0, "var")
  end

  # A color no declaration names is not bound by its value, outside a placeholder; nor is one naming a token the
  # theme does not have, though it is still painted.
  def test_a_color_no_known_token_names_is_painted_unbound
    plain, = drawn(colors: { "backgroundColor" => MUTED })
    unknown, = drawn(declared: { "background-color" => "var(--nothing)" }, colors: { "backgroundColor" => MUTED })

    assert_equal([[nil], [nil]], [plain, unknown].map { |tree| tree["fills"].map { it["var"] } })
    assert_in_delta 0.439, unknown.dig("fills", 0, "r"), 0.001
  end

  # A token named but another color drawn: left unbound, and said, by the layer's slot or else its tag.
  def test_a_token_named_but_not_drawn_is_left_unbound_and_said
    red = { "backgroundColor" => "rgb(200, 0, 0)" }
    named = { "background-color" => "var(--muted-foreground)" }
    plain, plain_warnings = drawn(declared: named, colors: red)
    _, slot_warnings = drawn(declared: named, colors: red, attrs: { "data-slot" => "badge" })
    said = "background-color names muted-foreground but Chrome drew another color; left unbound"

    assert_nil plain.dig("fills", 0, "var")
    assert_equal ["div: #{said}", "badge: #{said}"], plain_warnings + slot_warnings
  end

  # A placeholder's color binds the one token whose value it is, also when its declaration is currentcolor; one
  # that is no token's value, or several tokens' (the theme's border and input), binds none.
  def test_a_placeholder_binds_the_one_token_of_its_value
    unique = placeholder(MUTED)
    current = placeholder(MUTED, { "placeholder-color" => "currentcolor", "color" => "currentcolor" })

    assert_equal([%w[muted-foreground value]] * 2, [unique, current].map { it.first.values_at("var", "matched") })
    assert_equal([[nil, nil]] * 2, [placeholder("rgb(1, 2, 3)"), placeholder("oklch(0.922 0 0)")].map do |fills|
      fills.first.values_at("var", "matched")
    end)
  end
end
