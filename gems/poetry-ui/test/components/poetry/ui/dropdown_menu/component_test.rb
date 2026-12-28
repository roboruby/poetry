# frozen_string_literal: true

require "test_helper"

module Poetry
  module Ui
    module DropdownMenu
      class ComponentTest < ViewComponent::TestCase
        # The class strings carry ">" ([&_svg...] selectors) - attribute
        # assertions go through Nokogiri, never [^>]* regexes across
        # class attributes (the Accordion test hazard).
        def doc(html)
          Nokogiri::HTML5.fragment(html)
        end

        def render_menu(**, &block)
          block ||= lambda { |menu|
            menu.with_trigger(variant: :outline) { "Open" }
            menu.with_item { "Profile" }
            menu.with_item { "Billing" }
          }
          render_inline(Component.new(**), &block).to_html
        end

        def test_root_hosts_both_controllers_on_one_attributes_instance
          html = render_menu
          root = doc(html).css('[data-slot="dropdown-menu"]').first

          assert_equal "dropdown_menu", root["data-component"]
          # ONE shared Attributes instance: token-concatenated, not overwritten.
          assert_equal "poetry--core--menu poetry--core--popper", root["data-controller"]
          assert_equal "false", root["data-poetry--core--menu-open-value"]
          assert_equal "true", root["data-poetry--core--menu-modal-value"]
          assert_equal "false", root["data-poetry--core--menu-loop-value"]
          assert_equal "bottom", root["data-poetry--core--popper-side-value"]
          assert_equal "center", root["data-poetry--core--popper-align-value"]
          assert_equal "4", root["data-poetry--core--popper-side-offset-value"]
          assert_equal "true", root["data-poetry--core--popper-avoid-collisions-value"]
        end

        def test_trigger_is_an_aria_wired_menu_button
          html = render_menu
          trigger = doc(html).css('button[data-slot="dropdown-menu-trigger"]').first
          content = doc(html).css('[data-slot="dropdown-menu-content"]').first

          assert_equal "menu", trigger["aria-haspopup"]
          assert_equal "false", trigger["aria-expanded"]
          assert_equal content["id"], trigger["aria-controls"]
          refute trigger.key?("data-popup-open"), "closed trigger carries NO state attribute (absence IS the state)"
          assert_equal "anchor", trigger["data-poetry--core--popper-target"]
          assert_includes trigger["data-action"], "click->poetry--core--menu#toggle"
          assert_includes trigger["data-action"], "keydown->poetry--core--menu#triggerKeydown"
          # The composed poetry Button keeps its own identity (demo parity).
          assert_equal "button", trigger["data-component"]
        end

        def test_content_is_a_closed_labelled_menu_with_no_static_layer_controllers
          html = render_menu
          content = doc(html).css('[data-slot="dropdown-menu-content"]').first
          trigger = doc(html).css('[data-slot="dropdown-menu-trigger"]').first

          assert_equal "menu", content["role"]
          assert_equal "vertical", content["aria-orientation"]
          assert_equal trigger["id"], content["aria-labelledby"]
          assert_equal "-1", content["tabindex"]
          assert content.key?("data-closed"), "mounted-closed popup carries bare data-closed"
          refute content.key?("data-open")
          assert content.key?("hidden"), "closed content is hidden (truthful server render)"
          assert_equal "content", content["data-poetry--core--popper-target"]
          # The layer controllers (focus-scope/dismissable/roving-focus) are
          # token-ACTIVATED by the menu controller on open - a static trap
          # on a hidden menu would steal focus at page load.
          assert_nil content["data-controller"]
        end

        def test_open_state_is_server_rendered
          html = render_menu(open: true)
          content = doc(html).css('[data-slot="dropdown-menu-content"]').first
          trigger = doc(html).css('[data-slot="dropdown-menu-trigger"]').first

          assert content.key?("data-open"), "open popup carries bare data-open"
          refute content.key?("data-closed")
          refute content.key?("hidden")
          assert_equal "true", trigger["aria-expanded"]
          assert trigger.key?("data-popup-open"), "open trigger carries bare data-popup-open"
        end

        def test_items_are_role_menuitem_divs_in_the_collection
          html = render_menu
          item = doc(html).css('[data-slot="dropdown-menu-item"]').first

          assert_equal "div", item.name, "menu items are divs, not buttons (APG/Radix-exact)"
          assert_equal "menuitem", item["role"]
          assert_equal "-1", item["tabindex"]
          assert item.key?("data-poetry-collection-item")
          assert_equal "default", item["data-variant"]
          assert_equal "click->poetry--core--menu#activate", item["data-action"]
        end

        def test_item_options_variant_inset_disabled_text_value_close_on_select
          html = render_menu do |menu|
            menu.with_trigger { "Open" }
            menu.with_item(variant: :destructive) { "Delete" }
            menu.with_item(inset: true, text_value: "profile", close_on_select: false) { "Profile" }
            menu.with_item(disabled: true) { "API" }
          end
          destructive, inset, disabled = doc(html).css('[data-slot="dropdown-menu-item"]').to_a

          assert_equal "destructive", destructive["data-variant"]
          assert_equal "true", inset["data-inset"]
          assert_equal "profile", inset["data-text-value"]
          assert_equal "false", inset["data-close-on-select"]
          # divs have no native disabled: aria-disabled + data-disabled together.
          assert_equal "true", disabled["aria-disabled"]
          assert disabled.key?("data-disabled")
        end

        def test_link_item_is_the_anchor_itself_not_a_nested_link
          html = render_menu do |menu|
            menu.with_trigger { "Open" }
            menu.with_item(href: "/profile") { "Profile" }
          end
          item = doc(html).css('[data-slot="dropdown-menu-item"]').first

          # The item IS the anchor (role=menuitem on the <a>) - one interactive
          # element, so it navigates without tripping nested-interactive a11y.
          assert_equal "a", item.name
          assert_equal "/profile", item["href"]
          assert_equal "menuitem", item["role"]
          assert_equal "-1", item["tabindex"]
          assert item.key?("data-poetry-collection-item")
          assert_equal "click->poetry--core--menu#activate", item["data-action"]
          assert_nil item["target"], "an internal link stays same-tab"
        end

        def test_external_link_item_opens_a_new_tab_safely
          html = render_menu do |menu|
            menu.with_trigger { "Open" }
            menu.with_item(href: "https://example.com", external: true) { "Docs" }
          end
          item = doc(html).css('[data-slot="dropdown-menu-item"]').first

          assert_equal "a", item.name
          assert_equal "_blank", item["target"]
          assert_equal "noopener noreferrer", item["rel"]
        end

        def test_disabled_link_item_drops_its_href_and_cannot_navigate
          html = render_menu do |menu|
            menu.with_trigger { "Open" }
            menu.with_item(href: "/admin", disabled: true) { "Admin" }
          end
          item = doc(html).css('[data-slot="dropdown-menu-item"]').first

          # Anchors have no native disabled - a disabled link falls back to the
          # plain menuitem div with no href, so it cannot be followed.
          assert_equal "div", item.name
          refute item.key?("href")
          assert_equal "true", item["aria-disabled"]
          assert item.key?("data-disabled")
        end

        def test_submit_item_is_the_button_in_a_transparent_form
          html = render_menu do |menu|
            menu.with_trigger { "Open" }
            menu.with_item(submit: "/users/sign_out", method: :delete) { "Sign out" }
          end
          item = doc(html).css('[data-slot="dropdown-menu-item"]').first
          form = item.ancestors("form").first

          # The item IS the submit button (role=menuitem on the <button>) - one
          # interactive element - inside button_to's transparent (contents) form.
          assert_equal "button", item.name
          assert_equal "menuitem", item["role"]
          assert_equal "-1", item["tabindex"]
          assert item.key?("data-poetry-collection-item")
          assert_equal "click->poetry--core--menu#activate", item["data-action"]

          refute_nil form, "the submit item is wrapped in a form"
          assert_equal "/users/sign_out", form["action"]
          assert_includes form["class"].to_s, "contents"
          method_override = form.css('input[name="_method"]').first

          assert_equal "delete", method_override["value"], "the DELETE method override rides a hidden field"
        end

        # A <button> sizes to its label where the link items fill the row, so
        # the submit item carries the full width (and a host class still merges).
        def test_submit_item_fills_the_row
          html = render_menu do |menu|
            menu.with_trigger { "Open" }
            menu.with_item(href: "/settings") { "Settings" }
            menu.with_item(submit: "/users/sign_out", method: :delete, class: "gap-3") { "Sign out" }
          end
          link, submit = doc(html).css('[data-slot="dropdown-menu-item"]').to_a
          classes = submit["class"].split

          assert_includes classes, "w-full"
          assert_includes classes, "text-start"
          assert_includes classes, "gap-3"
          refute_includes link["class"].split, "w-full", "link items fill the row on their own"
        end

        def test_a_disabled_submit_item_is_the_plain_row
          html = render_menu do |menu|
            menu.with_trigger { "Open" }
            menu.with_item(submit: "/users/sign_out", method: :delete, disabled: true) { "Sign out" }
          end
          item = doc(html).css('[data-slot="dropdown-menu-item"]').first

          assert_equal "div", item.name
          refute_includes item["class"].split, "w-full"
        end

        def test_unknown_item_variant_raises
          assert_raises(ArgumentError) do
            render_menu do |menu|
              menu.with_trigger { "Open" }
              menu.with_item(variant: :sparkly) { "Nope" }
            end
          end
        end

        def test_checkbox_item_writes_aria_checked_and_data_checked_together
          html = render_menu do |menu|
            menu.with_trigger { "Open" }
            menu.with_checkbox_item(checked: true, close_on_select: false) { "Status Bar" }
            menu.with_checkbox_item(checked: false) { "Panel" }
          end
          checked, unchecked = doc(html).css('[data-slot="dropdown-menu-checkbox-item"]').to_a

          assert_equal "menuitemcheckbox", checked["role"]
          assert_equal "true", checked["aria-checked"]
          assert checked.key?("data-checked")
          refute checked.key?("data-unchecked")
          assert_equal "false", checked["data-close-on-select"]
          assert_equal "false", unchecked["aria-checked"]
          assert unchecked.key?("data-unchecked")
          refute unchecked.key?("data-checked")

          indicator = checked.css('[data-slot="dropdown-menu-checkbox-item-indicator"]').first

          assert indicator, "the check indicator ships built in, named (poetry addition over the anonymous span)"
          assert_equal "true", indicator.css("svg").first["aria-hidden"]
        end

        def test_radio_group_scopes_value_and_checks_the_matching_item
          html = render_menu do |menu|
            menu.with_trigger { "Open" }
            menu.with_radio_group(value: "top") do |group|
              group.with_radio_item(value: "top") { "Top" }
              group.with_radio_item(value: "bottom") { "Bottom" }
            end
          end
          group = doc(html).css('[data-slot="dropdown-menu-radio-group"]').first
          top, bottom = group.css('[data-slot="dropdown-menu-radio-item"]').to_a

          assert_equal "group", group["role"]
          assert_equal "top", group["data-value"]
          assert_equal "menuitemradio", top["role"]
          assert_equal(%w[true top], [top["aria-checked"], top["data-value"]])
          assert top.key?("data-checked")
          refute top.key?("data-unchecked")
          assert_equal "false", bottom["aria-checked"]
          assert bottom.key?("data-unchecked")
          refute bottom.key?("data-checked")
          assert_predicate group.css('[data-slot="dropdown-menu-radio-item-indicator"]'), :any?
        end

        def test_duplicate_radio_values_raise
          error = assert_raises(ArgumentError) do
            render_menu do |menu|
              menu.with_trigger { "Open" }
              menu.with_radio_group(value: "top") do |group|
                group.with_radio_item(value: "top") { "Top" }
                group.with_radio_item(value: "top") { "Top again" }
              end
            end
          end

          assert_includes error.message, "duplicate DropdownMenu radio value"
        end

        def test_label_separator_shortcut_and_group_parts
          html = render_menu do |menu|
            menu.with_trigger { "Open" }
            menu.with_label(inset: true) { "My Account" }
            menu.with_group do |group|
              group.with_item(shortcut: "⇧⌘P") { "Profile" }
            end
            menu.with_separator
            menu.with_item { "Billing" }
          end
          fragment = doc(html)
          label = fragment.css('[data-slot="dropdown-menu-label"]').first
          separator = fragment.css('[data-slot="dropdown-menu-separator"]').first
          group = fragment.css('[data-slot="dropdown-menu-group"]').first
          shortcut = fragment.css('[data-slot="dropdown-menu-shortcut"]').first

          assert_equal "My Account", label.text
          assert_equal "true", label["data-inset"]
          assert_nil label["role"], "label is a styled heading, no ARIA role (Radix-exact)"
          assert_nil label["aria-hidden"], "a label outside any group is plain text to AT"
          assert_equal "separator", separator["role"]
          assert_equal "horizontal", separator["aria-orientation"]
          assert_equal "group", group["role"]
          assert_predicate group.css('[data-slot="dropdown-menu-item"]'), :any?, "groups nest the same item union"
          assert_equal "⇧⌘P", shortcut.text
          assert_equal "true", shortcut["aria-hidden"], "shortcut is a visual hint only (family rule)"
        end

        def test_a_label_inside_a_group_names_the_group_and_hides_its_text
          html = render_menu do |menu|
            menu.with_trigger { "Open" }
            menu.with_group do |group|
              group.with_label { "Account" }
              group.with_item { "Profile" }
            end
          end
          group = doc(html).css('[data-slot="dropdown-menu-group"]').first
          label = group.css('[data-slot="dropdown-menu-label"]').first

          assert_equal label["id"], group["aria-labelledby"], "the group is named by its label"
          assert_equal "true", label["aria-hidden"], "the text is not read a second time as a stray child"
        end

        def test_content_class_lands_on_the_panel_not_the_root
          fragment = doc(render_menu(content_class: "w-56"))

          assert_includes fragment.css('[data-slot="dropdown-menu-content"]').first["class"], "w-56"
          refute_includes fragment.css('[data-slot="dropdown-menu"]').first["class"].to_s, "w-56"
        end

        def test_a_submenu_takes_its_own_content_class
          html = render_menu do |menu|
            menu.with_trigger { "Open" }
            menu.with_sub(content_class: "w-40") do |sub|
              sub.with_trigger { "Share" }
              sub.with_item { "Email" }
            end
          end

          assert_includes doc(html).css('[data-slot="dropdown-menu-sub-content"]').first["class"], "w-40"
        end

        def test_parts_are_ordered_as_declared
          html = render_menu do |menu|
            menu.with_trigger { "Open" }
            menu.with_label { "Account" }
            menu.with_item { "Profile" }
            menu.with_separator
            menu.with_item(variant: :destructive) { "Delete" }
          end
          slots = doc(html).css('[data-slot="dropdown-menu-content"] > [data-slot]').map { |node| node["data-slot"] }

          assert_equal %w[dropdown-menu-label dropdown-menu-item dropdown-menu-separator dropdown-menu-item], slots
        end

        def test_submenu_renders_a_nested_popper_root_with_its_own_aria_pair
          html = render_menu do |menu|
            menu.with_trigger { "Open" }
            menu.with_sub do |sub|
              sub.with_trigger(inset: true) { "Invite users" }
              sub.with_item { "Email" }
            end
          end
          sub = doc(html).css('[data-slot="dropdown-menu-sub"]').first
          sub_trigger = sub.css('[data-slot="dropdown-menu-sub-trigger"]').first
          sub_content = sub.css('[data-slot="dropdown-menu-sub-content"]').first

          # Each sub is a SECOND popper instance: sub_trigger anchor,
          # sub_content content, side right / align start (LTR).
          assert_equal "poetry--core--popper", sub["data-controller"]
          assert_equal "inline-end", sub["data-poetry--core--popper-side-value"]
          assert_equal "start", sub["data-poetry--core--popper-align-value"]

          assert_equal "menuitem", sub_trigger["role"]
          assert_equal "menu", sub_trigger["aria-haspopup"]
          assert_equal "false", sub_trigger["aria-expanded"]
          assert_equal sub_content["id"], sub_trigger["aria-controls"]
          refute sub_trigger.key?("data-popup-open"), "closed sub-trigger carries NO state attribute"
          assert_equal "true", sub_trigger["data-inset"]
          assert sub_trigger.key?("data-poetry-collection-item"), "sub-trigger sits in the PARENT's collection"
          assert_equal "anchor", sub_trigger["data-poetry--core--popper-target"]
          assert_includes sub_trigger["data-action"], "pointerenter->poetry--core--menu#subEnter"
          assert_includes sub_trigger["data-action"], "pointerleave->poetry--core--menu#subLeave"
          assert_includes sub_trigger["data-action"], "click->poetry--core--menu#openSub"
          assert_predicate sub_trigger.css("svg"), :any?, "the trailing chevron ships built in"

          assert_equal "menu", sub_content["role"]
          assert_equal sub_trigger["id"], sub_content["aria-labelledby"]
          assert sub_content.key?("data-closed"), "mounted-closed sub popup carries bare data-closed"
          assert sub_content.key?("hidden")
          assert_equal "content", sub_content["data-poetry--core--popper-target"]
          assert_nil sub_content["data-controller"], "sub layer controllers are runtime-activated"
        end

        def test_dir_sets_the_direction_the_submenu_side_is_read_from
          html = render_menu(dir: :rtl) do |menu|
            menu.with_trigger { "Open" }
            menu.with_sub do |sub|
              sub.with_trigger { "More" }
              sub.with_item { "Import" }
            end
          end
          root = doc(html).css('[data-slot="dropdown-menu"]').first
          sub = doc(html).css('[data-slot="dropdown-menu-sub"]').first

          assert_equal "rtl", root["dir"]
          assert_equal "inline-end", sub["data-poetry--core--popper-side-value"]
        end

        # The root takes a writing direction only when asked.
        def test_without_dir_the_root_takes_no_direction
          refute doc(render_menu).css('[data-slot="dropdown-menu"]').first.key?("dir")
        end

        def test_required_slot_guards
          assert_raises(ArgumentError, "missing trigger") do
            render_inline(Component.new) { |menu| menu.with_item { "Profile" } }
          end
          assert_raises(ArgumentError, "missing items") do
            render_inline(Component.new) { |menu| menu.with_trigger { "Open" } }
          end
          assert_raises(ArgumentError, "sub missing trigger") do
            render_inline(Component.new) do |menu|
              menu.with_trigger { "Open" }
              menu.with_sub { |sub| sub.with_item { "Email" } }
            end
          end
          assert_raises(ArgumentError, "empty radio group") do
            render_inline(Component.new) do |menu|
              menu.with_trigger { "Open" }
              menu.with_radio_group(value: "x")
            end
          end
        end

        def test_disabled_menu_disables_the_composed_trigger_button
          html = render_menu(disabled: true)
          trigger = doc(html).css('button[data-slot="dropdown-menu-trigger"]').first

          assert trigger.key?("disabled")
        end

        def test_source_exact_classes_land_on_content_and_item
          html = render_menu

          assert_includes html, "max-h-(--available-height)"
          assert_includes html, "origin-(--transform-origin)"
          # The destructive focus treatment rides .cn-dropdown-menu-item.
          assert_includes html, "cn-dropdown-menu-item"
        end

        # The wiring blocks below build markup the way a view would.
        # The trigger and the panel as a reader pairs them: every element
        # that wears the trigger's id, the id the panel is labelled by, and
        # whether the trigger still names the panel it opens.
        def pairing(html)
          fragment = doc(html)
          trigger = fragment.at_css('[data-slot="dropdown-menu-trigger"]')
          panel = fragment.at_css('[data-slot="dropdown-menu-content"]')
          [fragment.css(%([id="#{trigger["id"]}"])).map { |node| node["data-slot"] }, panel["aria-labelledby"],
           trigger["aria-controls"] == panel["id"]]
        end

        def test_an_id_given_to_the_trigger_is_the_id_the_panel_is_labelled_by
          symbol, string = [{ id: "account" }, { "id" => "account" }].map do |given|
            render_menu do |menu|
              menu.with_trigger(**given) { "Open" }
              menu.with_item { "Profile" }
            end
          end

          assert_equal [%w[dropdown-menu-trigger], "account", true], pairing(symbol)
          assert_equal pairing(symbol), pairing(string)
        end

        def test_a_blank_id_leaves_the_trigger_the_id_the_menu_gives_it
          html = render_menu do |menu|
            menu.with_trigger(id: "") { "Open" }
            menu.with_item { "Profile" }
          end
          slots, labelled_by, controls = pairing(html)

          assert_equal [%w[dropdown-menu-trigger], true], [slots, controls]
          assert_match(/\Apoetry-dropdown-menu-\h+-trigger\z/, labelled_by)
        end

        def test_a_composed_trigger_is_handed_the_id_it_was_given
          html = render_inline(Component.new) do |menu|
            menu.with_trigger(compose: true, id: "workspace") { |wiring| tag.button("Workspace", **wiring) }
            menu.with_item { "Profile" }
          end.to_html

          assert_equal [%w[dropdown-menu-trigger], "workspace", true], pairing(html)
        end

        def tag = ActionController::Base.helpers.tag

        def test_wiring_block_composes_a_custom_trigger
          html = render_inline(Component.new) do |menu|
            menu.with_trigger(compose: true) do |wiring|
              tag.button("Workspace", class: "custom-trigger", **wiring)
            end
            menu.with_item { "Profile" }
          end.to_html
          fragment = Nokogiri::HTML.fragment(html)
          trigger = fragment.css("button.custom-trigger").first

          assert trigger, "the block's markup renders as the trigger"
          assert_equal "menu", trigger["aria-haspopup"]
          assert_includes trigger["data-action"].to_s, "menu#toggle"
          assert_equal "dropdown-menu-trigger", trigger["data-slot"],
                       "the composed control wears the overlay's trigger identity"
        end

        def test_wiring_block_rejects_slot_options
          error = assert_raises(ArgumentError) do
            render_inline(Component.new) do |menu|
              menu.with_trigger(compose: true, variant: :outline) { |wiring| tag.button(**wiring) }
              menu.with_item { "Profile" }
            end
          end

          assert_match(/don't combine with compose/, error.message)
        end
      end

      # Stable-id replay proofs (the cache-composability foundation).
      class StableIdReplayTest < ViewComponent::TestCase
        def render_keyed(key)
          render_inline(Component.new(key: key)) do |menu|
            menu.with_trigger { "Actions" }
            menu.with_item { "Archive" }
          end.to_html
        end

        def test_keyed_renders_are_byte_identical_across_renders
          # THE fragment-cache replay property: a keyed component's HTML is
          # a pure function of its inputs, so cached copies and fresh
          # renders can never disagree (and never consume any allocator).
          assert_equal render_keyed("inbox-actions"), render_keyed("inbox-actions")
        end

        def test_distinct_keys_derive_distinct_namespaced_ids
          a = render_keyed("inbox-actions")
          b = render_keyed("archive-actions")

          assert_includes a, 'id="poetry-dropdown-menu-inbox-actions'
          assert_includes b, 'id="poetry-dropdown-menu-archive-actions'
        end

        def test_same_key_twice_on_one_page_is_the_documented_duplicate_hazard
          # Pinned, not fixed: duplicate keys are the caller's bug - the
          # composed-DOM tripwire (gate task) is what catches it live.
          page_html = render_keyed("inbox-actions") + render_keyed("inbox-actions")

          assert_equal 2, page_html.scan('id="poetry-dropdown-menu-inbox-actions-content"').size
        end

        def test_unkeyed_renders_stay_random
          unkeyed = lambda do
            render_inline(Component.new) do |menu|
              menu.with_trigger { "Actions" }
              menu.with_item { "Archive" }
            end.to_html
          end

          refute_equal unkeyed.call, unkeyed.call
        end

        def test_the_descriptions_preview_shows_a_line_under_the_label_of_each_kind_of_row
          fragment = render_preview(:descriptions, from: Preview)
          trigger = fragment.at_css('[data-slot="dropdown-menu-trigger"]')
          content = fragment.at_css('[data-slot="dropdown-menu-content"]')

          assert_equal %w[Edit outline true], [trigger.text.strip, trigger["data-variant"], trigger["aria-expanded"]]
          assert_equal [true, false, "start"],
                       [content.key?("data-open"), content.key?("hidden"), content["data-align"]]
          assert_includes content["class"].split, "w-64"
          assert_equal %w[item item separator checkbox-item radio-group], laid_out(content)
          assert_equal [["Copy", "Copy the selected text", "⌘C", false, nil, nil],
                        ["Cut", "Cut the selected text", "⌘X", true, nil, nil],
                        ["Sidebar", "Shown beside every page", nil, false, "true", nil],
                        ["List", "One row for each file", nil, false, "true", "list"],
                        ["Grid", nil, nil, false, "false", "grid"]], shown(content)
          assert_equal "list", content.at_css('[data-slot="dropdown-menu-radio-group"]')["data-value"]
        end

        private

        # Each row of a menu as a person meets it: its label's own words,
        # the line under them, its shortcut, whether an icon leads the
        # label, and what the row says of being checked and of its value.
        def shown(content)
          content.css("[role^=menuitem]").map do |row|
            text = row.at_css('[data-slot="dropdown-menu-item-text"]')
            description = row.at_css('[data-slot="dropdown-menu-item-description"]')
            shortcut = row.at_css('[data-slot="dropdown-menu-shortcut"]')
            lead = text.element_children.first if text
            [(text || row).xpath("text()").text.strip, description&.text, shortcut&.text,
             lead&.name == "svg", row["aria-checked"], row["data-value"]]
          end
        end

        # The slots of a panel's own children, in order, less the family's prefix.
        def laid_out(content)
          content.element_children.map { |child| child["data-slot"].delete_prefix("dropdown-menu-") }
        end
      end
    end
  end
end
