# frozen_string_literal: true

require "test_helper"

module Poetry
  module Ui
    module Bubble
      class ComponentTest < ViewComponent::TestCase
        def test_renders_the_contract_surface
          html = render_inline(Component.new) { "Hello" }.to_html

          assert_includes html, 'data-component="bubble"'
          assert_includes html, 'data-slot="bubble"'
          assert_includes html, 'data-variant="default"'
          assert_includes html, 'data-align="start"'
          assert_match(%r{<div[^>]*data-slot="bubble-content"[^>]*>Hello</div>}, html)
        end

        def test_every_variant_renders_with_its_data_marker
          Component::VARIANTS.each do |variant|
            html = render_inline(Component.new(variant: variant)) { "x" }.to_html

            assert_includes html, %(data-variant="#{variant}"), variant.to_s
          end
        end

        def test_variant_classes_style_the_content_child_from_the_root
          html = render_inline(Component.new) { "x" }.to_html

          # The root-styles-the-child pattern rides the variant theme rule.
          assert_includes html, "cn-bubble-variant-default"
        end

        def test_quick_reply_content_is_a_real_button_or_link
          button = render_inline(Component.new(variant: :outline, tag: :button)) { "Yes" }.to_html
          link = render_inline(Component.new(tag: :a, href: "/x")) { "View" }.to_html

          assert_match(%r{<button[^>]*>Yes</button>}, button)
          assert_match(/<button[^>]*type="button"/, button)
          assert_match(/<button[^>]*data-slot="bubble-content"/, button)
          assert_match(%r{<a[^>]*href="/x"[^>]*>View</a>}, link)
        end

        def test_reactions_require_a_label_and_stamp_placement_data
          html = render_inline(Component.new) do |bubble|
            bubble.with_reactions(label: "Reactions", side: :top, align: :start) { "👍" }
            bubble.with_content("x")
          end.to_html

          assert_match(/<div[^>]*data-slot="bubble-reactions"[^>]*>/, html)
          assert_includes html, 'data-side="top"'
          assert_includes html, 'data-align="start"'
          assert_includes html, 'role="group"'
          assert_includes html, 'aria-label="Reactions"'
          assert_raises(ArgumentError) do
            render_inline(Component.new) do |bubble|
              bubble.with_reactions { "x" }
              bubble.with_content("y")
            end
          end
        end

        def test_align_end_and_ghost_carry_their_layout_hooks
          html = render_inline(Component.new(align: :end, variant: :ghost)) { "x" }.to_html

          assert_includes html, "data-[align=end]:self-end"
          assert_includes html, "cn-bubble" # ghost's max-w-full rides the theme rule
        end

        def test_a_bubble_needs_its_message
          error = assert_raises(ArgumentError) { render_inline(Component.new) }

          assert_equal "Bubble requires a content block (the message content)", error.message
        end

        # href: alone makes the content a link.
        def test_an_href_alone_makes_the_content_a_link
          link = Nokogiri::HTML5.fragment(render_inline(Component.new(href: "/x")) { "View" }.to_html)
                                .at_css('[data-slot="bubble-content"]')

          assert_equal ["a", "/x"], [link.name, link["href"]]
          refute link.key?("type")
        end

        # A blank href makes no link, and a div content carries neither an
        # address nor a button's type.
        def test_a_blank_href_leaves_a_plain_div
          stray = %w[href type]
          [{}, { href: "" }].each do |given|
            content = Nokogiri::HTML5.fragment(render_inline(Component.new(**given)) { "Hi" }.to_html)
                                     .at_css('[data-slot="bubble-content"]')

            assert_equal "div", content.name, given.inspect
            assert_empty(stray.select { |name| content.key?(name) }, given.inspect)
          end
        end
      end
    end
  end
end
