# frozen_string_literal: true

require "test_helper"

module Poetry
  module Ui
    module Popover
      class ComponentTest < ViewComponent::TestCase
        # Attribute assertions go through Nokogiri, never [^>]* regexes
        # across class attributes (the Accordion test hazard).
        def doc(html)
          Nokogiri::HTML5.fragment(html)
        end

        def render_popover(**, &block)
          block ||= lambda { |popover|
            popover.with_trigger(variant: :outline) { "Open popover" }
            popover.with_title { "Dimensions" }
          }
          render_inline(Component.new(**), &block).to_html
        end

        def test_root_hosts_both_controllers_on_one_attributes_instance
          html = render_popover
          root = doc(html).css('[data-slot="popover"]').first
          trigger = doc(html).css('[data-slot="popover-trigger"]').first

          assert_equal "popover", root["data-component"]
          # ONE shared Attributes instance: token-concatenated, not overwritten.
          assert_equal "poetry--core--popover poetry--core--popper", root["data-controller"]
          assert_equal "false", root["data-poetry--core--popover-open-value"]
          # Radix Popover parity: modal defaults FALSE (the menu family's contrast).
          assert_equal "false", root["data-poetry--core--popover-modal-value"]
          assert_equal "bottom", root["data-poetry--core--popper-side-value"]
          assert_equal "center", root["data-poetry--core--popper-align-value"]
          assert_equal "4", root["data-poetry--core--popper-side-offset-value"]
          assert_equal "0", root["data-poetry--core--popper-align-offset-value"]
          assert_equal "true", root["data-poetry--core--popper-avoid-collisions-value"]
          # With no anchor part the trigger anchors by id selector.
          assert_equal "##{trigger["id"]}", root["data-poetry--core--popper-anchor-value"]
        end

        def test_trigger_is_an_aria_wired_dialog_button
          html = render_popover
          trigger = doc(html).css('button[data-slot="popover-trigger"]').first
          content = doc(html).css('[data-slot="popover-content"]').first

          assert_equal "dialog", trigger["aria-haspopup"]
          assert_equal "false", trigger["aria-expanded"]
          # aria-controls always rendered (Radix: open-only) - the static
          # server id is the controller's structural-resolution seam.
          assert_equal content["id"], trigger["aria-controls"]
          refute trigger.key?("data-popup-open"), "closed trigger carries NO state attribute (absence IS the state)"
          assert_equal "click->poetry--core--popover#toggle", trigger["data-action"]
          # No custom keydown map: native button Enter/Space arrive as click
          # (the deliberate contrast with the menu trigger).
          refute_includes trigger["data-action"], "keydown"
          # The composed poetry Button keeps its own identity (demo parity).
          assert_equal "button", trigger["data-component"]
        end

        def test_content_is_a_closed_named_dialog_with_no_static_layer_controllers
          html = render_popover
          content = doc(html).css('[data-slot="popover-content"]').first
          title = doc(html).css('[data-slot="popover-title"]').first

          assert_equal "dialog", content["role"]
          assert_equal "-1", content["tabindex"]
          assert content.key?("data-closed"), "mounted-closed popup carries bare data-closed"
          refute content.key?("data-open")
          assert content.key?("hidden"), "closed content is hidden (truthful server render)"
          assert_equal "content", content["data-poetry--core--popper-target"]
          assert_equal "bottom", content["data-side"]
          assert_equal "center", content["data-align"]
          # POETRY ADDITION over new-york-v4's unwired divs: the title part
          # names the dialog.
          assert_equal title["id"], content["aria-labelledby"]
          # The layer controllers (focus-scope/dismissable) are token-
          # ACTIVATED by the popover controller on open - a static trap on
          # hidden content would steal focus at page load.
          assert_nil content["data-controller"]
        end

        def test_header_title_and_description_parts_render_wired
          html = render_popover do |popover|
            popover.with_trigger { "Open" }
            popover.with_title { "Dimensions" }
            popover.with_description { "Set the dimensions for the layer." }
          end
          fragment = doc(html)
          header = fragment.css('[data-slot="popover-header"]').first
          title = fragment.css('[data-slot="popover-title"]').first
          description = fragment.css('p[data-slot="popover-description"]').first
          content = fragment.css('[data-slot="popover-content"]').first

          assert_includes header["class"], "flex-col"
          assert_equal "Dimensions", title.text
          assert_includes title["class"], "cn-popover-title"
          assert_equal "Set the dimensions for the layer.", description.text
          assert_includes description["class"], "cn-popover-description"
          assert_equal title["id"], content["aria-labelledby"]
          assert_equal description["id"], content["aria-describedby"]
          # No ARIA roles on the parts - name/description are wired by id.
          assert_nil title["role"]
        end

        def test_the_title_is_a_div_unless_title_tag_picks_a_heading
          titles = [{}, { title_tag: :h2 }, { title_tag: :h4 }].map do |given|
            fragment = doc(render_popover(**given) do |popover|
              popover.with_trigger { "Open" }
              popover.with_title { "Dimensions" }
            end)
            title = fragment.css('[data-slot="popover-title"]').first
            content = fragment.css('[data-slot="popover-content"]').first
            [title.name, title["id"] == content["aria-labelledby"], title["class"].include?("cn-popover-title")]
          end

          assert_equal [["div", true, true], ["h2", true, true], ["h4", true, true]], titles
        end

        # The heading_title preview shows a panel titled and named by an h2.
        def test_the_heading_title_preview_titles_its_panel_with_a_heading
          fragment = render_preview(:heading_title, from: Preview)
          title = fragment.at_css('[data-slot="popover-title"]')

          assert_equal ["h2", "Delivery options"], [title.name, title.text.strip]
          assert_equal title["id"], fragment.at_css('[data-slot="popover-content"]')["aria-labelledby"]
        end

        def test_title_tag_takes_a_div_or_a_heading_level_only
          assert_raises(ArgumentError) do
            render_popover(title_tag: :span) do |popover|
              popover.with_trigger { "Open" }
              popover.with_title { "Dimensions" }
            end
          end
        end

        def test_label_names_the_dialog_when_no_title_part
          html = render_popover(label: "Quick settings") do |popover|
            popover.with_trigger { "Open" }
            "Body"
          end
          content = doc(html).css('[data-slot="popover-content"]').first

          assert_equal "Quick settings", content["aria-label"]
          assert_nil content["aria-labelledby"]
          refute_predicate doc(html).css('[data-slot="popover-header"]'), :any?
        end

        def test_nameless_dialog_trips_the_lint_warning
          warnings = capture_rails_warnings do
            render_popover { |popover| popover.with_trigger { "Open" } }
          end

          assert_equal 1, warnings.size
          assert_includes warnings.first, "no accessible name"
        end

        def test_named_dialogs_do_not_warn
          warnings = capture_rails_warnings { render_popover }

          assert_empty warnings
        end

        def test_open_state_is_server_rendered
          html = render_popover(open: true)
          content = doc(html).css('[data-slot="popover-content"]').first
          trigger = doc(html).css('[data-slot="popover-trigger"]').first

          assert content.key?("data-open"), "open popup carries bare data-open"
          refute content.key?("data-closed")
          refute content.key?("hidden")
          assert_equal "true", trigger["aria-expanded"]
          assert trigger.key?("data-popup-open"), "open trigger carries bare data-popup-open"
        end

        def test_anchor_part_takes_the_popper_anchor_target
          html = render_popover do |popover|
            popover.with_trigger { "Open" }
            popover.with_anchor { "Anchored here" }
            popover.with_title { "Anchored" }
          end
          fragment = doc(html)
          root = fragment.css('[data-slot="popover"]').first
          anchor = fragment.css('[data-slot="popover-anchor"]').first

          assert_equal "anchor", anchor["data-poetry--core--popper-target"]
          # The trigger-selector fallback is dropped: the anchor part IS the
          # popper reference (Radix PopoverAnchor semantics).
          assert_nil root["data-poetry--core--popper-anchor-value"]
          refute_predicate fragment.css('[data-slot="popover-trigger"][data-poetry--core--popper-target]'), :any?
        end

        # The trigger and what points at it, as the page pairs them: every
        # element the popper's anchor finds (a selector, read as a browser
        # reads one), by its slot; the anchor as written; and whether the
        # trigger still names the panel it opens.
        def pairing(html)
          fragment = doc(html)
          root = fragment.at_css('[data-slot="popover"]')
          trigger = fragment.at_css('[data-slot="popover-trigger"]')
          selector = root["data-poetry--core--popper-anchor-value"]
          [fragment.css(selector).map { |node| node["data-slot"] }, selector, trigger["id"],
           trigger["aria-controls"] == fragment.at_css('[data-slot="popover-content"]')["id"]]
        end

        def with_trigger_id(**given)
          render_popover(label: "Panel") { |popover| popover.with_trigger(**given) { "Open" } }
        end

        def test_an_id_given_to_the_trigger_is_the_id_the_popper_anchors_to
          symbol, string = [{ id: "account" }, { "id" => "account" }].map { |given| pairing(with_trigger_id(**given)) }

          assert_equal [%w[popover-trigger], "#account", "account", true], symbol
          assert_equal symbol, string
          assert_equal [%w[popover-trigger], "#a", "a", true], pairing(with_trigger_id(id: "a"))
        end

        def test_a_blank_id_leaves_the_trigger_the_id_the_popover_gives_it
          found, selector, id, controls = pairing(with_trigger_id(id: ""))

          assert_match(/\Apoetry-popover-\h+-trigger\z/, id)
          assert_equal [%w[popover-trigger], "##{id}", true], [found, selector, controls]
        end

        # A hash before any of these would be no selector, or one for
        # another element: "#account.menu" asks for a class, "#1st" is not
        # a selector at all.
        def test_an_id_that_is_not_one_word_is_anchored_to_as_the_attribute_it_is
          {
            "account.menu:1" => '[id="account.menu:1"]',
            "1st" => '[id="1st"]',
            "_draft" => '[id="_draft"]',
            "account menu" => '[id="account menu"]',
            "konto-für" => '[id="konto-für"]',
            'the "big" \\one' => '[id="the \\"big\\" \\\\one"]'
          }.each do |id, selector|
            assert_equal [%w[popover-trigger], selector, id, true], pairing(with_trigger_id(id: id))
          end
        end

        def test_the_popovers_own_id_names_its_trigger_whatever_it_holds
          plain, dotted = %w[filters filters.panel].map do |id|
            pairing(render_popover(id: id, label: "Panel") { |popover| popover.with_trigger { "Open" } })
          end

          assert_equal [%w[popover-trigger], "#filters-trigger", "filters-trigger", true], plain
          assert_equal [%w[popover-trigger], '[id="filters.panel-trigger"]', "filters.panel-trigger", true], dotted
        end

        def test_a_composed_trigger_is_handed_the_id_it_was_given
          html = render_popover(label: "Panel") do |popover|
            popover.with_trigger(compose: true, id: "workspace") do |wiring|
              ActionController::Base.helpers.tag.button("Workspace", **wiring)
            end
          end

          assert_equal [%w[popover-trigger], "#workspace", "workspace", true], pairing(html)
        end

        def test_an_anchor_part_is_anchored_to_whatever_id_the_trigger_is_given
          html = render_popover do |popover|
            popover.with_anchor { "Anchored here" }
            popover.with_trigger(id: "account") { "Open" }
            popover.with_title { "Dimensions" }
          end
          fragment = doc(html)

          assert_nil fragment.at_css('[data-slot="popover"]')["data-poetry--core--popper-anchor-value"]
          assert_equal(%w[account], fragment.css('[data-slot="popover-trigger"]').map { |trigger| trigger["id"] })
        end

        def test_modal_true_forwards_to_the_controller_value
          root = doc(render_popover(modal: true)).css('[data-slot="popover"]').first

          assert_equal "true", root["data-poetry--core--popover-modal-value"]
        end

        def test_trigger_is_required
          assert_raises(ArgumentError) do
            render_inline(Component.new) { |popover| popover.with_title { "Nope" } }
          end
        end

        def test_source_exact_classes_land_on_the_content
          html = render_popover

          assert_includes html, "origin-(--transform-origin)"
          assert_includes html, "w-72"
          # Panel chrome + the animate/slide chains ride the theme rule.
          assert_includes html, "cn-popover-content"
          assert_includes html, "outline-hidden"
        end

        def test_content_class_overrides_the_source_width_via_merge
          content = doc(render_popover(content_class: "w-80")).css('[data-slot="popover-content"]').first

          # Demo parity: w-80 replaces the source w-72 (tailwind_merge -
          # caller classes win on conflicts, never append).
          assert_includes content["class"], "w-80"
          refute_includes content["class"], "w-72"
        end

        # with_trigger(compose: true) hands the block the trigger's wiring,
        # its data attributes under data:, which a Poetry component merges
        # with its own.
        def test_a_composed_trigger_gets_its_data_attributes_under_data
          wiring = nil
          render_popover do |popover|
            popover.with_trigger(compose: true) do |given|
              wiring = given
              ActionController::Base.helpers.tag.button("Open", **given)
            end
          end

          assert_equal "popover-trigger", wiring[:data][:slot]
          assert_equal "click->poetry--core--popover#toggle", wiring[:data][:action]
          assert_equal "dialog", wiring[:"aria-haspopup"]
          refute(wiring.keys.any? { |key| key.to_s.start_with?("data-") }, "data attributes ride under data:")
        end

        def test_compose_needs_a_block_and_takes_no_other_trigger_option
          blockless = assert_raises(ArgumentError) { render_popover { |popover| popover.with_trigger(compose: true) } }
          styled = assert_raises(ArgumentError) do
            render_popover do |popover|
              popover.with_trigger(compose: true, variant: :outline) { |wiring| ActionController::Base.helpers.tag.button("Open", **wiring) }
            end
          end

          assert_equal "compose: true requires a block taking |wiring|", blockless.message
          assert_equal "with_trigger options [:variant] don't combine with compose: true - " \
                       "put styling on the composed control itself", styled.message
        end

        def test_a_label_alone_names_the_dialog_with_no_warning
          warnings = capture_rails_warnings do
            render_popover(label: "Quick settings") { |popover| popover.with_trigger { "Open" } }
          end

          assert_empty warnings
        end

        def test_a_nameless_dialog_still_renders_where_rails_has_no_logger
          previous = Rails.logger
          Rails.logger = nil
          html = render_popover { |popover| popover.with_trigger { "Open" } }

          assert_includes html, 'role="dialog"'
        ensure
          Rails.logger = previous
        end

        # A blank label names nothing, and the panel points at no
        # description it does not have.
        def test_a_blank_label_and_no_description_write_no_naming_attributes
          content = doc(render_popover(label: "") { |popover| popover.with_trigger { "Open" } })
                    .css('[data-slot="popover-content"]').first

          %w[aria-label aria-describedby].each { |name| refute content.key?(name), name }
        end
      end
    end
  end
end
