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

        def test_multiple_takes_a_list_where_it_used_to_be_refused
          fragment = doc(render_select(multiple: true, name: "fruit", value: %w[banana apple]))

          assert_equal "Banana, Apple", fragment.at_css('[data-slot="select-value"]').text
          assert_equal(%w[apple banana],
                       fragment.css('select[multiple][name="fruit[]"] option[selected]').map { |o| o["value"] })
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

        def test_multiple_and_its_list_are_read_under_either_kind_of_key
          html = render_inline(Component.new("multiple" => true, "value" => %w[banana apple],
                                             "aria-label" => "Fruit")) do |select|
            select.with_item(value: "apple") { "Apple" }
            select.with_item(value: "banana") { "Banana" }
          end.to_html
          fragment = doc(html)

          assert_equal "Banana, Apple", fragment.at_css('[data-slot="select-value"]').text
          assert_equal '["banana","apple"]',
                       fragment.at_css('[data-slot="select"]')["data-poetry--core--select-value-value"]
        end

        # -- a value too long for its trigger ----------------------------------------------------

        # The trigger styles its value span: a block that truncates, so a
        # value that does not fit is cut with an ellipsis, with its text at
        # the start edge in either direction. It was a flex box clamped to
        # one line, which is cut with no ellipsis.
        def test_the_trigger_makes_its_value_a_block_that_truncates_with_its_text_at_the_start
          tokens = lambda do |html|
            doc(html).at_css('[data-slot="select-trigger"]')["class"].split.filter_map do |token|
              token.delete_prefix("*:data-[slot=select-value]:") if token.start_with?("*:data-[slot=select-value]:")
            end
          end

          assert_equal %w[block truncate text-start], tokens.call(render_select(value: "banana"))
          assert_equal %w[block truncate text-start],
                       tokens.call(render_select(multiple: true, value: %w[banana apple], trigger_class: "w-48"))
        end

        def test_the_long_value_preview_holds_a_long_label_and_several_joined_in_triggers_of_a_given_width
          fragment = render_preview(:long_value, from: Preview)
          one, several = fragment.css('[data-slot="select"]').to_a
          said = lambda do |select|
            trigger = select.at_css('[data-slot="select-trigger"]')
            [trigger["aria-label"], select.at_css('[data-slot="select-value"]').text,
             trigger["class"].split & %w[w-48 w-fit *:data-[slot=select-value]:truncate],
             select.css('[data-slot="select-item"]').map { |item| item["data-value"] }]
          end

          assert_equal ["Timezone", "Western European Summer Time (WEST)", %w[*:data-[slot=select-value]:truncate w-48],
                        %w[gmt west]], said.call(one)
          assert_equal ["Animals", "Kangaroo, Cat, Dog, Panda", %w[*:data-[slot=select-value]:truncate w-48],
                        %w[cat dog kangaroo panda]], said.call(several)
          assert_equal([false, true], [one, several].map { |select| select.at_css("select").key?("multiple") })
        end

        # -- several values (multiple: true) -----------------------------------------------------

        SELECT = "data-poetry--core--select"

        # A select of animals that takes several, one of them in a group.
        def animals(**given)
          render_inline(Component.new("aria-label": "Animals", multiple: true, **given)) do |select|
            select.with_item(value: "cat") { "Cat" }
            select.with_item(value: "dog", text_value: "Dog") { "Canis familiaris" }
            select.with_group(label: "Far away") { |group| group.with_item(value: "kangaroo") { "Kangaroo" } }
          end
          doc(rendered_content)
        end

        # What a rendered select says of its list: the root's value, the
        # native select's chosen options, the chosen items and the trigger's text.
        def said(fragment)
          chosen = fragment.css('[data-slot="select-item"][aria-selected="true"][data-selected]')
          [fragment.at_css('[data-slot="select"]')["#{SELECT}-value-value"],
           fragment.css('[data-slot="select-native"] option[selected]').map { |option| option["value"] },
           chosen.map { |item| item["data-value"] },
           fragment.at_css('[data-slot="select-value"]').text]
        end

        # ReActionView's server and client modes lay the same tags out on lines
        # of their own: there the markup is compared without the space between
        # them, and everywhere else byte for byte.
        def laid_out(markup)
          return markup unless %w[server client].include?(ENV["POETRY_REACTIONVIEW"])

          markup.strip.gsub(/>\s+/, ">").gsub(/\s+</, "<")
        end

        def fixture(name)
          File.read(File.expand_path("../../../../fixtures/select/#{name}.txt", __dir__))
        end

        # A select that passes no multiple: is the markup it was before the
        # option existed, byte for byte: the two files hold what the
        # component wrote then, a plain select and one given most of its
        # options. A group's id is random, and is written out of both.
        # One thing in them has changed since, on purpose: the trigger's
        # three classes for its value span, which now cut a long value with
        # an ellipsis (the test of the value span below says which).
        def test_a_select_given_no_multiple_renders_the_markup_it_did_before_the_option
          plain = lambda do |**given|
            render_inline(Component.new(id: "fruit", name: "fruit", placeholder: "Select a fruit", **given)) do |select|
              select.with_item(value: "apple") { "Apple" }
              select.with_item(value: "banana") { "Banana" }
            end
            rendered_content
          end
          render_inline(Component.new(id: "fruit", name: "cart[fruit]", value: "banana", required: true, open: true,
                                      size: :sm, dir: :rtl)) do |select|
            select.with_group(label: "Fruits") do |group|
              group.with_item(value: "apple") { "Apple" }
              group.with_item(value: "banana", text_value: "Yellow") { "Banana" }
            end
            select.with_separator
            select.with_item(value: "kiwi", disabled: true) { "Kiwi" }
          end
          dressed = rendered_content.gsub(/poetry-select-group-\h+/, "poetry-select-group-ID")

          assert_equal laid_out(fixture("plain")), laid_out(plain.call)
          assert_equal laid_out(fixture("dressed")), laid_out(dressed)
          assert_equal laid_out(fixture("plain")), laid_out(plain.call(multiple: false)),
                       "multiple: false is the select given nothing"
        end

        def test_a_select_of_one_value_says_nothing_of_several
          fragment = doc(render_select(name: "fruit", value: "banana"))

          assert_empty fragment.css("[multiple], [aria-multiselectable], [data-separator], [#{SELECT}-multiple-value]")
          assert_equal "fruit", fragment.at_css('[data-slot="select-native"]')["name"]
          assert_equal "banana", fragment.at_css('[data-slot="select"]')["#{SELECT}-value-value"]
        end

        # The list is written in four places at once: the root's value for
        # the controller, the native select that posts it, the options, and
        # the trigger, which shows the labels in the list's order.
        def test_several_values_are_chosen_together_and_shown_in_the_lists_order
          fragment = animals(name: "pets", value: %w[kangaroo cat], placeholder: "Select animals")
          display = fragment.at_css('[data-slot="select-value"]')

          assert_equal ['["kangaroo","cat"]', %w[cat kangaroo], %w[cat kangaroo], "Kangaroo, Cat"], said(fragment)
          assert_equal "true", fragment.at_css('[data-slot="select"]')["#{SELECT}-multiple-value"]
          assert_equal [", ", "Select animals"], display.to_h.values_at("data-separator", "data-placeholder")
          refute fragment.at_css('[data-slot="select-trigger"]').key?("data-placeholder")
          assert_equal "true", fragment.at_css('[data-slot="select-viewport"]')["aria-multiselectable"]
          assert_equal(%w[true false true],
                       fragment.css('[data-slot="select-item"]').map { |item| item["aria-selected"] })
          assert_equal(%w[dog], fragment.css('[data-slot="select-item"]:not([data-selected])').map do |item|
            item["data-value"]
          end)
        end

        def test_a_label_in_the_trigger_is_the_options_text_value_when_it_has_one
          assert_equal "Dog, Cat", animals(value: %w[dog cat]).at_css('[data-slot="select-value"]').text
        end

        # The native select posts a list as Rails reads one: under name[],
        # with no blank option, so nothing chosen posts nothing.
        def test_the_native_select_takes_several_under_a_name_with_brackets_and_has_no_blank_option
          native = ->(**given) { animals(**given).at_css('[data-slot="select-native"]') }
          named = native.call(name: "pets", value: %w[dog], placeholder: "Select animals", required: true)

          assert_equal ["pets[]", "multiple", "required"], named.to_h.values_at("name", "multiple", "required")
          assert_equal(%w[cat dog kangaroo], named.css("option").map { |option| option["value"] })
          assert_equal %w[pets[] owner[pets][]],
                       [native.call(name: "pets[]")["name"], native.call(name: "owner[pets]")["name"]]
          refute native.call.key?("name"), "a select given no name posts nothing"
          assert_empty native.call.css('option[value=""], option[selected]')
        end

        def test_an_empty_list_shows_the_placeholder_and_chooses_nothing
          shown = lambda do |**given|
            fragment = animals(placeholder: "Select animals", **given)
            [said(fragment), fragment.at_css('[data-slot="select-trigger"]').key?("data-placeholder")]
          end
          empty = [["[]", [], [], "Select animals"], true]

          assert_equal [empty, empty, empty, empty],
                       [shown.call, shown.call(value: []), shown.call(value: nil), shown.call(value: "")]
          assert_equal "", animals.at_css('[data-slot="select-value"]').text, "and nothing when no placeholder is given"
        end

        # value: is read as a list whatever it is given: one value is a list
        # of one, every entry is read as text, and blanks and repeats go.
        def test_a_list_is_read_from_one_value_from_values_that_are_not_text_and_without_blanks_or_repeats
          numbered = lambda do |value|
            render_inline(Component.new("aria-label": "Count", multiple: true, value: value)) do |select|
              select.with_item(value: 1) { "One" }
              select.with_item(value: 2) { "Two" }
            end
            said(doc(rendered_content))
          end

          assert_equal ['["dog"]', %w[dog], %w[dog], "Dog"], said(animals(value: "dog"))
          assert_equal ['["dog"]', %w[dog], %w[dog], "Dog"], said(animals(value: :dog))
          assert_equal ['["2","1"]', %w[1 2], %w[1 2], "Two, One"], numbered.call([2, 1])
          assert_equal ['["cat","dog"]', %w[cat dog], %w[cat dog], "Cat, Dog"],
                       said(animals(value: ["cat", "", nil, "cat", :dog, "dog"]))
        end

        # A value no option carries has no label to show and no option to
        # post. With none that an option carries, the placeholder stands.
        def test_a_value_no_option_carries_shows_nothing_and_posts_nothing
          some = animals(value: %w[emu cat], placeholder: "Select animals")
          none = animals(value: %w[emu], placeholder: "Select animals")

          assert_equal [%w[cat], %w[cat], "Cat"], said(some).drop(1)
          assert_equal [[], [], "Select animals"], said(none).drop(1)
          dimmed = [some, none].map { |shown| shown.at_css('[data-slot="select-trigger"]').key?("data-placeholder") }

          assert_equal [false, true], dimmed
        end

        # What joins the labels is the locale's, written on the value
        # display too, where the controller reads it. The locale files load
        # on the first read and would load over a translation stored before
        # it, so the test reads once first.
        def test_the_labels_are_joined_by_the_locales_separator_which_the_value_display_carries
          I18n.t("poetry.select.separator")
          I18n.backend.store_translations(:en, poetry: { select: { separator: " + " } })
          display = animals(value: %w[dog cat kangaroo]).at_css('[data-slot="select-value"]')

          assert_equal ["Dog + Cat + Kangaroo", " + "], [display.text, display["data-separator"]]
        ensure
          I18n.reload!
        end

        # The list is kept from the option that holds one value, and the
        # hash a caller built is not written to: a second select made from
        # it takes the same list.
        def test_a_list_leaves_the_one_value_unset_and_the_callers_hash_as_it_was
          given = { "aria-label": "Animals", multiple: true, value: %w[cat] }
          first = Component.new(given)

          assert_nil first.value
          assert_equal({ "aria-label": "Animals", multiple: true, value: %w[cat] }, given)
          assert_equal "banana", Component.new("aria-label": "Fruit", multiple: false, value: "banana").value
        end

        def test_a_select_of_several_rendered_open_is_open_with_every_chosen_option_marked
          fragment = animals(open: true, value: %w[cat dog])

          assert fragment.at_css('[data-slot="select-content"]').key?("data-open")
          assert_equal %w[cat dog], said(fragment)[2]
        end

        # -- the previews of several values ------------------------------------------------------

        def test_the_multiple_preview_is_a_named_select_holding_two_of_three_animals
          fragment = render_preview(:multiple, from: Preview)
          native = fragment.at_css('[data-slot="select-native"]')

          assert_equal ["pets[]", "multiple"], native.to_h.values_at("name", "multiple")
          assert_equal([%w[cat Cat], %w[dog Dog], %w[kangaroo Kangaroo]],
                       native.css("option").map { |option| [option["value"], option.text] })
          assert_equal ['["dog","cat"]', %w[cat dog], %w[cat dog], "Dog, Cat"], said(fragment)
          assert_equal "Select animals", fragment.at_css('[data-slot="select-value"]')["data-placeholder"]
          assert_equal "Animals", fragment.at_css('[data-slot="select-trigger"]')["aria-label"]
          assert fragment.at_css('[data-slot="select-content"]').key?("data-closed")
        end

        def test_the_multiple_open_preview_is_open_on_two_chosen_animals_with_one_it_cannot_take
          fragment = render_preview(:multiple_open, from: Preview)
          items = fragment.css('[data-slot="select-item"]')

          assert fragment.at_css('[data-slot="select-content"]').key?("data-open")
          assert_equal "true", fragment.at_css('[data-slot="select-trigger"]')["aria-expanded"]
          assert_equal ['["cat","kangaroo"]', %w[cat kangaroo], %w[cat kangaroo], "Cat, Kangaroo"], said(fragment)
          assert_equal([%w[cat Cat], %w[dog Dog], %w[kangaroo Kangaroo], %w[panda Panda]],
                       items.map { |item| [item["data-value"], item.text.strip] })
          assert_equal([nil, nil, nil, "true"], items.map { |item| item["aria-disabled"] })
          assert_equal "true", fragment.at_css('[data-slot="select-viewport"]')["aria-multiselectable"]
          assert_equal ["Select animals", "Animals"],
                       [fragment.at_css('[data-slot="select-value"]')["data-placeholder"],
                        fragment.at_css('[data-slot="select-trigger"]')["aria-label"]]
          assert fragment.at_css("select[multiple]:not([name])"), "it posts nothing: the preview shows the open list"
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
