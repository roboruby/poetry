# frozen_string_literal: true

require "test_helper"

module Poetry
  module Ui
    module DataTable
      class ComponentTest < ViewComponent::TestCase
        Row = Struct.new(:title, :author, keyword_init: true)

        ROWS = [
          Row.new(title: "Beta", author: "Ada"),
          Row.new(title: "Alpha", author: "Grace")
        ].freeze

        def state(params = {}, sortable: %w[title author], **)
          State.from_params(params, sortable: sortable, **)
        end

        def path
          ->(params) { "/notes?#{params.to_query}" }
        end

        def render_table(rows: ROWS, table_state: state({ sort: "title", dir: "asc" }), **, &block)
          block ||= lambda { |t|
            t.with_column("Title", key: :title, sortable: true, &:title)
            t.with_column("Author", &:author)
          }
          render_inline(Component.new(rows: rows, state: table_state, path: path, **), &block)
        end

        def test_renders_a_real_table_with_column_headers_and_cells
          html = render_table(caption: "Recent notes")

          assert_equal "Recent notes", html.css("caption").text.strip
          # The caption sits INSIDE the bordered container: Table's mt-4
          # plus the data-table's own mb-4, or it hugs the frame's border.
          assert_includes html.css("caption").first["class"].split, "mb-4"
          assert_equal(%w[Title Author], html.css("th").map { |th| th.text.strip })
          assert_equal(%w[Beta Ada], html.css("tbody tr").first.css("td").map { |td| td.text.strip })
        end

        def test_sticky_header_forwards_to_the_inner_table_container
          html = render_table(sticky_header: true, container_class: "max-h-56", caption: "Recent notes")
          container = html.css('[data-slot="table-container"]').first

          assert_includes container["class"], "[&_thead]:sticky"
          assert_includes container["class"], "max-h-56"
          assert_equal "Recent notes", container["aria-label"], "scroll_label falls back to the caption"
          assert_equal "0", container["tabindex"]
        end

        def test_the_active_column_announces_its_sort
          html = render_table

          assert_equal "ascending", html.css("th[aria-sort]").first["aria-sort"]
          assert_equal 1, html.css("th[aria-sort]").length, "only the active column carries aria-sort (APG)"
        end

        def test_sort_headers_are_real_links_to_the_toggled_ordering
          html = render_table

          link = html.css('[data-slot="data-table-sort"]').first

          assert_equal "a", link.name, "keyboard, middle-click, and share all need a real href"
          assert_includes link["href"], "sort=title"
          assert_includes link["href"], "dir=desc", "clicking the active asc column toggles to desc"
          # The ghost padding compensation: label text sits ON the column's
          # data text, not 12px off it.
          assert_includes link["class"].split, "-mx-3"
        end

        def test_the_filter_form_is_a_labelled_get_search_carrying_the_sort
          html = render_table(table_state: state({ sort: "title", dir: "asc", q: "beta", page: "3" }))

          form = html.css('form[data-slot="data-table-filter"]').first

          assert_equal "get", form["method"]
          assert_equal "search", form["role"]
          input = form.css("input[name=q]").first

          assert_equal "beta", input["value"]
          assert_equal form.css("label").first["for"], input["id"], "the filter input is labelled"
          assert_equal "title", form.css("input[type=hidden][name=sort]").first["value"]
          assert_empty form.css("input[type=hidden][name=page]"), "a new filter resets the page"
        end

        def test_pagination_renders_only_with_multiple_pages_and_keeps_the_view
          html = render_table(total: 3, table_state: state({ sort: "title", dir: "asc", q: "x" }))

          nav = html.css('nav[data-slot="pagination"]').first

          assert nav, "total: > 1 renders Pagination"
          page_two = nav.css("a").find { |a| a.text.strip == "2" }

          assert_includes page_two["href"], "page=2"
          assert_includes page_two["href"], "q=x", "pagination preserves the filtered view"

          assert_empty render_table(total: 1).css('[data-slot="pagination"]')
        end

        def test_no_rows_renders_the_empty_cell_across_all_columns
          html = render_table(rows: [])

          cell = html.css("tbody td").first

          assert_equal "2", cell["colspan"]
          assert_equal "No results.", cell.text.strip
        end

        def test_a_frame_wraps_the_table_and_advances_the_url
          html = render_table(frame: "notes-table")

          frame = html.css("turbo-frame").first

          assert_equal "notes-table", frame["id"]
          assert_equal "advance", frame["data-turbo-action"]
          assert_predicate frame.css("table"), :any?
        end

        def test_a_sortable_column_missing_from_the_whitelist_raises_at_render
          error = assert_raises(ArgumentError) do
            render_inline(Component.new(rows: ROWS, state: state({}, sortable: %w[title]), path: path)) do |t|
              t.with_column("Author", key: :author, sortable: true, &:author)
            end
          end

          assert_match(/missing from the controller's State sortable: whitelist/, error.message)
        end

        def test_a_table_without_columns_raises
          assert_raises(ArgumentError) do
            render_inline(Component.new(rows: ROWS, state: state, path: path))
          end
        end

        # -- the edges -----------------------------------------------------------------

        def test_a_column_announces_its_sort_only_when_it_is_sortable_and_sorted_and_says_which_way
          down = render_table(table_state: state({ sort: "title", dir: "desc" }))
          unsortable = render_table(table_state: state({ sort: "author", dir: "asc" })) do |t|
            t.with_column("Title", key: :title, sortable: true, &:title)
            t.with_column("Author", key: :author, &:author)
          end

          assert_equal(%w[descending], down.css("th[aria-sort]").map { |head| head["aria-sort"] })
          assert_empty unsortable.css("th[aria-sort]")
        end

        def test_a_sort_link_draws_which_way_its_column_is_sorted_or_that_it_is_not
          drawn = ->(name) { render_inline(Icon::Component.new(name: name)).at_css("svg").inner_html }
          shown = lambda do |params|
            render_table(table_state: state(params)).at_css('[data-slot="data-table-sort"] svg').inner_html
          end

          assert_equal drawn.call(:"arrow-up"), shown.call({ sort: "title", dir: "asc" })
          assert_equal drawn.call(:"arrow-down"), shown.call({ sort: "title", dir: "desc" })
          assert_equal drawn.call(:"arrow-up-down"), shown.call({ sort: "author", dir: "asc" })
        end

        def test_heads_and_cells_wear_the_tables_style_then_the_columns_own_classes
          html = render_table do |t|
            t.with_column("Title", key: :title, sortable: true, classes: "w-40", &:title)
            t.with_column("Author", &:author)
          end

          assert_equal(["#{Table::Style.css(:head)} w-40", Table::Style.css(:head)],
                       html.css("th").map { |head| head["class"] })
          assert_equal(["#{Table::Style.css(:cell)} w-40", Table::Style.css(:cell)],
                       html.css("tbody tr").first.css("td").map { |cell| cell["class"] })
          assert_equal(%w[table-cell], html.css("td").map { |cell| cell["data-slot"] }.uniq)
        end

        def test_the_filter_form_goes_to_the_path_with_no_parameter_of_its_own
          assert_equal "/notes?", render_table.at_css('[data-slot="data-table-filter"]')["action"]
        end

        # -- selection ---------------------------------------------------------------------

        def test_a_selectable_table_has_a_box_for_all_rows_and_one_for_each_that_posts_its_value
          html = render_table(selectable: ->(row) { row.title.downcase }, selection_name: "note_ids")
          all = html.at_css('[data-slot="data-table-select-all"]')
          rows = html.css('[data-slot="data-table-select-row"]')

          assert_equal ["checkbox", I18n.t("poetry.data_table.select_all"), "all"],
                       all.to_h.values_at("type", "aria-label", "data-poetry--core--table-selection-target")
          assert_equal([["checkbox", "note_ids[]", "beta"], ["checkbox", "note_ids[]", "alpha"]],
                       rows.map { |box| box.to_h.values_at("type", "name", "value") })
          assert_equal([I18n.t("poetry.data_table.select_row")], rows.map { |box| box["aria-label"] }.uniq)
          assert_equal I18n.t("poetry.data_table.selected_count"),
                       html.at_css('[data-slot="data-table"]')["data-poetry--core--table-selection-label-value"]
        end

        def test_a_table_given_nothing_to_select_by_has_no_box_and_no_selection_controller
          html = render_table

          assert_empty html.css('input[type="checkbox"]')
          refute_includes html.at_css('[data-slot="data-table"]')["data-controller"].to_s, "table-selection"
        end
      end
    end
  end
end
