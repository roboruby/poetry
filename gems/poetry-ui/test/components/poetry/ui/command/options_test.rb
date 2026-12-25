# frozen_string_literal: true

require "test_helper"

module Poetry
  module Ui
    module Command
      # What an item, a group and a separator say, how the command is named,
      # and that a plain one says nothing it was not given. ComponentTest
      # holds the anatomy.
      class OptionsTest < ViewComponent::TestCase
        GROUPS = lambda do |list|
          list.with_group(heading: "One") { |group| group.with_item(value: "a") { "A" } }
          list.with_group(heading: "Two", always_render: true) { |group| group.with_item(value: "b") { "B" } }
        end

        # -- items -----------------------------------------------------------------

        def test_a_plain_item_says_nothing_it_was_not_given
          unasked = %w[aria-disabled data-disabled data-keywords data-filter-value data-always-render]
          rendered = command

          assert_empty(rendered.css('[data-slot="command-item"]').flat_map { |item| item.attributes.keys & unasked })
          assert_empty rendered.css('[data-slot="command-shortcut"]')
        end

        def test_an_item_carries_its_keywords_its_shortcut_and_stays_when_asked_to
          item = command do |list|
            list.with_item(value: "a", keywords: %i[x y], always_render: true, shortcut: "⌘A") { "A" }
          end.at_css('[data-slot="command-item"]')

          assert_equal ["x y", ""], item.to_h.values_at("data-keywords", "data-always-render")
          assert_equal "⌘A", item.at_css('[data-slot="command-shortcut"]').text
        end

        def test_a_separator_is_an_empty_rule_hidden_from_a_screen_reader
          rule = command do |list|
            list.with_item(value: "a") { "A" }
            list.with_separator(id: "rule")
          end.at_css('[data-slot="command-separator"]')

          assert_equal ["true", "rule", 0], [rule["aria-hidden"], rule["id"], rule.children.size]
        end

        # -- groups ------------------------------------------------------------------

        def test_a_group_stays_when_asked_to_and_not_otherwise
          one, two = command(&GROUPS).css('[data-slot="command-group"]')

          assert_equal [false, ""], [one.key?("data-always-render"), two["data-always-render"]]
        end

        def test_each_group_is_labelled_by_a_heading_of_its_own
          rendered = command(&GROUPS)
          ids = rendered.css('[data-slot="command-group-heading"]').map { |heading| heading["id"] }

          assert_equal 2, ids.uniq.size
          assert_empty(ids.grep_v(/\Apoetry-command-group-\h+-heading\z/))
          assert_equal(ids, rendered.css('[data-slot="command-group"]').map { |group| group["aria-labelledby"] })
        end

        # -- ids, names and the caller's own attributes ----------------------------------

        def test_with_no_id_given_every_part_hangs_from_one_made_for_it
          rendered = command
          id = rendered.at_css('[data-slot="command"]')["id"]
          input = rendered.at_css('[data-slot="command-input"]')

          assert_match(/\Apoetry-command-\h+\z/, id)
          assert_equal ["#{id}-input", "#{id}-list", "#{id}-list", "#{id}-item-0"],
                       [input["id"], input["aria-controls"], rendered.at_css('[role="listbox"]')["id"],
                        rendered.at_css('[data-slot="command-item"]')["id"]]
        end

        def test_an_id_or_any_spelling_of_an_aria_name_names_it
          names = { { id: "palette" } => %w[id palette-input],
                    { "aria-labelledby": "lbl" } => %w[aria-labelledby lbl],
                    { aria: { labelledby: "lbl" } } => %w[aria-labelledby lbl],
                    { aria: { label: "Palette" } } => %w[aria-label Palette] }

          names.each do |given, (attribute, value)|
            rendered = unnamed(**given)

            assert_equal value, rendered.at_css('[data-slot="command-input"]')[attribute], given.inspect
            assert_empty rendered.at_css('[data-slot="command"]').attributes.keys.grep(/\Aaria-label/), given.inspect
          end
          assert_raises(ArgumentError) { unnamed }
        end

        def test_a_callers_own_attributes_stay_on_the_root
          rendered = command(class: "mt-2", "data-testid": "palette")
          root = rendered.at_css('[data-slot="command"]')

          assert_equal [true, "palette"], [root["class"].split.include?("mt-2"), root["data-testid"]]
          assert_equal 1, rendered.css("[data-testid]").size
        end

        # -- the input and the status ---------------------------------------------------------

        def test_a_plain_input_says_nothing_it_was_not_given
          input = command(placeholder: "").at_css('[data-slot="command-input"]')
          told = command(placeholder: "Search", disabled: true).at_css('[data-slot="command-input"]')

          assert_equal [false, false], [input.key?("placeholder"), input.key?("disabled")]
          assert_equal ["Search", true], [told["placeholder"], told.key?("disabled")]
        end

        def test_the_input_points_at_the_highlighted_item_or_at_none
          rendered = command(value: "b")
          none = command { |list| list.with_item(value: "a", disabled: true) { "A" } }

          assert_equal rendered.at_css('[data-value="b"]')["id"],
                       rendered.at_css('[data-slot="command-input"]')["aria-activedescendant"]
          refute none.at_css('[data-slot="command-input"]').key?("aria-activedescendant")
        end

        # -- the clear button (show_clear:) ---------------------------------------------------

        def test_no_clear_button_unless_asked_for
          assert_empty command.css('[data-slot="command-clear"]')
        end

        def test_the_clear_button_follows_the_input_named_hidden_and_off_the_tab_order
          rendered = command(show_clear: true, id: "palette")
          clear = rendered.at_css('[data-slot="command-clear"]')

          assert_equal "command-input", clear.previous_element["data-slot"]
          assert_equal ["button", I18n.t("poetry.command.clear"), "palette-input", "-1"],
                       clear.to_h.values_at("type", "aria-label", "aria-controls", "tabindex")
          assert clear.key?("hidden"), "an empty input has nothing to clear"
          refute clear.key?("disabled")
          assert_equal(%w[poetry--core--command#holdFocus poetry--core--command#clear],
                       clear["data-action"].split.map { |action| action.split("->").last })
          assert_equal(%w[pointerdown click], clear["data-action"].split.map { |action| action.split("->").first })
          assert_predicate clear.css("svg"), :any?
        end

        def test_a_disabled_command_disables_its_clear_button
          clear = command(show_clear: true, disabled: true).at_css('[data-slot="command-clear"]')

          assert clear.key?("disabled")
        end

        # The with_clear preview shows its three commands with the clear button.
        def test_the_with_clear_preview_shows_its_commands_and_the_clear_button
          preview = render_preview(:with_clear, from: Preview)

          assert_equal(["Calendar", "Search Emoji", "Settings"],
                       preview.css('[data-slot="command-item"]').map { |item| item.text.strip })
          assert preview.at_css('[data-slot="command-clear"]')
        end

        # The quiet_highlight preview shows its three actions, tells the
        # controller to wait for typing and highlights none of them.
        def test_the_quiet_highlight_preview_shows_its_actions_with_none_highlighted
          preview = render_preview(:quiet_highlight, from: Preview)
          root = preview.at_css('[data-slot="command"]')
          input = preview.at_css('[data-slot="command-input"]')

          assert_equal([["new-file", "Create new file"], ["new-folder", "Create new folder"], ["assign", "Assign to…"]],
                       preview.css('[data-slot="command-item"]').map { |item| [item["data-value"], item.text.strip] })
          assert_equal "typing", root["data-poetry--core--command-auto-highlight-value"]
          assert_empty preview.css("[data-highlighted]")
          assert_equal ["Quick actions", "Search actions…", false],
                       [input["aria-label"], input["placeholder"], input.key?("aria-activedescendant")]
          assert_equal %w[rounded-lg border shadow-md], root["class"].split.last(3)
        end

        def test_the_status_region_starts_empty
          status = command.at_css('[data-slot="command-status"]')

          assert_equal ["status", "polite", 0], [status["role"], status["aria-live"], status.children.size]
        end

        private

        # A rendered command, named.
        def command(**, &)
          unnamed("aria-label": "Palette", **, &)
        end

        # A rendered command with two items, or the block's.
        def unnamed(**given, &block)
          block ||= lambda do |list|
            list.with_item(value: "a") { "A" }
            list.with_item(value: "b") { "B" }
          end
          render_inline(Component.new(**given), &block)
        end
      end
    end
  end
end
