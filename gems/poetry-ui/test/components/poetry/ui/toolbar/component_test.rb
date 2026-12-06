# frozen_string_literal: true

require "test_helper"

module Poetry
  module Ui
    module Toolbar
      # One Tab stop: the arrows move between the controls slotted into it.
      class ComponentTest < ViewComponent::TestCase
        ROVING = "data-poetry--core--roving-focus-"

        def test_a_toolbar_with_no_control_is_refused
          error = assert_raises(ArgumentError) { render_inline(Component.new(label: "Actions")) }

          assert_equal "Toolbar requires at least one control slot", error.message
        end

        def test_it_is_a_named_toolbar_that_roves_along_its_axis_and_wraps
          root = toolbar(label: "Bulk actions") { |bar| bar.with_button { "Archive" } }

          assert_equal ["toolbar", "Bulk actions", "horizontal", "horizontal"],
                       root.to_h.values_at("role", "aria-label", "aria-orientation", "data-orientation")
          assert_equal ["poetry--core--roving-focus", "keydown->poetry--core--roving-focus#keydown"],
                       root.to_h.values_at("data-controller", "data-action")
          assert_equal %w[horizontal true], root.to_h.values_at("#{ROVING}orientation-value", "#{ROVING}loop-value")
        end

        def test_a_vertical_toolbar_that_does_not_wrap_says_so_everywhere
          root = toolbar(label: "Tools", orientation: :vertical, loop: false) { |bar| bar.with_button { "Bold" } }

          assert_equal %w[vertical vertical vertical false],
                       root.to_h.values_at("aria-orientation", "data-orientation", "#{ROVING}orientation-value",
                                           "#{ROVING}loop-value")
        end

        def test_each_control_is_an_item_the_arrows_reach_and_a_separator_is_not
          root = toolbar(label: "Actions") do |bar|
            bar.with_button(variant: :outline) { "Archive" }
            bar.with_separator
            bar.with_input(name: "q", placeholder: "Filter")
            bar.with_button(disabled: true) { "Delete" }
          end
          controls = root.element_children

          assert_equal(%w[button div input button], controls.map(&:name))
          assert_equal([true, false, true, true], controls.map do |control|
            control.key?("data-poetry-collection-item")
          end)
          assert_equal([false, false, false, true], controls.map { |control| control.key?("data-disabled") })
          assert_equal %w[outline Archive q Filter],
                       [controls[0]["data-variant"], controls[0].text.strip, controls[2]["name"],
                        controls[2]["placeholder"]]
        end

        def test_a_separator_crosses_the_toolbars_axis
          across = %i[horizontal vertical].map do |orientation|
            root = toolbar(label: "Actions", orientation: orientation) do |bar|
              bar.with_button { "A" }
              bar.with_separator(id: "rule")
            end
            root.at_css("#rule").to_h.values_at("data-slot", "data-orientation")
          end

          assert_equal [%w[separator vertical], %w[separator horizontal]], across
          separator = toolbar(label: "Actions", &:with_separator).at_css('[data-slot="separator"]')

          assert_includes separator["class"], "self-stretch"
        end

        # The separator splits the strip into groups a screen reader hears:
        # role=separator, never hidden, its orientation across the strip's
        # (vertical is said; horizontal is the role's own default).
        def test_a_separator_is_announced_with_the_orientation_across_the_strip
          announced = %i[horizontal vertical].map do |orientation|
            rule = toolbar(label: "Actions", orientation: orientation) do |bar|
              bar.with_button { "A" }
              bar.with_separator
              bar.with_button { "B" }
            end.at_css('[data-slot="separator"]')
            rule.to_h.values_at("role", "aria-orientation", "aria-hidden")
          end

          assert_equal [["separator", "vertical", nil], ["separator", nil, nil]], announced
        end

        def test_a_caller_may_still_ask_for_a_decorative_separator
          rule = toolbar(label: "Actions") do |bar|
            bar.with_button { "A" }
            bar.with_separator(decorative: true)
          end.at_css('[data-slot="separator"]')

          assert_equal [nil, "true"], rule.to_h.values_at("role", "aria-hidden")
        end

        # A caller who already asks for the announced one gets what the
        # default gives.
        def test_asking_for_an_announced_separator_is_the_default
          rules = [{}, { decorative: false }].map do |options|
            toolbar(label: "Actions") do |bar|
              bar.with_button { "A" }
              bar.with_separator(**options)
            end.at_css('[data-slot="separator"]').to_h
          end

          assert_equal rules.first, rules.last
        end

        private

        # The root of a rendered toolbar.
        def toolbar(**, &)
          render_inline(Component.new(**), &).at_css('[data-slot="toolbar"]')
        end
      end
    end
  end
end
