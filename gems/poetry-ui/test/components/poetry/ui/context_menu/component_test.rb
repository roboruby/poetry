# frozen_string_literal: true

require "test_helper"

module Poetry
  module Ui
    module ContextMenu
      class ComponentTest < ViewComponent::TestCase
        # The class strings carry ">" ([&_svg...] selectors) - attribute
        # assertions go through Nokogiri, never [^>]* regexes across
        # class attributes (the Accordion test hazard).
        def doc(html)
          Nokogiri::HTML5.fragment(html)
        end

        def render_menu(**, &block)
          block ||= lambda { |menu|
            menu.with_trigger { "Surface" }
            menu.with_item { "Rename" }
            menu.with_item { "Duplicate" }
          }
          render_inline(Component.new(**), &block).to_html
        end

        def test_root_hosts_all_three_controllers_on_one_attributes_instance
          html = render_menu
          root = doc(html).css('[data-slot="context-menu"]').first

          assert_equal "context_menu", root["data-component"]
          # ONE shared Attributes instance: token-concatenated, not overwritten.
          assert_equal "poetry--core--context-menu poetry--core--menu poetry--core--popper",
                       root["data-controller"]
          assert_equal "700", root["data-poetry--core--context-menu-long-press-delay-value"]
          assert_equal "false", root["data-poetry--core--context-menu-disabled-value"]
          assert_equal "false", root["data-poetry--core--menu-open-value"]
          assert_equal "true", root["data-poetry--core--menu-modal-value"]
          # side: defaults to the end of the line; align start / side_offset 2 stay fixed.
          assert_equal "inline-end", root["data-poetry--core--popper-side-value"]
          assert_equal "start", root["data-poetry--core--popper-align-value"]
          assert_equal "2", root["data-poetry--core--popper-side-offset-value"]
          assert_equal "true", root["data-poetry--core--popper-avoid-collisions-value"]
        end

        # side: is API (Base UI parity - ContextMenuContent exposes side);
        # it seeds BOTH the popper value and the content's data-side.
        def test_side_option_seeds_popper_and_content
          html = render_menu(side: :top)
          fragment = doc(html)

          assert_equal "top",
                       fragment.css('[data-slot="context-menu"]').first["data-poetry--core--popper-side-value"]
          assert_equal "top", fragment.css('[data-slot="context-menu-content"]').first["data-side"]
        end

        # The panel says one of the four sides until popper has placed it.
        def test_the_default_side_is_the_end_of_the_line_as_far_as_the_server_knows_it
          { {} => %w[inline-end right], { dir: :ltr } => %w[inline-end right], { dir: :rtl } => %w[inline-end left],
            { dir: :rtl, side: :right } => %w[right right], { side: :left } => %w[left left] }.each do |options, sides|
            menu = doc(render_menu(**options))
            root = menu.css('[data-slot="context-menu"]').first
            content = menu.css('[data-slot="context-menu-content"]').first

            assert_equal sides, [root["data-poetry--core--popper-side-value"], content["data-side"]], options.inspect
          end
        end

        def test_trigger_is_a_role_less_surface_not_a_button
          html = render_menu
          trigger = doc(html).css('[data-slot="context-menu-trigger"]').first
          content = doc(html).css('[data-slot="context-menu-content"]').first

          assert_equal "span", trigger.name, "the surface defaults to an inline span"
          # The DELTA, asserted not just unasserted: the surface is NOT a widget.
          assert_nil trigger["aria-haspopup"]
          assert_nil trigger["aria-expanded"]
          assert_nil trigger["role"]
          assert_nil trigger["tabindex"]
          refute trigger.key?("data-popup-open"), "closed trigger carries NO state attribute (absence IS the state)"
          assert_includes trigger["style"], "-webkit-touch-callout: none"
          assert_equal content["id"], trigger["aria-controls"]
          assert_equal "anchor", trigger["data-poetry--core--popper-target"]
          assert_includes trigger["data-action"], "contextmenu->poetry--core--context-menu#open"
          assert_includes trigger["data-action"], "pointerdown->poetry--core--context-menu#pressStart"
          assert_includes trigger["data-action"], "pointermove->poetry--core--context-menu#pressCancel"
          assert_includes trigger["data-action"], "pointerup->poetry--core--context-menu#pressCancel"
          assert_includes trigger["data-action"], "pointercancel->poetry--core--context-menu#pressCancel"
        end

        def test_trigger_surface_is_polymorphic_and_merges_style
          html = render_menu do |menu|
            menu.with_trigger(tag: :div, style: "min-height: 150px", class: "border-dashed") { "Card" }
            menu.with_item { "Open" }
          end
          trigger = doc(html).css('[data-slot="context-menu-trigger"]').first

          assert_equal "div", trigger.name
          assert_includes trigger["style"], "-webkit-touch-callout: none"
          assert_includes trigger["style"], "min-height: 150px"
          assert_includes trigger["class"], "border-dashed"
        end

        def test_content_is_a_closed_labelled_menu_with_no_static_layer_controllers
          html = render_menu
          content = doc(html).css('[data-slot="context-menu-content"]').first

          assert_equal "menu", content["role"]
          assert_equal "vertical", content["aria-orientation"]
          # No aria-labelledby to a non-widget surface: the i18n fallback names the menu.
          assert_nil content["aria-labelledby"]
          assert_equal "Context menu", content["aria-label"]
          assert_equal "-1", content["tabindex"]
          assert content.key?("data-closed"), "mounted-closed popup carries bare data-closed"
          refute content.key?("data-open")
          assert content.key?("hidden"), "closed content is hidden (truthful server render)"
          assert_equal "right", content["data-side"]
          assert_equal "start", content["data-align"]
          assert_equal "content", content["data-poetry--core--popper-target"]
          # The layer controllers are token-ACTIVATED by the menu controller on open.
          assert_nil content["data-controller"]
        end

        def test_label_option_names_the_menu
          html = render_menu(label: "Row actions")
          content = doc(html).css('[data-slot="context-menu-content"]').first

          assert_equal "Row actions", content["aria-label"]
        end

        def test_open_state_is_server_rendered
          html = render_menu(open: true)
          content = doc(html).css('[data-slot="context-menu-content"]').first
          trigger = doc(html).css('[data-slot="context-menu-trigger"]').first

          assert content.key?("data-open"), "open popup carries bare data-open"
          refute content.key?("data-closed")
          refute content.key?("hidden")
          assert trigger.key?("data-popup-open"), "open trigger carries bare data-popup-open"
          assert_nil trigger["aria-expanded"], "open state never introduces ARIA onto the surface"
        end

        def test_disabled_surface_keeps_no_inert_markup_only_the_styling_hook
          html = render_menu(disabled: true)
          root = doc(html).css('[data-slot="context-menu"]').first
          trigger = doc(html).css('[data-slot="context-menu-trigger"]').first

          # disabled stands the JS handlers down (native menu passthrough) -
          # the wiring stays; only the value + the styling hook flip.
          assert_equal "true", root["data-poetry--core--context-menu-disabled-value"]
          assert trigger.key?("data-disabled")
          assert_includes trigger["data-action"], "contextmenu->poetry--core--context-menu#open"
        end

        def test_focusable_surface_mode_is_opt_in
          html = render_menu(focusable_surface: true)
          trigger = doc(html).css('[data-slot="context-menu-trigger"]').first

          assert_equal "0", trigger["tabindex"]
          assert_equal "Shift+F10", trigger["aria-keyshortcuts"]
          assert_nil trigger["role"], "focusable-surface mode still adds no role"
          assert_nil trigger["aria-haspopup"]
        end

        def test_long_press_delay_is_an_option
          html = render_menu(long_press_delay: 500)
          root = doc(html).css('[data-slot="context-menu"]').first

          assert_equal "500", root["data-poetry--core--context-menu-long-press-delay-value"]
        end

        def test_items_are_role_menuitem_divs_in_the_collection
          html = render_menu
          item = doc(html).css('[data-slot="context-menu-item"]').first

          assert_equal "div", item.name, "menu items are divs, not buttons (APG/Radix-exact)"
          assert_equal "menuitem", item["role"]
          assert_equal "-1", item["tabindex"]
          assert item.key?("data-poetry-collection-item")
          assert_equal "default", item["data-variant"]
          assert_equal "click->poetry--core--menu#activate", item["data-action"]
        end

        def test_link_and_submit_items_render_as_anchor_and_button
          html = render_menu do |menu|
            menu.with_trigger { "Surface" }
            menu.with_item(href: "/open") { "Open" }
            menu.with_item(submit: "/archive", method: :delete) { "Archive" }
          end
          link, submit = doc(html).css('[data-slot="context-menu-item"]').to_a

          # Link/submit items ARE the anchor / submit button (role=menuitem), a11y-clean.
          assert_equal "a", link.name
          assert_equal "/open", link["href"]
          assert_equal "menuitem", link["role"]

          assert_equal "button", submit.name
          assert_includes submit["class"].split, "w-full", "the submit item fills the row"
          assert_equal "menuitem", submit["role"]
          refute_nil submit.ancestors("form").first, "the submit item is wrapped in a form"
        end

        def test_item_options_variant_inset_disabled_shortcut
          html = render_menu do |menu|
            menu.with_trigger { "Surface" }
            menu.with_item(variant: :destructive) { "Delete" }
            menu.with_item(inset: true, shortcut: "⌘R") { "Reload" }
            menu.with_item(disabled: true) { "Forward" }
          end
          destructive, inset, disabled = doc(html).css('[data-slot="context-menu-item"]').to_a
          shortcut = doc(html).css('[data-slot="context-menu-shortcut"]').first

          assert_equal "destructive", destructive["data-variant"]
          assert_equal "true", inset["data-inset"]
          assert_equal "true", disabled["aria-disabled"]
          assert disabled.key?("data-disabled")
          assert_equal "⌘R", shortcut.text
          assert_equal "true", shortcut["aria-hidden"], "shortcut is a visual hint only (family rule)"
        end

        def test_unknown_item_variant_raises
          assert_raises(ArgumentError) do
            render_menu do |menu|
              menu.with_trigger { "Surface" }
              menu.with_item(variant: :sparkly) { "Nope" }
            end
          end
        end

        def test_checkbox_and_radio_items_write_aria_checked_and_data_checked_together
          html = render_menu do |menu|
            menu.with_trigger { "Surface" }
            menu.with_checkbox_item(checked: true, close_on_select: false) { "Show Bookmarks" }
            menu.with_radio_group(value: "pedro") do |group|
              group.with_radio_item(value: "pedro") { "Pedro" }
              group.with_radio_item(value: "colm") { "Colm" }
            end
          end
          checkbox = doc(html).css('[data-slot="context-menu-checkbox-item"]').first
          group = doc(html).css('[data-slot="context-menu-radio-group"]').first
          pedro, colm = group.css('[data-slot="context-menu-radio-item"]').to_a

          assert_equal "menuitemcheckbox", checkbox["role"]
          assert_equal "true", checkbox["aria-checked"]
          assert checkbox.key?("data-checked")
          refute checkbox.key?("data-unchecked")
          assert_equal "false", checkbox["data-close-on-select"]
          assert_equal "group", group["role"]
          assert_equal "pedro", group["data-value"]
          assert_equal "true", pedro["aria-checked"]
          assert pedro.key?("data-checked")
          refute pedro.key?("data-unchecked")
          assert_equal "false", colm["aria-checked"]
          assert colm.key?("data-unchecked")
          refute colm.key?("data-checked")
          assert_predicate group.css('[data-slot="context-menu-radio-item-indicator"]'), :any?
        end

        def test_duplicate_radio_values_raise
          error = assert_raises(ArgumentError) do
            render_menu do |menu|
              menu.with_trigger { "Surface" }
              menu.with_radio_group(value: "a") do |group|
                group.with_radio_item(value: "a") { "A" }
                group.with_radio_item(value: "a") { "A again" }
              end
            end
          end

          assert_includes error.message, "duplicate ContextMenu radio value"
        end

        def test_label_separator_and_group_parts
          html = render_menu do |menu|
            menu.with_trigger { "Surface" }
            menu.with_label(inset: true) { "People" }
            menu.with_group do |group|
              group.with_item { "Open" }
            end
            menu.with_separator
            menu.with_item { "Rename" }
          end
          fragment = doc(html)
          label = fragment.css('[data-slot="context-menu-label"]').first
          separator = fragment.css('[data-slot="context-menu-separator"]').first
          group = fragment.css('[data-slot="context-menu-group"]').first

          assert_equal "People", label.text
          assert_equal "true", label["data-inset"]
          assert_nil label["role"]
          assert_equal "separator", separator["role"]
          assert_equal "group", group["role"]
          assert_predicate group.css('[data-slot="context-menu-item"]'), :any?
        end

        def test_submenu_renders_a_nested_popper_root_with_its_own_aria_pair
          html = render_menu do |menu|
            menu.with_trigger { "Surface" }
            menu.with_sub do |sub|
              sub.with_trigger(inset: true) { "More Tools" }
              sub.with_item { "Developer Tools" }
            end
          end
          sub = doc(html).css('[data-slot="context-menu-sub"]').first
          sub_trigger = sub.css('[data-slot="context-menu-sub-trigger"]').first
          sub_content = sub.css('[data-slot="context-menu-sub-content"]').first

          assert_equal "poetry--core--popper", sub["data-controller"]
          assert_equal "inline-end", sub["data-poetry--core--popper-side-value"]
          assert_equal "start", sub["data-poetry--core--popper-align-value"]

          # Sub-triggers ARE menuitems - the widget ARIA lives here, not on the surface.
          assert_equal "menuitem", sub_trigger["role"]
          assert_equal "menu", sub_trigger["aria-haspopup"]
          assert_equal "false", sub_trigger["aria-expanded"]
          assert_equal sub_content["id"], sub_trigger["aria-controls"]
          assert_equal "true", sub_trigger["data-inset"]
          assert_predicate sub_trigger.css("svg"), :any?, "the trailing chevron ships built in"

          assert_equal "menu", sub_content["role"]
          assert_equal sub_trigger["id"], sub_content["aria-labelledby"]
          assert sub_content.key?("hidden")
          assert_nil sub_content["data-controller"], "sub layer controllers are runtime-activated"
        end

        def test_dir_sets_the_direction_the_submenu_side_is_read_from
          html = render_menu(dir: :rtl) do |menu|
            menu.with_trigger { "Surface" }
            menu.with_sub do |sub|
              sub.with_trigger { "More" }
              sub.with_item { "Import" }
            end
          end
          root = doc(html).css('[data-slot="context-menu"]').first
          sub = doc(html).css('[data-slot="context-menu-sub"]').first

          assert_equal "rtl", root["dir"]
          assert_equal "inline-end", sub["data-poetry--core--popper-side-value"]
        end

        def test_required_slot_guards
          assert_raises(ArgumentError, "missing trigger") do
            render_inline(Component.new) { |menu| menu.with_item { "Rename" } }
          end
          assert_raises(ArgumentError, "missing items") do
            render_inline(Component.new) { |menu| menu.with_trigger { "Surface" } }
          end
        end

        def test_source_exact_classes_land_on_content_label_and_sub_trigger
          html = render_menu do |menu|
            menu.with_trigger { "Surface" }
            menu.with_label { "People" }
            menu.with_sub do |sub|
              sub.with_trigger { "More" }
              sub.with_item { "Import" }
            end
          end

          assert_includes html, "max-h-(--available-height)"
          assert_includes html, "origin-(--transform-origin)"
          # The context deltas vs the dropdown dictionary now live in the
          # theme rules (label adds text-foreground; the sub-trigger omits
          # gap-2) - the names prove the family split:
          label = doc(html).css('[data-slot="context-menu-label"]').first
          sub_trigger = doc(html).css('[data-slot="context-menu-sub-trigger"]').first

          assert_includes label["class"], "cn-context-menu-label"
          assert_includes sub_trigger["class"], "cn-context-menu-sub-trigger"
          refute_includes sub_trigger["class"], "gap-2", "the context sub-trigger omits gap-2 (source-exact)"
        end

        def test_content_class_lands_on_the_panel_not_the_surface
          fragment = Nokogiri::HTML5.fragment(render_menu(content_class: "w-48"))

          assert_includes fragment.css('[data-slot="context-menu-content"]').first["class"], "w-48"
          refute_includes fragment.css('[data-slot="context-menu"]').first["class"].to_s, "w-48"
        end

        # The surface's id is its own, and the root takes no writing
        # direction unless asked.
        def test_the_surface_has_its_own_id_and_the_root_no_direction
          fragment = doc(render_menu)
          surface = fragment.at_css('[data-slot="context-menu-trigger"]')

          assert_match(/\Apoetry-context-menu-\h+-trigger\z/, surface["id"])
          refute fragment.at_css('[data-slot="context-menu"]').key?("dir")
        end

        def test_a_described_row_wears_this_familys_parts_and_hangs_its_ids_from_the_menus_own
          fragment = doc(render_menu do |menu|
            menu.with_trigger { "Surface" }
            menu.with_item(description: "Keeps the original", shortcut: "⌘D") { "Duplicate" }
            menu.with_checkbox_item(description: "Stays at the top") { "Pinned" }
          end)
          menu_id = fragment.at_css('[data-slot="context-menu-content"]')["id"].delete_suffix("-content")
          item = fragment.at_css('[data-slot="context-menu-item"]')
          box = fragment.at_css('[data-slot="context-menu-checkbox-item"]')
          text = item.at_css('[data-slot="context-menu-item-text"]')
          description = item.at_css('[data-slot="context-menu-item-description"]')

          assert_equal ["Duplicate", "#{menu_id}-item-1-text", Style.css(:item_text)],
                       [text.text, text["id"], text["class"]]
          assert_equal ["Keeps the original", "#{menu_id}-item-1-description", Style.css(:item_description)],
                       [description.text, description["id"], description["class"]]
          assert_equal Style.css(:item, class: Style.css(:item_described)), item["class"]
          assert_equal Style.css(:checkbox_item, class: Style.css(:item_described)), box["class"]
          assert_equal [text["id"], description["id"]], item.to_h.values_at("aria-labelledby", "aria-describedby")
          assert_equal ["#{menu_id}-item-2-text", "#{menu_id}-item-2-description"],
                       box.to_h.values_at("aria-labelledby", "aria-describedby")
        end

        def test_the_descriptions_preview_shows_a_line_under_the_label_of_each_kind_of_row
          fragment = render_preview(:descriptions, from: Preview)
          surface = fragment.at_css('[data-slot="context-menu-trigger"]')
          content = fragment.at_css('[data-slot="context-menu-content"]')

          assert_equal ["div", "quarterly-report.pdf", Preview::SURFACE_CLASSES],
                       [surface.name, surface.text, surface["class"]]
          assert_equal [true, false], [content.key?("data-open"), content.key?("hidden")]
          assert_equal %w[item item separator checkbox-item radio-group], laid_out(content)
          assert_equal [["Open", "In a new tab", "⌘O", false, nil, nil],
                        ["Duplicate", "Keeps the original", nil, true, nil, nil],
                        ["Pinned", "Stays at the top of the list", nil, false, "true", nil],
                        ["Team", "Everyone in the workspace", nil, false, "true", "team"],
                        ["Private", nil, nil, false, "false", "private"]], shown(content)
          assert_equal "team", content.at_css('[data-slot="context-menu-radio-group"]')["data-value"]
        end

        private

        # Each row of a menu as a person meets it: its label's own words,
        # the line under them, its shortcut, whether an icon leads the
        # label, and what the row says of being checked and of its value.
        def shown(content)
          content.css("[role^=menuitem]").map do |row|
            text = row.at_css('[data-slot="context-menu-item-text"]')
            description = row.at_css('[data-slot="context-menu-item-description"]')
            shortcut = row.at_css('[data-slot="context-menu-shortcut"]')
            lead = text.element_children.first if text
            [(text || row).xpath("text()").text.strip, description&.text, shortcut&.text,
             lead&.name == "svg", row["aria-checked"], row["data-value"]]
          end
        end

        # The slots of a panel's own children, in order, less the family's prefix.
        def laid_out(content)
          content.element_children.map { |child| child["data-slot"].delete_prefix("context-menu-") }
        end
      end
    end
  end
end
