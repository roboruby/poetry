# frozen_string_literal: true

require "test_helper"

module Poetry
  module Ui
    module Pagination
      # The Pagination is data-driven, so the contract is the truncation
      # math + the accessible nav (aria-current, aria-label, disabled edges).
      class ComponentTest < ViewComponent::TestCase
        PATH = ->(page) { "?page=#{page}" }

        def render_pagination(current:, total:, **)
          render_inline(Component.new(current: current, total: total, path: PATH, **))
        end

        # --- the truncation math ---

        def test_a_short_range_shows_every_page
          assert_equal [1, 2, 3, 4], Component.new(current: 2, total: 4, path: PATH).items
        end

        def test_a_long_range_windows_around_current_with_gaps
          assert_equal [1, :gap, 4, 5, 6, :gap, 20],
                       Component.new(current: 5, total: 20, path: PATH).items
        end

        def test_the_window_widens_with_siblings
          assert_equal [1, :gap, 3, 4, 5, 6, 7, :gap, 20],
                       Component.new(current: 5, total: 20, siblings: 2, path: PATH).items
        end

        def test_near_an_edge_only_one_gap_appears
          assert_equal [1, 2, 3, :gap, 20], Component.new(current: 2, total: 20, path: PATH).items
        end

        # --- the accessible nav ---

        def test_it_is_a_labelled_navigation_landmark
          nav = render_pagination(current: 4, total: 10).css('nav[data-slot="pagination"]').first

          assert_equal "navigation", nav["role"]
          assert_equal "pagination", nav["aria-label"]
        end

        def test_the_current_page_is_marked_and_styled
          fragment = render_pagination(current: 4, total: 10)
          current = fragment.css('[aria-current="page"]').first

          assert current, "the current page carries aria-current"
          assert_equal "true", current["data-active"]
          assert_equal "outline", current["data-variant"], "current = outline; the rest are ghost"
        end

        # The opt-in filled treatment - primary Button
        # as the unambiguous active state; parity default untouched above.
        def test_the_filled_current_variant_renders_the_primary_button
          fragment = render_pagination(current: 4, total: 10, current_variant: :filled)
          current = fragment.css('[aria-current="page"]').first

          assert_equal "default", current["data-variant"], "filled = the primary Button treatment"
          other = fragment.css('a[data-slot="pagination-link"]:not([aria-current])').first

          assert_equal "ghost", other["data-variant"], "non-current pages stay ghost under :filled"
        end

        def test_the_current_variant_enum_is_registry_visible
          # The inclusion validator projects into the registry, so poetry
          # check rejects current_variant: :solid
          # statically - the roster's enum options are contracts, not
          # documentation.
          entry = Component.prop_definitions[:options].find { |option| option[:name] == :current_variant }

          assert_equal %i[outline filled], entry[:variants]
        end

        def test_page_links_are_real_anchors_with_the_path
          links = render_pagination(current: 4, total: 10).css('a[data-slot="pagination-link"]')

          assert(links.any? { |a| a["href"] == "?page=5" }, "the path: callable builds each href")
        end

        def test_previous_is_disabled_on_the_first_page
          fragment = render_pagination(current: 1, total: 10)
          previous = fragment.css('[aria-label="Go to previous page"]').first

          assert_equal "true", previous["aria-disabled"], "no previous page to go to"
        end

        def test_next_is_disabled_on_the_last_page
          fragment = render_pagination(current: 10, total: 10)
          nxt = fragment.css('[aria-label="Go to next page"]').first

          assert_equal "true", nxt["aria-disabled"]
        end

        def test_the_ellipsis_is_decorative_with_sr_text
          ellipsis = render_pagination(current: 10, total: 20).css('[data-slot="pagination-ellipsis"]').first

          assert_equal "true", ellipsis["aria-hidden"]
          assert_includes ellipsis.text, "More pages"
        end

        # --- where the truncation starts and ends ---

        def test_every_page_shows_up_to_five_and_two_for_each_sibling
          assert_equal (1..7).to_a, items(current: 4, total: 7)
          assert_equal [1, :gap, 3, 4, 5, :gap, 8], items(current: 4, total: 8)
          assert_equal (1..9).to_a, items(current: 5, total: 9, siblings: 2)
          assert_equal [1, :gap, 3, 4, 5, 6, 7, :gap, 10], items(current: 5, total: 10, siblings: 2)
        end

        def test_the_first_and_the_last_page_appear_once_at_either_end
          assert_equal [1, 2, :gap, 20], items(current: 1, total: 20)
          assert_equal [1, :gap, 18, 19, 20], items(current: 19, total: 20)
          assert_equal [1, :gap, 19, 20], items(current: 20, total: 20)
        end

        # --- the links ---

        def test_only_the_current_page_is_current_and_wears_the_outline
          links = links(current: 2, total: 3, edges: :none)

          assert_equal([nil, "page", nil], links.map { |link| link["aria-current"] })
          assert_equal(%w[ghost outline ghost], links.map { |link| link["data-variant"] })
          assert_equal(%w[false true false], links.map { |link| link["data-active"] })
        end

        def test_an_edge_link_is_disabled_only_past_the_first_or_the_last_page
          disabled = lambda do |current|
            links(current: current, total: 3, pages: false).map { |link| link["aria-disabled"] }
          end

          assert_equal ["true", nil], disabled.call(1)
          assert_equal [nil, nil], disabled.call(2)
          assert_equal [nil, "true"], disabled.call(3)
        end

        def test_labeled_edges_show_their_words_and_icon_edges_only_name_themselves
          labeled = links(current: 2, total: 3, pages: false)
          icons = links(current: 2, total: 3, pages: false, edges: :icons)
          names = ["Go to previous page", "Go to next page"]

          assert_equal([%w[Previous Next], %w[default default], names],
                       [labeled.map { |link| link.text.strip }, labeled.map { |link| link["data-size"] },
                        labeled.map { |link| link["aria-label"] }])
          assert_equal([["", ""], %w[icon icon], names],
                       [icons.map { |link| link.text.strip }, icons.map { |link| link["data-size"] },
                        icons.map { |link| link["aria-label"] }])
        end

        def test_only_labeled_edges_carry_the_edge_padding
          padded = lambda do |**given|
            links(current: 2, total: 3, pages: false, **given).map do |link|
              link["class"].split & [Style.css(:edge_previous), Style.css(:edge_next)]
            end
          end

          assert_equal [[Style.css(:edge_previous)], [Style.css(:edge_next)]], padded.call
          assert_equal [[], []], padded.call(edges: :icons)
        end

        def test_edges_none_leaves_only_the_pages_and_pages_false_only_the_edges
          assert_equal(%w[1 2 3], links(current: 2, total: 3, edges: :none).map { |link| link.text.strip })
          assert_equal 2, links(current: 2, total: 3, pages: false, edges: :icons).size
        end

        def test_a_pagination_with_neither_pages_nor_edges_is_refused
          error = assert_raises(ArgumentError) { links(current: 2, total: 3, pages: false, edges: :none) }

          assert_match(/needs edges/, error.message)
        end

        private

        # The entries the component works out: page numbers and gaps.
        def items(**)
          Component.new(path: PATH, **).items
        end

        # The links of a rendered pagination, in order.
        def links(**)
          render_inline(Component.new(path: PATH, **)).css('[data-slot="pagination-link"]').to_a
        end
      end
    end
  end
end
