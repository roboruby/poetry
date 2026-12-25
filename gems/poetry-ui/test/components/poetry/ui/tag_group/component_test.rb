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

        # -- selection ----------------------------------------------------------------------

        # A caller who says nothing of selection gets the markup the group
        # always rendered: the same bytes as one told it selects none, with
        # no attribute, class, action or input of a selection anywhere.
        def test_a_group_told_nothing_of_selection_renders_as_one_that_selects_none
          untold, told = [{}, { selection_mode: :none, selected: nil, selection_name: " " }].map do |options|
            render_inline(Component.new(label: "Topics", id: "t", name: "topics", **options)) do |tags|
              assorted(tags)
            end.to_html
          end

          assert_equal untold, told
        end

        def test_a_group_that_selects_none_carries_no_mark_of_a_selection
          root = group(label: "Topics", id: "t", name: "topics") { |tags| assorted(tags) }
          grid = root.at_css('[data-slot="tag-group-grid"]')
          row = root.at_css("#t-tag-ada")

          assert_equal %w[data-slot class role aria-labelledby aria-live aria-atomic aria-relevant data-controller
                          data-action data-poetry--core--roving-focus-orientation-value
                          data-poetry--core--roving-focus-loop-value], grid.keys
          assert_equal "keydown->poetry--core--tag-group#keydown keydown->poetry--core--roving-focus#keydown",
                       grid["data-action"]
          assert_equal %w[id role data-slot data-value data-poetry-collection-item aria-label tabindex class], row.keys
          assert_equal Style.css(:tag), row["class"]
          assert_equal(%w[hidden hidden hidden], root.css("input").map { |input| input["type"] })
          assert_empty root.css("[aria-selected], [data-selected], [aria-multiselectable]")
        end

        # With no selection to speak for, a selected mark a host sets by
        # hand is the host's own and rides through as any attribute does.
        def test_a_group_that_selects_none_leaves_a_hand_set_selected_mark_alone
          row = group(label: "Topics") do |tags|
            tags.with_tag(value: "ada", data: { selected: "true" }, aria: { selected: "true" })
          end.at_css('[data-slot="tag-group-tag"]')

          assert_equal %w[true true], row.to_h.values_at("data-selected", "aria-selected")
        end

        def test_a_group_that_selects_tells_its_controller_the_mode_and_the_count_words_and_hears_a_click
          mode = "data-poetry--core--tag-group-selection-mode-value"
          words = "data-poetry--core--tag-group-selected-label-value"
          single, multiple = %i[single multiple].map do |selection_mode|
            group(label: "Sizes", selection_mode: selection_mode) { |tags| tags.with_tag(value: "s") }
              .at_css('[data-slot="tag-group-grid"]')
          end

          said = I18n.t("poetry.tag_group.selected_count")

          assert_equal "%{count} selected", said # rubocop:disable Style/FormatStringToken
          assert_equal ["single", said, nil], single.to_h.values_at(mode, words, "aria-multiselectable")
          assert_equal ["multiple", said, "true"], multiple.to_h.values_at(mode, words, "aria-multiselectable")
          assert_equal "keydown->poetry--core--tag-group#keydown click->poetry--core--tag-group#select " \
                       "keydown->poetry--core--roving-focus#keydown", single["data-action"]
          assert_equal single["data-action"], multiple["data-action"]
        end

        # aria-multiselectable is a grid's attribute, and an empty grid is a group.
        def test_an_empty_group_that_selects_several_is_a_group_and_says_nothing_of_several
          grid = group(label: "Sizes", selection_mode: :multiple).at_css('[data-slot="tag-group-grid"]')

          assert_equal ["group", "multiple", false],
                       [grid["role"], grid["data-poetry--core--tag-group-selection-mode-value"],
                        grid.key?("aria-multiselectable")]
        end

        def test_the_selected_values_mark_their_tags_selected_and_every_other_tag_not
          root = group(label: "People", selection_mode: :multiple, selected: [:ada, "joan", 7, "nobody"]) do |tags|
            tags.with_tag(value: "ada")
            tags.with_tag(value: "grace")
            tags.with_tag(value: :joan)
            tags.with_tag(value: 7)
          end

          assert_equal [["true", ""], ["false", nil], ["true", ""], ["true", ""]], selection_of(root)
        end

        def test_one_selected_value_need_not_be_a_list
          root = group(label: "People", selection_mode: :multiple, selected: "grace") do |tags|
            %w[ada grace].each { |value| tags.with_tag(value: value) }
          end

          assert_equal [["false", nil], ["true", ""]], selection_of(root)
        end

        # At most one tag is selected in :single, so it reads one value.
        def test_a_group_that_selects_one_reads_the_first_selected_value_alone
          root = group(label: "People", selection_mode: :single, selected: %w[grace ada joan]) do |tags|
            %w[ada grace joan].each { |value| tags.with_tag(value: value) }
          end

          assert_equal [["false", nil], ["true", ""], ["false", nil]], selection_of(root)
        end

        def test_a_tag_that_can_be_selected_wears_the_selectable_look_over_the_tags_own
          root = group(label: "People", selection_mode: :single) do |tags|
            tags.with_tag(value: "ada")
            tags.with_tag(value: "grace", class: "mine")
          end
          look = "#{Style.css(:tag)} #{Style.css(:selectable)}"

          assert_equal([look, "#{look} mine"], root.css('[data-slot="tag-group-tag"]').map { |row| row["class"] })
          assert_equal %w[cursor-pointer data-selected:bg-primary data-selected:text-primary-foreground],
                       Style.css(:selectable).split
        end

        # A link tag's press follows its link, so it takes no part in the
        # selection, whatever selected: or the caller says of it. A tag
        # with a blank href is no link.
        def test_a_link_tag_is_never_selected_and_carries_nothing_of_the_selection
          root = group(label: "Topics", selection_mode: :multiple, selected: %w[rails blank],
                       selection_name: "picked") do |tags|
            tags.with_tag(value: "rails", href: "/rails", data: { selected: "true" }, aria: { selected: "true" })
            tags.with_tag(value: "blank", href: "")
          end
          link, blank = root.css('[data-slot="tag-group-tag"]').to_a

          assert_equal [false, false, Style.css(:tag)],
                       [link.key?("aria-selected"), link.key?("data-selected"), link["class"]]
          assert_empty link.css("input")
          assert_equal ["true", "", "blank"], [*blank.to_h.values_at("aria-selected", "data-selected"),
                                               blank.at_css("input")["value"]]
        end

        # A disabled tag renders its text bare, as no link, so it is a tag
        # like any other disabled one: selected as the group says.
        def test_a_disabled_tag_is_selected_as_the_group_says_and_stays_disabled_link_or_not
          root = group(label: "Topics", selection_mode: :multiple, selected: %w[locked soon]) do |tags|
            tags.with_tag(value: "locked", disabled: true)
            tags.with_tag(value: "soon", href: "/soon", disabled: true)
            tags.with_tag(value: "later", disabled: true)
          end
          said = root.css('[data-slot="tag-group-tag"]').map do |row|
            row.to_h.values_at("aria-selected", "data-selected", "aria-disabled", "data-disabled")
          end

          assert_equal [["true", "", "true", ""], ["true", "", "true", ""], ["false", nil, "true", ""]], said
          assert_empty root.css("a")
        end

        # The selection is the group's word: no spelling of a caller's can
        # select a tag the group did not, or clear one it did.
        def test_a_callers_selected_mark_loses_to_the_groups_in_a_group_that_selects
          root = group(label: "People", selection_mode: :multiple, selected: %w[grace]) do |tags|
            tags.with_tag(value: "ada", data: { selected: "true" }, aria: { selected: "true" })
            tags.with_tag(value: "grace", "data-selected": "false", "aria-selected": "false")
          end

          assert_equal [["false", nil], ["true", ""]], selection_of(root)
        end

        def test_a_named_selection_posts_through_one_hidden_checkbox_a_tag_checked_while_selected
          root = group(label: "People", selection_mode: :multiple, selected: %w[grace joan],
                       selection_name: "cc") do |tags|
            tags.with_tag(value: "ada")
            tags.with_tag(value: "grace")
            tags.with_tag(value: "joan", disabled: true)
            tags.with_tag(value: 7, disabled: true)
          end
          boxes = root.css('[data-slot="tag-group-selection-input"]')

          assert_equal([["checkbox", "cc[]", "ada", false, false], ["checkbox", "cc[]", "grace", true, false],
                        ["checkbox", "cc[]", "joan", true, true], ["checkbox", "cc[]", "7", false, true]],
                       boxes.map do |box|
                         [*box.to_h.values_at("type", "name", "value"), box.key?("checked"), box.key?("disabled")]
                       end)
          assert_equal ["true", "-1", Style.css(:selection_input), "sr-only"],
                       [*boxes.first.to_h.values_at("aria-hidden", "tabindex", "class"), Style.css(:selection_input)]
          assert_equal boxes.to_a, root.css("input").to_a
        end

        def test_a_group_that_selects_one_posts_one_value_under_the_bare_name
          root = group(label: "Size", selection_mode: :single, selected: "m", selection_name: "size") do |tags|
            %w[s m].each { |value| tags.with_tag(value: value) }
          end

          assert_equal([["size", "s", false], ["size", "m", true]], root.css("input").map do |box|
            [*box.to_h.values_at("name", "value"), box.key?("checked")]
          end)
        end

        def test_a_selection_with_no_name_or_a_blank_one_posts_nothing
          unnamed, blank = [{}, { selection_name: " " }].map do |options|
            group(label: "Size", selection_mode: :single, selected: "m", **options) { |tags| tags.with_tag(value: "m") }
          end

          assert_empty unnamed.css("input")
          assert_empty blank.css("input")
          assert_equal [["true", ""]], selection_of(unnamed)
        end

        # name: posts the tags present and selection_name: the tags
        # chosen: two lists, two inputs, the selection's last in the cell.
        def test_a_group_that_posts_its_tags_and_its_selection_keeps_both_inputs_in_the_cell
          root = group(label: "People", name: "to", selection_mode: :multiple, selection_name: "cc") do |tags|
            tags.with_tag(value: "ada")
            tags.with_tag(value: "docs", href: "/docs")
          end
          cells = root.css('[role="gridcell"]').map do |cell|
            cell.element_children.map { |child| [child.name, child["type"], child["name"]] }
          end

          assert_equal [[%w[button button] + [nil], %w[input hidden to[]], %w[input checkbox cc[]]],
                        [["a", nil, nil], %w[button button] + [nil], %w[input hidden to[]]]], cells
        end

        def test_selected_values_handed_to_a_group_that_selects_none_are_refused
          error = assert_raises(ArgumentError) do
            render_inline(Component.new(label: "Size", selected: "m")) { |tags| tags.with_tag(value: "m") }
          end

          assert_equal "TagGroup selected: needs selection_mode: :single or :multiple - " \
                       "there is no selection to render", error.message
        end

        def test_a_selection_name_handed_to_a_group_that_selects_none_is_refused
          error = assert_raises(ArgumentError) do
            render_inline(Component.new(label: "Size", selection_mode: :none, selection_name: "size"))
          end

          assert_equal "TagGroup selection_name: needs selection_mode: :single or :multiple - " \
                       "there is no selection to post", error.message
        end

        def test_a_selection_mode_off_the_list_is_refused
          error = assert_raises(ArgumentError) { Component.new(label: "Size", selection_mode: :several) }

          assert_includes error.message, "selection_mode: :several is not one of :none, :single, :multiple"
        end

        # The previews are the docs' examples and the pictures' pages.
        def test_the_single_selection_preview_shows_three_sizes_with_one_selected_and_none_removable
          fragment = render_preview(:single_selection, from: Preview)
          grid = fragment.at_css('[data-slot="tag-group-grid"]')

          assert_equal [%w[Small false], %w[Medium true], %w[Large false]], named_selection_of(fragment)
          assert_equal ["single", false], [grid["data-poetry--core--tag-group-selection-mode-value"],
                                           grid.key?("aria-multiselectable")]
          assert_empty fragment.css('[data-slot="tag-group-remove"], input')
        end

        def test_the_multiple_selection_preview_shows_four_filters_two_selected_one_of_them_disabled
          fragment = render_preview(:multiple_selection, from: Preview)

          assert_equal [%w[Open true], ["Assigned to me", "false"], ["In review", "false"], %w[Locked true]],
                       named_selection_of(fragment)
          assert_equal(%w[Locked], fragment.css("[data-disabled]").map { |row| row["aria-label"] })
          assert_equal "true", fragment.at_css('[data-slot="tag-group-grid"]')["aria-multiselectable"]
        end

        def test_the_selection_as_form_value_preview_posts_the_tags_present_and_the_one_selected
          fragment = render_preview(:selection_as_form_value, from: Preview)
          checked = fragment.css('[data-slot="tag-group-selection-input"]').map do |box|
            [box["name"], box["value"], box.key?("checked")]
          end

          assert_equal [["cc[]", "ada", false], ["cc[]", "grace", true], ["cc[]", "joan", false]], checked
          assert_equal(%w[ada grace joan], fragment.css('input[name="to[]"]').map { |input| input["value"] })
          assert_equal 3, fragment.css('[data-slot="tag-group-remove"]').size
        end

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

        # Which tags of the selecting previews a person can remove: none of
        # the sizes or the filters, Locked among them, and each recipient.
        def test_the_selecting_previews_show_sizes_and_filters_that_stay_and_recipients_that_can_be_removed
          sizes, filters, recipients = %i[single_selection multiple_selection selection_as_form_value].map do |example|
            shown(render_preview(example, from: Preview))
          end

          assert_equal [["Small", false, false], ["Medium", false, false], ["Large", false, false]], sizes
          assert_equal [["Open", false, false], ["Assigned to me", false, false], ["In review", false, false],
                        ["Locked", false, true]], filters
          assert_equal [["Ada", true, false], ["Grace", true, false], ["Joan", true, false]], recipients
        end

        def test_the_default_preview_shows_three_topics_each_with_its_remove_button
          fragment = render_preview(:default, from: Preview)

          assert_equal "Topics", fragment.at_css('[data-slot="tag-group-label"]').text
          assert_equal [["Rails", true, false], ["Hotwire", true, false], ["Ruby", true, false]], shown(fragment)
          assert_empty fragment.css('[data-slot="tag-group"] input')
        end

        def test_the_as_form_value_preview_posts_each_of_its_two_tags_under_the_fields_name
          fragment = render_preview(:as_form_value, from: Preview)

          assert_equal [["News", true, false], ["Release", true, false]], shown(fragment)
          assert_equal([%w[hidden post[topics][] news], %w[hidden post[topics][] release]],
                       fragment.css("input").map { |input| input.to_h.values_at("type", "name", "value") })
        end

        def test_the_with_disabled_preview_shows_three_filters_with_locked_alone_disabled
          fragment = render_preview(:with_disabled, from: Preview)

          assert_equal [["Status: open", true, false], ["Locked", true, true], ["Assignee: me", true, false]],
                       shown(fragment)
          assert_equal([false, true, false],
                       fragment.css('[data-slot="tag-group-remove"]').map { |button| button.key?("disabled") })
        end

        def test_the_without_removal_preview_shows_two_capabilities_and_no_remove_button
          fragment = render_preview(:without_removal, from: Preview)

          assert_equal "Capabilities", fragment.at_css('[data-slot="tag-group-label"]').text
          assert_equal [["Read", false, false], ["Write", false, false]], shown(fragment)
        end

        private

        # The root of a rendered group.
        def group(**, &)
          render_inline(Component.new(**), &).at_css('[data-slot="tag-group"]')
        end

        # One tag of each kind a group renders: plain, disabled, link.
        def assorted(tags)
          tags.with_tag(value: "ada", label: "Ada")
          tags.with_tag(value: "joan", disabled: true, removable: false)
          tags.with_tag(value: "docs", href: "/docs")
        end

        # What each tag says of its selection: aria-selected, and the bare
        # data-selected (an empty string) or nil without it.
        def selection_of(root)
          root.css('[data-slot="tag-group-tag"]').map { |row| row.to_h.values_at("aria-selected", "data-selected") }
        end

        # Each tag's name with its aria-selected, a selected tag wearing
        # data-selected and no other.
        def named_selection_of(fragment)
          fragment.css('[data-slot="tag-group-tag"]').map do |row|
            assert_equal row["aria-selected"] == "true", row.key?("data-selected")

            [row["aria-label"], row["aria-selected"]]
          end
        end

        # Each tag as a person meets it: its words, whether it has a remove
        # button and whether it is disabled.
        def shown(fragment)
          fragment.css('[data-slot="tag-group-tag"]').map do |row|
            [row.at_css('[role="gridcell"]').text.strip, row.css('[data-slot="tag-group-remove"]').size == 1,
             row.key?("data-disabled")]
          end
        end
      end
    end
  end
end
