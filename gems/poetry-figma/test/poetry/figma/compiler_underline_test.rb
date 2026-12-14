# frozen_string_literal: true

require "test_helper"
require_relative "compiler_facts"

# Figma gives a text bound to a property one decoration across its set. Where the
# variants' texts differ only in an underline, each underlined one has its line
# drawn as a layer of its own; any other difference is left as it is.
class CompilerUnderlineTest < Minitest::Test
  include FigmaFixtures
  include CompilerFacts

  def label(decoration = nil, **extra)
    { "type" => "TEXT", "name" => "label", "x" => 0, "y" => 0, "w" => 40, "h" => 20, "property" => "Label",
      "decoration" => decoration }.compact.merge(extra.transform_keys(&:to_s))
  end

  def set(*labels)
    labels.map do |text|
      { "props" => {}, "tree" => { "type" => "FRAME", "name" => "link", "sizing" => { "h" => "HUG", "v" => "HUG" },
                                   "layout" => { "mode" => "VERTICAL" }, "children" => [text] } }
    end
  end

  def lines(variants)
    variants.map { |variant| variant.dig("tree", "children").select { |node| node["name"] == "::underline" } }
  end

  def test_the_set_comes_back_with_the_underlined_variants_line_as_a_layer
    variants = set(label, label("UNDERLINE"))

    assert_same variants, compiler.underline_layers(variants)
    plain, underlined = lines(variants)
    text = variants.last.dig("tree", "children").first

    assert_empty plain
    assert_equal [nil, "UNDERLINE"], text.values_at("decoration", "lined")
    refute sole(underlined).key?("visible")
    refute sole(underlined).key?("toggle")
  end

  def test_texts_underlined_alike_or_struck_through_keep_their_decoration
    alike = compiler.underline_layers(set(label("UNDERLINE"), label("UNDERLINE")))
    struck = compiler.underline_layers(set(label, label("STRIKETHROUGH")))

    assert_equal [[], []], lines(alike)
    assert_equal [[], []], lines(struck)
    assert_equal "STRIKETHROUGH", struck.last.dig("tree", "children").first["decoration"]
  end

  # A component that is one text has no frame to hold a line.
  def test_a_text_that_is_the_whole_component_keeps_its_decoration
    variants = [label, label("UNDERLINE")].map { |text| { "props" => {}, "tree" => text } }
    compiler.underline_layers(variants)

    assert_equal "UNDERLINE", variants.last.dig("tree", "decoration")
  end
end
