# frozen_string_literal: true

require "test_helper"

module Poetry
  module Ui
    module Dialog
      class ComponentTest < ViewComponent::TestCase
        def render_dialog(**, &config)
          render_inline(Component.new(**).tap do |dialog|
            dialog.with_trigger(variant: :outline) { "Open" }
            dialog.with_title { "Settings" }
            config&.call(dialog)
          end.with_content("Body")).to_html
        end

        def test_renders_a_native_dialog_on_the_platform_trap
          html = render_dialog

          assert_includes html, "<dialog"
          assert_includes html, 'data-controller="poetry--core--dialog"'
          assert_includes html, 'data-closed=""'
          assert_includes html, "cn-dialog-content" # panel chrome + backdrop tint ride the theme rule
          # The arrow is read off the attribute: serialized markup escapes it
          # as the HTML standard asks (nokogiri 1.19.5).
          dialog = Nokogiri::HTML5.fragment(html).at_css("dialog")

          assert_equal "cancel->poetry--core--dialog#close click->poetry--core--dialog#backdropClose",
                       dialog["data-action"]
        end

        def test_closed_dialog_stays_hidden_under_ua_styles
          html = render_dialog

          # open:grid, never bare grid: a bare display class defeats the
          # UA's dialog:not([open]) display:none and shows the dialog
          # inline while closed.
          assert_includes html, "open:grid"
          refute_match(/class="[^"]*(?<![:\w-])grid[ "]/, html, "no unconditional display class on the <dialog>")
        end

        # The backdrop fades in and out with the panel, on the same keyframes,
        # and for as long: it inherits the panel's time and curve, whatever the
        # installed theme gives it, and states none of its own.
        def test_the_backdrop_fades_with_the_panel_and_takes_its_time_from_it
          names = Nokogiri::HTML5.fragment(render_dialog).at_css("dialog")["class"].split
          fade = %w[data-open:backdrop:[animation-name:enter] data-open:backdrop:fade-in-0
                    data-closed:backdrop:[animation-name:exit]
                    data-closed:backdrop:fade-out-0 backdrop:[animation-duration:inherit]
                    backdrop:[animation-timing-function:inherit]]

          assert_empty fade - names
          assert_empty names.grep(/backdrop:(duration|ease|animation-duration|delay)-/), "no time or curve of its own"
          assert_empty names.grep(/backdrop:.*!\z/), "an app's own rule for the backdrop wins"
        end

        def test_trigger_is_a_poetry_button_wired_to_open
          html = render_dialog

          assert_match(/<button[^>]*data-action="poetry--core--dialog#open"[^>]*>/, html)
          assert_includes html, 'data-variant="outline"'
        end

        def test_aria_labelledby_always_wires_to_the_title
          html = render_dialog

          id = html[/aria-labelledby="([^"]+)"/, 1]

          assert id
          assert_includes html, %(<h2 id="#{id}")
        end

        def test_describedby_only_with_a_description
          refute_includes render_dialog, "aria-describedby"

          html = render_dialog { |d| d.with_description { "Why" } }
          id = html[/aria-describedby="([^"]+)"/, 1]

          assert id
          assert_includes html, %(<p id="#{id}")
        end

        def test_title_is_required
          error = assert_raises(ArgumentError) do
            render_inline(Component.new.tap { |d| d.with_trigger { "Open" } }.with_content("x"))
          end

          assert_match(/with_title/, error.message)
        end

        def test_close_button_is_icon_only_with_i18n_accessible_name
          html = render_dialog

          assert_includes html, 'aria-label="Close"'
          assert_includes html, 'data-action="poetry--core--dialog#close"'
        end

        def test_show_close_button_false_removes_the_corner_x
          html = render_dialog(show_close_button: false)

          refute_includes html, 'data-action="poetry--core--dialog#close"'
          refute_includes html, 'aria-label="Close"'
          # Esc still closes - the <dialog> cancel wiring is untouched.
          assert_includes Nokogiri::HTML5.fragment(html).at_css("dialog")["data-action"],
                          "cancel->poetry--core--dialog#close"
        end

        def test_dismissible_false_flows_to_the_controller_value
          html = render_dialog(dismissible: false)

          assert_includes html, 'data-poetry--core--dialog-dismissible-value="false"'
        end

        def test_two_dialogs_never_share_label_ids
          first = render_dialog[/aria-labelledby="([^"]+)"/, 1]
          second = render_dialog[/aria-labelledby="([^"]+)"/, 1]

          refute_equal first, second
        end

        # The wiring blocks below build markup the way a view would.
        def tag = ActionController::Base.helpers.tag

        def test_wiring_block_composes_a_custom_trigger
          html = render_inline(Component.new) do |dialog|
            dialog.with_trigger(compose: true) do |wiring|
              tag.button("Open it", class: "custom-trigger", **wiring)
            end
            dialog.with_title { "Title" }
            "Body"
          end.to_html
          trigger = Nokogiri::HTML.fragment(html).css("button.custom-trigger").first

          assert trigger, "the block's markup renders as the trigger"
          assert_includes trigger["data-action"].to_s, "open"
        end

        # open: true is the server's word to the controller. The native
        # open attribute is never rendered: a dialog opened by it is not
        # modal, and the controller would close it as a stale snapshot.
        def test_open_hands_the_controller_its_value_and_never_renders_the_native_attribute
          fragment = Nokogiri::HTML5.fragment(render_dialog(open: true))
          dialog = fragment.at_css("dialog")

          assert_equal "true", fragment.at_css('[data-slot="dialog"]')["data-poetry--core--dialog-server-open-value"]
          refute dialog.key?("open"), "the server never renders a dialog natively open"
          assert dialog.key?("data-closed"), "closed is the rendered state; the controller opens it on connect"
          refute dialog.key?("data-open")
        end

        def test_a_dialog_carries_no_open_value_unless_asked
          fragment = Nokogiri::HTML5.fragment(render_dialog)

          assert_nil fragment.at_css('[data-slot="dialog"]')["data-poetry--core--dialog-server-open-value"]
          assert_nil Nokogiri::HTML5.fragment(render_dialog(open: false))
                                    .at_css('[data-slot="dialog"]')["data-poetry--core--dialog-server-open-value"]
        end

        def test_a_dialog_the_server_opens_needs_no_trigger
          html = render_inline(Component.new(open: true)) do |dialog|
            dialog.with_title { "Edit profile" }
            "Body"
          end.to_html
          fragment = Nokogiri::HTML5.fragment(html)

          assert_equal "true", fragment.at_css('[data-slot="dialog"]')["data-poetry--core--dialog-server-open-value"]
          assert_empty(fragment.css("button").select { |button| button["data-action"].to_s.end_with?("#open") })
          assert fragment.at_css("dialog h2"), "the title is still the accessible name"
        end

        def test_open_is_part_of_the_contract_of_the_whole_modal_family
          [Component, Poetry::Ui::Sheet::Component, Poetry::Ui::Drawer::Component,
           Poetry::Ui::AlertDialog::Component].each do |component|
            assert_includes component.option_attributes, :open, "#{component} takes open:"
          end
        end

        # The in-flow wrapper carries a host's class once and nothing of the
        # theme, across the family, merged as every root's is (the last of
        # two conflicting utilities wins).
        def test_the_wrapper_carries_a_host_class_once
          [Component, Poetry::Ui::Sheet::Component, Poetry::Ui::Drawer::Component].each do |component|
            html = render_inline(component.new(class: "host-wrap p-2 p-4").tap do |dialog|
              dialog.with_trigger { "Open" }
              dialog.with_title { "Settings" }
            end.with_content("Body")).to_html

            assert_equal "host-wrap p-4", Nokogiri::HTML5.fragment(html).children.find(&:element?)["class"],
                         component.name
          end
        end

        def test_content_class_lands_on_the_panel
          panel = Nokogiri::HTML5.fragment(render_dialog(content_class: "max-h-[50vh]")).at_css("dialog")

          assert_includes panel["class"].split, "max-h-[50vh]"
        end

        # A host kit that brings its own CSS declares :bem on its subclass;
        # its wrapper keeps the block token, its styling contract.
        class HostDialog < Component
          css_mode :bem
        end

        def test_a_host_subclass_in_bem_keeps_its_block_on_the_wrapper
          html = render_inline(HostDialog.new(class: "host-wrap").tap do |dialog|
            dialog.with_trigger { "Open" }
            dialog.with_title { "Settings" }
          end.with_content("Body")).to_html
          wrapper = Nokogiri::HTML5.fragment(html).children.find(&:element?)

          assert_equal "#{HostDialog.new.css} host-wrap", wrapper["class"]
        end
      end
    end
  end
end
