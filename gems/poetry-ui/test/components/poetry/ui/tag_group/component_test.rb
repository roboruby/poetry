# frozen_string_literal: true

require "test_helper"

module Poetry
  module Ui
    module TagGroup
      # A grid of removable chips named by a caption. Each chip is a row
      # whose identity is its value.
      class ComponentTest < ViewComponent::TestCase
        def test_a_group_with_no_label_is_refused
          error = assert_raises(ArgumentError) { render_inline(Component.new(label: " ")) }

          assert_equal "TagGroup requires label: (the grid's accessible name)", error.message
        end

        def test_the_caption_names_a_grid_of_tags
          root = group(label: "Recipients", id: "to") { |tags| tags.with_tag(value: "ada", label: "Ada") }
          caption = root.at_css('[data-slot="tag-group-label"]')
          grid = root.at_css('[data-slot="tag-group-grid"]')

          assert_equal ["to-label", "Recipients", Style.css(:label), Style.css],
                       [caption["id"], caption.text, caption["class"], root["class"]]
          assert_equal %w[grid to-label off false additions],
                       grid.to_h.values_at("role", "aria-labelledby", "aria-live", "aria-atomic", "aria-relevant")
          assert_empty(%w[aria-describedby data-empty tabindex].select { |name| grid.key?(name) })
        end

        # With no row to rove to, the grid is the stop a person tabs to.
        def test_an_empty_group_is_a_group_that_takes_focus_itself_and_is_described_by_the_hint
          grid = group(label: "Recipients", described_by: "to-hint").at_css('[data-slot="tag-group-grid"]')
          undescribed = group(label: "Recipients", described_by: " ").at_css('[data-slot="tag-group-grid"]')

          assert_equal ["group", "", "0", "to-hint"],
                       grid.to_h.values_at("role", "data-empty", "tabindex", "aria-describedby")
          refute undescribed.key?("aria-describedby")
        end

        def test_a_tag_is_a_row_named_and_shown_by_its_label_or_else_its_value
          root = group(label: "Recipients", id: "to") do |tags|
            tags.with_tag(value: "ada", label: "Ada")
            tags.with_tag(value: "grace")
          end
          rows = root.css('[data-slot="tag-group-tag"]')

          assert_equal([%w[to-tag-ada ada Ada], %w[to-tag-grace grace grace]],
                       rows.map { |row| row.to_h.values_at("id", "data-value", "aria-label") })
          assert_equal(%w[Ada grace], rows.map { |row| row.at_css('[role="gridcell"]').text.strip })
          assert_equal ["row", "-1", "", Style.css(:tag), false],
                       [*rows.first.to_h.values_at("role", "tabindex", "data-poetry-collection-item", "class"),
                        rows.first.key?("data-disabled")]
          assert_equal Style.css(:cell), rows.first.at_css('[role="gridcell"]')["class"]
        end

        def test_a_tags_block_is_what_it_shows
          root = group(label: "Recipients") do |tags|
            tags.with_tag(value: "ada", label: "Ada") { "<b>A</b>".html_safe }
          end

          assert_equal "A", root.at_css('[role="gridcell"] b').text
          assert_equal "Ada", root.at_css('[data-slot="tag-group-tag"]')["aria-label"]
        end

        def test_a_tag_can_be_removed_by_a_button_named_for_it_unless_it_is_not_removable
          root = group(label: "Recipients", id: "to") do |tags|
            tags.with_tag(value: "ada")
            tags.with_tag(value: "grace", removable: false)
            tags.with_tag(value: "joan", disabled: true)
          end
          buttons = root.css('[data-slot="tag-group-remove"]')

          assert_equal(%w[to-tag-ada-remove to-tag-joan-remove], buttons.map { |button| button["id"] })
          assert_equal ["button", I18n.t("poetry.tag_group.remove"), "to-tag-ada-remove to-tag-ada"],
                       buttons.first.to_h.values_at("type", "aria-label", "aria-labelledby")
          assert_equal Style.css(:remove), buttons.first["class"]
          assert_equal([false, true], buttons.map { |button| button.key?("disabled") })
          assert_equal "", root.at_css("#to-tag-joan")["data-disabled"]
          assert buttons.first.at_css("svg")
        end

        # A disabled tag's row is announced disabled, not only drawn so; an
        # enabled one says nothing of it.
        def test_a_disabled_tags_row_says_disabled_to_assistive_technology
          root = group(label: "Recipients", id: "to") do |tags|
            tags.with_tag(value: "ada")
            tags.with_tag(value: "joan", disabled: true)
          end

          assert_equal([[nil, false], ["true", true]], root.css('[data-slot="tag-group-tag"]').map do |row|
            [row["aria-disabled"], row.key?("data-disabled")]
          end)
        end

        def test_a_named_group_posts_each_tag_and_an_unnamed_one_posts_nothing
          named = group(label: "Recipients", name: "to") do |tags|
            %w[ada grace].each { |value| tags.with_tag(value: value) }
          end
          unnamed = group(label: "Recipients") { |tags| tags.with_tag(value: "ada") }

          assert_equal([%w[hidden to[] ada], %w[hidden to[] grace]],
                       named.css("input").map { |input| input.to_h.values_at("type", "name", "value") })
          assert_empty unnamed.css("input")
        end

        def test_a_rows_id_is_the_callers_or_the_groups_and_its_value_or_made_up_for_a_value_that_names_nothing
          root = group(label: "Recipients", id: "to") do |tags|
            tags.with_tag(value: "Ada Lovelace", id: "first")
            tags.with_tag(value: "Ada Lovelace")
            tags.with_tag(value: "")
          end
          ids = root.css('[data-slot="tag-group-tag"]').map { |row| row["id"] }

          assert_equal %w[first to-tag-ada-lovelace], ids.first(2)
          assert_match(/\Ato-tag-\h{16}\z/, ids.last)
        end

        # The value is the row's identity in the collection: no spelling of a caller's can replace it.
        def test_a_tag_keeps_the_callers_attributes_but_its_value_is_its_own
          root = group(label: "Recipients") do |tags|
            tags.with_tag(value: "ada", class: "mine", "data-value": "spoofed", data: { kind: "x" })
            tags.with_tag(value: "grace", "data-value" => "spoofed")
            tags.with_tag(value: "joan", data: { value: "spoofed" })
          end
          rows = root.css('[data-slot="tag-group-tag"]')

          assert_equal(%w[ada grace joan], rows.map { |row| row["data-value"] })
          assert_equal ["#{Style.css(:tag)} mine", "x"], rows.first.to_h.values_at("class", "data-kind")
        end

        # -- link tags ------------------------------------------------------------------

        def test_a_link_tags_text_is_its_link_and_takes_no_tab
          root = group(label: "Topics") do |tags|
            tags.with_tag(value: "rails", label: "Rails", href: "/rails")
            tags.with_tag(value: "ruby", href: "/ruby") { "<b>Ruby</b>".html_safe }
          end
          links = root.css('[data-slot="tag-group-link"]')

          said = links.map { |link| [link.name, *link.to_h.values_at("href", "tabindex"), link.text, link["class"]] }
          tags = links.map { |link| link.ancestors('[data-slot="tag-group-tag"]').first["data-value"] }
          link = Style.css(:link)

          assert_equal [["a", "/rails", "-1", "Rails", link], ["a", "/ruby", "-1", "Ruby", link]], said
          assert links.last.at_css("b")
          assert_equal %w[rails ruby], tags
        end

        # The remove button and the form's input sit beside the link, never
        # inside it, and the row stays the one stop.
        def test_a_link_tag_keeps_its_remove_button_and_its_input_beside_the_link
          root = group(label: "Topics", name: "topics") { |tags| tags.with_tag(value: "rails", href: "/rails") }
          cell = root.at_css('[role="gridcell"]')

          assert_equal(%w[a button input], cell.element_children.map(&:name))
          assert_equal "-1", root.at_css('[data-slot="tag-group-tag"]')["tabindex"]
        end

        def test_a_disabled_tag_and_a_blank_href_are_no_link_and_the_row_takes_no_href
          root = group(label: "Topics") do |tags|
            tags.with_tag(value: "locked", label: "Locked", href: "/locked", disabled: true)
            tags.with_tag(value: "blank", label: "Blank", href: "")
          end

          assert_empty root.css("a")
          assert_equal(%w[Locked Blank], root.css('[role="gridcell"]').map { |cell| cell.text.strip })
          assert_empty root.css('[data-slot="tag-group-tag"][href]')
        end

        # -- the empty state ----------------------------------------------------------------

        def test_the_empty_state_is_what_an_empty_group_shows_inside_its_grid
          grid = group(label: "Topics") { |tags| tags.with_empty { "No topics yet." } }
                 .at_css('[data-slot="tag-group-grid"]')
          empty = grid.at_css('[data-slot="tag-group-empty"]')

          assert_equal ["group", "0", "No topics yet.", Style.css(:empty)],
                       [grid["role"], grid["tabindex"], empty.text, empty["class"]]
        end

        # Rendered with tags too, after them, so it is there to show when
        # the last one is removed; its class hides it while the grid holds
        # a row of the slot the tags wear.
        def test_the_empty_state_waits_after_the_tags_hidden_while_the_grid_holds_one
          grid = group(label: "Topics") do |tags|
            tags.with_tag(value: "rails")
            tags.with_empty { "No topics yet." }
          end.at_css('[data-slot="tag-group-grid"]')

          tag = grid.at_css('[role="row"]')["data-slot"]

          assert_equal(%w[tag-group-tag tag-group-empty], grid.element_children.map { |child| child["data-slot"] })
          assert_includes Style.css(:empty).split, "[[data-slot=#{grid["data-slot"]}]:has([data-slot=#{tag}])_&]:hidden"
        end

        def test_a_group_given_no_empty_state_renders_none
          tagged = group(label: "Topics") { |tags| tags.with_tag(value: "rails") }

          assert_empty group(label: "Topics").css('[data-slot="tag-group-empty"]')
          assert_empty tagged.css('[data-slot="tag-group-empty"]')
        end

        # The previews are the docs' examples and the pictures' pages.
        def test_the_link_tags_preview_shows_three_tags_each_a_link
          links = render_preview(:link_tags, from: Preview).css('[data-slot="tag-group-tag"]').map do |row|
            row.at_css('[data-slot="tag-group-link"]').then { |link| [link.text, link["href"]] }
          end

          assert_equal [%w[Rails #rails], %w[Hotwire #hotwire], %w[Ruby #ruby]], links
        end

        def test_the_empty_state_preview_shows_its_words_and_no_tag
          fragment = render_preview(:empty_state, from: Preview)

          assert_empty fragment.css('[data-slot="tag-group-tag"]')
          assert_equal "No topics yet.", fragment.at_css('[data-slot="tag-group-empty"]').text
        end

        private

        # The root of a rendered group.
        def group(**, &)
          render_inline(Component.new(**), &).at_css('[data-slot="tag-group"]')
        end
      end
    end
  end
end
