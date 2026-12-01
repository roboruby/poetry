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

  def test_a_selects_shown_option_becomes_a_value_property
    registry = { "poetry/ui/native_select" => { "helper" => "poetry_native_select", "options" => [] } }
    select = { "kind" => "element", "tag" => "select", "attrs" => { "data-slot" => "native-select" },
               "input" => { "value" => "Newest first", "placeholder" => "" }, "children" => [] }
    root = { "kind" => "element", "tag" => "div", "attrs" => { "data-slot" => "native-select-wrapper" },
             "children" => [select] }
    found = library(registry).derive(library(registry).components.first, root)

    assert_equal [{ "type" => "TEXT", "name" => "Value", "default" => "Newest first" }], found["properties"]
    assert_equal({ text: "Value" }, found.dig("roles", "value"))
    assert_equal({ "to" => "selected" }, found.dig("code", "texts", "Value"))
  end

  # A text Button draws no icon in its preview; the capture fills its leading slot with a marked one.
  def test_an_icon_filled_in_becomes_a_swap_a_boolean_shows
    registry = { "poetry/ui/button" => { "helper" => "poetry_button", "options" => [] } }
    svg = { "kind" => "element", "tag" => "svg",
            "attrs" => { "data-icon" => "settings", "data-figma-optional" => "leading" }, "children" => [] }
    icon = { "kind" => "element", "tag" => "span", "attrs" => { "data-slot" => "icon" }, "children" => [svg] }
    root = { "kind" => "element", "tag" => "button", "attrs" => { "data-slot" => "button" },
             "children" => [icon, { "kind" => "text", "text" => "Save" }] }
    library = Poetry::Figma::Library.new(registry: registry, slots: { "poetry/ui/button" => {
                                           "leading" => { "many" => false, "kind" => "block" }
                                         } })
    found = library.derive(library.components.first, root)

    assert_includes found["properties"], { "type" => "BOOLEAN", "name" => "Leading icon", "default" => false }
    assert_equal "Leading icon", found.dig("code", "swaps", "Leading", "toggle")
  end

  # Leading and trailing icons share a part; the capture's marks tell them apart.
  def test_a_leading_and_a_trailing_icon_are_two_swaps
    registry = { "poetry/ui/button" => { "helper" => "poetry_button", "options" => [] } }
    marked = lambda do |slot|
      { "kind" => "element", "tag" => "span", "attrs" => { "data-slot" => "icon" }, "children" => [
        { "kind" => "element", "tag" => "svg", "children" => [],
          "attrs" => { "data-icon" => "settings", "data-figma-optional" => slot } }
      ] }
    end
    root = { "kind" => "element", "tag" => "button", "attrs" => { "data-slot" => "button" },
             "children" => [marked.call("leading"), { "kind" => "text", "text" => "Next" }, marked.call("trailing")] }
    slots = { "leading" => { "many" => false, "kind" => "block" },
              "trailing" => { "many" => false, "kind" => "block" } }
    library = Poetry::Figma::Library.new(registry: registry, slots: { "poetry/ui/button" => slots })
    found = library.derive(library.components.first, root)

    assert_equal(%w[Leading Trailing], found.dig("code", "swaps").keys)
    assert_equal(["Trailing icon"], found["properties"].filter_map { |p| p["name"] if p["name"] == "Trailing icon" })
  end

  # A Sheet's trigger renders a Button; its layer is named for the Button, not for a slot.
  def test_a_slot_rendering_a_component_is_held_by_its_layer
    registry = { "poetry/ui/sheet" => { "helper" => "poetry_sheet", "options" => [] } }
    trigger = { "kind" => "element", "tag" => "button", "children" => [],
                "attrs" => { "data-component" => "button", "data-slot" => "button" } }
    root = { "kind" => "element", "tag" => "div", "attrs" => { "data-slot" => "sheet" }, "children" => [trigger] }
    slots = { "poetry/ui/sheet" => { "trigger" => { "many" => false, "kind" => "lambda",
                                                    "renders" => "poetry/ui/button" } } }
    library = Poetry::Figma::Library.new(registry: registry, slots: slots)
    found = library.derive(library.components.first, root)

    assert_equal({ "trigger" => { "component" => "poetry/ui/button", "layer" => "button" } }, found.dig("code", "held"))
  end

  # An alert dialog's trigger, action and cancel are all Buttons named for the Button: no telling them apart.
  def test_slots_sharing_a_layer_are_not_held
    registry = { "poetry/ui/alert_dialog" => { "helper" => "poetry_alert_dialog", "options" => [] } }
    button = { "kind" => "element", "tag" => "button", "children" => [],
               "attrs" => { "data-component" => "button", "data-slot" => "button" } }
    root = { "kind" => "element", "tag" => "div", "attrs" => { "data-slot" => "alert-dialog" }, "children" => [button] }
    held = { "many" => false, "kind" => "lambda", "renders" => "poetry/ui/button" }
    library = Poetry::Figma::Library.new(registry: registry,
                                         slots: { "poetry/ui/alert_dialog" => { "trigger" => held, "action" => held } })

    assert_nil library.derive(library.components.first, root).dig("code", "held")
  end

  # An open alert dialog's action and cancel are parts named for their slots: each is held by its own layer.
  def test_slots_named_for_their_parts_are_held_apart
    registry = { "poetry/ui/alert_dialog" => { "helper" => "poetry_alert_dialog", "options" => [] } }
    button = lambda do |slot|
      { "kind" => "element", "tag" => "button", "children" => [],
        "attrs" => { "data-component" => "button", "data-slot" => slot } }
    end
    footer = { "kind" => "element", "tag" => "div", "attrs" => { "data-slot" => "alert-dialog-footer" },
               "children" => [button.call("alert-dialog-cancel"), button.call("alert-dialog-action")] }
    root = { "kind" => "element", "tag" => "div", "attrs" => { "data-slot" => "alert-dialog" }, "children" => [footer] }
    held = { "many" => false, "kind" => "lambda", "renders" => "poetry/ui/button" }
    slots = { "trigger" => held, "action" => held, "cancel" => held }
    library = Poetry::Figma::Library.new(registry: registry, slots: { "poetry/ui/alert_dialog" => slots })
    found = library.derive(library.components.first, root).dig("code", "held")

    assert_equal({ "action" => "alert-dialog-action", "cancel" => "alert-dialog-cancel" },
                 found.transform_values { |hint| hint["layer"] })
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
