# frozen_string_literal: true

require "test_helper"

module Poetry
  module Ui
    # The parts every menu family shares (Menus), read through a dropdown
    # menu at the edges the families' own tests leave: what a part does not
    # wear, and parts nested in each other.
    class MenusTest < ViewComponent::TestCase
      def render_menu(**)
        render_inline(DropdownMenu::Component.new(**)) do |menu|
          menu.with_trigger { "Open" }
          yield menu
        end
      end

      def part(html, name) = html.at_css(%([data-slot="dropdown-menu-#{name}"]))

      def parts(html, name) = html.css(%([data-slot="dropdown-menu-#{name}"]))

      # A row's children as a stylesheet and a reader meet them: a part by
      # its slot, words as they are.
      def children(row)
        row.children.map { |child| child.text? ? child.text : child["data-slot"] }
      end

      # What every row wore before description: existed, whatever its kind.
      ROW = { "tabindex" => "-1", "data-poetry-collection-item" => "",
              "data-action" => "click->poetry--core--menu#activate" }.freeze

      def test_an_item_wears_the_flags_it_is_given_and_no_other
        html = render_menu do |menu|
          menu.with_item { "Profile" }
          menu.with_item(inset: true, disabled: true, text_value: "p", close_on_select: false) { "Billing" }
        end
        flags = %w[data-inset aria-disabled data-disabled data-text-value data-close-on-select]
        plain, flagged = parts(html, "item")

        assert_empty flags & plain.keys
        assert_equal ["true", "true", "", "p", "false"], flagged.to_h.values_at(*flags)
      end

      def test_a_checkbox_item_is_unchecked_until_told_and_its_indicator_wears_the_familys_classes_alone
        html = render_menu { |menu| menu.with_checkbox_item { "Status bar" } }
        box = part(html, "checkbox-item")
        style = DropdownMenu::Style

        assert_equal ["false", ""], box.to_h.values_at("aria-checked", "data-unchecked")
        refute box.key?("data-checked")
        assert_equal style.css(:item_indicator, class: [style.css(:item_indicator_state)]),
                     part(html, "checkbox-item-indicator")["class"]
      end

      def test_a_label_is_inset_only_when_asked_and_a_separator_holds_nothing
        html = render_menu do |menu|
          menu.with_label { "Account" }
          menu.with_label(inset: true) { "Team" }
          menu.with_separator
          menu.with_item { "Profile" }
        end
        plain, inset = parts(html, "label")

        refute plain.key?("data-inset")
        assert_equal "true", inset["data-inset"]
        assert_equal "", part(html, "separator").inner_html
      end

      def test_a_group_is_named_by_its_label_only_when_it_has_one
        html = render_menu do |menu|
          menu.with_group { |group| group.with_item { "Bare" } }
          menu.with_group do |group|
            group.with_label { "Named" }
            group.with_item { "Profile" }
          end
        end
        bare, named = parts(html, "group")

        refute bare.key?("aria-labelledby")
        assert_match(/\Apoetry-dropdown-menu-group-\h+-label\z/, named["aria-labelledby"])
        assert_equal named["aria-labelledby"], part(named, "label")["id"]
      end

      def test_a_radio_group_with_no_value_checks_nothing_and_says_no_value
        html = render_menu do |menu|
          menu.with_radio_group do |group|
            group.with_radio_item(value: "") { "None" }
            group.with_radio_item(value: "a") { "A" }
          end
        end

        refute part(html, "radio-group").key?("data-value")
        assert_equal(%w[false false], parts(html, "radio-item").map { |item| item["aria-checked"] })
      end

      def test_a_submenu_takes_its_side_from_the_menus_direction_through_any_nesting
        nested = lambda do |menu|
          menu.with_group do |group|
            group.with_sub do |sub|
              sub.with_trigger { "More" }
              sub.with_sub do |deeper|
                deeper.with_trigger { "Deeper" }
                deeper.with_group do |inner|
                  inner.with_sub do |deepest|
                    deepest.with_trigger { "Deepest" }
                    deepest.with_item { "End" }
                  end
                end
              end
            end
          end
        end
        sides = ->(html) { parts(html, "sub").map { |sub| sub["data-poetry--core--popper-side-value"] } }

        assert_equal %w[inline-end inline-end inline-end], sides.call(render_menu(dir: :rtl, &nested))
        assert_equal %w[inline-end inline-end inline-end], sides.call(render_menu(&nested))
      end

      def test_a_submenu_needs_an_item_and_its_ids_hang_from_one_made_for_it
        error = assert_raises(ArgumentError) do
          render_menu { |menu| menu.with_sub { |sub| sub.with_trigger { "More" } } }
        end
        html = render_menu do |menu|
          2.times do
            menu.with_sub do |sub|
              sub.with_trigger { "More" }
              sub.with_item { "End" }
            end
          end
        end
        first, second = parts(html, "sub-trigger")

        assert_match(/sub requires at least one item/, error.message)
        assert_match(/\Apoetry-dropdown-menu-sub-\h+-trigger\z/, first["id"])
        assert_equal first["id"].sub(/trigger\z/, "content"), first["aria-controls"]
        refute_equal first["id"], second["id"]
      end

      def test_an_id_given_to_a_submenus_trigger_is_the_id_the_submenu_is_labelled_by
        html = render_menu do |menu|
          [{ id: "share" }, { "id" => "export" }, { id: "" }].each do |given|
            menu.with_sub do |sub|
              sub.with_trigger(**given) { "More" }
              sub.with_item { "End" }
            end
          end
        end
        triggers = parts(html, "sub-trigger")
        panels = parts(html, "sub-content")

        assert_equal(%w[share export], triggers.first(2).map { |trigger| trigger["id"] })
        assert_match(/\Apoetry-dropdown-menu-sub-\h+-trigger\z/, triggers.last["id"])
        assert_equal(triggers.map { |trigger| trigger["id"] }, panels.map { |panel| panel["aria-labelledby"] })
        assert_equal(panels.map { |panel| panel["id"] }, triggers.map { |trigger| trigger["aria-controls"] })
        assert_equal([1, 1, 1], triggers.map { |trigger| html.css(%([id="#{trigger["id"]}"])).size })
      end

      def test_a_submit_items_form_is_the_menus_own_whatever_form_is_asked_for
        html = render_menu do |menu|
          menu.with_item(submit: "/logout", form: { class: "mine" }) { "Log out" }
          menu.with_item(submit: "/leave", "form" => { class: "mine" }) { "Leave" }
        end

        assert_equal(%w[contents contents], html.css("form").map { |form| form["class"] })
        assert_equal(%w[post post], html.css("form").map { |form| form["method"] })
        assert_empty html.css("button[form]")
      end

      def test_a_row_given_no_description_is_the_markup_it_always_was
        html = render_menu do |menu|
          menu.with_item(shortcut: "⌘P") { "Profile" }
          menu.with_checkbox_item(class: "mine") { "Status bar" }
          menu.with_radio_group { |group| group.with_radio_item(value: "top", class: "mine") { "Top" } }
        end
        style = DropdownMenu::Style
        item, box, radio = %w[item checkbox-item radio-item].map { |name| part(html, name) }

        assert_equal ROW.merge("data-slot" => "dropdown-menu-item", "role" => "menuitem", "data-variant" => "default",
                               "class" => style.css(:item)), item.to_h
        assert_equal %(Profile<span data-slot="dropdown-menu-shortcut" aria-hidden="true" ) +
                     %(class="cn-dropdown-menu-shortcut">⌘P</span>), item.inner_html
        assert_equal ROW.merge("data-slot" => "dropdown-menu-checkbox-item", "role" => "menuitemcheckbox",
                               "aria-checked" => "false", "data-unchecked" => "",
                               "class" => style.css(:checkbox_item, class: "mine")), box.to_h
        assert_equal ["dropdown-menu-checkbox-item-indicator", "Status bar"], children(box)
        assert_equal ROW.merge("data-slot" => "dropdown-menu-radio-item", "role" => "menuitemradio",
                               "data-value" => "top", "aria-checked" => "false", "data-unchecked" => "",
                               "class" => style.css(:radio_item, class: "mine")), radio.to_h
        assert_equal %w[dropdown-menu-radio-item-indicator Top], children(radio)
      end

      def test_a_blank_description_is_no_description
        html = render_menu do |menu|
          menu.with_item(shortcut: "⌘P") { "Profile" }
          menu.with_item(shortcut: "⌘P", description: " ") { "Profile" }
          menu.with_checkbox_item { "Status bar" }
          menu.with_checkbox_item(description: "") { "Status bar" }
          menu.with_radio_group do |group|
            group.with_radio_item(value: "top") { "Top" }
            group.with_radio_item(value: "end", description: nil) { "Top" }
          end
        end

        %w[item checkbox-item radio-item].each do |name|
          plain, blank = parts(html, name)

          assert_equal plain.to_html.sub(%(data-value="top"), %(data-value="end")), blank.to_html
        end
        assert_empty html.css("[aria-describedby], [data-slot$=-item-text], [data-slot$=-item-description]")
      end

      def test_a_described_item_holds_its_label_and_its_description_in_parts_of_their_own_before_the_shortcut
        html = render_menu { |menu| menu.with_item(description: "Name & photo", shortcut: "⌘P") { "Profile" } }
        row = part(html, "item")
        text = part(row, "item-text")
        description = part(row, "item-description")
        style = DropdownMenu::Style

        assert_equal %w[dropdown-menu-item-text dropdown-menu-item-description dropdown-menu-shortcut], children(row)
        assert_equal style.css(:item, class: style.css(:item_described)), row["class"]
        assert_equal([true, false], %w[grid flex].map { |display| row["class"].split.include?(display) })
        assert_equal ["span", "Profile", style.css(:item_text)], [text.name, text.inner_html, text["class"]]
        assert_equal ["span", "Name &amp; photo", style.css(:item_description)],
                     [description.name, description.inner_html, description["class"]]
        assert_includes description["class"].split, "cn-field-description"
      end

      def test_a_described_row_is_named_by_its_label_and_described_by_its_description
        html = render_menu { |menu| menu.with_item(description: "Your name and photo") { "Profile" } }
        row = part(html, "item")
        menu_id = part(html, "trigger")["id"].delete_suffix("-trigger")

        assert_equal ["#{menu_id}-item-1-text", "#{menu_id}-item-1-description"],
                     row.to_h.values_at("aria-labelledby", "aria-describedby")
        assert_equal row.to_h.values_at("aria-labelledby", "aria-describedby"),
                     [part(row, "item-text")["id"], part(row, "item-description")["id"]]
      end

      def test_a_described_checkbox_or_radio_item_keeps_its_indicator_first_and_wears_the_same_layout
        html = render_menu do |menu|
          menu.with_checkbox_item(description: "Shown beside every page", shortcut: "⌘B") { "Sidebar" }
          menu.with_radio_group do |group|
            group.with_radio_item(value: "list", description: "One row for each file", shortcut: "⌘1") { "List" }
          end
        end
        style = DropdownMenu::Style
        box = part(html, "checkbox-item")
        radio = part(html, "radio-item")
        after = %w[dropdown-menu-item-text dropdown-menu-item-description dropdown-menu-shortcut]

        assert_equal ["dropdown-menu-checkbox-item-indicator", *after], children(box)
        assert_equal ["dropdown-menu-radio-item-indicator", *after], children(radio)
        assert_equal style.css(:checkbox_item, class: style.css(:item_described)), box["class"]
        assert_equal style.css(:radio_item, class: style.css(:item_described)), radio["class"]
        assert_equal ["Sidebar", "Shown beside every page", "⌘B"], box.element_children.drop(1).map(&:text)
        assert_equal ["List", "One row for each file", "⌘1"], radio.element_children.drop(1).map(&:text)
        [box, radio].each do |row|
          assert_equal [part(row, "item-text")["id"], part(row, "item-description")["id"]],
                       row.to_h.values_at("aria-labelledby", "aria-describedby")
        end
      end

      def test_described_rows_are_counted_at_their_own_level_and_hang_their_ids_from_its_id
        html = render_menu do |menu|
          menu.with_item(description: "One") { "First" }
          menu.with_item { "Plain" }
          menu.with_checkbox_item(description: "Two") { "Second" }
          menu.with_group do |group|
            group.with_label { "Group" }
            group.with_item(description: "Three") { "Third" }
          end
          menu.with_radio_group do |group|
            group.with_radio_item(value: "a", description: "Four") { "Fourth" }
            group.with_radio_item(value: "b", description: "Five") { "Fifth" }
          end
          menu.with_sub do |sub|
            sub.with_trigger { "More" }
            sub.with_item(description: "Six") { "Sixth" }
          end
        end
        ids = parts(html, "item-text").map { |text| text["id"] }
        menu_id = part(html, "trigger")["id"].delete_suffix("-trigger")
        group_id = part(html, "label")["id"].delete_suffix("-label")
        sub_id = part(html, "sub-trigger")["id"].delete_suffix("-trigger")

        assert_equal ["#{menu_id}-item-1-text", "#{menu_id}-item-2-text", "#{group_id}-item-1-text"], ids.first(3)
        assert_match(/\Apoetry-dropdown-menu-radio-group-\h+-item-1-text\z/, ids[3])
        assert_equal ids[3].sub(/1-text\z/, "2-text"), ids[4]
        assert_equal "#{sub_id}-item-1-text", ids[5]
        assert_equal(ids.map { |id| id.sub(/text\z/, "description") },
                     parts(html, "item-description").map { |description| description["id"] })
      end

      def test_a_keyed_menu_renders_the_same_ids_for_its_described_rows_every_time
        described = lambda do |menu|
          menu.with_item(description: "One") { "First" }
          menu.with_radio_group(key: "view") do |group|
            group.with_radio_item(value: "list", description: "Two") { "Second" }
          end
        end
        named = lambda do
          render_menu(key: "edit", &described).css("[aria-describedby]").map { |row| row["aria-labelledby"] }
        end

        assert_equal %w[poetry-dropdown-menu-edit-item-1-text poetry-dropdown-menu-radio-group-view-item-1-text],
                     named.call
        assert_equal named.call, named.call
      end

      def test_a_described_row_keeps_the_name_and_the_descriptions_its_caller_gave_it
        html = render_menu do |menu|
          menu.with_item(description: "One", "aria-describedby" => "hint") { "First" }
          menu.with_item(description: "Two", aria: { describedby: "hint more", label: "Second row" }) { "Second" }
          menu.with_checkbox_item(description: "Three", "aria-labelledby" => "elsewhere") { "Third" }
        end
        first, second = parts(html, "item")
        third = part(html, "checkbox-item")
        own = ->(row) { part(row, "item-description")["id"] }

        assert_equal [part(first, "item-text")["id"], "#{own.call(first)} hint"],
                     first.to_h.values_at("aria-labelledby", "aria-describedby")
        assert_equal ["Second row", nil, "#{own.call(second)} hint more"],
                     second.to_h.values_at("aria-label", "aria-labelledby", "aria-describedby")
        assert_equal ["elsewhere", own.call(third)], third.to_h.values_at("aria-labelledby", "aria-describedby")
      end

      def test_a_described_link_and_a_described_submit_item_hold_the_same_parts
        html = render_menu do |menu|
          menu.with_item(description: "Your name and photo", href: "/profile") { "Profile" }
          menu.with_item(description: "Ends the session", submit: "/logout") { "Log out" }
        end
        link, button = parts(html, "item")
        style = DropdownMenu::Style

        assert_equal %w[a button], [link.name, button.name]
        assert_equal ["Profile", "Your name and photo"], link.element_children.map(&:text)
        assert_equal ["Log out", "Ends the session"], button.element_children.map(&:text)
        assert_equal style.css(:item, class: [style.css(:item_described), style.css(:item_submit)]), button["class"]
        [link, button].each do |row|
          assert_equal %w[dropdown-menu-item-text dropdown-menu-item-description], children(row)
          assert_equal [part(row, "item-text")["id"], part(row, "item-description")["id"]],
                       row.to_h.values_at("aria-labelledby", "aria-describedby")
        end
      end

      # In focus a row's fill is too dark for the muted colour a description
      # wears at rest (3.99:1 in light mode), on a destructive row as on any.
      def test_a_description_takes_its_rows_colour_while_the_row_has_focus_on_a_destructive_row_too
        html = render_menu do |menu|
          menu.with_item(description: "Keeps the original") { "Duplicate" }
          menu.with_item(variant: :destructive, description: "Cannot be undone") { "Delete" }
        end
        plain, destructive = parts(html, "item-description").map { |description| description["class"].split }

        assert_equal plain, destructive
        assert_includes plain, "[:focus>&]:text-inherit"
        assert_empty(plain.grep(/destructive/))
        [ContextMenu, Menubar].each do |family|
          assert_equal DropdownMenu::Style.css(:item_description), family::Style.css(:item_description)
        end
      end

      def test_a_callers_class_on_a_described_row_wins_over_the_rows_layout
        html = render_menu do |menu|
          menu.with_item(description: "One", class: "gap-y-2") { "First" }
          menu.with_checkbox_item(description: "Two", class: "gap-y-2") { "Second" }
          menu.with_radio_group do |group|
            group.with_radio_item(value: "a", description: "Three", class: "gap-y-2") { "Third" }
          end
        end

        %w[item checkbox-item radio-item].each do |name|
          classes = part(html, name)["class"].split

          assert_equal %w[grid gap-y-2], classes & %w[grid gap-y-0.5 gap-y-2]
        end
      end
    end
  end
end
