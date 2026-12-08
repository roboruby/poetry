# frozen_string_literal: true

require "test_helper"

module Poetry
  module Ui
    module Collapsible
      class ComponentTest < ViewComponent::TestCase
        def render_collapsible(**)
          render_inline(Component.new(**)) do |collapsible|
            collapsible.with_trigger { "Show" }
            collapsible.with_content("details")
          end.to_html
        end

        def test_renders_the_disclosure_contract
          html = render_collapsible

          assert_includes html, 'data-component="collapsible"'
          assert_includes html, 'data-controller="poetry--core--state"'
          trigger = Nokogiri::HTML5.fragment(html).at_css('button[data-slot="collapsible-trigger"]')

          assert trigger, "the trigger is a real button"
          assert_equal "button", trigger["type"]
          assert_equal "button", trigger["data-component"], "the trigger is a poetry Button - Button's treatment"
          assert_equal "click->poetry--core--state#toggle", trigger["data-action"]
          assert_includes html, 'data-poetry--core--state-target="trigger"'
          assert_includes html, 'data-poetry--core--state-target="content"'
        end

        def test_closed_by_default_with_wired_aria
          html = render_collapsible
          controls = html[/aria-controls="([^"]+)"/, 1]

          assert_includes html, 'aria-expanded="false"'
          assert_includes html, 'data-closed=""'
          assert_includes html, %(id="#{controls}")
          assert_match(/<div[^>]*id="#{controls}"[^>]*hidden/, html)
        end

        def test_open_server_renders_visible
          html = render_collapsible(open: true)

          assert_includes html, 'aria-expanded="true"'
          refute_match(/<div[^>]*data-slot="collapsible-content"[^>]*hidden/, html)
        end

        def test_content_class_lands_on_the_panel_not_the_root
          animated = "h-(--collapsible-panel-height) overflow-hidden transition-[height]"
          fragment = Nokogiri::HTML5.fragment(render_collapsible(content_class: animated, class: "w-full"))
          panel = fragment.at_css('[data-slot="collapsible-content"]')

          assert_equal animated, panel["class"]
          assert_equal "poetry--core--state", panel.ancestors("[data-slot=collapsible]").first["data-controller"]
          refute_includes fragment.at_css('[data-slot="collapsible"]')["class"].to_s, "transition-[height]"
        end

        # The panel is a group named by its trigger: a screen reader that
        # enters it hears what it discloses.
        def test_the_panel_is_a_group_named_by_its_trigger
          fragment = Nokogiri::HTML5.fragment(render_collapsible)
          trigger = fragment.at_css('[data-slot="collapsible-trigger"]')
          panel = fragment.at_css('[data-slot="collapsible-content"]')

          assert_match(/\Apoetry-collapsible-\h+-trigger\z/, trigger["id"])
          assert_equal ["group", trigger["id"]], panel.to_h.values_at("role", "aria-labelledby")
          assert_equal panel["id"], trigger["aria-controls"]
        end

        def test_a_trigger_id_given_names_the_panel
          html = render_inline(Component.new) do |collapsible|
            collapsible.with_trigger(id: "shipping-toggle") { "Show" }
            collapsible.with_content("details")
          end.to_html
          fragment = Nokogiri::HTML5.fragment(html)

          assert_equal [["shipping-toggle"], "shipping-toggle"],
                       [fragment.css("[id]").map { |node| node["id"] }.grep(/toggle/),
                        fragment.at_css('[data-slot="collapsible-content"]')["aria-labelledby"]]
        end

        def test_a_composed_trigger_takes_the_id_the_panel_points_at
          html = render_inline(Component.new) do |collapsible|
            collapsible.with_trigger(compose: true) { |wiring| tag.a("Toggle", href: "#", **wiring) }
            "Body"
          end.to_html
          fragment = Nokogiri::HTML5.fragment(html)

          assert_equal fragment.at_css("a")["id"],
                       fragment.at_css('[data-slot="collapsible-content"]')["aria-labelledby"]
        end

        def test_no_heading_unless_heading_level_is_given
          fragment = Nokogiri::HTML5.fragment(render_collapsible)

          assert_empty fragment.css('[data-slot="collapsible-header"]')
          assert_equal "collapsible", fragment.at_css('[data-slot="collapsible-trigger"]').parent["data-slot"]
        end

        def test_heading_level_wraps_the_trigger_in_that_heading
          fragment = Nokogiri::HTML5.fragment(render_collapsible(heading_level: :h4))
          header = fragment.at_css('[data-slot="collapsible-header"]')

          assert_equal "h4", header.name
          assert_equal(["collapsible-trigger"], header.element_children.map { |child| child["data-slot"] })
          assert_equal "collapsible", header.parent["data-slot"]
        end

        def test_heading_level_takes_h2_to_h6_only
          assert_raises(ArgumentError) { render_collapsible(heading_level: :h1) }
          assert_raises(ArgumentError) { render_collapsible(heading_level: :div) }
        end

        # disabled: locks the disclosure the way an Accordion item locks: a
        # natively disabled trigger, and data-disabled for styling.
        def test_disabled_locks_the_trigger_and_marks_the_root
          locked = Nokogiri::HTML5.fragment(render_collapsible(disabled: true))
          plain = Nokogiri::HTML5.fragment(render_collapsible)
          stamps = [locked, plain].map do |fragment|
            root = fragment.at_css('[data-slot="collapsible"]')
            trigger = fragment.at_css('button[data-slot="collapsible-trigger"]')
            [root.key?("data-disabled"), root.key?("disabled"), trigger.key?("disabled"), trigger.key?("data-disabled")]
          end

          assert_equal [[true, false, true, true], [false, false, false, false]], stamps
        end

        # The disabled preview shows a disclosure locked shut.
        def test_the_disabled_preview_shows_a_locked_trigger
          fragment = render_preview(:disabled, from: Preview)
          trigger = fragment.at_css('button[data-slot="collapsible-trigger"]')

          assert_equal ["Gift cards", true], [trigger.text.strip, trigger.key?("disabled")]
          assert fragment.at_css('[data-slot="collapsible"]').key?("data-disabled")
        end

        def test_disabled_also_given_on_the_trigger_renders_one_disabled_attribute
          html = render_inline(Component.new(disabled: true)) do |collapsible|
            collapsible.with_trigger(disabled: true) { "Gift cards" }
            collapsible.with_content("Not yet.")
          end.to_html

          assert_equal 1, html.scan(/\sdisabled(?:=|\s|>)/).size
        end

        def test_a_composed_trigger_receives_disabled_in_its_wiring
          html = render_inline(Component.new(disabled: true)) do |collapsible|
            collapsible.with_trigger(compose: true) { |wiring| tag.button("Toggle", type: "button", **wiring) }
            "Body"
          end.to_html
          trigger = Nokogiri::HTML5.fragment(html).at_css("button")

          assert_equal [true, true], [trigger.key?("disabled"), trigger.key?("data-disabled")]
        end

        def test_trigger_is_required
          assert_raises(ArgumentError) { render_inline(Component.new) { "content only" } }
        end

        # The wiring blocks below build markup the way a view would.
        def tag = ActionController::Base.helpers.tag

        def test_wiring_block_composes_a_custom_trigger
          html = render_inline(Component.new) do |collapsible|
            collapsible.with_trigger(compose: true) do |wiring|
              tag.a("Toggle", href: "#", class: "custom-trigger", **wiring)
            end
            "Body"
          end.to_html
          fragment = Nokogiri::HTML.fragment(html)
          trigger = fragment.css("a.custom-trigger").first

          assert trigger, "the block's markup renders as the trigger"
          assert_equal "false", trigger["aria-expanded"]
          assert_includes trigger["data-action"].to_s, "state#toggle"
          assert_equal "collapsible-trigger", trigger["data-slot"]
        end

        # Stimulus runs actions in attribute order: the toggle goes first,
        # so a caller's action on the trigger reads the state it leaves.
        def test_a_caller_action_on_the_trigger_runs_after_the_toggle
          html = render_inline(Component.new) do |collapsible|
            collapsible.with_trigger(data: { action: "click->host#remember" }) { "Show" }
            collapsible.with_content("details")
          end.to_html
          trigger = Nokogiri::HTML5.fragment(html).at_css('button[data-slot="collapsible-trigger"]')

          assert_equal "click->poetry--core--state#toggle click->host#remember", trigger["data-action"]
        end

        def panel(html) = Nokogiri::HTML5.fragment(html).at_css('[data-slot="collapsible-content"]')

        def test_a_collapsible_needs_its_panel_body
          error = assert_raises(ArgumentError) do
            render_inline(Component.new.tap { |collapsible| collapsible.with_trigger { "Show" } })
          end

          assert_equal "Collapsible requires a content block (the disclosed panel body)", error.message
        end

        def test_the_panel_carries_the_open_or_closed_stamp
          [[true, "data-open", "data-closed"], [false, "data-closed", "data-open"]].each do |open, stamped, absent|
            stamps = panel(render_collapsible(open: open))

            assert stamps.key?(stamped), "#{stamped} on the panel"
            refute stamps.key?(absent), "no #{absent} on the panel"
          end
        end

        def test_a_blank_content_class_writes_no_class
          refute panel(render_collapsible(content_class: "")).key?("class")
        end
      end
    end
  end
end
