# frozen_string_literal: true

require "test_helper"

module Poetry
  module Ui
    module Select
      class ComponentTest < ViewComponent::TestCase
        # The class strings carry ">" ([&_svg...] selectors) - attribute
        # assertions go through Nokogiri, never [^>]* regexes across
        # class attributes (the Accordion test hazard).
        def doc(html)
          Nokogiri::HTML5.fragment(html)
        end

        def render_select(**, &block)
          block ||= lambda { |select|
            select.with_item(value: "apple") { "Apple" }
            select.with_item(value: "banana") { "Banana" }
          }
          defaults = { "aria-label": "Fruit", placeholder: "Select a fruit" }
          render_inline(Component.new(**defaults, **), &block).to_html
        end

        def test_root_hosts_both_controllers_on_one_attributes_instance
          html = render_select
          root = doc(html).css('[data-slot="select"]').first

          assert_equal "select", root["data-component"]
          # ONE shared Attributes instance: token-concatenated, not overwritten.
          assert_equal "poetry--core--select poetry--core--popper", root["data-controller"]
          assert_equal "false", root["data-poetry--core--select-open-value"]
          assert_equal "", root["data-poetry--core--select-value-value"]
          assert_equal "true", root["data-poetry--core--select-modal-value"]
          assert_equal "false", root["data-poetry--core--select-loop-value"]
          assert_equal "bottom", root["data-poetry--core--popper-side-value"]
          assert_equal "start", root["data-poetry--core--popper-align-value"]
          assert_equal "4", root["data-poetry--core--popper-side-offset-value"]
          assert_equal "true", root["data-poetry--core--popper-avoid-collisions-value"]
        end

        def test_trigger_is_an_aria_wired_combobox_button
          html = render_select
          trigger = doc(html).css('button[data-slot="select-trigger"]').first
          content = doc(html).css('[data-slot="select-content"]').first

          assert_equal "combobox", trigger["role"]
          assert_equal "button", trigger["type"], "never an implicit submit"
          assert_equal "false", trigger["aria-expanded"]
          assert_equal content["id"], trigger["aria-controls"]
          assert_equal "none", trigger["aria-autocomplete"]
          refute trigger.key?("data-popup-open"), "closed trigger carries NO state attribute (absence IS the state)"
          assert_equal "default", trigger["data-size"]
          assert_equal "Fruit", trigger["aria-label"]
          assert_equal "anchor", trigger["data-poetry--core--popper-target"]
          assert_includes trigger["data-action"], "click->poetry--core--select#toggle"
          assert_includes trigger["data-action"], "keydown->poetry--core--select#triggerKeydown"
          assert trigger.key?("data-placeholder"), "empty value dims the display (data-[placeholder])"
          assert_predicate trigger.css("svg"), :any?, "the trailing chevron ships built in"
        end

        def test_value_display_shows_the_placeholder_then_the_selected_label
          placeholder_value = doc(render_select).css('[data-slot="select-value"]').first

          assert_equal "Select a fruit", placeholder_value.text
          assert_equal "Select a fruit", placeholder_value["data-placeholder"],
                       "the span carries the placeholder so a clear can restore it"

          html = render_select(value: "banana")
          fragment = doc(html)
          display = fragment.css('[data-slot="select-value"]').first

          assert_equal "Banana", display.text, "the LABEL, never the raw value"
          refute fragment.css('[data-slot="select-trigger"]').first.key?("data-placeholder")
        end

        def test_native_select_is_the_server_rendered_serialization_truth
          html = render_select(name: "cart[fruit]", value: "banana", required: true)
          native = doc(html).css('select[data-slot="select-native"]').first
          options = native.css("option")

          assert_equal "cart[fruit]", native["name"]
          assert_equal "true", native["aria-hidden"]
          assert_equal "-1", native["tabindex"]
          assert native.key?("required"), "native constraint validation rides the real select"
          assert_includes native["class"], "sr-only", "visually hidden, never display:none (autofill needs paint)"
          assert_equal "change->poetry--core--select#nativeChanged", native["data-action"]
          # The blank option rides the placeholder; the value's option is selected.
          assert_equal(["", "apple", "banana"], options.map { |option| option["value"] })
          assert_equal "Select a fruit", options.first.text
          assert options.find { |option| option["value"] == "banana" }.key?("selected")
          refute options.first.key?("selected")
        end

        def test_native_blank_option_is_selected_when_no_value
          native = doc(render_select).css('[data-slot="select-native"]').first
          options = native.css("option")

          assert options.first.key?("selected"), "the blank option holds the empty value pre-commit"
          assert(options[1..].none? { |option| option.key?("selected") })
        end

        def test_content_is_a_closed_labelled_listbox_with_no_static_layer_controllers
          html = render_select
          content = doc(html).css('[data-slot="select-content"]').first
          trigger = doc(html).css('[data-slot="select-trigger"]').first

          # role=listbox lives on the VIEWPORT (options' parent) - the popup
          # shell holds scroll buttons too (axe aria-required-children).
          viewport = doc(html).css('[data-slot="select-viewport"]').first

          assert_nil content["role"]
          assert_equal "listbox", viewport["role"]
          assert_equal trigger["id"], viewport["aria-labelledby"]
          assert_equal "-1", content["tabindex"]
          assert content.key?("data-closed"), "mounted-closed popup carries bare data-closed"
          refute content.key?("data-open")
          assert_equal "bottom", content["data-side"]
          assert_equal "start", content["data-align"]
          assert content.key?("hidden"), "closed content is hidden (truthful server render)"
          assert_equal "content", content["data-poetry--core--popper-target"]
          # focus-scope/dismissable/roving-focus are token-ACTIVATED by the
          # select controller on open - never server-rendered.
          assert_nil content["data-controller"]
        end

        def test_viewport_and_scroll_buttons_wrap_the_options_automatically
          html = render_select
          content = doc(html).css('[data-slot="select-content"]').first
          slots = content.elements.map { |node| node["data-slot"] }

          assert_equal %w[select-scroll-up-button select-viewport select-scroll-down-button], slots

          viewport = content.css('[data-slot="select-viewport"]').first

          assert_equal "scroll->poetry--core--select#syncScrollButtons", viewport["data-action"]
          assert_predicate viewport.css('[data-slot="select-item"]'), :any?

          content.css('[data-slot^="select-scroll-"]').each do |button|
            assert button.key?("hidden"), "scroll buttons render hidden; the controller owns visibility"
            assert_equal "true", button["aria-hidden"]
            assert_includes button["data-action"], "pointerenter->poetry--core--select#scrollHoldStart"
            assert_includes button["data-action"], "pointerleave->poetry--core--select#scrollHoldStop"
            assert_predicate button.css("svg"), :any?
          end
        end

        def test_items_are_role_option_divs_with_the_twin_selected_write
          html = render_select(value: "banana")
          apple, banana = doc(html).css('[data-slot="select-item"]').to_a

          assert_equal "div", apple.name, "options are divs, not buttons (APG/Radix-exact)"
          assert_equal "option", apple["role"]
          assert_equal "-1", apple["tabindex"]
          assert apple.key?("data-poetry-collection-item")
          assert_equal "apple", apple["data-value"]
          assert_equal "click->poetry--core--select#commit", apple["data-action"]
          # aria-selected and data-selected flip TOGETHER, never separately
          # (unselected = data-selected ABSENT - no data-unselected exists).
          assert_equal "false", apple["aria-selected"]
          refute apple.key?("data-selected")
          assert_equal "true", banana["aria-selected"]
          assert banana.key?("data-selected")
          assert_equal 1, doc(html).css('[data-slot="select-item"][aria-selected="true"]').size,
                       "exactly one option selected per non-nil value"

          indicator = banana.css('[data-slot="select-item-indicator"]').first

          assert indicator, "the check indicator ships built in (right gutter)"
          assert_equal "true", indicator.css("svg").first["aria-hidden"]
          assert_equal "Banana", banana.css('[data-slot="select-item-text"]').first.text,
                       "item-text is the node whose textContent becomes the display on commit"
        end

        def test_item_options_disabled_and_text_value
          html = render_select do |select|
            select.with_item(value: "up", text_value: "Move up") { "↑" }
            select.with_item(value: "api", disabled: true) { "API" }
          end
          icon_rich, disabled = doc(html).css('[data-slot="select-item"]').to_a

          assert_equal "Move up", icon_rich["data-text-value"]
          # divs have no native disabled: aria-disabled + data-disabled together.
          assert_equal "true", disabled["aria-disabled"]
          assert disabled.key?("data-disabled")
        end

        def test_an_items_own_options_never_reach_its_markup_as_attributes
          html = render_select do |select|
            select.with_item(value: "up", text_value: "Move up", disabled: true, title: "Kept") { "↑" }
          end
          item = doc(html).css('[data-slot="select-item"]').first

          assert_empty item.attributes.keys & %w[text_value disabled]
          assert_equal "Move up", item["data-text-value"]
          assert_equal "true", item["aria-disabled"]
          assert_equal "Kept", item["title"], "what is not an option of the item still passes through"
        end

        def test_text_value_feeds_the_native_option_label
          html = render_select(value: "up") do |select|
            select.with_item(value: "up", text_value: "Move up") { "↑" }
          end
          fragment = doc(html)

          assert_equal "Move up", fragment.css('[data-slot="select-native"] option[value="up"]').first.text
          assert_equal "Move up", fragment.css('[data-slot="select-value"]').first.text
        end

        def test_groups_wire_their_label_via_aria_labelledby
          html = render_select do |select|
            select.with_group(label: "Fruits") do |group|
              group.with_item(value: "apple") { "Apple" }
            end
            select.with_separator
            select.with_item(value: "other") { "Other" }
          end
          fragment = doc(html)
          group = fragment.css('[data-slot="select-group"]').first
          label = group.css('[data-slot="select-label"]').first
          separator = fragment.css('[data-slot="select-separator"]').first

          assert_equal "group", group["role"]
          assert_equal label["id"], group["aria-labelledby"]
          assert_equal "Fruits", label.text
          assert_equal "true", label["aria-hidden"], "named through the reference, never read twice"
          assert_nil label["role"], "label is a styled heading, no ARIA role (Radix-exact)"
          # Decorative inside a listbox: aria-hidden, no separator role
          # (only option/group children are valid; axe rule).
          assert_equal "true", separator["aria-hidden"]
          assert_nil separator["role"]
          # Grouped options still land in the shared native select.
          assert_equal(%w[apple other],
                       fragment.css('[data-slot="select-native"] option:not([value=""])').map { |o| o["value"] })
        end

        def test_parts_are_ordered_as_declared
          html = render_select do |select|
            select.with_item(value: "a") { "A" }
            select.with_separator
            select.with_group(label: "G") { |group| group.with_item(value: "b") { "B" } }
          end
          slots = doc(html).css('[data-slot="select-viewport"] > [data-slot]').map { |node| node["data-slot"] }

          assert_equal %w[select-item select-separator select-group], slots
        end

        def test_open_state_is_server_rendered
          html = render_select(open: true)
          content = doc(html).css('[data-slot="select-content"]').first
          trigger = doc(html).css('[data-slot="select-trigger"]').first

          assert content.key?("data-open"), "open popup carries bare data-open"
          refute content.key?("data-closed")
          refute content.key?("hidden")
          assert_equal "true", trigger["aria-expanded"]
          assert trigger.key?("data-popup-open"), "open trigger carries bare data-popup-open"
        end

        def test_size_variant_is_a_data_attribute
          trigger = doc(render_select(size: :sm)).css('[data-slot="select-trigger"]').first

          assert_equal "sm", trigger["data-size"]
        end

        def test_disabled_disables_trigger_and_native_together
          fragment = doc(render_select(disabled: true))

          assert fragment.css('[data-slot="select-trigger"]').first.key?("disabled")
          assert fragment.css('[data-slot="select-native"]').first.key?("disabled")
        end

        def test_explicit_id_lands_on_the_trigger_with_derived_content_and_native_ids
          html = render_select(id: "order-fruit", "aria-describedby": "order-fruit-error",
                               "aria-invalid": "true")
          fragment = doc(html)
          trigger = fragment.css('[data-slot="select-trigger"]').first

          assert_equal "order-fruit", trigger["id"], "label[for] must reach the combobox"
          assert_equal "order-fruit-content", fragment.css('[data-slot="select-content"]').first["id"]
          assert_equal "order-fruit-native", fragment.css('[data-slot="select-native"]').first["id"]
          # Field control_attributes land on the TRIGGER, never the root.
          assert_equal "order-fruit-error", trigger["aria-describedby"]
          assert_equal "true", trigger["aria-invalid"]
          root = fragment.css('[data-slot="select"]').first

          assert_nil root["aria-describedby"]
          assert_nil root["aria-invalid"]
        end

        def test_rtl_sets_dir_on_the_root
          root = doc(render_select(dir: :rtl)).css('[data-slot="select"]').first

          assert_equal "rtl", root["dir"]
        end

        def test_unknown_value_falls_back_to_the_placeholder_display
          html = render_select(value: "kiwi")
          fragment = doc(html)

          assert_equal "Select a fruit", fragment.css('[data-slot="select-value"]').first.text
          assert fragment.css('[data-slot="select-trigger"]').first.key?("data-placeholder")
          assert_empty fragment.css('[data-slot="select-item"][aria-selected="true"]')
        end

        def test_duplicate_option_values_raise
          error = assert_raises(ArgumentError) do
            render_select do |select|
              select.with_item(value: "apple") { "Apple" }
              select.with_group(label: "More") { |group| group.with_item(value: "apple") { "Apple again" } }
            end
          end

          assert_includes error.message, "duplicate Select option value"
        end

        def test_blank_item_value_raises
          assert_raises(ArgumentError) do
            render_select { |select| select.with_item(value: "") { "Empty" } }
          end
        end

        def test_multiple_raises
          assert_raises(ArgumentError) { Component.new(multiple: true, "aria-label": "Fruit") }
        end

        def test_a_nameless_bare_select_fails_the_render
          error = assert_raises(ArgumentError) do
            render_inline(Component.new(placeholder: "Pick")) do |select|
              select.with_item(value: "a") { "A" }
            end
          end

          assert_includes error.message, "accessible name"
        end

        def test_an_explicit_id_counts_as_field_label_pairable
          html = render_inline(Component.new(id: "prefs-lang", placeholder: "Pick")) do |select|
            select.with_item(value: "en") { "English" }
          end.to_html

          assert_includes html, 'id="prefs-lang"'
        end

        def test_required_slot_guards
          assert_raises(ArgumentError, "missing items") do
            render_inline(Component.new("aria-label": "Fruit"))
          end
          assert_raises(ArgumentError, "empty group") do
            render_inline(Component.new("aria-label": "Fruit")) { |select| select.with_group(label: "G") }
          end
        end

        def test_source_exact_classes_land_on_the_parts
          html = render_select

          assert_includes html, "max-h-(--available-height)"
          assert_includes html, "origin-(--transform-origin)"
          assert_includes html, "min-w-[var(--radix-select-trigger-width)]"
          # The field chrome (placeholder dim, size heights) and the baked-in
          # popper translate nudges ride the theme rules.
          assert_includes html, "cn-select-trigger"
          assert_includes html, "cn-select-content"
        end

        # The popup moves to the body when it opens, so its own class is
        # the one hook a stylesheet scopes one select's popup by. It joins
        # the dictionary's classes there and nowhere else, and a utility
        # given there wins its conflict, as the trigger's does.
        def test_content_class_lands_on_the_popup_alone
          fragment = doc(render_select(content_class: "shelter-popup w-64"))
          content = fragment.at_css('[data-slot="select-content"]')

          assert_equal %w[shelter-popup w-64], content["class"].split & %w[shelter-popup w-64]
          assert_includes content["class"], "cn-select-content"
          refute_includes content["class"], "w-(--anchor-width)"
          assert_equal [content], fragment.css(".shelter-popup").to_a
        end

        def test_a_popup_given_no_class_renders_as_before
          plain = doc(render_select(id: "fruit")).at_css('[data-slot="select-content"]').to_h
          blank = doc(render_select(id: "fruit", content_class: nil)).at_css('[data-slot="select-content"]').to_h

          assert_equal plain, blank
          assert_equal Style.css(:content), plain["class"]
        end

        # -- what a select says only when it is so ---------------------------------------

        def test_a_plain_select_and_its_items_say_nothing_they_were_not_given
          fragment = doc(render_inline(Component.new("aria-label": "Fruit", name: "", placeholder: "")) do |select|
            select.with_item(value: "apple", "data-value": "spoofed") { "Apple" }
          end.to_html)
          native = fragment.css('[data-slot="select-native"]').first
          item = fragment.css('[data-slot="select-item"]').first

          assert_equal "apple", item["data-value"], "an item's value is its own, whatever a caller spells"

          assert_empty(%w[name required disabled].select { |name| native.key?(name) })
          assert_empty(%w[aria-disabled data-disabled data-text-value data-selected].select { |name| item.key?(name) })
          assert_equal [false, false, false],
                       [fragment.css('[data-slot="select-trigger"]').first.key?("disabled"),
                        fragment.css('[data-slot="select"]').first.key?("dir"),
                        fragment.css('[data-slot="select-value"]').first.key?("data-placeholder")]
          refute native.css("option").last.key?("disabled")
        end

        def test_a_disabled_item_is_a_disabled_option_of_the_native_select
          fragment = doc(render_select do |select|
            select.with_item(value: "apple") { "Apple" }
            select.with_item(value: "kiwi", disabled: true) { "Kiwi" }
          end)

          assert_equal([false, true],
                       fragment.css('[data-slot="select-native"] option:not([value=""])').map do |o|
                         o.key?("disabled")
                       end)
          assert_equal([nil, "true"], fragment.css('[data-slot="select-item"]').map { |item| item["aria-disabled"] })
        end

        def test_the_native_select_has_a_blank_option_unless_a_value_is_chosen_and_no_placeholder_is_shown
          blank = lambda do |**given|
            fragment = doc(render_inline(Component.new("aria-label": "Fruit", **given)) do |select|
              select.with_item(value: "apple") { "Apple" }
            end.to_html)
            fragment.css('[data-slot="select-native"] option[value=""]').map { |option| option.key?("selected") }
          end

          assert_equal [true], blank.call
          assert_empty blank.call(value: "apple")
          assert_equal [false], blank.call(value: "apple", placeholder: "Pick")
          assert_equal [true], blank.call(placeholder: "Pick")
        end

        def test_multiple_is_refused_under_either_kind_of_key
          assert_raises(ArgumentError) { Component.new("multiple" => true, "aria-label": "Fruit") }
        end

        # -- names ------------------------------------------------------------------------------

        def test_a_select_is_named_by_aria_given_flat_or_nested_and_the_list_by_the_same_label
          flat = doc(render_inline(Component.new("aria-labelledby": "fruit-label", "data-kind": "fruit")) do |select|
            select.with_item(value: "apple") { "Apple" }
          end.to_html)
          nested = doc(render_inline(Component.new(aria: { label: "Fruit" })) do |select|
            select.with_item(value: "apple") { "Apple" }
          end.to_html)
          trigger = flat.css('[data-slot="select-trigger"]').first

          assert_equal %w[fruit-label fruit-label fruit],
                       [trigger["aria-labelledby"], flat.css('[data-slot="select-viewport"]').first["aria-labelledby"],
                        flat.css('[data-slot="select"]').first["data-kind"]]
          assert_equal "Fruit", nested.css('[data-slot="select-trigger"]').first["aria-label"]
          assert_equal nested.css('[data-slot="select-trigger"]').first["id"],
                       nested.css('[data-slot="select-viewport"]').first["aria-labelledby"]
        end

        # -- separators and groups -----------------------------------------------------------------

        # An item takes its caller's attributes once: the class used to be
        # read from one copy and merged from another, and came out twice.
        def test_a_callers_class_on_an_item_is_written_once
          item = doc(render_select do |select|
            select.with_item(value: "a", class: "letter") { "A" }
          end).at_css('[data-slot="select-item"]')["class"].split

          assert_equal [1, "letter"], [item.count("letter"), item.last]
        end

        def test_a_separator_is_an_empty_rule
          separator = doc(render_select do |select|
            select.with_item(value: "a") { "A" }
            select.with_separator(class: "mine")
          end).css('[data-slot="select-separator"]').first

          assert_equal ["", "true"], [separator.inner_html, separator["aria-hidden"]]
          assert_includes separator["class"].split, "mine"
        end

        def test_a_group_is_labelled_by_its_heading_or_its_label_and_by_nothing_without_words
          groups = doc(render_select(value: "kiwi") do |select|
            select.with_group(heading: "Fruits") { |group| group.with_item(value: "kiwi") { "Kiwi" } }
            select.with_group { |group| group.with_item(value: "leek") { "Leek" } }
            select.with_group(label: "") { |group| group.with_item(value: "corn") { "Corn" } }
          end).css('[data-slot="select-group"]')

          assert_equal ["Fruits"], groups.css('[data-slot="select-label"]').map(&:text)
          assert_match(/\Apoetry-select-group-\h+-label\z/, groups.first["aria-labelledby"])
          assert_equal groups.first["aria-labelledby"], groups.css('[data-slot="select-label"]').first["id"]
          assert_equal([true, false, false], groups.map { |group| group.key?("aria-labelledby") })
          assert_equal(%w[kiwi], groups.css('[data-slot="select-item"][data-selected]').map do |item|
            item["data-value"]
          end)
        end
      end
    end
  end
end
