# frozen_string_literal: true

require "test_helper"

module Poetry
  module Ui
    module NavigationMenu
      class ComponentTest < ViewComponent::TestCase
        def render_nav(**)
          render_inline(Component.new(label: "Main", **)) do |nav|
            nav.with_item("Products", value: "products") { "panel links" }
            nav.with_link("Docs", href: "/docs")
          end
        end

        def test_the_bar_is_a_named_nav_landmark_in_viewport_false_mode
          html = render_nav

          nav = html.css("nav").first

          assert_equal "Main", nav["aria-label"]
          assert_equal "false", nav["data-viewport"], "the popup-chrome mode marker"
          assert_includes nav["data-controller"], "poetry--core--navigation-menu"
          assert_includes nav["data-action"], "keydown->poetry--core--navigation-menu#keydown"
          assert_includes nav["data-action"], "focusout->poetry--core--navigation-menu#focusLeft"
        end

        def test_a_panel_item_wires_the_disclosure_not_a_menu
          html = render_nav

          trigger = html.css('button[data-slot="navigation-menu-trigger"]').first

          assert_equal "false", trigger["aria-expanded"]
          panel = html.css('[data-slot="navigation-menu-content"]').first

          assert_equal trigger["aria-controls"], panel["id"]
          assert panel["hidden"], "server-rendered closed"
          assert panel["data-closed"]
          assert_empty html.css("[role=menu], [role=menuitem]"), "a disclosure bar, never menu roles"
          item = html.css('[data-slot="navigation-menu-item"]').first

          assert_includes item["data-action"], "pointerenter->poetry--core--navigation-menu#scheduleOpen"
          assert_includes trigger["data-action"], "click->poetry--core--navigation-menu#toggle"
        end

        def test_a_top_level_link_is_a_real_destination_with_trigger_styling
          html = render_nav

          link = html.css('a[data-slot="navigation-menu-link"]').first

          assert_equal "/docs", link["href"]
          assert_includes link["class"], "h-9", "wears the trigger style"
          docs_item = html.css('[data-slot="navigation-menu-item"]').last

          assert_nil docs_item["data-action"], "link items schedule nothing"
          assert_nil link["data-active"], "a link is not the current page unless it says so"
          assert_nil link["aria-current"]
        end

        def test_an_active_top_level_link_marks_the_current_page
          html = render_inline(Component.new(label: "Main")) do |nav|
            nav.with_link("Docs", href: "/docs", active: true)
            nav.with_link("Pricing", href: "/pricing")
          end
          docs, pricing = html.css('a[data-slot="navigation-menu-link"]').to_a

          assert_equal "true", docs["data-active"]
          assert_equal "page", docs["aria-current"]
          assert_includes docs["class"], "data-active:bg-muted/50", "the current-page treatment rides data-active"
          assert_nil pricing["data-active"]
          assert_raises(ArgumentError) do
            render_inline(Component.new(label: "Main")) { |nav| nav.with_item("Products", active: true) { "p" } }
          end
        end

        # -- the morphing shared viewport ------------------------------------

        def render_viewport_nav
          render_inline(Component.new(label: "Main", viewport: true)) do |nav|
            nav.with_item("Products", value: "products") { "panel links" }
            nav.with_link("Docs", href: "/docs")
          end
        end

        def test_a_disabled_trigger_is_inert_and_marked
          html = render_inline(Component.new(label: "Main")) do |nav|
            nav.with_item("Products", value: "products") { "panel links" }
            nav.with_item("Labs", value: "labs", disabled: true) { "coming soon" }
          end

          products, labs = html.css('button[data-slot="navigation-menu-trigger"]').to_a

          assert labs["disabled"], "native disabled: the button is inert"
          assert_equal "", labs["data-disabled"], "the contract's styling hook"
          assert_nil products["disabled"]
          assert_nil products["data-disabled"]
        end

        def test_disabled_applies_to_triggers_not_links
          assert_raises(ArgumentError) do
            render_inline(Component.new(label: "Main")) do |nav|
              nav.with_item("Docs", href: "/docs", disabled: true)
            end
          end
        end

        def test_viewport_mode_renders_the_shared_shell_and_registers_the_popper
          html = render_viewport_nav
          nav = html.css("nav").first

          assert_equal "true", nav["data-viewport"], "the shared-shell mode marker"
          assert_includes nav["data-controller"], "poetry--core--popper"
          assert_equal "absolute", nav["data-poetry--core--popper-strategy-value"]
          assert_equal "bottom", nav["data-poetry--core--popper-side-value"]
          assert_equal "start", nav["data-poetry--core--popper-align-value"]
          assert_equal "6", nav["data-poetry--core--popper-side-offset-value"]

          positioner = html.css('[data-slot="navigation-menu-positioner"]').first

          assert positioner["hidden"], "the shell is server-rendered closed"
          assert_equal "content", positioner["data-poetry--core--popper-target"]
          assert_includes positioner["data-action"],
                          "pointerenter->poetry--core--navigation-menu#cancelClose"
          assert_includes positioner["data-action"],
                          "pointerleave->poetry--core--navigation-menu#scheduleClose"
          popup = positioner.css('[data-slot="navigation-menu-popup"]').first

          assert popup["data-closed"]
          refute_empty popup.css('[data-slot="navigation-menu-viewport"]'),
                       "positioner > popup > viewport, the Base UI shell"
        end

        def test_viewport_mode_panels_stack_for_adoption_not_item_positioning
          html = render_viewport_nav
          panel = html.css('[data-slot="navigation-menu-content"]').first

          assert_includes panel["class"], "data-ending-style:absolute",
                          "an exiting panel lifts out of flow; the ACTIVE one sizes the popup"
          refute_includes panel["class"], "top-full", "per-item placement stays out of viewport mode"

          refute_empty render_nav.css('[data-slot="navigation-menu-content"].top-full'),
                       "viewport=false keeps the per-item placement"
          assert_empty render_nav.css('[data-slot="navigation-menu-positioner"]'),
                       "no shell outside viewport mode"
        end

        # A duration-* class in the dictionary would beat every length a
        # theme gives; how long the parts then take is a proof in a browser.
        def test_no_part_a_theme_times_names_a_length_of_its_own
          html = render_viewport_nav
          parts = %w[content positioner popup].map { |part| html.at_css("[data-slot='navigation-menu-#{part}']") }

          (parts << render_nav.at_css('[data-slot="navigation-menu-content"]')).each do |part|
            assert_includes part["class"].split, "[transition-duration:var(--tw-duration,0.35s)]", part["data-slot"]
            assert_empty part["class"].split.grep(/(\A|:)duration-/), part["data-slot"]
          end
          chevron = html.at_css('[data-slot="navigation-menu-trigger"] svg')["class"].split

          assert_includes chevron, "[transition-duration:var(--tw-duration,300ms)]"
          assert_empty chevron.grep(/(\A|:)duration-/)
        end

        def test_the_nav_requires_a_label_and_entries
          assert_raises(ArgumentError) do
            render_inline(Component.new) { |nav| nav.with_link("Docs", href: "/docs") }
          end
          assert_raises(ArgumentError) { render_inline(Component.new(label: "Main")) }
        end

        def test_an_item_needs_a_panel_or_an_href
          assert_raises(ArgumentError) do
            render_inline(Component.new(label: "Main")) { |nav| nav.with_item("Broken") }
          end
        end

        def test_a_blank_label_is_refused_by_name
          error = assert_raises(ArgumentError) do
            render_inline(Component.new(label: " ")) { |nav| nav.with_item("Docs", href: "/docs") }
          end

          assert_equal "NavigationMenu requires label: (the nav landmark's name)", error.message
        end

        def test_a_panel_id_is_the_menus_own
          assert_match(/\Apoetry-nav-\h+-panel-products\z/, render_nav.at_css('[id$="-panel-products"]')["id"])
        end
      end
    end
  end
end
