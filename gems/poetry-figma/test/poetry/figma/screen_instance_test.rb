# frozen_string_literal: true

require "test_helper"
require_relative "screen_facts"

# A page's Poetry component as an instance of the library's component
# (ScreenCompiler#place_component): its props, texts, swaps, slots and the
# keys an instance carries only when the page gives them.
class ScreenInstanceTest < Minitest::Test
  include ScreenFacts

  def placed(library, *elements)
    compiler = screen_compiler_of(*library)
    tree = compiler.screen(page(*elements))
    [instances(tree), compiler]
  end

  def separator(**extra)
    library_entry("separator", layer("FRAME", "separator"), **extra)
  end

  def test_an_instance_carries_only_what_the_page_gives_it
    found, = placed([separator], part("separator", [0, 0, 100, 1]))

    assert_equal [{ "type" => "INSTANCE", "name" => "separator", "component" => "poetry/ui/separator", "props" => {},
                    "x" => 0.0, "y" => 0.0, "w" => 100, "h" => 1, "sizing" => { "h" => "FILL", "v" => "HUG" } }], found
  end

  def test_an_instance_without_a_part_name_is_named_for_its_component
    found, = placed([separator], part("separator", [0, 0, 100, 1], slot: nil))

    assert_equal(["Separator"], found.map { |node| node["name"] })
  end

  def test_a_component_without_code_hints_is_still_an_instance
    found, = placed([separator.except("code")], part("separator", [0, 0, 100, 1]))

    assert_equal(["poetry/ui/separator"], found.map { |node| node["component"] })
  end

  def switch
    axes = [{ "name" => "size", "values" => %w[default sm], "default" => "default" },
            { "name" => "checked", "values" => %w[false true], "default" => "false" }]
    variants = %w[default sm].product(%w[false true]).map do |size, checked|
      { "props" => { "size" => size, "checked" => checked }, "key" => "size=#{size}, checked=#{checked}",
        "tree" => layer("FRAME", "switch") }
    end
    library_entry("switch", nil, axes: axes, variants: variants)
  end

  # On or off as the page has it: aria-checked, else data-checked when that is all there is.
  def test_a_checked_component_is_on_or_off_as_the_page_has_it
    checked = lambda do |attrs|
      found, = placed([switch], part("switch", [0, 0, 32, 18], attrs: attrs))
      found.first["props"]
    end

    assert_equal({ "checked" => "true" }, checked.call("aria-checked" => "true"))
    assert_equal({ "checked" => "false" }, checked.call("aria-checked" => "false", "data-checked" => ""))
    assert_equal({ "checked" => "true" }, checked.call("data-checked" => ""))
    assert_equal({ "size" => "sm", "checked" => "false" }, checked.call("data-size" => "sm"))
  end

  def test_a_component_without_a_checked_axis_takes_none
    found, = placed([separator(axes: [{ "name" => "size", "values" => %w[default], "default" => "default" }])],
                    part("separator", [0, 0, 100, 1], attrs: { "aria-checked" => "true" }))

    assert_equal([{}], found.map { |node| node["props"] })
  end
end
