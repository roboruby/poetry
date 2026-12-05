# frozen_string_literal: true

require "test_helper"

# The library builder, on facts Chrome reported for real Poetry components.
class LibraryTest < Minitest::Test
  include FigmaFixtures

  REGISTRY = {
    "poetry/ui/card" => { "helper" => "poetry_card", "content" => true, "styles" => [] },
    "poetry/ui/alert" => { "helper" => "poetry_alert", "content" => true,
                           "styles" => [{ "name" => "variant", "variants" => %w[default destructive],
                                          "default" => "default" }] },
    "poetry/ui/button" => { "helper" => "poetry_button", "content" => true,
                            "styles" => [{ "name" => "variant", "variants" => %w[default outline],
                                           "default" => "default" },
                                         { "name" => "size", "variants" => %w[default sm], "default" => "default" }] },
    "poetry/ui/data_table/row" => { "helper" => "poetry_data_table_row" }
  }.freeze
  SLOTS = {
    "poetry/ui/card" => { "title" => { "many" => false, "kind" => "block" },
                          "description" => { "many" => false, "kind" => "block" },
                          "footer" => { "many" => false, "kind" => "lambda" } },
    "poetry/ui/alert" => { "icon" => { "many" => false, "kind" => "icon" },
                           "title" => { "many" => false, "kind" => "block" } }
  }.freeze

  def library
    Poetry::Figma::Library.new(registry: REGISTRY, slots: SLOTS)
  end

  def component(path)
    library.components.find { |entry| entry["path"] == path }
  end

  def test_components_are_the_top_level_entries_with_every_axis_combination
    paths = library.components.map { |entry| entry["path"] }
    keys = component("poetry/ui/button")["variants"].map { |variant| variant["key"] }

    refute_includes paths, "poetry/ui/data_table/row"
    assert_equal ["variant=default, size=default", "variant=default, size=sm", "variant=outline, size=default",
                  "variant=outline, size=sm"], keys
    assert_equal [{ "key" => "default", "props" => {} }], component("poetry/ui/card")["variants"]
  end

  def test_a_card_gets_text_properties_for_its_text_slots_and_slots_for_its_regions
    found = library.derive(component("poetry/ui/card"), facts.dig("cells", "card|default"))
    properties = found["properties"].to_h { |property| [property["name"], property["type"]] }

    assert_equal({ "Title" => "TEXT", "Description" => "TEXT", "Footer" => "SLOT", "Content" => "SLOT" }, properties)
    assert_equal({ "to" => "slot", "name" => "title" }, found.dig("code", "texts", "Title"))
    assert_equal({ "to" => "content" }, found.dig("code", "slots", "Content"))
    assert_equal({ text: "Title" }, found.dig("roles", "card-title"))
  end

  def test_an_alert_with_axes_keeps_its_description_as_text
    found = library.derive(component("poetry/ui/alert"), facts.dig("cells", "alert|variant=destructive"))

    assert_equal(%w[Title Description], found["properties"].map { |property| property["name"] })
    assert_equal({ "to" => "content" }, found.dig("code", "texts", "Description"))
    assert_equal({ "variant" => { "to" => "style", "default" => "default" } }, found.dig("code", "axes"))
  end

  # A table's sections go straight into its <table>: the elements the capture marked as the content
  # block's become a Content slot; the root's own markup (here a caption from an option) does not.
  def test_content_put_straight_into_the_root_becomes_a_content_slot_of_the_marked_parts
    part = lambda do |slot, marked|
      attrs = { "data-slot" => slot }
      attrs["data-figma-content"] = "" if marked
      { "kind" => "element", "tag" => "div", "attrs" => attrs, "children" => [] }
    end
    root = { "kind" => "element", "tag" => "table", "attrs" => { "data-slot" => "table" },
             "children" => [part.call("table-caption", false), part.call("table-header", true),
                            part.call("table-body", true)] }
    table = { "helper" => "poetry_table", "content" => true, "styles" => [] }
    built = Poetry::Figma::Library.new(registry: { "poetry/ui/table" => table }, slots: {})
    found = built.derive(built.components.first, root)

    assert_equal [{ "type" => "SLOT", "name" => "Content" }], found["properties"]
    assert_equal({ "to" => "content", "at" => "root", "parts" => %w[table-header table-body] },
                 found.dig("code", "slots", "Content"))
    assert_equal({ content: "Content" }, found.dig("roles", "content:root"))
  end

  def test_a_slot_whose_part_an_option_classes_names_that_option
    card = REGISTRY["poetry/ui/card"].merge("options" => [{ "name" => "content_class" }, { "name" => "header_class" }])
    with_options = Poetry::Figma::Library.new(registry: REGISTRY.merge("poetry/ui/card" => card), slots: SLOTS)
    entry = with_options.components.find { |found| found["path"] == "poetry/ui/card" }
    found = with_options.derive(entry, facts.dig("cells", "card|default"))

    assert_equal({ "to" => "content", "class" => "content_class" }, found.dig("code", "slots", "Content"))
    assert_equal({ "to" => "slot", "name" => "footer" }, found.dig("code", "slots", "Footer"))
  end

  def test_a_component_that_is_on_or_off_gets_a_checked_axis
    switch = { "helper" => "poetry_switch", "styles" => [],
               "options" => [{ "name" => "checked", "type" => "boolean", "default" => false }] }
    entry = Poetry::Figma::Library.new(registry: { "poetry/ui/switch" => switch }, slots: {}).components.first
    axis = entry["axes"].find { |found| found["name"] == "checked" }

    assert_equal %w[false true], axis["values"]
    assert_equal({ "checked" => true }, axis.dig("options", "true"))
    assert_includes(entry["variants"].map { |variant| variant["key"] }, "checked=true")
    assert_equal({ checked: false }, Poetry::Figma::Library.overrides(entry["axes"], { "checked" => "false" }))
  end

  def test_png_names_match_the_plugin
    assert_equal "button--variant-outline--size-sm.png",
                 Poetry::Figma::Library.png_name("button", "variant=outline, size=sm")
  end
end
