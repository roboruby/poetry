# frozen_string_literal: true

require "test_helper"

module Poetry
  module Ui
    module SearchField
      # The search input, its states, and the clear button that shows only
      # while there is something to clear.
      class ComponentTest < ViewComponent::TestCase
        OPTIONAL = %w[value placeholder aria-label aria-invalid aria-describedby disabled readonly required].freeze

        def test_a_bare_field_is_a_search_input_with_its_name_and_nothing_else
          root = field(name: "q")
          input = root.at_css("input")
          classes = "#{Input::Style.css(class: InputGroup::Style.css(:control_input))} #{Style.css(:input)}"

          assert_equal %w[search q input-group-control off off false],
                       input.to_h.values_at("type", "name", "data-slot", "autocomplete", "autocorrect", "spellcheck")
          assert_empty(OPTIONAL.select { |name| input.key?(name) })
          assert_equal [Style.css, classes], [root["class"], input["class"]]
        end

        def test_what_it_is_given_is_on_the_input
          input = field(name: "q", id: "find", value: "ruby", placeholder: "Search", label: "Search the docs",
                        described_by: "find-hint", required: true, readonly: true, disabled: true).at_css("input")

          assert_equal ["find", "ruby", "Search", "Search the docs", "find-hint"],
                       input.to_h.values_at("id", "value", "placeholder", "aria-label", "aria-describedby")
          assert_equal([true, true, true], %w[required readonly disabled].map { |name| input.key?(name) })
        end

        def test_a_blank_placeholder_label_or_hint_id_is_no_attribute
          input = field(name: "q", value: "", placeholder: " ", label: "", described_by: " ").at_css("input")

          assert_empty(OPTIONAL.select { |name| input.key?(name) })
        end

        # A disabled control is out of the form: nothing about it is announced as wrong.
        def test_an_invalid_field_says_so_unless_it_is_disabled
          said = [{ invalid: true }, { invalid: true, disabled: true }, { disabled: true }, {}].map do |states|
            field(name: "q", **states).at_css("input")["aria-invalid"]
          end

          assert_equal ["true", nil, nil, nil], said
        end

        # A disabled field keeps its clear button (disabled, see below); a
        # read-only one has nothing to clear.
        def test_the_field_is_marked_empty_and_the_clear_button_hidden_until_there_is_a_query
          shown = [{}, { value: "ruby" }, { value: "ruby", readonly: true },
                   { value: "ruby", disabled: true }].map do |given|
            root = field(name: "q", **given)
            [root.key?("data-empty"), root.at_css('[data-slot="search-field-clear"]').key?("hidden")]
          end

          assert_equal [[true, true], [false, false], [false, true], [false, false]], shown
        end

        # The group a reader enters says the field is unavailable.
        def test_a_disabled_field_disables_its_group
          groups = [{ disabled: true }, { readonly: true }, {}].map do |states|
            group = field(name: "q", **states).at_css('[role="group"]')
            [group["data-slot"], group["aria-disabled"]]
          end

          assert_equal [%w[search-field-group true], ["search-field-group", nil], ["search-field-group", nil]],
                       groups
        end

        def test_the_clear_button_names_itself_controls_the_input_and_is_off_the_tab_order
          root = field(name: "q", id: "find", value: "ruby", disabled: true)
          button = root.at_css('[data-slot="search-field-clear"]')
          free = field(name: "q", value: "ruby").at_css('[data-slot="search-field-clear"]')

          assert_equal [I18n.t("poetry.search_field.clear"), "find", "-1", "ghost", "icon-xs"],
                       button.to_h.values_at("aria-label", "aria-controls", "tabindex", "data-variant", "data-size")
          assert_equal [true, false], [button.key?("disabled"), free.key?("disabled")]
          assert_empty InputGroup::Style.css(:button_icon_xs).split - button["class"].split
        end

        def test_the_group_holds_the_glyph_before_the_input_and_the_button_after
          root = field(name: "q")
          group = root.at_css('[role="group"]')
          addons = group.css('[data-slot="input-group-addon"]')

          assert_equal InputGroup::Style.css, group["class"]
          assert_equal(%w[inline-start inline-end], addons.map { |addon| addon["data-align"] })
          assert_equal InputGroup::Style.css(:addon, class: InputGroup::Style.css(:addon_inline_start)),
                       addons.first["class"]
          assert_equal %w[div input div], group.element_children.map(&:name)
          assert addons.first.at_css("svg"), "the search glyph"
        end

        def test_an_input_with_no_id_given_has_one_the_clear_button_can_point_at
          root = field(name: "q", value: "ruby")
          id = root.at_css("input")["id"]

          assert_match(/\Apoetry-search-field-\h+\z/, id)
          assert_equal id, root.at_css('[data-slot="search-field-clear"]')["aria-controls"]
        end

        private

        # The root of a rendered field.
        def field(**)
          render_inline(Component.new(**)).at_css('[data-slot="search-field"]')
        end
      end
    end
  end
end
