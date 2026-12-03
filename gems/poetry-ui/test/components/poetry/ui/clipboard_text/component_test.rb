# frozen_string_literal: true

require "test_helper"

module Poetry
  module Ui
    module ClipboardText
      # A value shown read-only beside the button that copies it.
      class ComponentTest < ViewComponent::TestCase
        VALUE = "data-poetry--core--clipboard-text-"

        def test_the_value_is_shown_in_a_read_only_input_that_names_nothing_more
          root = field(value: "gem install poetry-ui")
          input = root.at_css("input")
          classes = "#{Input::Style.css(class: InputGroup::Style.css(:control_input))} #{Style.css(:input)}"

          assert_equal ["text", "gem install poetry-ui", "input-group-control", "off", "false", classes],
                       input.to_h.values_at("type", "value", "data-slot", "autocomplete", "spellcheck", "class")
          assert_equal [true, false, false, false],
                       [input.key?("readonly"), input.key?("aria-label"), input.key?("aria-describedby"),
                        input.key?("disabled")]
          assert_equal [Style.css, I18n.t("poetry.clipboard_text.copied"), false],
                       [root["class"], root["#{VALUE}message-value"], root.key?("#{VALUE}text-value")]
        end

        def test_what_it_is_given_is_on_the_input_and_the_text_to_copy_goes_to_the_controller
          root = field(value: "sk-...", text_to_copy: "sk-123", id: "key", label: "API key", described_by: "key-hint",
                       disabled: true)
          input = root.at_css("input")

          assert_equal ["key", "API key", "key-hint", true],
                       [*input.to_h.values_at("id", "aria-label", "aria-describedby"), input.key?("disabled")]
          assert_equal "sk-123", root["#{VALUE}text-value"]
        end

        def test_a_blank_label_or_hint_id_is_no_attribute
          input = field(value: "x", label: " ", described_by: "").at_css("input")

          assert_equal [false, false], [input.key?("aria-label"), input.key?("aria-describedby")]
        end

        def test_the_copy_button_names_itself_controls_the_input_and_is_disabled_with_it
          free = field(value: "x", id: "cmd").at_css('[data-slot="clipboard-text-copy"]')
          disabled = field(value: "x", disabled: true).at_css('[data-slot="clipboard-text-copy"]')

          assert_equal [I18n.t("poetry.clipboard_text.copy"), "cmd", "ghost", "icon-xs"],
                       free.to_h.values_at("aria-label", "aria-controls", "data-variant", "data-size")
          assert_equal [false, true], [free.key?("disabled"), disabled.key?("disabled")]
          assert_empty InputGroup::Style.css(:button_icon_xs).split - free["class"].split
          assert_equal 2, free.css("svg").size, "the copy glyph and the tick that follows it"
        end

        def test_the_group_holds_the_input_and_one_trailing_cell
          root = field(value: "x")
          group = root.at_css('[role="group"]')
          addon = group.at_css('[data-slot="input-group-addon"]')

          assert_equal InputGroup::Style.css, group["class"]
          assert_equal ["inline-end", InputGroup::Style.css(:addon, class: InputGroup::Style.css(:addon_inline_end))],
                       addon.to_h.values_at("data-align", "class")
        end

        def test_an_input_with_no_id_given_has_one_the_button_can_point_at
          root = field(value: "x")
          id = root.at_css("input")["id"]

          assert_match(/\Apoetry-clipboard-text-\h+\z/, id)
          assert_equal id, root.at_css('[data-slot="clipboard-text-copy"]')["aria-controls"]
        end

        private

        # The root of a rendered field.
        def field(**)
          render_inline(Component.new(**)).at_css('[data-slot="clipboard-text"]')
        end
      end
    end
  end
end
