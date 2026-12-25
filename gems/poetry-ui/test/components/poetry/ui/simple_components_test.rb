# frozen_string_literal: true

require "test_helper"

module Poetry
  module Ui
    # M6a: Link, Badge, Card, Alert - contract tests.
    class SimpleComponentsTest < ViewComponent::TestCase
      # -- Link ---------------------------------------------------------------

      def test_link_renders_a_real_anchor_with_the_contract
        html = render_inline(Link::Component.new(href: "/pricing")) { "Pricing" }.to_html

        assert_includes html, 'href="/pricing"'
        assert_includes html, 'data-component="link"'
        assert_includes html, "cn-link-underline-hover"
        refute_includes html, "aria-current"
      end

      def test_link_needs_its_text_and_opens_in_place_unless_external
        error = assert_raises(ArgumentError) { render_inline(Link::Component.new(href: "/d")) }
        link = render_inline(Link::Component.new(href: "/d")) { "D" }.at_css("a")

        assert_equal "Link requires a content block (the visible link text)", error.message
        %w[target rel].each { |name| refute link.key?(name), name }
      end

      def test_link_current_and_external
        html = render_inline(Link::Component.new(href: "/d", current: true, external: true)) { "D" }.to_html

        assert_includes html, 'aria-current="page"'
        assert_includes html, 'target="_blank"'
        assert_includes html, 'rel="noopener noreferrer"'
      end

      def test_link_underline_variants
        assert_includes render_inline(Link::Component.new(href: "/", underline: :always)) { "x" }.to_html,
                        "cn-link-underline-always"
        refute_includes render_inline(Link::Component.new(href: "/", underline: :none)) { "x" }.to_html,
                        "cn-link-underline-hover"
      end

      # A link that passes no disabled: is the markup it was before the
      # option existed, byte for byte.
      def test_link_without_disabled_renders_the_markup_it_did_before_the_option
        plain = render_inline(Link::Component.new(href: "/pricing")) { "Pricing" }.to_html
        dressed = render_inline(Link::Component.new(href: "/d", current: true, external: true, underline: :always,
                                                    class: "text-sm", id: "docs")) { "Docs" }.to_html

        assert_equal '<a class="cn-link inline-flex items-center outline-none transition-colors ' \
                     'cn-link-underline-hover" data-slot="link" data-component="link" href="/pricing">Pricing</a>',
                     plain
        assert_equal '<a class="cn-link inline-flex items-center outline-none transition-colors ' \
                     'cn-link-underline-always text-sm" id="docs" data-slot="link" data-component="link" ' \
                     'href="/d" aria-current="page" target="_blank" rel="noopener noreferrer">Docs</a>', dressed
      end

      def test_link_with_disabled_false_is_the_link_that_passes_nothing
        assert_equal render_inline(Link::Component.new(href: "/pricing")) { "Pricing" }.to_html,
                     render_inline(Link::Component.new(href: "/pricing", disabled: false)) { "Pricing" }.to_html
      end

      # No href, so a click goes nowhere and Tab passes it. An anchor with
      # no href has no role of its own, so the link role is written, and
      # the disabled look joins the end of the dictionary's classes.
      def test_a_disabled_link_goes_nowhere_and_says_it_is_a_disabled_link
        html = render_inline(Link::Component.new(href: "/billing", disabled: true)) { "Billing" }.to_html

        assert_equal '<a class="cn-link inline-flex items-center outline-none transition-colors ' \
                     "cn-link-underline-hover aria-disabled:pointer-events-none aria-disabled:opacity-50\" " \
                     'data-slot="link" data-component="link" role="link" aria-disabled="true">Billing</a>', html
      end

      def test_a_disabled_link_writes_no_address_no_tab_stop_and_no_native_disabled
        link = render_inline(Link::Component.new(href: "/billing", disabled: true)) { "Billing" }.at_css("a")

        %w[href target rel tabindex disabled data-disabled aria-current].each { |name| refute link.key?(name), name }
      end

      # The address stays in the call, so a link is switched on again by
      # dropping one keyword: a disabled link without one is still refused.
      def test_a_disabled_link_still_needs_its_href
        error = assert_raises(ArgumentError) { Link::Component.new(disabled: true) }

        assert_equal "link requires href:", error.message
      end

      def test_a_disabled_external_link_opens_no_tab
        link = render_inline(Link::Component.new(href: "https://example.com", disabled: true, external: true)) do
          "API reference"
        end.at_css("a")

        assert_equal %w[link true], [link["role"], link["aria-disabled"]]
        %w[href target rel].each { |name| refute link.key?(name), name }
      end

      def test_a_disabled_link_still_marks_the_current_page
        link = render_inline(Link::Component.new(href: "/d", disabled: true, current: true)) { "D" }.at_css("a")

        assert_equal ["page", "true", "link", false],
                     [link["aria-current"], link["aria-disabled"], link["role"], link.key?("href")]
      end

      def test_only_a_disabled_link_wears_the_disabled_look_and_a_callers_class_follows_it
        look = %w[aria-disabled:pointer-events-none aria-disabled:opacity-50]
        off, on = [true, false].map do |disabled|
          render_inline(Link::Component.new(href: "/", disabled: disabled, class: "text-sm")) { "x" }
            .at_css("a")["class"].split
        end

        assert_equal [*look, "text-sm"], off.last(3)
        assert_equal on, off - look
      end

      # A crumb for a page the reader may not open: a block item holding a
      # disabled link. The trail's own page stays the one current crumb.
      def test_a_disabled_link_is_a_crumb_in_a_breadcrumb_block_item
        trail = render_in_view_context do
          poetry_breadcrumb do |crumb|
            crumb.with_item("Home", href: "/")
            crumb.with_item { poetry_link(href: "/components", disabled: true) { "Components" } }
            crumb.with_item("Breadcrumb")
          end
        end
        read = %w[data-slot href role aria-disabled]
        crumbs = trail.css('[data-slot="breadcrumb-item"] > *').map { |crumb| read.map { |name| crumb[name] } }
        words = trail.css('[data-slot="breadcrumb-item"]').map { |item| item.text.strip }

        assert_equal [["breadcrumb-link", "/", nil, nil], ["link", nil, "link", "true"],
                      ["breadcrumb-page", nil, "link", "true"]], crumbs
        assert_equal [%w[Home Components Breadcrumb], %w[Breadcrumb]], [words, trail.css("[aria-current]").map(&:text)]
      end

      # The previews are the docs' examples and the pictures' pages: each
      # is held to its words, its address and the one option it shows.
      def test_each_link_preview_shows_the_option_it_is_named_for
        read = %w[href aria-current target aria-disabled]
        shown = Link::Preview.examples.sort.to_h do |example|
          link = render_preview(example, from: Link::Preview).at_css('[data-slot="link"]')
          [example, [link.text, *read.map { |name| link[name] }, link["class"][/cn-link-underline-\w+/]]]
        end

        assert_equal(
          { "always_underlined" => ["Terms of service", "#", nil, nil, nil, "cn-link-underline-always"],
            "current_nav_item" => ["Dashboard", "#", "page", nil, nil, "cn-link-underline-hover"],
            "default" => ["Documentation", "#", nil, nil, nil, "cn-link-underline-hover"],
            "disabled" => ["Billing", nil, nil, nil, "true", "cn-link-underline-hover"],
            "external" => ["API reference", "https://example.com", nil, "_blank", nil, "cn-link-underline-hover"],
            "never_underlined" => ["Settings", "#", nil, nil, nil, "cn-link-underline-none"] }, shown
        )
      end

      # -- Badge --------------------------------------------------------------

      def test_badge_variants_render_on_semantic_tokens
        Badge::Component::VARIANTS.each do |variant|
          html = render_inline(Badge::Component.new(variant: variant)) { "New" }.to_html

          assert_includes html, %(data-variant="#{variant}")
        end

        destructive = render_inline(Badge::Component.new(variant: :destructive)) { "x" }.to_html

        # The composited dark treatment (dark:bg-destructive/60) lives in
        # the theme rule this name resolves to (themes/default.css).
        assert_includes destructive, "cn-badge-variant-destructive"
      end

      # A blank href is no link: the badge stays a span with no address.
      def test_badge_with_a_blank_href_stays_a_span
        badge = render_inline(Badge::Component.new(href: "")) { "New" }.at_css('[data-slot="badge"]')

        assert_equal ["span", false], [badge.name, badge.key?("href")]
      end

      # A label points at its control by id, and a blank id points nowhere.
      def test_label_writes_for_only_with_an_id
        labels = ["email", ""].map do |for_id|
          render_inline(Label::Component.new(for_id: for_id)) { "Email" }.at_css('[data-slot="label"]')
        end

        assert_equal(["email", nil], labels.map { |label| label["for"] })
      end

      def test_badge_without_text_refuses_to_render
        error = assert_raises(ArgumentError) { render_inline(Badge::Component.new) }

        assert_match(/content block/, error.message)
      end

      def test_badge_is_a_span_by_default_and_a_real_link_with_href
        span = render_inline(Badge::Component.new) { "New" }
        link = render_inline(Badge::Component.new(href: "/changelog", variant: :secondary)) { "v2.0" }

        assert_equal "span", span.css('[data-slot="badge"]').first.name
        anchor = link.css('a[data-slot="badge"]').first

        assert_equal "/changelog", anchor["href"]
        assert_equal "secondary", anchor["data-variant"], "variant styling survives the anchor form"
      end

      # -- Alert --------------------------------------------------------------

      def test_alert_default_is_polite_status
        html = render_inline(Alert::Component.new) do |alert|
          alert.with_title { "Heads up" }
          "Something happened."
        end.to_html

        assert_includes html, 'role="status"'
        assert_includes html, 'data-slot="alert-title"'
        assert_includes html, 'data-slot="alert-description"'
        assert_includes html, "cn-alert-title" # the title element resolves through the dictionary
      end

      def test_alert_destructive_announces_assertively
        html = render_inline(Alert::Component.new(variant: :destructive)) { "Payment failed." }.to_html

        assert_includes html, 'role="alert"'
        assert_includes html, "cn-alert-variant-destructive"
      end

      def test_alert_icon_slot_is_typed
        html = render_inline(Alert::Component.new) do |alert|
          alert.with_icon(name: :"triangle-alert")
          "Careful."
        end.to_html

        assert_includes html, 'data-component="icon"'
      end

      # -- Card ---------------------------------------------------------------

      def test_card_composes_via_data_slots
        html = render_inline(Card::Component.new) do |card|
          card.with_title { "Revenue" }
          card.with_description { "Last 30 days" }
          card.with_action { "···" }
          card.with_footer { "Updated hourly" }
          "$12,345"
        end.to_html

        %w[card card-header card-title card-description card-action card-content card-footer].each do |slot|
          assert_includes html, %(data-slot="#{slot}"), "missing #{slot}"
        end
        assert_includes html, "has-data-[slot=card-action]:grid-cols-[1fr_auto]"
      end

      def test_card_footer_accepts_a_class_merge
        html = render_inline(Card::Component.new) do |card|
          card.with_footer(class: "border-t") { "Meta" }
          "Body"
        end.to_html

        assert_match(/data-slot="card-footer" class="[^"]*border-t/, html)
        assert_includes html, "Meta"
      end

      def test_card_without_header_parts_renders_no_header
        html = render_inline(Card::Component.new) { "Body only" }.to_html

        refute_includes html, 'data-slot="card-header"'
        assert_includes html, 'data-slot="card-content"'
      end

      # Any one of the header's three parts brings the header.
      def test_card_header_comes_with_a_description_or_an_action_alone
        %i[with_description with_action].each do |part|
          card = Card::Component.new.tap { |built| built.public_send(part) { "Part" } }

          assert_includes render_inline(card.with_content("Body")).to_html, 'data-slot="card-header"', part
        end
      end

      # with_media heads the header, above the title, across its columns;
      # the action then starts on the title's row.
      def test_card_media_heads_the_header_above_the_title
        html = render_inline(Card::Component.new) do |card|
          card.with_media { "AE" }
          card.with_title { "Annie Easley" }
          card.with_action { "Follow" }
          "Body"
        end
        header = html.css('[data-slot="card-header"]').first
        media = header.element_children.first
        action = header.css('[data-slot="card-action"]').first["class"].split

        assert_equal(%w[card-media card-title card-action], header.element_children.map { |node| node["data-slot"] })
        assert_equal "AE", media.text
        assert_includes media["class"].split, "col-span-full"
        assert_includes action, "row-start-2"
        refute_includes action, "row-start-1"
      end

      # Without media the action keeps the header's first row, and media
      # alone brings the header.
      def test_card_action_keeps_the_first_row_without_media_and_media_alone_brings_a_header
        plain = render_inline(Card::Component.new) do |card|
          card.with_title { "Team" }
          card.with_action { "Invite" }
        end
        action = plain.css('[data-slot="card-action"]').first["class"].split

        assert_includes action, "row-start-1"
        refute_includes action, "row-start-2"
        assert_empty plain.css('[data-slot="card-media"]')
        alone = render_inline(Card::Component.new.tap { |card| card.with_media { "AE" } }.with_content("Body"))

        assert_equal(["card-media"], alone.css('[data-slot="card-header"] > *').map { |node| node["data-slot"] })
      end

      # The preview the docs and the pictures read shows the whole header:
      # the avatar above the name, which names her, so the avatar stays
      # out of the accessibility tree, and the action beside the name.
      def test_card_preview_with_media_heads_a_named_header_with_a_quiet_avatar
        header = render_preview(:with_media, from: Card::Preview).css('[data-slot="card-header"]').first
        avatar = header.css('[data-slot="card-media"] [data-slot="avatar"]').first

        assert_equal(%w[card-media card-title card-description card-action],
                     header.element_children.map { |node| node["data-slot"] })
        words = %w[card-title card-description card-action].map do |slot|
          header.css(%([data-slot="#{slot}"])).text.strip
        end

        assert_equal ["Annie Easley", "Propulsion systems", "Follow"], words
        assert_equal "true", avatar["aria-hidden"]
      end

      def test_card_without_content_renders_no_body_cell
        html = render_inline(Card::Component.new) do |card|
          card.with_title { "Revenue" }
          card.with_footer { "Updated hourly" }
        end.to_html

        assert_includes html, 'data-slot="card-header"'
        assert_includes html, 'data-slot="card-footer"'
        refute_includes html, 'data-slot="card-content"', "no empty body cell between header and footer"
      end

      # -- Cross-cutting -------------------------------------------------------

      def test_all_four_are_in_the_registry_with_agent_rules
        entries = Poetry::Core::Registry.new(source_root: Poetry::Ui.root).entries

        %w[link badge card alert].each do |name|
          entry = entries.fetch("poetry/ui/#{name}")

          assert_predicate entry["agent_rules"], :any?, "#{name} must carry agent rules"
        end
      end

      # poetry-ui is Tailwind-native and pins its namespace: a host's global
      # :bem (set for a kit of its own on the DSL) never reaches it. The BEM
      # token IR stays reachable per call.
      def test_poetry_ui_stays_tailwind_whatever_the_global_mode
        Poetry::Core::Config.current.css_mode = :bem
        html = render_inline(Badge::Component.new(variant: :outline)) { "x" }.to_html

        assert_equal :tailwind, Badge::Component.css_mode
        assert_includes html, "cn-badge"
        refute_includes html, "poetry-ui-badge--variant-outline"
        assert_includes Badge::Component.new(variant: :outline).css(css_mode: :bem), "poetry-ui-badge--variant-outline"
      ensure
        Poetry::Core::Config.current.css_mode = :tailwind
      end

      # The merger follows the mode too: a host's BEM merger, set for a kit
      # of its own, never reaches poetry-ui's Tailwind conflict resolution.
      def test_poetry_ui_keeps_tailwind_merging_under_a_global_bem_merger
        Poetry::Core::Config.current.classname_merger = Poetry::Core::CSS::BemMerger.new
        html = render_inline(Button::Component.new(class: "p-4 p-2")) { "x" }.to_html

        assert_includes html, "p-2"
        refute_includes html, "p-4", "utility conflicts still resolve"
        # The elements too, not only the root the component re-merges:
        # the dictionary merges by its own mode.
        header = Accordion::Style.css(:header, class: "block").split

        assert_includes header, "block"
        refute_includes header, "flex", "an element-level join resolves the display conflict under a global BEM merger"
        assert_equal ["size-6"], Button::Style.css(:icon, class: "size-6").split
      ensure
        Poetry::Core::Config.current.classname_merger = Poetry::Core::CSS::TailwindMerger.new
      end
    end
  end
end
