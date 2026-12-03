# frozen_string_literal: true

require "test_helper"

module Poetry
  module Ui
    module NativeSelect
      # The styled native select: what it is given is on the select itself.
      class ComponentTest < ViewComponent::TestCase
        OPTIONAL = %w[name id aria-label aria-describedby disabled aria-invalid].freeze

        def test_a_bare_select_says_nothing_it_was_not_given
          select = control(options: %w[pt es])

          assert_equal ["native-select", Style.css(:select)], select.to_h.values_at("data-slot", "class")
          assert_empty(OPTIONAL.select { |name| select.key?(name) })
        end

        def test_what_it_is_given_is_on_the_select
          select = control(options: %w[pt], name: "country", id: "where", label: "Country", described_by: "where-hint",
                           disabled: true, invalid: true)

          assert_equal %w[country where Country where-hint true],
                       select.to_h.values_at("name", "id", "aria-label", "aria-describedby", "aria-invalid")
          assert select.key?("disabled")
        end

        def test_a_blank_name_id_label_or_hint_id_is_no_attribute
          select = control(options: %w[pt], name: "", id: " ", label: "", described_by: " ")

          assert_empty(OPTIONAL.select { |name| select.key?(name) })
        end

        def test_aria_given_flat_or_nested_lands_on_the_select
          select = control(options: %w[pt], "aria-required": "true", aria: { labelledby: "where-label" })

          assert_equal %w[true where-label], select.to_h.values_at("aria-required", "aria-labelledby")
        end

        def test_an_option_is_a_pair_or_a_bare_value_and_the_selected_one_alone_says_so
          select = control(options: [%w[Portugal pt], "es", 7], selected: 7)
          options = select.css("option")

          assert_equal([%w[Portugal pt], %w[es es], %w[7 7]], options.map { |option| [option.text, option["value"]] })
          assert_equal([false, false, true], options.map { |option| option.key?("selected") })
          assert_empty control(options: %w[pt es]).css("option[selected]")
        end

        private

        # The rendered select.
        def control(**)
          render_inline(Component.new(**)).at_css("select")
        end
      end
    end
  end
end
