# frozen_string_literal: true

require "test_helper"

module Poetry
  module Ui
    module Combobox
      # What an item, a group and a separator say; how the combobox is named;
      # and that a plain one says nothing it was not given. ComponentTest
      # holds the anatomy, MultipleTest the combobox that takes several.
      class OptionsTest < ViewComponent::TestCase
        ITEMS = { "next.js" => "Next.js", "sveltekit" => "SvelteKit", "remix" => "Remix" }.freeze
        LETTERS = lambda do |list|
          list.with_group(heading: "One") { |group| group.with_item(value: "a") { "A" } }
          list.with_group(heading: "Two", class: "letters", always_render: true) do |group|
            group.with_item(value: "b") { "B" }
          end
        end

        # -- items -----------------------------------------------------------------

        def test_one_item_takes_the_highlight_and_no_more
          skipping = lambda do |list|
            list.with_item(value: "a", disabled: true) { "A" }
            list.with_item(value: "b") { "B" }
            list.with_item(value: "c") { "C" }
          end

          assert_equal %w[next.js], highlighted(combobox)
          assert_equal %w[remix], highlighted(combobox(value: "remix"))
          assert_equal %w[b], highlighted(combobox(&skipping))
        end

        def test_an_item_is_selected_by_its_whole_value_and_none_is_when_nothing_is_chosen
          rendered = combobox(value: "next.js") do |list|
            list.with_item(value: "next") { "Next" }
            list.with_item(value: "next.js") { "Next.js" }
          end

          assert_equal(%w[false true], rendered.css('[data-slot="combobox-item"]').map { |item| item["aria-selected"] })
          assert_equal(%w[false], combobox.css('[data-slot="combobox-item"]').map { |item| item["aria-selected"] }.uniq)
          assert_empty combobox.css("[data-selected]")
        end

        def test_a_plain_item_says_nothing_it_was_not_given
          unasked = %w[aria-disabled data-disabled data-text-value data-keywords data-filter-value data-always-render]

          assert_empty(combobox.css('[data-slot="combobox-item"]').flat_map { |item| item.attributes.keys & unasked })
        end

        def test_an_item_carries_its_keywords_and_stays_when_asked_to
          item = combobox { |list| list.with_item(value: "a", keywords: %i[x y], always_render: true) { "A" } }
                 .at_css('[data-slot="combobox-item"]')

          assert_equal ["x y", ""], item.to_h.values_at("data-keywords", "data-always-render")
        end

        def test_a_disabled_item_is_a_disabled_native_option
          options = combobox(value: "remix") do |list|
            list.with_item(value: "next.js") { "Next.js" }
            list.with_item(value: "sveltekit", disabled: true) { "SvelteKit" }
            list.with_item(value: "remix") { "Remix" }
          end.css("select option")

          assert_equal([false, true, false], options.map { |option| option.key?("disabled") })
          assert_equal([false, false, true], options.map { |option| option.key?("selected") })
        end

        def test_a_separator_is_an_empty_rule_hidden_from_a_screen_reader
          rule = combobox do |list|
            list.with_item(value: "a") { "A" }
            list.with_separator(class: "my-2", id: "rule")
          end.at_css('[data-slot="combobox-separator"]')

          assert_equal ["true", "rule", 0], [rule["aria-hidden"], rule["id"], rule.children.size]
          assert_includes rule["class"].split, "my-2"
        end

        # -- groups ------------------------------------------------------------------

        def test_a_group_hands_the_chosen_value_to_its_items
          rendered = combobox(value: "b") do |list|
            list.with_group(heading: "Letters") do |group|
              group.with_item(value: "a") { "A" }
              group.with_item(value: "b") { "B" }
            end
          end

          assert_equal(%w[false true], rendered.css('[data-slot="combobox-item"]').map { |item| item["aria-selected"] })
          assert_equal %w[b], highlighted(rendered)
        end

        def test_a_group_carries_the_callers_class_or_none_and_stays_when_asked_to
          one, two = combobox(&LETTERS).css('[data-slot="combobox-group"]')

          assert_equal [false, false], [one.key?("class"), one.key?("data-always-render")]
          assert_equal ["letters", ""], two.to_h.values_at("class", "data-always-render")
        end

        def test_a_callers_class_on_an_item_is_written_once_after_the_styles_own
          item = combobox { |list| list.with_item(value: "a", class: "letter w-10") { "A" } }
                 .at_css('[data-slot="combobox-item"]')

          assert_equal %w[letter w-10], item["class"].split.last(2)
          assert_equal 1, item["class"].split.count("letter")
          refute_includes item["class"].split, Style.css(:item_fill)
          assert_includes combobox.at_css('[data-slot="combobox-item"]')["class"].split, Style.css(:item_fill)
        end

        def test_each_group_is_labelled_by_a_heading_of_its_own
          rendered = combobox(&LETTERS)
          ids = rendered.css('[data-slot="combobox-label"]').map { |heading| heading["id"] }

          assert_equal 2, ids.uniq.size
          assert_empty(ids.grep_v(/\Apoetry-combobox-group-\h+-heading\z/))
          assert_equal(ids, rendered.css('[data-slot="combobox-group"]').map { |group| group["aria-labelledby"] })
        end

        # -- ids, names and the caller's own attributes ----------------------------------

        def test_with_no_id_given_every_part_hangs_from_one_made_for_it
          rendered = combobox
          trigger = rendered.at_css('[data-slot="combobox-trigger"]')
          id = trigger["id"]

          assert_match(/\Apoetry-combobox-\h+\z/, id)
          assert_equal ["#{id}-list", "#{id}-list", "#{id}-content", "#{id}-native", "#{id}-input", "#{id}-item-0"],
                       [trigger["aria-controls"], rendered.at_css('[role="listbox"]')["id"],
                        rendered.at_css('[data-slot="combobox-content"]')["id"], rendered.at_css("select")["id"],
                        rendered.at_css('[data-slot="combobox-input"]')["id"],
                        rendered.at_css('[data-slot="combobox-item"]')["id"]]
        end

        # The list takes the combobox's own name, never the trigger's text.
        # Named by a label[for], it keeps the generic list label until the
        # controller points it at that label.
        def test_the_list_is_named_as_the_combobox_is
          names = [{ "aria-labelledby": "lbl" }, { "aria-label": "Framework" }, { id: "framework" }].map do |given|
            named(**given).at_css('[role="listbox"]').to_h.values_at("aria-labelledby", "aria-label")
          end

          assert_equal [["lbl", nil], [nil, "Framework"], [nil, I18n.t("poetry.command.list_label")]], names
        end

        def test_any_spelling_of_an_aria_name_names_it_and_lands_on_the_trigger
          names = { { "aria-labelledby": "lbl" } => %w[aria-labelledby lbl],
                    { aria: { labelledby: "lbl" } } => %w[aria-labelledby lbl],
                    { aria: { label: "Framework" } } => %w[aria-label Framework] }

          names.each do |given, (attribute, value)|
            rendered = named(**given)

            assert_equal value, rendered.at_css('[data-slot="combobox-trigger"]')[attribute], given.inspect
            refute rendered.at_css('[data-slot="combobox"]').key?(attribute), given.inspect
          end
        end

        def test_a_callers_own_attributes_stay_on_the_root
          rendered = combobox(class: "mt-2", "data-testid": "framework")
          root = rendered.at_css('[data-slot="combobox"]')

          assert_equal [true, "framework"], [root["class"].split.include?("mt-2"), root["data-testid"]]
          assert_equal 1, rendered.css("[data-testid]").size
        end

        # -- a plain combobox, and one told more -------------------------------------------

        def test_a_plain_combobox_says_nothing_it_was_not_given
          rendered = combobox(show_clear: true)

          assert_empty rendered.css("[disabled], [required], [multiple], [dir], [aria-multiselectable], [data-chips]")
          assert_empty rendered.css('[data-slot="combobox-chips"], template')
          assert_equal %w[poetry--core--combobox poetry--core--popper],
                       rendered.at_css('[data-slot="combobox"]')["data-controller"].split
        end

        def test_required_is_the_native_selects_and_a_direction_is_the_roots
          rendered = combobox(required: true, dir: :rtl)

          assert_equal(%w[combobox-native], rendered.css("[required]").map { |node| node["data-slot"] })
          assert_equal(%w[combobox], rendered.css("[dir]").map { |node| node["data-slot"] })
        end

        def test_a_disabled_combobox_disables_the_select_the_trigger_the_clear_button_and_the_filter
          disabled = combobox(disabled: true, show_clear: true).css("[disabled]").map { |node| node["data-slot"] }

          assert_equal %w[combobox-native combobox-trigger combobox-clear combobox-input], disabled
        end

        def test_the_trigger_is_as_wide_as_the_style_says_unless_told
          classes = ->(**given) { combobox(**given).at_css('[data-slot="combobox-trigger"]')["class"].split }

          assert_includes classes.call, Style.css(:default_width)
          refute_includes classes.call(width: "w-80"), Style.css(:default_width)
        end

        def test_a_placeholder_is_written_where_it_is_given_and_a_blank_one_is_no_attribute
          given = combobox(placeholder: "Pick one", search_placeholder: "Search")
          blank = combobox(placeholder: "", search_placeholder: "")
          read = lambda do |rendered|
            [rendered.at_css('[data-slot="combobox-value"]')["data-placeholder"],
             rendered.at_css('[data-slot="combobox-input"]')["placeholder"]]
          end

          assert_equal ["Pick one", "Search"], read.call(given)
          assert_equal [nil, nil], read.call(blank)
        end

        def test_the_filter_points_at_the_highlighted_option_or_at_none
          rendered = combobox(value: "remix")
          none = combobox { |list| list.with_item(value: "a", disabled: true) { "A" } }

          assert_equal rendered.at_css("[data-highlighted]")["id"],
                       rendered.at_css('[data-slot="combobox-input"]')["aria-activedescendant"]
          refute none.at_css('[data-slot="combobox-input"]').key?("aria-activedescendant")
        end

        # -- what a form posts -----------------------------------------------------------------

        def test_the_blank_native_option_is_there_whenever_the_select_can_rest_on_nothing
          values = ->(**given) { combobox(**given).css("select option").map { |option| option["value"] } }

          assert_equal ITEMS.keys, values.call(value: "remix")
          assert_equal ["", *ITEMS.keys], values.call
          assert_equal ["", *ITEMS.keys], values.call(value: "remix", placeholder: "Pick one")
          assert_equal ["", *ITEMS.keys], values.call(value: "remix", show_clear: true)
        end

        def test_the_native_select_rests_on_the_chosen_option_or_on_the_blank_one
          chosen = ->(**given) { combobox(**given).css("select option[selected]").map { |option| option["value"] } }

          assert_equal [""], chosen.call
          assert_equal [""], chosen.call(value: "gone")
          assert_equal %w[remix], chosen.call(value: "remix", placeholder: "Pick one")
          assert_equal "framework", combobox(name: "framework").at_css("select")["name"]
        end

        # -- the rows only the host or the controller shows ---------------------------------------

        def test_the_loading_row_is_hidden_and_holds_the_words_then_the_slot
          loading = combobox do |list|
            list.with_item(value: "a") { "A" }
            list.with_loading { "Spinner" }
          end.at_css('[data-slot="combobox-loading"]')

          assert loading.key?("hidden")
          assert_equal %w[option true], loading.to_h.values_at("role", "aria-disabled")
          assert_equal "#{I18n.t("poetry.command.loading")}Spinner", loading.text.strip
          assert_equal I18n.t("poetry.command.loading"), combobox.at_css('[data-slot="combobox-loading"]').text.strip
        end

        def test_the_status_region_starts_empty
          status = combobox.at_css('[data-slot="combobox-status"]')

          assert_equal ["status", "polite", 0], [status["role"], status["aria-live"], status.children.size]
        end

        private

        # A rendered single combobox, named.
        def combobox(**, &)
          named("aria-label": "Framework", **, &)
        end

        # A rendered single combobox with the three frameworks, or the block's.
        def named(**given, &block)
          block ||= ->(list) { ITEMS.each { |value, label| list.with_item(value: value) { label } } }
          render_inline(Component.new(**given), &block)
        end

        # The values of the highlighted items.
        def highlighted(rendered)
          rendered.css("[data-highlighted]").map { |item| item["data-value"] }
        end
      end
    end
  end
end
