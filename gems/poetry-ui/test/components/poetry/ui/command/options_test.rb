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
