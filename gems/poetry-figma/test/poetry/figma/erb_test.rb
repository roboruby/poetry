# frozen_string_literal: true

require "test_helper"

# The round trip's last leg, on a design read back from Figma on
# 2026-11-28: a Card whose slots hold an Alert with a swapped icon, an
# invalid Input and two Buttons, beside Badges and a heading.
class ErbTest < Minitest::Test
  include FigmaFixtures

  def emitter
    Poetry::Figma::Erb.new(JSON.parse(File.read(File.join(FIXTURES, "plan-code.json"))))
  end

  def snapshot
    JSON.parse(File.read(File.join(FIXTURES, "snapshot.json"))).fetch("root")
  end

  def test_the_checkout_design_becomes_the_erb_poetry_check_passed
    erb = emitter
    output = erb.render(snapshot)

    assert_equal File.read(File.join(FIXTURES, "checkout.html.erb")), output
    assert_empty erb.warnings
  end

  def test_instances_become_helper_calls_by_lookup
    output = emitter.render(snapshot)

    assert_includes output, %(<%= poetry_button(variant: :outline) { "Cancel" } %>)
    assert_includes output, %(<%= poetry_button { "Retry" } %>)
    assert_includes output, %(<%= poetry_input(invalid: true, placeholder: "Card number") %>)
    assert_includes output, %(<% alert.with_icon(name: :"triangle-alert") %>)
    assert_includes output, %(<% card.with_footer do %>)
  end

  def test_a_selects_value_becomes_its_one_option
    select = { "id" => "poetry/ui/native_select",
               "code" => { "helper" => "poetry_native_select", "texts" => { "Value" => { "to" => "selected" } } } }
    plan = { "textStyles" => [], "components" => [select] }
    layout = { "mode" => "VERTICAL", "gap" => 0, "primary" => "MIN", "counter" => "MIN",
               "padding" => { "t" => 0, "r" => 0, "b" => 0, "l" => 0 } }
    instance = { "kind" => "component", "id" => "poetry/ui/native_select", "name" => "Native Select",
                 "variant" => {}, "texts" => { "Value" => "Newest first" }, "swaps" => {}, "slots" => {} }
    root = { "kind" => "frame", "name" => "Page", "layout" => layout, "children" => [instance] }

    assert_includes Poetry::Figma::Erb.new(plan).render(root), %(<%= poetry_native_select(options: ["Newest first"]) %>)
  end

  # A menu whose trigger is an icon button: the trigger comes back as with_trigger, its accessible name as label:.
  def test_a_held_trigger_comes_back_as_its_buttons_call
    style = { "to" => "style", "default" => "default" }
    button = { "id" => "poetry/ui/button", "code" => {
      "helper" => "poetry_button", "block" => "button", "axes" => { "size" => style, "variant" => style },
      "texts" => { "Label" => { "to" => "content" } },
      "swaps" => { "Leading" => { "name" => "leading", "form" => "block" } }
    } }
    menu = { "id" => "poetry/ui/dropdown_menu", "code" => {
      "helper" => "poetry_dropdown_menu", "block" => "dropdown_menu",
      "texts" => { "Trigger" => { "to" => "slot", "name" => "trigger" } }
    } }
    trigger = { "kind" => "component", "id" => "poetry/ui/button",
                "variant" => { "size" => "icon", "variant" => "ghost" },
                "texts" => { "Label" => "Notifications" }, "swaps" => { "Leading" => "bell" },
                "booleans" => { "Text" => false, "Icon" => true }, "slots" => {} }
    instance = { "kind" => "component", "id" => "poetry/ui/dropdown_menu", "name" => "Dropdown Menu", "variant" => {},
                 "texts" => { "Trigger" => "Open" }, "swaps" => {}, "slots" => {},
                 "nested" => { "dropdown-menu-trigger" => trigger } }
    layout = { "mode" => "VERTICAL", "gap" => 0, "primary" => "MIN", "counter" => "MIN",
               "padding" => { "t" => 0, "r" => 0, "b" => 0, "l" => 0 } }
    root = { "kind" => "frame", "name" => "Page", "layout" => layout, "children" => [instance] }
    output = Poetry::Figma::Erb.new({ "textStyles" => [], "components" => [button, menu] }).render(root)

    call = %(dropdown_menu.with_trigger(size: :icon, variant: :ghost, label: "Notifications"))

    assert_includes output, "#{call} { poetry_icon(name: :bell) }"
  end

  # A Sheet with an icon trigger: held by its layer, written back as with_trigger.
  def test_a_held_slot_without_a_text_comes_back_by_its_layer
    style = { "to" => "style", "default" => "default" }
    button = { "id" => "poetry/ui/button", "code" => {
      "helper" => "poetry_button", "block" => "button", "axes" => { "size" => style, "variant" => style },
      "texts" => { "Label" => { "to" => "content" } }, "swaps" => { "Leading" => { "name" => "leading" } }
    } }
    sheet = { "id" => "poetry/ui/sheet", "code" => {
      "helper" => "poetry_sheet", "block" => "sheet",
      "held" => { "trigger" => { "component" => "poetry/ui/button", "layer" => "button" } }
    } }
    trigger = { "kind" => "component", "id" => "poetry/ui/button", "variant" => { "size" => "icon" },
                "texts" => { "Label" => "Notifications" }, "swaps" => { "Leading" => "bell" }, "slots" => {} }
    instance = { "kind" => "component", "id" => "poetry/ui/sheet", "name" => "Sheet", "variant" => {},
                 "texts" => {}, "swaps" => {}, "slots" => {}, "nested" => { "button" => trigger } }
    layout = { "mode" => "VERTICAL", "gap" => 0, "primary" => "MIN", "counter" => "MIN",
               "padding" => { "t" => 0, "r" => 0, "b" => 0, "l" => 0 } }
    root = { "kind" => "frame", "name" => "Page", "layout" => layout, "children" => [instance] }
    output = Poetry::Figma::Erb.new({ "textStyles" => [], "components" => [button, sheet] }).render(root)

    assert_includes output, %(sheet.with_trigger(size: :icon, label: "Notifications") { poetry_icon(name: :bell) })
  end

  def test_a_slot_whose_gap_changed_is_wrapped_without_the_slots_own_padding
    output = emitter.render(snapshot)

    assert_includes output, %(<div class="flex flex-col gap-3">)
    refute_match(/gap-3 px-6/, output)
  end

  def test_what_it_cannot_translate_is_reported_not_guessed
    erb = emitter
    output = erb.render({ "kind" => "unknown", "type" => "VECTOR", "name" => "Blob" })

    assert_includes output, %(<%# Figma: VECTOR "Blob" not translated %>)
    assert_equal 1, erb.warnings.length
  end

  def test_off_scale_spacing_is_an_arbitrary_value_and_a_warning
    erb = emitter
    frame = { "kind" => "frame", "name" => "Row", "width" => 100, "sizing" => { "h" => "HUG" }, "children" => [],
              "layout" => { "mode" => "HORIZONTAL", "gap" => 13, "padding" => {}, "paddingVars" => {} } }

    assert_includes erb.render(frame), "gap-[13.0px]"
    assert_equal ["gap 13px is not on Poetry's spacing scale"], erb.warnings
  end
end
