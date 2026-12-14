# frozen_string_literal: true

require "test_helper"
require_relative "screen_facts"

# The variant an instance takes (ScreenCompiler's pick_variant): the one
# with the page's style values and the rest at their defaults, else the
# first with the page's values, else the first. Each variant here names its
# label layer for itself, which the page's colored label shows.
class ScreenVariantTest < Minitest::Test
  include ScreenFacts

  AXES = [{ "name" => "size", "values" => %w[default sm xs], "default" => "default" },
          { "name" => "variant", "values" => %w[default outline ghost], "default" => "default" }].freeze

  def chosen(variants, attrs = {})
    trees = variants.map do |size, variant|
      { "props" => { "size" => size, "variant" => variant }, "key" => "#{size}/#{variant}",
        "tree" => layer("FRAME", "badge", children: [text_layer("#{size}/#{variant}", "Label")]) }
    end
    badge = library_entry("badge", nil, axes: AXES, variants: trees,
                                        code: { "texts" => { "Label" => { "to" => "content" } } })
    element = part("badge", [0, 0, 60, 20], [words("Go", [4, 0, 30, 20])], attrs: attrs)
    instances(screen_compiler_of(badge).screen(page(element))).first["textFills"].keys.first
  end

  def test_the_variant_with_the_pages_values_and_the_rest_at_defaults
    variants = [%w[default default], %w[sm outline], %w[sm default]]

    assert_equal "sm/default", chosen(variants, "data-size" => "sm")
    assert_equal "default/default", chosen(variants)
  end

  def test_else_the_first_variant_with_the_pages_values
    variants = [%w[default default], %w[xs outline], %w[sm outline], %w[sm ghost]]

    assert_equal "sm/outline", chosen(variants, "data-size" => "sm")
    assert_equal "default/default", chosen(variants, "data-size" => "xs", "data-variant" => "ghost")
  end

  def test_else_the_first_variant
    assert_equal "sm/outline", chosen([%w[sm outline], %w[default default]], "data-size" => "xl")
  end
end
