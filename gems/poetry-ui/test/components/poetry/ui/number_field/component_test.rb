# frozen_string_literal: true

require "test_helper"

module Poetry
  module Ui
    module NumberField
      class ComponentTest < ViewComponent::TestCase
        CURRENCY = { style: "currency", currency: "USD" }.freeze

        def doc(html)
          Nokogiri::HTML5.fragment(html)
        end

        VALUE = "data-poetry--core--number-field-"
        VISIBLE = %w[placeholder value aria-label aria-invalid aria-describedby disabled readonly required].freeze

        # The visible input shows the formatted number; the hidden one is what a form posts.
        def test_a_bare_field_is_a_text_input_beside_a_hidden_number_with_its_name
          root = field(name: "quantity")
          visible, hidden = inputs(root)

          assert_equal ["text", "decimal", "input-group-control", I18n.t("poetry.number_field.roledescription")],
                       visible.to_h.values_at("type", "inputmode", "data-slot", "aria-roledescription")
          assert_empty(VISIBLE.select { |name| visible.key?(name) })
          assert_equal %w[number quantity -1 true 1],
                       hidden.to_h.values_at("type", "name", "tabindex", "aria-hidden", "step")
          assert_empty(%w[value min max disabled required].select { |name| hidden.key?(name) })
          assert_equal [Style.css, []], [root["class"], %w[data-disabled data-invalid data-filled].select do |n|
            root.key?(n)
          end]
        end

        def test_what_it_is_given_is_on_both_inputs_and_the_states_on_the_root
          root = field(name: "q", id: "qty", value: 5, min: 1, max: 9.5, placeholder: "0", label: "Quantity",
                       described_by: "qty-hint", required: true, readonly: true, disabled: true, invalid: true)
          visible, hidden = inputs(root)

          assert_equal %w[qty 5 0 Quantity qty-hint],
                       visible.to_h.values_at("id", "value", "placeholder", "aria-label", "aria-describedby")
          assert_equal([true, true, true], %w[disabled readonly required].map { |name| visible.key?(name) })
          assert_equal %w[5 1 9.5], hidden.to_h.values_at("value", "min", "max")
          assert_equal [true, true, false], [hidden.key?("disabled"), hidden.key?("required"), hidden.key?("readonly")]
          assert_equal(["", "", ""], %w[data-disabled data-invalid data-filled].map { |name| root[name] })
        end

        def test_each_bound_is_written_alone_and_told_to_the_controller
          floor = field(name: "q", min: 2)
          ceiling = field(name: "q", max: 8)

          assert_equal ["2", nil, "2", nil],
                       [*inputs(floor).last.to_h.values_at("min", "max"), floor["#{VALUE}min-value"],
                        floor["#{VALUE}max-value"]]
          assert_equal [nil, "8", nil, "8"],
                       [*inputs(ceiling).last.to_h.values_at("min", "max"), ceiling["#{VALUE}min-value"],
                        ceiling["#{VALUE}max-value"]]
          assert_equal %w[10 0.1], floor.to_h.values_at("#{VALUE}large-step-value", "#{VALUE}small-step-value")
        end

        def test_a_blank_placeholder_label_or_hint_id_is_no_attribute
          visible = inputs(field(name: "q", value: "", placeholder: " ", label: "", described_by: " ")).first

          assert_empty(VISIBLE.select { |name| visible.key?(name) })
        end

        # A disabled control is out of the form: nothing about it is announced as wrong.
        def test_an_invalid_field_says_so_unless_it_is_disabled
          said = [{ invalid: true }, { invalid: true, disabled: true }, { disabled: true }, {}].map do |states|
            inputs(field(name: "q", **states)).first["aria-invalid"]
          end

          assert_equal ["true", nil, nil, nil], said
        end

        # The group a reader enters says the field is unavailable.
        def test_a_disabled_field_disables_its_group
          groups = [{ disabled: true }, {}].map do |states|
            group = field(name: "q", **states).at_css('[role="group"]')
            [group["data-slot"], group["aria-disabled"]]
          end

          assert_equal [%w[number-field-group true], ["number-field-group", nil]], groups
        end

        def test_a_value_is_a_number_or_text_that_reads_as_one
          given = [5, "-2.5", BigDecimal("3.5"), 7.0, 1e20]
          written = given.map { |value| inputs(field(name: "q", value: value)).last["value"] }
          error = assert_raises(ArgumentError) { Component.new(name: "q", value: "1e3") }

          assert_equal %w[5 -2.5 3.5 7 100000000000000000000], written
          assert_equal 'value: must be a number (got "1e3")', error.message
          assert_raises(ArgumentError) { Component.new(name: "q", value: "5 apples") }
        end

        def test_the_digit_keyboard_is_for_whole_numbers_from_zero_up_shown_as_they_are
          modes = [{ min: 0 }, { min: 3 }, {}, { min: -1 }, { min: 0.5 }, { min: 0, step: 0.5 }, { min: 0, step: 2 },
                   { min: 0, format: CURRENCY }].map { |given| inputs(field(name: "q", **given)).first["inputmode"] }

          assert_equal %w[numeric numeric decimal decimal decimal decimal numeric decimal], modes
        end

        def test_the_steppers_take_one_away_and_add_one_and_point_at_the_visible_input
          root = field(name: "q", id: "qty")
          steppers = root.css("button")

          assert_equal(%w[number-field-decrement number-field-increment], steppers.map { |button| button["data-slot"] })
          assert_equal([I18n.t("poetry.number_field.decrement"), I18n.t("poetry.number_field.increment")],
                       steppers.map { |button| button["aria-label"] })
          assert_equal([%w[qty -1], %w[qty -1]], steppers.map do |button|
            button.to_h.values_at("aria-controls", "tabindex")
          end)
          assert_equal([1, 2], steppers.map { |button| button.css("svg > *").size }, "a minus, then a plus")
        end

        # Three fields' steppers read apart: each is named after its field.
        def test_the_steppers_are_named_after_the_field_they_belong_to
          names = [{ label: "Quantity" }, { label: "Seats", disabled: true }].map do |given|
            field(name: "q", **given).css("button").map { |button| button["aria-label"] }
          end

          assert_equal [["Decrease Quantity", "Increase Quantity"], ["Decrease Seats", "Increase Seats"]], names
        end

        # A Field's label or a Label pointing at the input is read by the
        # controller, which fills these templates with it.
        def test_the_controller_is_handed_the_steppers_names_to_fill_with_the_label
          templates = JSON.parse(field(name: "q")["#{VALUE}stepper-labels-value"])
          filled = templates.transform_values { |template| template.sub("%{label}", "Guests") } # rubocop:disable Style/FormatStringToken

          assert_equal %w[increment decrement], templates.keys
          assert_equal(%w[increment decrement].to_h do |direction|
            [direction, I18n.t("poetry.number_field.#{direction}_field", label: "Guests")]
          end, filled)
          assert_equal "Increase Guests", filled["increment"]
        end

        # The browser holds what is typed to the hidden input's step.
        def test_a_step_is_the_increment_and_the_grain_the_browser_holds_a_value_to
          fragment = doc(render_inline(Component.new(name: "opacity", min: 0, step: 0.25)).to_html)
          root = fragment.at_css('[data-slot="number-field"]')

          assert_equal "0.25", fragment.at_css('input[type="number"]')["step"]
          assert_equal "0.25", root["data-poetry--core--number-field-step-value"]
          assert_equal "decimal", fragment.at_css("input[inputmode]")["inputmode"]
        end

        def test_a_step_of_any_takes_every_fraction_and_leaves_the_arrows_moving_by_one
          [:any, "any"].each do |step|
            fragment = doc(render_inline(Component.new(name: "price", min: 0, step: step)).to_html)
            root = fragment.at_css('[data-slot="number-field"]')

            assert_equal "any", fragment.at_css('input[type="number"]')["step"]
            assert_equal "1", root["data-poetry--core--number-field-step-value"]
            assert_equal "decimal", fragment.at_css("input[inputmode]")["inputmode"], "fractions need the full keyboard"
          end
        end

        def test_whole_steps_from_zero_up_take_the_digit_keyboard
          fragment = doc(render_inline(Component.new(name: "quantity", min: 0)).to_html)

          assert_equal "1", fragment.at_css('input[type="number"]')["step"]
          assert_equal "numeric", fragment.at_css("input[inputmode]")["inputmode"]
        end

        def test_the_display_format_reaches_the_controller_as_json
          fragment = doc(render_inline(Component.new(name: "price", format: CURRENCY)).to_html)
          root = fragment.css('[data-controller~="poetry--core--number-field"]').first

          assert_equal CURRENCY.to_json, root["data-poetry--core--number-field-format-value"]
          assert_equal "decimal", fragment.css("input[inputmode]").first["inputmode"]
        end

        # Rails asks what it renders for `format` and reads the answer as
        # the format of the template. A render that goes through the
        # renderer asks, as a render from a controller does, so the
        # option's Hash is never what the component answers with.
        def test_a_display_format_renders_through_the_renderer
          component = Component.new(name: "price", format: CURRENCY)

          html = vc_test_controller.view_context.render(renderable: component)

          assert_includes html, "data-poetry--core--number-field-format-value"
          assert_nil component.format
          assert_equal CURRENCY.stringify_keys, component.number_format
        end

        def test_a_format_that_is_not_a_hash_is_refused
          error = assert_raises(ArgumentError) do
            render_inline(Component.new(name: "price", format: "currency"))
          end

          assert_match(/format: takes an Intl\.NumberFormatOptions Hash/, error.message)
        end

        private

        # The root of a rendered field.
        def field(**)
          render_inline(Component.new(**)).at_css('[data-slot="number-field"]')
        end

        # A field's visible input and its hidden one.
        def inputs(root)
          [root.at_css('input[type="text"]'), root.at_css('input[type="number"]')]
        end
      end
    end
  end
end
