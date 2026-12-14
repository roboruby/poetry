# frozen_string_literal: true

require "test_helper"
require_relative "compiler_facts"

# What counts as one run of text: a block's texts and inline elements, but not an
# icon, a control or a component in the line; under white-space: pre, tokens that
# hold text; and only an element with no box of its own to draw becomes a text.
class CompilerInlineTest < Minitest::Test
  include FigmaFixtures
  include CompilerFacts

  PRE = { "whiteSpace" => "pre" }.freeze

  def compile(root)
    @compiler = compiler
    @compiler.variant(root)
  end

  def inline(tag, kids = [], x: 40, **extra)
    el(tag, { "x" => x, "w" => 20 }, style: { "display" => "inline" }, children: kids, **extra)
  end

  def line(*kids, style: {}, **extra)
    el("p", { "w" => 200, "h" => 24 }, style: style, children: kids, **extra)
  end

  def types(node)
    node["children"].map { |child| child["type"] }
  end

  def test_an_icon_or_a_component_in_a_line_stays_a_layer_of_its_own
    icon = el("svg", { "x" => 40, "w" => 16, "h" => 16 }, style: { "display" => "inline" }, svg: "<svg></svg>")
    badge = inline("span", [words("New", { "x" => 40, "w" => 20 })], attrs: { "data-component" => "badge" })

    # Each in the row of the line's items (see CompilerInlineRowTest).
    assert_includes types(compile(line(words("Click"), icon, words("here", { "x" => 60 })))["children"].first), "ICON"
    assert_includes types(compile(line(words("Status"), badge))["children"].first), "INSTANCE"
  end

  # In a flex box every child is a flex item, an inline span too.
  def test_texts_in_a_flex_box_are_its_items
    bold = inline("b", [words("there", { "x" => 40, "w" => 20 })])
    tree = compile(flex({ "w" => 200, "h" => 24 }, [words("Hi"), bold]))

    assert_equal %w[TEXT TEXT], types(tree)
  end

  def test_under_white_space_pre_tokens_holding_text_are_one_text
    pre = ->(kids) { compile(el("pre", { "w" => 200, "h" => 24 }, style: PRE, children: kids)) }
    tokens = pre.call([inline("span", [words("def")]), inline("span", [words("x")])])
    nested = pre.call([inline("span", [inline("em", [words("def")])]), inline("span")])

    assert_equal %w[TEXT defx], tokens.values_at("type", "characters")
    assert_equal %w[TEXT def], nested.values_at("type", "characters")
  end

  def test_under_white_space_pre_bare_texts_or_empty_tokens_stay_layers
    texts = compile(el("pre", { "w" => 200, "h" => 48 }, style: PRE, children: [words("a"), words("b", { "y" => 24 })]))
    empty = compile(el("pre", { "w" => 200, "h" => 24 }, style: PRE, children: [inline("span"), inline("span", x: 70)]))

    assert_equal %w[TEXT TEXT], types(texts)
    assert_equal %w[FRAME FRAME], types(empty)
  end

  def test_a_text_on_a_background_or_over_a_border_is_held_in_its_box
    filled = compile(line(words("Hi"), colors: { "backgroundColor" => "rgb(255, 0, 0)" }))
    ruled = compile(line(words("Hi"), style: { "borderBottomWidth" => "1px", "borderBottomStyle" => "solid" }))

    assert_equal %w[TEXT], types(filled)
    assert_equal %w[TEXT], types(ruled)
  end

  # A contents span's slot names its texts; the boxes inside it are built from their own facts, untouched.
  def test_a_box_inside_a_contents_span_is_traced_to_its_own_fact
    box = el("div", { "y" => 24 })
    label = el("span", style: { "display" => "contents" }, attrs: { "data-slot" => "label" },
                       children: [words("Name"), box])
    tree = compile(el("div", { "w" => 100, "h" => 44 }, children: [label]))

    assert_equal %w[label div], names(tree)
    assert_same box, @compiler.origins["1"]
    refute box.key?("role")
  end
end
