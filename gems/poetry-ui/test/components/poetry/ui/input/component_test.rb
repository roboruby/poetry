# frozen_string_literal: true

require "test_helper"

module Poetry
  module Ui
    module Input
      # The native input: what it is given is on it, and nothing it was not given.
      class ComponentTest < ViewComponent::TestCase
        OPTIONAL = %w[name value placeholder disabled aria-invalid data-controller].freeze

        def test_a_bare_input_is_a_text_input_with_nothing_else_said
          input = field

          assert_equal %w[text input], input.to_h.values_at("type", "data-slot")
          assert_empty(OPTIONAL.select { |name| input.key?(name) })
        end

        def test_what_it_is_given_is_on_it
          input = field(type: :email, name: "email", value: "a@b.c", placeholder: "you@example.com", disabled: true,
                        invalid: true)

          assert_equal ["email", "email", "a@b.c", "you@example.com", "true"],
                       input.to_h.values_at("type", "name", "value", "placeholder", "aria-invalid")
          assert input.key?("disabled")
        end

        def test_a_blank_name_value_or_placeholder_is_no_attribute
          input = field(name: "", value: "", placeholder: " ")

          assert_empty(OPTIONAL.select { |name| input.key?(name) })
        end

        def test_a_mask_wires_the_mask_controller_with_its_pattern
          input = field(name: "phone", mask: "(###) ###-####")

          assert_equal ["poetry--core--mask", "(###) ###-####"],
                       input.to_h.values_at("data-controller", "data-poetry--core--mask-mask-value")
          refute field(name: "phone", mask: "").key?("data-controller")
        end

        private

        # The rendered input.
        def field(**)
          render_inline(Component.new(**)).at_css("input")
        end
      end
    end
  end
end
