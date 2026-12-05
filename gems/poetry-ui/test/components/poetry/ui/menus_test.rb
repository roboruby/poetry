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

        assert_equal %w[left left left], sides.call(render_menu(dir: :rtl, &nested))
        assert_equal %w[right right right], sides.call(render_menu(&nested))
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

      def test_a_submit_items_form_is_the_menus_own_whatever_form_is_asked_for
        html = render_menu do |menu|
          menu.with_item(submit: "/logout", form: { class: "mine" }) { "Log out" }
          menu.with_item(submit: "/leave", "form" => { class: "mine" }) { "Leave" }
        end

        assert_equal(%w[contents contents], html.css("form").map { |form| form["class"] })
        assert_equal(%w[post post], html.css("form").map { |form| form["method"] })
        assert_empty html.css("button[form]")
      end
    end
  end
end
