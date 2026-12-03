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
      end
    end
  end
end
