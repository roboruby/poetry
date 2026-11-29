# frozen_string_literal: true

require "test_helper"

# Properties found by sentinel rendering: options that draw text, list items,
# and required options filled from the component's own preview.
class PropertiesTest < Minitest::Test
  include FigmaFixtures

  def library(registry)
    Poetry::Figma::Library.new(registry: registry, slots: {})
  end

  def test_an_option_that_draws_a_placeholder_becomes_a_text_property
    registry = { "poetry/ui/input" => { "helper" => "poetry_input",
                                        "options" => [{ "name" => "placeholder", "type" => "string" }] } }
    component = library(registry).components.first.merge("option_parts" => { "placeholder" => "placeholder" })
    found = library(registry).derive(component, facts.dig("cells", "input|state=default"))

    assert_equal [{ "type" => "TEXT", "name" => "Placeholder", "default" => "Email" }], found["properties"]
    assert_equal({ text: "Placeholder" }, found.dig("roles", "placeholder"))
    assert_equal({ "to" => "option", "name" => "placeholder" }, found.dig("code", "texts", "Placeholder"))
  end

  def item(title, answer)
    { "kind" => "element", "tag" => "div", "attrs" => { "data-slot" => "accordion-item" },
      "children" => [{ "kind" => "element", "tag" => "button", "attrs" => { "data-slot" => "accordion-trigger" },
                       "children" => [{ "kind" => "text", "text" => title }] },
                     { "kind" => "element", "tag" => "div", "attrs" => { "data-slot" => "accordion-content" },
                       "children" => [{ "kind" => "text", "text" => answer }] }] }
  end

  def test_items_under_the_root_become_a_slot_with_their_slot_call
    registry = { "poetry/ui/accordion" => { "helper" => "poetry_accordion",
                                            "options" => [{ "name" => "label", "type" => "string",
                                                            "required" => true }] } }
    items = { "items" => { "item" => "accordion-item", "method" => "with_item", "required" => %w[value title],
                           "keywords" => { "title" => "accordion-trigger", "content" => "accordion-content" } } }
    component = library(registry).components.first.merge("item_parts" => items,
                                                         "example_props" => { "label" => "\"FAQ\"" })
    root = { "kind" => "element", "tag" => "div", "attrs" => { "data-slot" => "accordion" },
             "children" => [item("Shipping", "Free over $50.")] }
    found = library(registry).derive(component, root)

    assert_equal({ items: "Items" }, found.dig("roles", "items:accordion-item"))
    assert_equal "items", found.dig("code", "slots", "Items", "to")
    assert_equal({ "label" => "\"FAQ\"" }, found.dig("code", "required"))
  end

  def test_the_emitter_writes_items_and_fills_a_required_option
    code = { "helper" => "poetry_accordion", "block" => "accordion", "required" => { "label" => "\"FAQ\"" },
             "slots" => { "Items" => { "to" => "items", "method" => "with_item", "item" => "accordion-item",
                                       "required" => %w[value title],
                                       "keywords" => { "title" => "accordion-trigger",
                                                       "content" => "accordion-content" } } } }
    frame = lambda do |name, children|
      { "kind" => "frame", "name" => name, "children" => children, "layout" => { "mode" => "VERTICAL" } }
    end
    text = ->(characters) { { "kind" => "text", "name" => "text", "characters" => characters, "style" => nil } }
    rows = [frame.call("accordion-item", [frame.call("accordion-trigger", [text.call("Delivery")]),
                                          frame.call("accordion-content", [text.call("Two days.")])]),
            frame.call("accordion-item", [frame.call("accordion-trigger", [text.call("Gift wrap")])])]
    snap = { "kind" => "component", "id" => "poetry/ui/accordion", "variant" => {}, "texts" => {}, "swaps" => {},
             "slots" => { "Items" => { "layout" => { "mode" => "VERTICAL", "gap" => 0 }, "children" => rows } } }
    erb = Poetry::Figma::Erb.new({ "components" => [{ "id" => "poetry/ui/accordion", "code" => code }] })
    output = erb.render(snap)

    assert_includes output, %(<%= poetry_accordion(label: "FAQ", open: %w[delivery]) do |accordion| %>)
    assert_includes output, %(<% accordion.with_item(value: "delivery", title: "Delivery") { "Two days." } %>)
    assert_includes output, %(<% accordion.with_item(value: "gift-wrap", title: "Gift wrap") { "" } %>)
    assert(erb.warnings.any? { |line| line.include?("label:") })
  end
end
