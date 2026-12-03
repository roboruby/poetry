# frozen_string_literal: true

require "test_helper"

module Poetry
  module Ui
    module SensitiveInput
      # A secret behind a mask. With a value the real input is inert and the
      # mask is the control a person reaches; with none the input is.
      class ComponentTest < ViewComponent::TestCase
        OPTIONAL = %w[value placeholder aria-label aria-invalid aria-describedby disabled required readonly aria-hidden
                      tabindex].freeze

        def test_an_empty_field_is_a_password_input_a_person_types_into
          root = field(name: "api_key")
          input = root.at_css("input")
          mask = root.at_css('[data-slot="sensitive-input-mask"]')
          classes = "#{Input::Style.css(class: InputGroup::Style.css(:control_input))} #{Style.css(:input)}"

          assert_equal %w[password api_key input-group-control off false],
                       input.to_h.values_at("type", "name", "data-slot", "autocomplete", "spellcheck")
          assert_empty(OPTIONAL.select { |name| input.key?(name) })
          assert_equal ["empty", Style.css, false, classes],
                       [root["data-state"], root["class"], root.key?("data-disabled"), input["class"]]
          assert_empty(%w[role tabindex aria-label aria-describedby].select { |name| mask.key?(name) })
        end

        def test_a_field_with_a_value_is_masked_and_the_mask_is_the_button_that_reveals_it
          root = field(name: "api_key", id: "key", value: "sk-123", label: "API key")
          input = root.at_css("input")
          mask = root.at_css('[data-slot="sensitive-input-mask"]')

          assert_equal "masked", root["data-state"]
          assert_equal ["sk-123", "true", "-1", true], [*input.to_h.values_at("value", "aria-hidden", "tabindex"),
                                                        input.key?("readonly")]
          assert_equal ["button", "0", I18n.t("poetry.sensitive_input.masked_label", label: "API key"), "key-hint"],
                       mask.to_h.values_at("role", "tabindex", "aria-label", "aria-describedby")
          assert_equal ["key-hint", "sr-only", I18n.t("poetry.sensitive_input.hint")],
                       [*root.at_css("#key-hint").to_h.values_at("id", "class"), root.at_css("#key-hint").text]
        end

        def test_a_masked_field_with_no_label_is_named_by_the_fallback_and_a_disabled_one_leaves_the_tab_order
          mask = field(name: "k", value: "sk", disabled: true).at_css('[data-slot="sensitive-input-mask"]')
          root = field(name: "k", value: "sk", disabled: true)

          assert_equal [I18n.t("poetry.sensitive_input.masked_fallback"), "-1"],
                       mask.to_h.values_at("aria-label", "tabindex")
          assert_equal ["", true], [root["data-disabled"], root.at_css("input").key?("disabled")]
        end

        def test_what_it_is_given_is_on_the_input
          input = field(name: "k", placeholder: "sk-", label: "API key", described_by: "k-hint", required: true,
                        readonly: true).at_css("input")

          assert_equal ["sk-", "API key", "k-hint"],
                       input.to_h.values_at("placeholder", "aria-label", "aria-describedby")
          assert_equal [true, true, false], [input.key?("required"), input.key?("readonly"), input.key?("aria-hidden")]
        end

        def test_a_blank_placeholder_label_or_hint_id_is_no_attribute
          input = field(name: "k", value: "", placeholder: " ", label: "", described_by: " ").at_css("input")

          assert_empty(OPTIONAL.select { |name| input.key?(name) })
        end

        # A disabled control is out of the form: nothing about it is announced as wrong.
        def test_an_invalid_field_says_so_unless_it_is_disabled
          said = [{ invalid: true }, { invalid: true, disabled: true }, { disabled: true }, {}].map do |states|
            field(name: "k", **states).at_css("input")["aria-invalid"]
          end

          assert_equal ["true", nil, nil, nil], said
        end

        def test_the_eye_is_hidden_until_the_value_is_revealed_and_the_copy_button_is_there_only_when_asked
          plain = field(name: "k", id: "key", value: "sk")
          copying = field(name: "k", value: "sk", copy: true)
          eye = plain.at_css('[data-slot="sensitive-input-toggle"]')
          copy = copying.at_css('[data-slot="clipboard-text-copy"]')

          assert_equal [I18n.t("poetry.sensitive_input.hide"), "key", true, false],
                       [eye["aria-label"], eye["aria-controls"], eye.key?("hidden"), eye.key?("tabindex")]
          assert_nil plain.at_css('[data-slot="clipboard-text-copy"]')
          assert_equal [I18n.t("poetry.clipboard_text.copy"), false, false],
                       [copy["aria-label"], copy.key?("hidden"), copy.key?("tabindex")]
          assert_equal 2, copy.css("svg").size, "the copy glyph and the tick that follows it"
        end

        def test_the_controllers_are_given_the_words_they_announce
          root = field(name: "k", value: "sk", copy: true)

          assert_equal I18n.t("poetry.sensitive_input.hidden"),
                       root["data-poetry--core--sensitive-input-hidden-message-value"]
          assert_equal I18n.t("poetry.clipboard_text.copied"), root["data-poetry--core--clipboard-text-message-value"]
        end

        def test_the_group_wears_its_own_classes_and_one_trailing_cell
          root = field(name: "k")
          group = root.element_children.first
          addons = group.css('[data-slot="input-group-addon"]')

          assert_equal InputGroup::Style.css(class: Style.css(:group)), group["class"]
          assert_equal(%w[inline-end], addons.map { |addon| addon["data-align"] })
        end

        private

        # The root of a rendered field.
        def field(**)
          render_inline(Component.new(**)).at_css('[data-slot="sensitive-input"]')
        end
      end
    end
  end
end
