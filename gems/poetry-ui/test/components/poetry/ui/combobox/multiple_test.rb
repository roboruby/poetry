# frozen_string_literal: true

require "test_helper"

module Poetry
  module Ui
    module Combobox
      # A combobox that takes several values: the chips field with its inline
      # input, the list a form posts, and what the popup and the controller
      # are told. ComponentTest holds the single combobox.
      class MultipleTest < ViewComponent::TestCase
        ITEMS = { "next.js" => "Next.js", "sveltekit" => "SvelteKit", "remix" => "Remix" }.freeze
        COMBOBOX = "data-poetry--core--combobox-"

        # -- the values ----------------------------------------------------------

        def test_the_chosen_values_are_a_list_of_text_with_no_blank_and_no_repeat
          given = combobox(value: [:remix, "", "next.js", "remix"])
          one = combobox(value: "remix")

          assert_equal %w[remix next.js], JSON.parse(given.at_css('[data-slot="combobox"]')["#{COMBOBOX}value-value"])
          assert_equal(%w[remix next.js], chips(given).map { |chip| chip["data-value"] })
          assert_equal(%w[remix], chips(one).map { |chip| chip["data-value"] })
          assert_equal "[]", combobox.at_css('[data-slot="combobox"]')["#{COMBOBOX}value-value"]
        end

        # The list is read from the hash a caller built and the hash is left
        # as it was: the combobox used to take value: out of it, so a second
        # combobox built from the same hash held nothing.
        def test_a_callers_hash_is_left_as_it_was_and_a_second_combobox_built_from_it_holds_the_list_too
          chosen = %w[remix next.js]
          [{ "aria-label": "Frameworks", multiple: true, value: chosen.dup },
           { "aria-label" => "Frameworks", "multiple" => true, "value" => chosen.dup }].each do |given|
            before = given.dup
            held = Array.new(2) { chips(built_from(given)).map { |chip| chip["data-value"] } }

            assert_equal before, given, "the hash is as the caller built it"
            assert_equal [chosen, chosen], held
          end
        end

        # The list never reaches the option that holds one value, which
        # would read it as one piece of text.
        def test_the_list_is_kept_from_the_option_that_holds_one_value
          assert_nil Component.new("aria-label": "Frameworks", multiple: true, value: %w[remix next.js]).value
          assert_nil Component.new("aria-label" => "Frameworks", "multiple" => true, "value" => %w[remix]).value
          assert_equal "remix", Component.new("aria-label": "Frameworks", multiple: false, value: "remix").value
        end

        def test_the_root_tells_both_controllers_it_takes_several
          root = combobox(loop: true).at_css('[data-slot="combobox"]')

          assert_equal %w[poetry--core--combobox poetry--core--command poetry--core--popper],
                       root["data-controller"].split
          assert_equal %w[true true true],
                       root.to_h.values_at("#{COMBOBOX}multiple-value", "data-poetry--core--command-filter-value",
                                           "data-poetry--core--command-loop-value")
        end

        # -- the chips -------------------------------------------------------------

        def test_each_chosen_value_is_a_chip_named_by_its_options_label
          rendered = combobox(value: %w[remix next.js])
          found = chips(rendered)

          assert_equal(%w[Remix Next.js], found.map { |chip| chip["aria-label"] })
          assert_equal(%w[Remix Next.js], found.map { |chip| chip.text.strip })
          assert_equal(%w[-1 -1], found.map { |chip| chip["tabindex"] })
          assert_equal(["keydown->poetry--core--combobox#chipKeydown"], found.map { |chip| chip["data-action"] }.uniq)
          assert_empty rendered.at_css('[data-slot="combobox-chips"]').css("[aria-disabled], [data-disabled]")
        end

        def test_a_chips_button_removes_it_and_says_which
          buttons = chips(combobox(value: %w[remix next.js])).map do |chip|
            chip.at_css('[data-slot="combobox-chip-remove"]')
          end

          assert_equal(["Remove Remix", "Remove Next.js"], buttons.map { |button| button["aria-label"] })
          assert_equal([%w[button -1]], buttons.map { |button| button.to_h.values_at("type", "tabindex") }.uniq)
          assert_equal(["click->poetry--core--combobox#removeChip"], buttons.map do |button|
            button["data-action"]
          end.uniq)
          assert_empty(buttons.select { |button| button.key?("disabled") })
          assert_equal([1], buttons.map { |button| button.css("svg").size }.uniq)
        end

        # The controller names a chip the same way: by the option's label, or
        # by the value when no option carries it.
        def test_a_value_no_item_carries_is_a_chip_named_by_the_value
          chip = chips(combobox(value: %w[gone])).first

          assert_equal %w[gone gone gone], [chip["data-value"], chip["aria-label"], chip.text.strip]
          assert_equal "Remove gone", chip.at_css("button")["aria-label"]
        end

        def test_the_template_ships_one_blank_chip_for_the_controller
          template = Nokogiri::HTML5.fragment(combobox(value: %w[remix]).at_css("template").inner_html)
          chip = template.at_css('[data-slot="combobox-chip"]')

          assert_equal 1, template.css('[data-slot="combobox-chip"]').size
          assert_equal [false, false, ""], [chip.key?("data-value"), chip.key?("aria-label"), chip.text.strip]
          assert_equal "keydown->poetry--core--combobox#chipKeydown", chip["data-action"]
          refute chip.at_css('[data-slot="combobox-chip-remove"]').key?("aria-label")
          assert_equal "click->poetry--core--combobox#removeChip", chip.at_css("button")["data-action"]
        end

        # -- the field that holds them ---------------------------------------------------

        def test_the_field_is_a_toolbar_only_while_it_holds_chips
          full = combobox(value: %w[remix]).at_css('[data-slot="combobox-chips"]')
          bare = combobox.at_css('[data-slot="combobox-chips"]')

          assert_equal ["toolbar", false], [full["role"], full.key?("data-placeholder")]
          assert_equal [false, ""], [bare.key?("role"), bare["data-placeholder"]]
          assert_equal ["Remove %{label}", "anchor", "mousedown->poetry--core--combobox#chipsPointerdown"], # rubocop:disable Style/FormatStringToken
                       full.to_h.values_at("data-remove-label", "data-poetry--core--popper-target", "data-action")
          refute full.key?("data-disabled")
        end

        def test_the_field_is_as_wide_as_asked_or_as_the_style_says
          width = ->(**given) { combobox(**given).at_css('[data-slot="combobox-chips"]')["class"].split }

          assert_includes width.call, Style.css(:default_width)
          assert_equal [true, false], [width.call(width: "w-80").include?("w-80"),
                                       width.call(width: "w-80").include?(Style.css(:default_width))]
        end

        def test_the_field_ends_with_the_input_and_the_template_and_no_trigger_button
          rendered = combobox(value: %w[remix next.js])
          children = rendered.at_css('[data-slot="combobox-chips"]').element_children

          assert_equal(%w[combobox-chip combobox-chip combobox-chip-input], children.first(3).map do |child|
            child["data-slot"]
          end)
          assert_equal "template", children.last.name
          assert_empty(%w[trigger input clear].flat_map { |part| rendered.css(%([data-slot="combobox-#{part}"])).to_a })
          assert_equal 1, rendered.css('input[type="text"]').size
        end

        def test_a_disabled_combobox_disables_the_field_every_chip_its_button_and_the_input
          rendered = combobox(value: %w[remix], disabled: true)
          chip = chips(rendered).first

          assert_equal "", rendered.at_css('[data-slot="combobox-chips"]')["data-disabled"]
          assert_equal ["true", ""], chip.to_h.values_at("aria-disabled", "data-disabled")
          assert chip.at_css("button").key?("disabled")
          assert rendered.at_css('[data-slot="combobox-chip-input"]').key?("disabled")
          assert rendered.at_css("select").key?("disabled")
          assert_empty combobox(value: %w[remix]).css("input[disabled], select[disabled], button[disabled]")
        end

        # -- the inline input ------------------------------------------------------------------

        def test_the_inline_input_is_the_combobox_and_carries_the_id_and_the_name_given
          input = combobox(id: "stack", "aria-describedby": "stack-hint").at_css('[data-slot="combobox-chip-input"]')

          assert_equal %w[text stack combobox false stack-list listbox list],
                       input.to_h.values_at("type", "id", "role", "aria-expanded", "aria-controls", "aria-haspopup",
                                            "aria-autocomplete")
          assert_equal %w[off off false], input.to_h.values_at("autocomplete", "autocorrect", "spellcheck")
          assert_equal %w[Frameworks stack-hint], input.to_h.values_at("aria-label", "aria-describedby")
          assert_equal "input->poetry--core--command#filterInput keydown->poetry--core--command#keydown " \
                       "keydown->poetry--core--combobox#inputKeydown", input["data-action"]
        end

        def test_the_inline_input_points_at_the_highlighted_option_only_while_open
          closed = combobox(value: %w[remix]).at_css('[data-slot="combobox-chip-input"]')
          open = combobox(value: %w[remix], open: true)
          input = open.at_css('[data-slot="combobox-chip-input"]')

          assert_equal [false, false, "false"],
                       [closed.key?("aria-activedescendant"), closed.key?("data-popup-open"), closed["aria-expanded"]]
          assert_equal [open.at_css("[data-highlighted]")["id"], "", "true"],
                       input.to_h.values_at("aria-activedescendant", "data-popup-open", "aria-expanded")
        end

        def test_the_placeholder_is_the_inputs_and_a_blank_one_is_no_attribute
          placeholder = ->(given) { combobox(placeholder: given).at_css('[data-slot="combobox-chip-input"]') }

          assert_equal "Pick some", placeholder.call("Pick some")["placeholder"]
          refute placeholder.call("").key?("placeholder")
          refute placeholder.call(nil).key?("placeholder")
        end

        # -- what a form posts -------------------------------------------------------------------

        def test_the_native_select_posts_a_list_under_the_name_with_brackets
          native = ->(**given) { combobox(**given).at_css("select") }

          assert_equal ["frameworks[]", true], [native.call(name: "frameworks")["name"], native.call.key?("multiple")]
          assert_equal "post[frameworks][]", native.call(name: "post[frameworks][]")["name"]
          refute native.call.key?("name")
        end

        def test_the_native_options_are_the_items_with_the_chosen_ones_selected_and_no_blank_one
          options = combobox(name: "frameworks", value: %w[remix next.js],
                             placeholder: "Pick some").css("select option")

          assert_equal(%w[next.js sveltekit remix], options.map { |option| option["value"] })
          assert_equal([true, false, true], options.map { |option| option.key?("selected") })
        end

        # -- the popup -----------------------------------------------------------------------------

        def test_the_popup_says_it_hangs_from_a_chips_field
          popup = combobox.at_css('[data-slot="combobox-content"]')

          assert_equal "true", popup["data-chips"]
          assert_includes popup["class"].split, "data-[chips=true]:min-w-(--anchor-width)"
          assert_empty combobox.css('[data-slot="combobox-chip-input"][data-chips], [data-slot="combobox-command"]')
        end

        def test_the_listbox_takes_several_and_marks_each_chosen_item
          rendered = combobox(value: %w[remix next.js])
          items = rendered.css('[data-slot="combobox-item"]')

          assert_equal "true", rendered.at_css('[role="listbox"]')["aria-multiselectable"]
          assert_equal(%w[true false true], items.map { |item| item["aria-selected"] })
          assert_equal([true, false, true], items.map { |item| item.key?("data-selected") })
        end

        def test_the_first_chosen_value_takes_the_highlight_and_with_none_the_first_item
          highlighted = lambda do |**given|
            combobox(**given).css("[data-highlighted]").map { |item| item["data-value"] }
          end

          assert_equal %w[remix], highlighted.call(value: %w[remix next.js])
          assert_equal %w[next.js], highlighted.call
        end

        private

        # A rendered combobox that takes several values.
        def combobox(**given, &block)
          block ||= ->(list) { ITEMS.each { |value, label| list.with_item(value: value) { label } } }
          render_inline(Component.new("aria-label": "Frameworks", multiple: true, **given), &block)
        end

        # A combobox built from a hash the caller holds, as it was given.
        def built_from(hash)
          render_inline(Component.new(hash)) do |list|
            ITEMS.each { |value, label| list.with_item(value: value) { label } }
          end
        end

        # The chips of the field, without the template's blank one.
        def chips(rendered)
          rendered.css('[data-slot="combobox-chips"] > [data-slot="combobox-chip"]')
        end
      end
    end
  end
end
