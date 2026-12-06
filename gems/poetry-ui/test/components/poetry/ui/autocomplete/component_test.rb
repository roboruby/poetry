# frozen_string_literal: true

require "test_helper"

module Poetry
  module Ui
    module Autocomplete
      class ComponentTest < ViewComponent::TestCase
        def render_autocomplete(**)
          html = render_inline(Component.new(name: "tag", label: "Tags", **)) do |auto|
            auto.with_item(label: "feature")
            auto.with_item(label: "fix")
          end
          Nokogiri::HTML5.fragment(html.to_html)
        end

        # The popup used to ride the popper's zero default and sit flush
        # against the input; every sibling popup opens with a gap.
        def test_the_suggestion_popup_opens_four_pixels_below_the_input_like_combobox
          root = render_autocomplete.at_css('[data-component="autocomplete"]')

          assert_equal "4", root["data-poetry--core--popper-side-offset-value"]
        end

        def test_side_offset_sets_the_gap
          root = render_autocomplete(side_offset: 8).at_css('[data-component="autocomplete"]')

          assert_equal "8", root["data-poetry--core--popper-side-offset-value"]
        end

        def test_the_given_id_lands_on_the_input_and_the_other_ids_derive_from_it
          fragment = render_autocomplete(id: "city", "aria-describedby": "city-hint", aria: { invalid: true })
          input = fragment.at_css("input")
          root = fragment.at_css('[data-component="autocomplete"]')

          assert_equal "city", input["id"], "the Field label's for= target is the real control"
          assert_equal "city-root", root["id"]
          assert_equal "city-list", fragment.at_css('[role="listbox"]')["id"]
          assert_equal "city-list", input["aria-controls"]
          assert_equal "city-item-0", fragment.at_css('[role="option"]')["id"]
          assert_equal "city-hint", input["aria-describedby"], "flat aria-* moves to the input"
          assert_equal "true", input["aria-invalid"], "nested aria: {} moves to the input"
          assert_nil root["aria-describedby"]
          assert_nil root["aria-invalid"]
        end

        def test_without_an_id_the_input_gets_a_stable_instance_id
          input = render_autocomplete.at_css("input")

          assert_match(/\Apoetry-autocomplete-/, input["id"])
          assert_equal "#{input["id"]}-list", input["aria-controls"]
        end

        def test_the_input_is_named_by_a_label_or_by_aria_attributes_that_land_on_it_and_nowhere_else
          html = render_inline(Component.new(name: "tag", "aria-labelledby": "tag-label",
                                             aria: { describedby: "tag-hint" }, "data-kind": "tags")) do |auto|
            auto.with_item(label: "fix")
          end
          input = html.at_css('[data-slot="autocomplete-input"]')
          root = html.at_css('[data-slot="autocomplete"]')
          labelled = render_inline(Component.new(name: "tag", label: "Tags")).at_css('[data-slot="autocomplete-input"]')

          assert_equal ["tag-label", "tag-hint", nil],
                       input.to_h.values_at("aria-labelledby", "aria-describedby", "aria-label")
          assert_equal ["tags", nil, nil], [root["data-kind"], root["aria-labelledby"], input["data-kind"]]
          assert_equal "Tags", labelled["aria-label"]
        end

        # The listbox takes the input's name; an input named by a label[for]
        # leaves the list to the controller, which points it at that label.
        # A blank aria-label is no name: it leaves the list to the controller
        # too.
        def test_the_list_is_named_as_the_input_is
          names = [{ label: "Tags" }, { "aria-label": "Tags" }, { "aria-labelledby": "tag-label" },
                   { "aria-labelledby": "tag-label", label: "Tags" }, { id: "tag" },
                   { "aria-label": "" }].map do |given|
            render_inline(Component.new(name: "tag", **given)).at_css('[data-slot="autocomplete-list"]')
                                                              .to_h.values_at("aria-labelledby", "aria-label")
          end

          assert_equal [[nil, "Tags"], [nil, "Tags"], ["tag-label", nil], ["tag-label", nil], [nil, nil], [nil, nil]],
                       names
        end

        def test_the_list_is_closed_and_hidden_until_it_is_open
          closed = render_inline(Component.new(name: "tag", label: "Tags")).at_css('[data-slot="autocomplete-content"]')
          open = render_inline(Component.new(name: "tag", label: "Tags", open: true))
                 .at_css('[data-slot="autocomplete-content"]')

          assert_equal [true, false, true],
                       [closed.key?("data-closed"), closed.key?("data-open"), closed.key?("hidden")]
          assert_equal [false, true, false], [open.key?("data-closed"), open.key?("data-open"), open.key?("hidden")]
        end

        def test_an_item_says_what_it_commits_and_whether_it_is_highlighted_or_disabled
          html = render_inline(Component.new(name: "tag", label: "Tags")) do |auto|
            auto.with_item(label: "feature").with_item(label: "Fix", value: "fix", highlighted: true, disabled: true)
          end
          plain, full = html.css('[data-slot="autocomplete-item"]')
          states = %w[data-value data-highlighted data-disabled aria-disabled]

          assert_equal ["feature", []], [plain["data-label"], states.select { |name| plain.key?(name) }]
          assert_equal ["Fix", "fix", "", "", "true"], full.to_h.values_at("data-label", *states)
        end

        def test_a_blank_label_or_item_value_is_no_attribute
          html = render_inline(Component.new(name: "tag", label: " ", "aria-labelledby": "tag-label")) do |auto|
            auto.with_item(label: "fix", value: "")
          end

          refute html.at_css('[data-slot="autocomplete-input"]').key?("aria-label")
          refute html.at_css('[data-slot="autocomplete-item"]').key?("data-value")
        end
      end
    end
  end
end
