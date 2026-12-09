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

        # A toggle group in the strip is the strip's: no roving focus of
        # its own (the toolbar's arrows reach its items), the toolbar's
        # orientation, and the radio vocabulary it always has.
        def test_a_toggle_group_joins_the_strips_roving_focus
          root = toolbar(label: "Formatting") do |bar|
            bar.with_button { "Undo" }
            bar.with_toggle_group(label: "Alignment", value: "left") do |group|
              group.with_item(value: "left") { "Left" }
              group.with_item(value: "right") { "Right" }
            end
          end
          group = root.at_css('[data-slot="toggle-group"]')

          assert_equal ["poetry--core--toggle-group", nil, "radiogroup", "Alignment", "horizontal"],
                       group.to_h.values_at("data-controller", "data-action", "role", "aria-label",
                                            "data-orientation")
          refute group.key?("data-poetry-collection-item")
          assert_equal([true, true], group.css('[data-slot="toggle-group-item"]').map do |item|
            item.key?("data-poetry-collection-item")
          end)
          assert_equal "keydown->poetry--core--roving-focus#keydown", root["data-action"]
        end

        def test_a_toggle_group_takes_the_vertical_toolbars_orientation
          orientations = [{}, { orientation: :vertical }, { orientation: "vertical" }].map do |options|
            toolbar(label: "Tools", orientation: :vertical) do |bar|
              bar.with_toggle_group(label: "Tool", **options) { |group| group.with_item(value: "pen") { "Pen" } }
            end.at_css('[data-slot="toggle-group"]')["data-orientation"]
          end

          assert_equal %w[vertical vertical vertical], orientations
        end

        # role=toolbar promises arrow keys of its own: inside the strip a
        # multiple group is a plain group.
        def test_a_multiple_toggle_group_in_the_strip_is_a_group_not_a_second_toolbar
          group = toolbar(label: "Formatting") do |bar|
            bar.with_toggle_group(type: :multiple, values: %w[bold], label: "Style") do |item|
              item.with_item(value: "bold") { "Bold" }
            end
          end.at_css('[data-slot="toggle-group"]')

          assert_equal %w[group Style], group.to_h.values_at("role", "aria-label")
          assert_equal "true", group.at_css("[data-value=bold]")["aria-pressed"]
        end

        def test_a_toggle_group_that_contradicts_the_toolbar_is_refused_under_either_kind_of_key
          messages = [{ "orientation" => "vertical" }, { "roving" => true }].map do |options|
            assert_raises(ArgumentError) do
              render_inline(Component.new(label: "Formatting")) do |bar|
                bar.with_toggle_group(label: "Style", **options) { |group| group.with_item(value: "b") { "B" } }
              end
            end.message
          end

          assert_equal ["a toggle group in a toolbar takes orientation: :horizontal from the toolbar, not \"vertical\"",
                        "a toggle group in a toolbar takes roving: false from the toolbar, not true"], messages
        end

        def test_a_toggle_group_given_the_toolbars_own_values_as_strings_renders_once_with_them
          group = toolbar(label: "Tools", orientation: :vertical) do |bar|
            bar.with_toggle_group("orientation" => "vertical", "roving" => false, label: "Tool") do |item|
              item.with_item(value: "pen") { "Pen" }
            end
          end.at_css('[data-slot="toggle-group"]')

          assert_equal ["vertical", "poetry--core--toggle-group", nil],
                       group.to_h.values_at("data-orientation", "data-controller", "orientation")
        end

        def test_a_toggle_group_that_contradicts_the_toolbar_is_refused
          messages = [{ orientation: :vertical }, { roving: true }].map do |options|
            assert_raises(ArgumentError) do
              render_inline(Component.new(label: "Formatting")) do |bar|
                bar.with_toggle_group(label: "Style", **options) { |group| group.with_item(value: "b") { "B" } }
              end
            end.message
          end

          assert_equal ["a toggle group in a toolbar takes orientation: :horizontal from the toolbar, not :vertical",
                        "a toggle group in a toolbar takes roving: false from the toolbar, not true"], messages
        end

        def test_asking_a_toggle_group_for_what_the_toolbar_gives_is_the_default
          groups = [{}, { orientation: :horizontal, roving: false }].map do |options|
            toolbar(label: "Formatting") do |bar|
              bar.with_toggle_group(label: "Style", **options) { |group| group.with_item(value: "b") { "B" } }
            end.at_css('[data-slot="toggle-group"]').to_h
          end

          assert_equal groups.first, groups.last
        end

        # The toolbar renders its slots only: markup written in the block
        # used to vanish without a word.
        def test_markup_written_in_the_block_is_refused
          error = assert_raises(ArgumentError) do
            render_inline(Component.new(label: "Actions")) do |bar|
              bar.with_button { "Archive" }
              '<span class="stray">Stray</span>'.html_safe
            end
          end

          assert_equal "Toolbar renders its slots only - the markup written in its block is dropped; compose " \
                       "with with_button, with_input, with_toggle_group and with_separator", error.message
        end

        def test_markup_written_in_the_block_is_logged_and_dropped_outside_a_local_environment
          log = StringIO.new
          original_logger = Rails.logger
          original_env = Rails.env
          Rails.logger = Logger.new(log)
          Rails.env = "production"
          root = toolbar(label: "Actions") do |bar|
            bar.with_button { "Archive" }
            '<span class="stray">Stray</span>'.html_safe
          end

          assert_nil root.at_css(".stray")
          assert_match(/poetry: Toolbar renders its slots only/, log.string)
        ensure
          Rails.logger = original_logger
          Rails.env = original_env
        end

        def test_a_block_that_only_fills_the_slots_renders_quietly
          log = StringIO.new
          original_logger = Rails.logger
          Rails.logger = Logger.new(log)
          root = toolbar(label: "Actions") { |bar| bar.with_button { "Archive" } }

          assert_equal "Archive", root.text.strip
          assert_empty log.string
        ensure
          Rails.logger = original_logger
        end

        # The previews the pictures are taken of: a formatting strip with a
        # multiple group for the marks and a single one for the alignment,
        # each the strip's own, at the strip's small size.
        def test_the_toggle_groups_preview_is_a_formatting_strip
          assert_equal [["Text formatting", "horizontal"],
                        ["button", "Undo", "ghost", "sm"],
                        ["separator"],
                        ["group", "Text style", "sm", [%w[bold Bold true], %w[italic Italic false],
                                                       %w[underline Underline false]]],
                        ["separator"],
                        ["radiogroup", "Alignment", "sm", [%w[left Left true], %w[center Center false],
                                                           %w[right Right false]]]],
                       strip(:with_toggle_groups)
        end

        def test_the_vertical_preview_stacks_a_tool_group_over_a_button
          assert_equal [["Canvas tools", "vertical"],
                        ["radiogroup", "Tool", "sm", [%w[select Select true], %w[draw Draw false]]],
                        ["separator"],
                        ["button", "Erase", "ghost", "sm"]],
                       strip(:vertical_with_toggle_group)
        end

        private

        # The root of a rendered toolbar.
        def toolbar(**, &)
          render_inline(Component.new(**), &).at_css('[data-slot="toolbar"]')
        end

        # A preview's strip: its name and axis, then each control in order -
        # a button's words and look, a group's role, name, size, and each
        # item's value, words and whether it is pressed.
        def strip(example)
          root = render_preview(example, from: Preview).at_css('[data-slot="toolbar"]')
          controls = root.element_children.map do |node|
            case node["data-slot"]
            when "separator" then ["separator"]
            when "toggle-group" then group_of(node)
            else [node["data-slot"], node.text.strip, node["data-variant"], node["data-size"]]
            end
          end
          [root.to_h.values_at("aria-label", "aria-orientation"), *controls]
        end

        def group_of(node)
          items = node.css('[data-slot="toggle-group-item"]').map do |item|
            [item["data-value"], item.text.strip, item["aria-pressed"] || item["aria-checked"]]
          end
          [*node.to_h.values_at("role", "aria-label", "data-size"), items]
        end
      end
    end
  end
end
