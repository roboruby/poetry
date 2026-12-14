# frozen_string_literal: true

require "test_helper"

# What a rendered component's parts become (Library#derive): which give TEXT,
# SLOT, INSTANCE_SWAP and BOOLEAN properties, which the compiler's roles name,
# and the ERB hints, on small trees shaped as the walker reports them.
class LibraryDeriveTest < Minitest::Test
  def el(tag, slot = nil, children = [], attrs: {}, **extra)
    attrs = attrs.merge("data-slot" => slot) if slot
    { "kind" => "element", "tag" => tag, "attrs" => attrs, "children" => children }.merge(extra.transform_keys(&:to_s))
  end

  def words(text)
    { "kind" => "text", "text" => text }
  end

  def icon(name, optional: nil)
    attrs = { "data-icon" => name }
    attrs["data-figma-optional"] = optional if optional
    { "kind" => "element", "tag" => "svg", "attrs" => attrs }
  end

  def button(slot, label)
    el("button", slot, [words(label)], attrs: { "data-component" => "button" })
  end

  def style_axis
    [{ "name" => "variant", "variants" => %w[default destructive], "default" => "default" }]
  end

  # One component's derivation: its registry entry, its slots, and what the capture found besides.
  def derive(dir, root, entry: {}, slots: {}, structured: [], **found)
    path = "poetry/ui/#{dir}"
    entry = { "helper" => "poetry_#{dir}", "styles" => [] }.merge(entry)
    library = Poetry::Figma::Library.new(registry: { path => entry }, slots: { path => slots },
                                         structured: { path => structured })
    library.derive(library.components.first.merge(found.transform_keys(&:to_s)), root)
  end

  def types(found)
    found["properties"].map { |property| [property["type"], property["name"], property["default"]] }
  end

  def test_a_part_holding_elements_is_no_slot_on_a_component_with_style_axes
    root = el("div", "alert", [el("div", "alert-action", [button("button", "Undo")])])
    found = derive("alert", root, entry: { "styles" => style_axis }, slots: { "action" => { "kind" => "block" } })

    assert_empty found["properties"]
    assert_empty found["roles"]
    assert_empty found.dig("code", "slots")
  end

  # An axis an older plan wrote without a kind is a style axis: no slots, and a style argument.
  def test_an_axis_of_no_kind_is_a_style_axis
    library = Poetry::Figma::Library.new(registry: { "poetry/ui/alert" => { "helper" => "poetry_alert" } },
                                         slots: { "poetry/ui/alert" => { "action" => { "kind" => "block" } } })
    component = { "path" => "poetry/ui/alert", "dir" => "alert", "helper" => "poetry_alert",
                  "axes" => [{ "name" => "variant", "values" => %w[default destructive], "default" => "default" }] }
    found = library.derive(component, el("div", "alert", [el("div", "alert-action", [button("button", "Undo")])]))

    assert_empty found["properties"]
    assert_equal({ "variant" => { "to" => "style", "default" => "default" } }, found.dig("code", "axes"))
  end

  def test_open_and_state_axes_become_the_options_they_stand_for
    options = [{ "name" => "open", "type" => "boolean", "default" => false },
               { "name" => "disabled", "type" => "boolean" }]
    found = derive("dialog", el("div", "dialog"), entry: { "options" => options })

    assert_equal({ "open" => { "values" => { "true" => { "open" => true } } },
                   "state" => { "values" => { "disabled" => { "disabled" => true } } } }, found.dig("code", "axes"))
  end

  def test_a_slot_of_many_items_is_no_text_property
    root = el("div", "tabs", [el("button", "tabs-tab", [words("One")])])

    assert_empty derive("tabs", root, slots: { "tab" => { "many" => true, "kind" => "block" } })["properties"]
  end

  # A slot that takes an icon by name (kind "icon") swaps the icon its component draws, whatever the slot is called.
  def test_an_icon_slot_of_any_name_swaps_the_icon_drawn_in_the_component
    found = derive("brand", el("a", "brand", [icon("rocket")]), slots: { "logo" => { "kind" => "icon" } })

    assert_equal [["INSTANCE_SWAP", "Logo", "icon/rocket"]], types(found)
    assert_equal({ "icon:brand" => { swap: "Logo" } }, found["roles"])
    assert_equal({ "Logo" => { "name" => "logo", "argument" => "name", "form" => "argument" } },
                 found.dig("code", "swaps"))
  end

  # Button's leading and trailing slots both look for an icon in the button: the first claims it, written as a block.
  def test_the_first_of_two_icon_slots_claims_an_unmarked_icon
    slots = { "leading" => { "kind" => "block" }, "trailing" => { "kind" => "block" } }
    found = derive("button", el("button", "button", [icon("plus")]), slots: slots)

    assert_equal [["INSTANCE_SWAP", "Leading", "icon/plus"]], types(found)
    assert_equal({ "icon:button" => { swap: "Leading" } }, found["roles"])
    assert_equal({ "Leading" => { "name" => "leading", "argument" => "name", "form" => "block" } },
                 found.dig("code", "swaps"))
  end

  # An icon the capture filled in for a slot the preview left empty is that slot's, shown by a boolean.
  def test_an_icon_filled_in_for_a_slot_is_that_slots_and_a_boolean_shows_it
    slots = { "leading" => { "kind" => "block" }, "trailing" => { "kind" => "block" } }
    root = el("button", "button", [icon("plus", optional: "leading"), words("New")])
    found = derive("button", root, slots: slots)

    assert_equal [["INSTANCE_SWAP", "Leading", "icon/plus"], ["BOOLEAN", "Leading icon", false]], types(found)
    assert_equal({ "icon:button:leading" => { swap: "Leading" } }, found["roles"])
    assert_equal "Leading icon", found.dig("code", "swaps", "Leading", "toggle")
  end

  def test_an_icon_inside_another_part_is_not_the_slots
    root = el("div", "card", [el("div", "card-footer", [el("button", nil, [icon("plus")])])])

    assert_empty derive("card", root, slots: { "icon" => { "kind" => "icon" } })["properties"]
  end

  # The icon's part is the nearest named element around it: its own part, or the component when none is named.
  def test_an_icon_belongs_to_the_nearest_named_part_around_it
    in_part = derive("alert", el("div", "alert", [el("span", "alert-icon", [icon("info")])]),
                     slots: { "icon" => { "kind" => "icon" } })
    in_wrapper = derive("alert", el("div", "alert", [el("span", nil, [icon("info")])]),
                        slots: { "icon" => { "kind" => "icon" } })

    assert_equal({ "icon:alert-icon" => { swap: "Icon" } }, in_part["roles"])
    assert_equal({ "icon:alert" => { swap: "Icon" } }, in_wrapper["roles"])
  end

  def test_a_part_named_by_the_bare_slot_name_is_the_slots
    found = derive("dialog", el("div", "dialog", [el("h2", "title", [words("Edit profile")])]),
                   slots: { "title" => { "kind" => "block" } })

    assert_equal [["TEXT", "Title", "Edit profile"]], types(found)
    assert_equal({ "title" => { text: "Title" } }, found["roles"])
    assert_equal({ "Title" => { "to" => "slot", "name" => "title" } }, found.dig("code", "texts"))
  end

  def test_an_empty_part_is_a_slot_not_an_empty_text
    found = derive("card", el("div", "card", [el("div", "card-footer")]), slots: { "footer" => { "kind" => "block" } })

    assert_equal [["SLOT", "Footer", nil]], types(found)
    assert_equal({ "card-footer" => { slot: "Footer" } }, found["roles"])
  end

  # A label drawn through an element that lays out as its contents is still only text.
  def test_text_inside_a_display_contents_element_is_the_parts_text
    label = el("span", nil, [words("Cancel")], style: { "display" => "contents" })
    found = derive("card", el("div", "card", [el("div", "card-footer", [label])]),
                   slots: { "footer" => { "kind" => "block" } })

    assert_equal [%w[TEXT Footer Cancel]], types(found)
  end

  def test_a_part_holding_an_element_beside_its_text_is_a_slot
    wrapped = el("span", nil, [el("b", nil, [words("Total")])], style: { "display" => "contents" })
    mixed = el("div", "card-footer", [words("Total"), el("button", nil, [words("Pay")])])
    slots = { "footer" => { "kind" => "block" } }

    assert_equal [["SLOT", "Footer", nil]],
                 types(derive("card", el("div", "card", [el("div", "card-footer", [wrapped])]), slots: slots))
    assert_equal [["SLOT", "Footer", nil]], types(derive("card", el("div", "card", [mixed]), slots: slots))
  end

  # A slot Poetry's blocks fill with elements is a slot even where the preview has text, on a component without
  # style axes only.
  def test_a_part_blocks_fill_with_elements_is_a_slot_only_where_slots_work
    root = el("div", "card", [el("div", "card-footer", [words("Cancel")])])
    slots = { "footer" => { "kind" => "block" } }
    lone = derive("card", root, slots: slots, structured: ["footer"])
    styled = derive("card", root, slots: slots, structured: ["footer"], entry: { "styles" => style_axis })

    assert_equal [["SLOT", "Footer", nil]], types(lone)
    assert_equal [%w[TEXT Footer Cancel]], types(styled)
  end

  # A Sheet's trigger renders a Button: the layer its instance becomes is held for the way back. With no part named
  # for the slot, the first of the component's own Buttons is taken, by its part's name.
  def test_a_slot_that_renders_a_component_holds_the_first_such_part
    slots = { "trigger" => { "kind" => "lambda", "renders" => "poetry/ui/button" } }
    root = el("div", "sheet", [el("div", "sheet-header", [words("Edit")]), button("sheet-open", "Open"),
                               button("button", "Close")])

    assert_equal({ "trigger" => { "component" => "poetry/ui/button", "layer" => "sheet-open" } },
                 derive("sheet", root, slots: slots).dig("code", "held"))
  end

  # A Button the component does not name is its instance's own layer, named for the component.
  def test_a_held_component_in_no_part_of_its_own_is_named_for_the_component
    slots = { "trigger" => { "kind" => "lambda", "renders" => "poetry/ui/button" } }
    root = el("div", "sheet", [el("div", "sheet-header", [words("Edit")]), button(nil, "Open")])

    assert_equal({ "trigger" => { "component" => "poetry/ui/button", "layer" => "button" } },
                 derive("sheet", root, slots: slots).dig("code", "held"))
  end

  def test_a_slot_whose_component_the_preview_does_not_draw_holds_nothing
    slots = { "trigger" => { "kind" => "lambda", "renders" => "poetry/ui/button" } }

    refute derive("sheet", el("div", "sheet", [el("div", "sheet-header")]), slots: slots)["code"].key?("held")
  end

  # An alert dialog's action and cancel are held by the parts named for them; its trigger, one of three, by none.
  def test_slots_rendering_the_same_component_are_held_by_their_named_parts_only
    slots = %w[action cancel trigger].to_h { |name| [name, { "kind" => "lambda", "renders" => "poetry/ui/button" }] }
    root = el("div", "alert-dialog", [button("alert-dialog-action", "OK"), button("alert-dialog-cancel", "Cancel"),
                                      button("button", "Delete")])

    assert_equal({ "action" => { "component" => "poetry/ui/button", "layer" => "alert-dialog-action" },
                   "cancel" => { "component" => "poetry/ui/button", "layer" => "alert-dialog-cancel" } },
                 derive("alert_dialog", root, slots: slots).dig("code", "held"))
  end

  # An input's placeholder, wherever the component wraps it, is a TEXT property set through the option.
  def test_a_placeholder_option_is_the_inputs_placeholder_text
    root = el("div", "input-group", [el("input", "input", input: { "placeholder" => "Email", "value" => "" })])
    found = derive("input", root, option_parts: { "placeholder" => "placeholder" })

    assert_equal [%w[TEXT Placeholder Email]], types(found)
    assert_equal({ "placeholder" => { text: "Placeholder" } }, found["roles"])
    assert_equal({ "Placeholder" => { "to" => "option", "name" => "placeholder" } }, found.dig("code", "texts"))
  end

  def test_a_placeholder_option_with_no_placeholder_drawn_is_no_property
    root = el("div", "input-group", [el("input", "input", input: { "placeholder" => "", "value" => "" })])
    found = derive("input", root, option_parts: { "placeholder" => "placeholder" })

    assert_empty found["properties"]
    assert_empty found.dig("code", "texts")
  end

  def test_the_placeholder_is_one_options_only
    root = el("input", "input", input: { "placeholder" => "Email", "value" => "" })
    found = derive("input", root, option_parts: { "placeholder" => "placeholder", "hint" => "placeholder" })

    assert_equal [%w[TEXT Placeholder Email]], types(found)
    assert_equal ["Placeholder"], found.dig("code", "texts").keys
  end

  # An option drawn as the text of a named part; one whose part holds elements, is taken, or is not drawn gives none.
  def test_an_option_drawn_in_a_part_of_text_is_a_text_property
    hint = el("p", "field-hint", [el("a", nil, [words("Help")])])
    root = el("div", "field", [el("label", "field-label", [words("Email")]), hint])
    found = derive("field", root, option_parts: { "label" => "field-label", "caption" => "field-label",
                                                  "hint" => "field-hint", "error" => "field-error" })

    assert_equal [%w[TEXT Label Email]], types(found)
    assert_equal({ "field-label" => { text: "Label" } }, found["roles"])
    assert_equal({ "Label" => { "to" => "option", "name" => "label" } }, found.dig("code", "texts"))
  end

  # An option drawn as the component's own text (a tooltip's): the root is no part of its own.
  def test_an_option_drawn_as_the_roots_own_text_is_its_content
    found = derive("tooltip", el("div", "tooltip", [words("Save")]), option_parts: { "title" => "tooltip" })

    assert_equal [%w[TEXT Title Save]], types(found)
    assert_equal({ "text" => { text: "Title" } }, found["roles"])
    # An option drawn in a part this preview leaves out is not the root's text.
    assert_empty derive("tooltip", el("div", "tooltip", [words("Save")]),
                        option_parts: { "shortcut" => "tooltip-shortcut" })["properties"]
  end

  def test_a_selects_chosen_option_is_a_value_text
    root = el("div", "native-select-wrapper",
              [el("select", "native-select", input: { "value" => "Newest", "placeholder" => "" })])
    found = derive("native_select", root)

    assert_equal [%w[TEXT Value Newest]], types(found)
    assert_equal({ "value" => { text: "Value" } }, found["roles"])
    assert_equal({ "Value" => { "to" => "selected" } }, found.dig("code", "texts"))
  end

  def test_only_a_select_with_a_chosen_option_has_a_value
    empty = el("div", "native-select-wrapper",
               [el("select", "native-select", input: { "value" => "", "placeholder" => "" })])
    input = el("div", "field", [el("input", "field-input", input: { "value" => "Ada", "placeholder" => "" })])

    assert_empty derive("native_select", empty)["properties"]
    assert_empty derive("field", input)["properties"]
  end

  def test_a_value_part_a_slot_already_claims_keeps_its_slot
    root = el("div", "select", [el("span", "value", [words("Pick")]),
                                el("select", "select-native", input: { "value" => "Newest", "placeholder" => "" })])
    found = derive("select", root, slots: { "value" => { "kind" => "block" } })

    assert_equal [%w[TEXT Value Pick]], types(found)
    assert_equal({ "Value" => { "to" => "slot", "name" => "value" } }, found.dig("code", "texts"))
  end

  def accordion_items
    { "items" => { "item" => "accordion-item", "method" => "with_item",
                   "keywords" => { "title" => "accordion-trigger" }, "required" => ["value"] } }
  end

  def item(slot, text)
    el("div", slot, [el("button", "#{slot.split("-").first}-trigger", [words(text)])])
  end

  def test_items_sitting_in_the_root_are_a_slot_of_the_root
    root = el("div", "accordion", [item("accordion-item", "One"), item("accordion-item", "Two")])
    found = derive("accordion", root, item_parts: accordion_items)

    assert_equal [["SLOT", "Items", nil]], types(found)
    assert_equal({ "items:accordion-item" => { items: "Items" } }, found["roles"])
    assert_equal({ "to" => "items", "method" => "with_item", "item" => "accordion-item",
                   "keywords" => { "title" => "accordion-trigger" }, "required" => ["value"] },
                 found.dig("code", "slots", "Items"))
  end

  def test_items_in_a_named_part_make_that_part_the_slot
    list = el("div", "tabs-list", [el("button", "tabs-trigger"), el("button", "tabs-trigger")])
    found = derive("tabs", el("div", "tabs", [el("div", "tabs-content"), list]),
                   item_parts: { "triggers" => { "item" => "tabs-trigger", "method" => "with_trigger" } })

    assert_equal [["SLOT", "Triggers", nil]], types(found)
    assert_equal({ "tabs-list" => { slot: "Triggers" } }, found["roles"])
  end

  def test_items_the_slot_cannot_be_found_again_for_stay_as_they_are
    unnamed = el("nav", "pagination", [el("ul", nil, [el("li", "pagination-item")])])
    claimed = el("div", "tabs", [el("div", "tabs-list", [el("button", "tabs-trigger")])])
    items = { "item" => "tabs-trigger", "method" => "with_trigger" }

    assert_empty derive("pagination", unnamed,
                        item_parts: { "items" => items.merge("item" => "pagination-item") })["properties"]
    assert_equal [["SLOT", "List", nil]], types(derive("tabs", claimed, slots: { "list" => { "kind" => "block" } },
                                                                        item_parts: { "triggers" => items }))
  end

  def test_items_the_preview_does_not_draw_or_that_sit_beside_other_parts_are_no_slot
    beside = el("div", "accordion", [el("h3", "accordion-heading"), item("accordion-item", "One")])
    missing = el("div", "accordion", [el("h3", "accordion-heading")])
    styled = el("div", "accordion", [item("accordion-item", "One")])

    assert_equal({ "items:accordion-item" => { items: "Items" } },
                 derive("accordion", beside, item_parts: accordion_items)["roles"])
    assert_empty derive("accordion", missing, item_parts: accordion_items)["properties"]
    assert_empty derive("accordion", styled, item_parts: accordion_items,
                                             entry: { "styles" => style_axis })["properties"]
  end

  def test_required_options_are_taken_from_the_previews_example
    options = [{ "name" => "value", "required" => true }, { "name" => "class" }]
    found = derive("accordion_item", el("div", "accordion-item"), entry: { "options" => options },
                                                                  example_props: { "value" => '"a"', "class" => '"x"' })

    assert_equal({ "value" => '"a"' }, found.dig("code", "required"))
  end

  def test_a_component_without_a_content_block_has_no_content_property
    assert_empty derive("badge", el("span", "badge", [words("New")]))["properties"]
  end

  def test_the_roots_own_text_is_its_label
    found = derive("badge", el("span", "badge", [words("New")]), entry: { "content" => true })

    assert_equal [%w[TEXT Label New]], types(found)
    assert_equal({ "text" => { text: "Label" } }, found["roles"])
    assert_equal({ "Label" => { "to" => "content" } }, found.dig("code", "texts"))
  end

  # A named part for the content block comes before the root's own text.
  def test_a_named_content_part_comes_before_the_roots_own_text
    root = el("label", "label", [words("Email"), el("span", "label-description", [words("Work address")])])
    found = derive("label", root, entry: { "content" => true })

    assert_equal [["TEXT", "Description", "Work address"]], types(found)
  end

  def marked(slot)
    el("div", slot, [], attrs: { "data-figma-content" => "" })
  end

  def test_marked_content_is_a_root_content_slot_only_when_nothing_else_carries_it
    content = { "content" => true }
    texted = el("table", "table", [words("Totals"), marked("table-body")])
    styled = el("table", "table", [marked("table-body")])
    taken = el("table", "table", [el("div", "content", [el("p")]), marked("table-body")])

    assert_equal [%w[TEXT Label Totals]], types(derive("table", texted, entry: content))
    assert_empty derive("table", styled, entry: content.merge("styles" => style_axis))["properties"]
    assert_equal({ "to" => "slot", "name" => "content" },
                 derive("table", taken, entry: content,
                                        slots: { "content" => { "kind" => "block" } }).dig("code", "slots", "Content"))
  end

  def test_no_content_block_or_no_marks_is_no_root_content_slot
    assert_empty derive("table", el("table", "table", [marked("table-body")]))["properties"]
    assert_empty derive("table", el("table", "table", [el("div", "table-body")]),
                        entry: { "content" => true })["properties"]
  end

  # Only a part's slot can be classed by an option: an items slot names no part.
  def test_an_items_slot_is_classed_by_no_option
    root = el("div", "accordion", [item("accordion-item", "One")])
    found = derive("accordion", root, item_parts: accordion_items,
                                      entry: { "options" => [{ "name" => "_class" }] })

    refute found.dig("code", "slots", "Items").key?("class")
  end

  # Every variant derived and merged (Library#derive_all): a part one variant draws (a Button's icon, in its icon
  # size only) is still a property, each property once, the first variant to draw it giving its default.
  def test_every_variants_parts_merge_into_one_set_of_properties
    path = "poetry/ui/button"
    entry = { "helper" => "poetry_button", "content" => true,
              "styles" => [{ "name" => "size", "variants" => %w[default icon], "default" => "default" }] }
    library = Poetry::Figma::Library.new(registry: { path => entry },
                                         slots: { path => { "leading" => { "kind" => "block" } } })
    roots = [el("button", "button", [words("New")]), el("button", "button", [icon("plus")]),
             el("button", "button", [words("Save")])]
    found = library.derive_all(library.components.first, roots)

    assert_equal [["TEXT", "Label", "New"], ["INSTANCE_SWAP", "Leading", "icon/plus"]], types(found)
    assert_equal({ "text" => { text: "Label" }, "icon:button" => { swap: "Leading" } }, found["roles"])
    assert_equal [["Label"], ["Leading"]], [found.dig("code", "texts").keys, found.dig("code", "swaps").keys]
  end

  # A hint keeps what any variant adds to it: the toggle of an icon filled in where the preview had none.
  def test_a_hint_keeps_what_a_later_variant_adds_to_it
    path = "poetry/ui/button"
    library = Poetry::Figma::Library.new(registry: { path => { "helper" => "poetry_button" } },
                                         slots: { path => { "leading" => { "kind" => "block" } } })
    roots = [el("button", "button", [icon("plus")]), el("button", "button", [icon("plus", optional: "leading")])]
    hint = library.derive_all(library.components.first, roots).dig("code", "swaps", "Leading")

    assert_equal({ "name" => "leading", "argument" => "name", "form" => "block", "toggle" => "Leading icon" }, hint)
  end

  # A held slot found in any variant is kept: a trigger drawn in one variant only, each slot in a variant of its own.
  def test_a_held_slot_found_in_any_variant_is_kept
    held = { "kind" => "lambda", "renders" => "poetry/ui/button" }
    sheet = Poetry::Figma::Library.new(registry: { "poetry/ui/sheet" => {} },
                                       slots: { "poetry/ui/sheet" => { "trigger" => held } })
    dialog = Poetry::Figma::Library.new(registry: { "poetry/ui/alert_dialog" => {} },
                                        slots: { "poetry/ui/alert_dialog" => { "action" => held, "cancel" => held } })
    drawn = sheet.derive_all(sheet.components.first, [el("div", "sheet"), el("div", "sheet", [button(nil, "Open")]),
                                                      el("div", "sheet")])
    split = dialog.derive_all(dialog.components.first,
                              [el("div", "alert-dialog", [button("alert-dialog-action", "OK")]),
                               el("div", "alert-dialog", [button("alert-dialog-cancel", "Cancel")])])

    assert_equal({ "trigger" => { "component" => "poetry/ui/button", "layer" => "button" } },
                 drawn.dig("code", "held"))
    assert_equal %w[action cancel], split.dig("code", "held").keys.sort
  end
end
