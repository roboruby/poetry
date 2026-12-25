# frozen_string_literal: true

require "test_helper"
require "support/recorded_markup"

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
          inputs = rows.map { |box| html.at_css("##{box["data-poetry--core--checked-input-id-value"]}") }

          assert_equal ["checkbox", I18n.t("poetry.data_table.select_all"), "all"],
                       all.to_h.values_at("role", "aria-label", "data-poetry--core--table-selection-target")
          assert_nil all["data-poetry--core--checked-input-id-value"], "select-all submits nothing"
          assert_equal([["checkbox", "note_ids[]", "beta"], ["checkbox", "note_ids[]", "alpha"]],
                       inputs.map { |input| input.to_h.values_at("type", "name", "value") })
          assert_empty html.css('input[type="hidden"][name="note_ids[]"]'), "an unchecked row submits nothing"
          assert_equal([I18n.t("poetry.data_table.select_row")], rows.map { |box| box["aria-label"] }.uniq)
          assert_equal I18n.t("poetry.data_table.selected_count"),
                       html.at_css('[data-slot="data-table"]')["data-poetry--core--table-selection-label-value"]
        end

        # The boxes are Poetry's Checkbox (the theme's look, a restyle of the
        # checkbox reaches them), wearing the data table's slots and wiring
        # and no class of the table's own.
        def test_the_selection_boxes_are_poetry_checkboxes_wired_to_the_selection
          html = render_table(selectable: ->(row) { row.title.downcase })
          checkbox = Checkbox::Style.css.split
          all = html.at_css('[data-slot="data-table-select-all"]')
          rows = html.css('[data-slot="data-table-select-row"]')

          [all, *rows].each do |box|
            assert_equal %w[button checkbox false checkbox], [box.name, box["role"], box["aria-checked"],
                                                              box["data-component"]]
            assert_equal checkbox, box["class"].split, "the Checkbox's own classes, cn-checkbox among them, alone"
            assert_includes box["data-action"], "click->poetry--core--checked#toggle"
          end
          assert_includes all["data-action"], "poetry:checkbox:change->poetry--core--table-selection#toggleAll"
          rows.each do |box|
            assert_includes box["data-action"], "poetry:checkbox:change->poetry--core--table-selection#toggled"
            assert_includes box["data-action"], "pointerdown->poetry--core--table-selection#press"
          end
          assert_empty html.css('input[type="checkbox"]:not([data-slot="checkbox-input"])'), "no bare native box"
        end

        def test_a_table_given_nothing_to_select_by_has_no_box_and_no_selection_controller
          html = render_table

          assert_empty html.css('input[type="checkbox"]')
          refute_includes html.at_css('[data-slot="data-table"]')["data-controller"].to_s, "table-selection"
        end

        # -- selection by a click on the row ----------------------------------------------

        def test_select_on_row_click_wires_every_body_row_to_toggle_its_box
          html = render_table(selectable: ->(row) { row.title.downcase }, select_on_row_click: true)
          body_rows = html.css('tbody [data-slot="table-row"]')
          actions = body_rows.map { |row| row["data-action"] }
          boxes = body_rows.map { |row| row.at_css('input[data-slot="checkbox-input"]')["value"] }

          assert_equal ["click->poetry--core--table-selection#rowClick"] * 2, actions
          assert_equal %w[beta alpha], boxes
          assert_nil html.at_css('thead [data-slot="table-row"]')["data-action"], "the header row selects nothing"
          assert_equal([Table::Style.css(:row)] * 2, body_rows.map { |row| row["class"] })
        end

        def test_rows_select_by_their_box_alone_unless_asked
          [render_table, render_table(selectable: lambda(&:title))].each do |html|
            rows = html.css('tbody [data-slot="table-row"]')

            assert_equal 2, rows.size
            assert(rows.none? { |row| row.key?("data-action") })
            assert_equal([Table::Style.css(:row)] * 2, rows.map { |row| row["class"] })
          end
          refute Component.new(rows: ROWS, state: state, path: path).select_on_row_click
        end

        def test_select_on_row_click_without_a_selection_is_refused
          error = assert_raises(ArgumentError) { render_table(select_on_row_click: true) }

          assert_equal "DataTable select_on_row_click: needs selectable: - there is no selection to toggle",
                       error.message
        end

        def test_an_empty_table_has_no_row_to_click
          html = render_table(rows: [], selectable: lambda(&:title), select_on_row_click: true)

          assert_nil html.at_css('tbody [data-slot="table-row"]')["data-action"]
        end

        # -- the markup a table had before rows could open --------------------------------

        # A table given none of the options added since renders what it did
        # before them, byte for byte: each file under
        # test/fixtures/markup/data_table is that render, recorded before the
        # options existed (RecordedMarkup says how the two are compared).
        include RecordedMarkup

        PLAIN_TABLES = {
          "plain" => ->(test) { test.render_table(caption: "Recent notes") },
          "selecting" => lambda { |test|
            test.render_table(caption: "Recent notes", selectable: ->(row) { row.title.downcase },
                              selection_name: "note_ids", select_on_row_click: true)
          },
          "paged" => lambda { |test|
            test.render_table(total: 3, frame: "notes",
                              table_state: test.state({ sort: "title", dir: "desc", q: "x", page: "2" }))
          },
          "empty" => ->(test) { test.render_table(rows: [], filter: false, empty_text: "Nothing here.") },
          "sticky" => lambda { |test|
            test.render_table(caption: "Recent notes", sticky_header: true, container_class: "max-h-56")
          }
        }.freeze

        PLAIN_TABLES.each do |name, render|
          define_method(:"test_a_#{name}_table_given_no_newer_option_renders_the_markup_it_did_before_them") do
            html = Poetry::Core::StableId.with_seed("data-table-#{name}") do
              render.call(self)
              rendered_content.to_s
            end

            assert_markup_recorded("data_table/#{name}", html)
          end
        end

        def test_nil_for_the_newer_options_is_the_table_that_passes_none
          plain, given = [{}, { children: nil, expanded: nil, resizable: false }].map do |options|
            Poetry::Core::StableId.with_seed("data-table-nil") do
              render_table(caption: "Recent notes", **options)
              rendered_content.to_s
            end
          end

          assert_equal plain, given
        end

        # -- rows that open ------------------------------------------------------------------

        Entry = Struct.new(:name, :kind, :children, keyword_init: true)

        def entry(name, kind = "File", children = [])
          Entry.new(name: name, kind: kind, children: children)
        end

        # Two folders and a file: the first folder holds a folder (which holds
        # a file) and a file, the second holds one file.
        def files
          [
            entry("Docs", "Folder", [entry("Plans", "Folder", [entry("Q1")]), entry("Budget")]),
            entry("Photos", "Folder", [entry("Harbour")]),
            entry("Readme")
          ]
        end

        def render_tree(rows: files, open: [], **)
          render_table(rows: rows, table_state: state, id: "files", children: lambda(&:children),
                       expanded: ->(row) { open.include?(row.name) }, **) do |t|
            t.with_column("Name", &:name)
            t.with_column("Kind", &:kind)
          end
        end

        def body(html) = html.css('tbody [data-slot="table-row"]')

        # Every part a table whose rows open adds to a cell, and everything
        # it adds to a body row.
        TREE_PARTS = '[data-slot^="data-table-toggle"], [data-slot^="data-table-tree"]'
        TREE_ROW_ATTRIBUTES = %w[id data-value data-level style data-expanded hidden].freeze

        # The preview's folders as they render: the open one and what it
        # holds, the closed one hiding its file, and the file beside them.
        PREVIEW_ROWS = [
          ["Documents", "1", false, "true"], ["Contracts", "2", false, "false"], ["Lease.pdf", "3", true, nil],
          ["Budget.xlsx", "2", false, nil], ["Notes.txt", "2", false, nil], ["Photos", "1", false, "false"],
          ["Harbour.jpg", "2", true, nil], ["Readme.md", "1", false, nil]
        ].freeze
        PREVIEW_FACTS = [
          ["Folder", "3 items"], ["Folder", "1 item"], ["PDF", "240 KB"], ["Spreadsheet", "88 KB"],
          ["Text", "2 KB"], ["Folder", "1 item"], ["Image", "1.2 MB"], ["Text", "1 KB"]
        ].freeze

        # Each body row's id and identity.
        def told_apart(rows) = rows.map { |row| row.to_h.values_at("id", "data-value") }

        # What each chevron says, top to bottom.
        def chevrons(html) = html.css('[data-slot="data-table-toggle"]').map { |button| button["aria-expanded"] }

        # Each body row: its name, its depth, whether it is hidden, and what
        # its chevron says ("true", "false", or nil for a row with none).
        def shown(html)
          body(html).map do |row|
            toggle = row.at_css('[data-slot="data-table-toggle"]')
            [row.at_css('[data-slot="data-table-tree-label"]').text, row["data-level"], row.key?("hidden"),
             toggle && toggle["aria-expanded"]]
          end
        end

        def test_children_renders_every_row_depth_first_with_its_depth_and_hides_the_rows_under_a_closed_one
          assert_equal [["Docs", "1", false, "false"], ["Plans", "2", true, "false"], ["Q1", "3", true, nil],
                        ["Budget", "2", true, nil], ["Photos", "1", false, "false"], ["Harbour", "2", true, nil],
                        ["Readme", "1", false, nil]], shown(render_tree)
        end

        def test_expanded_says_which_parents_render_open_and_a_row_shows_only_when_every_row_above_it_is_open
          assert_equal [["Docs", "1", false, "true"], ["Plans", "2", false, "false"], ["Q1", "3", true, nil],
                        ["Budget", "2", false, nil], ["Photos", "1", false, "false"], ["Harbour", "2", true, nil],
                        ["Readme", "1", false, nil]], shown(render_tree(open: %w[Docs]))
          # Plans renders open under a closed Docs: it and its row stay
          # hidden, and Plans says open for the moment Docs opens.
          assert_equal [["Docs", "1", false, "false"], ["Plans", "2", true, "true"], ["Q1", "3", true, nil],
                        ["Budget", "2", true, nil]], shown(render_tree(open: %w[Plans])).first(4)
          assert_equal([false] * 7, shown(render_tree(open: %w[Docs Plans Photos])).map { |row| row[2] })
        end

        def test_a_row_with_no_rows_under_it_never_renders_open_whatever_expanded_says
          html = render_tree(open: %w[Docs Budget Readme])

          assert_equal [["Budget", "2", false, nil], ["Readme", "1", false, nil]], shown(html).values_at(3, 6)
          assert_equal(%w[files-row-1], html.css("tr[data-expanded]").map { |row| row["id"] })
          assert_equal %w[true false false], chevrons(html)
        end

        def test_expanded_takes_any_truthy_answer_and_children_may_answer_nil_for_a_leaf
          rows = [entry("Docs", "Folder", [entry("Budget", "File", nil)])]
          html = render_table(rows: rows, table_state: state, children: lambda(&:children),
                              expanded: ->(row) { row.name if row.name == "Docs" }) do |t|
            t.with_column("Name", &:name)
          end

          assert_equal [["Docs", "1", false, "true"], ["Budget", "2", false, nil]], shown(html)
        end

        def test_without_expanded_every_parent_renders_closed
          html = render_table(rows: files, table_state: state, children: lambda(&:children)) do |t|
            t.with_column("Name", &:name)
          end

          showing = body(html).reject { |row| row.key?("hidden") }

          assert_equal %w[false false false], chevrons(html)
          assert_empty html.css("tr[data-expanded]")
          assert_equal(%w[Docs Photos Readme], showing.map { |row| row.text.strip })
        end

        def test_a_tree_row_says_its_id_its_place_its_depth_and_whether_it_is_an_open_parent
          rows = body(render_tree(open: %w[Docs]))
          said = rows.map { |row| row.to_h.values_at("id", "data-value", "data-level", "style", "data-expanded") }

          assert_equal [["files-row-1", "1", "1", "--poetry-table-level: 1", ""],
                        ["files-row-1-1", "1-1", "2", "--poetry-table-level: 2", nil],
                        ["files-row-1-1-1", "1-1-1", "3", "--poetry-table-level: 3", nil],
                        ["files-row-1-2", "1-2", "2", "--poetry-table-level: 2", nil],
                        ["files-row-2", "2", "1", "--poetry-table-level: 1", nil],
                        ["files-row-2-1", "2-1", "2", "--poetry-table-level: 2", nil],
                        ["files-row-3", "3", "1", "--poetry-table-level: 1", nil]], said
          assert_equal([Table::Style.css(:row)] * 7, rows.map { |row| row["class"] })
          assert(rows.none? { |row| row.key?("aria-expanded") || row.key?("aria-level") || row.key?("role") },
                 "the rows stay plain table rows: the chevron says open, not the row")
        end

        def test_a_parents_chevron_is_a_button_that_says_open_or_closed_and_is_named_by_its_word_and_the_row
          html = render_tree(open: %w[Docs])
          docs, plans = html.css('[data-slot="data-table-toggle"]').first(2)

          assert_equal %w[button button files-row-1-toggle true Collapse],
                       [docs.name, *docs.to_h.values_at("type", "id", "aria-expanded", "aria-label")]
          assert_equal "files-row-1-toggle files-row-1-label", docs["aria-labelledby"]
          assert_equal "Docs", html.at_css("#files-row-1-label").text
          assert_equal %w[files-row-1-1-toggle false Expand], plans.to_h.values_at("id", "aria-expanded", "aria-label")
          assert_equal "files-row-1-1-toggle files-row-1-1-label", plans["aria-labelledby"]
          [docs, plans].each do |toggle|
            assert_equal %w[Expand Collapse], toggle.to_h.values_at("data-expand-label", "data-collapse-label")
            assert_equal "click->poetry--core--table-tree#toggle", toggle["data-action"]
            assert_equal Style.css(:toggle), toggle["class"]
            assert toggle.at_css("svg"), "the chevron is drawn"
            refute toggle.key?("tabindex"), "a Tab reaches the chevron: the table has no keys of its own"
          end
        end

        def test_the_chevron_takes_its_two_words_from_the_translations
          words = { expand: "Open", collapse: "Close" }
          html = I18n.with_locale(:en) do
            I18n.t("poetry.data_table.expand") # read one first: the locale files load on the first read
            I18n.backend.store_translations(:en, poetry: { data_table: words })
            render_tree(open: %w[Docs])
          ensure
            I18n.backend.reload!
          end
          docs, plans = html.css('[data-slot="data-table-toggle"]').first(2)

          assert_equal %w[Close Open Close],
                       docs.to_h.values_at("aria-label", "data-expand-label", "data-collapse-label")
          assert_equal %w[Open Open Close],
                       plans.to_h.values_at("aria-label", "data-expand-label", "data-collapse-label")
        end

        def test_the_first_column_holds_the_chevron_or_a_leafs_spacer_and_then_the_cells_content
          html = render_tree(open: %w[Docs])
          cells = body(html).map { |row| row.css("td") }

          cells.each do |name, kind|
            wrapper = name.at_css('> [data-slot="data-table-tree-cell"]')

            assert_equal ["div", Style.css(:tree_cell)], [wrapper.name, wrapper["class"]]
            assert_equal Table::Style.css(:cell), name["class"]
            assert_equal "table-cell", name["data-slot"]
            assert_empty kind.css(TREE_PARTS), "the other columns are plain cells"
          end
          parts = cells.map do |name, _kind|
            name.css('[data-slot="data-table-tree-cell"] > *').map { |node| node["data-slot"].sub("data-table-", "") }
          end

          assert_equal [%w[toggle tree-label], %w[toggle tree-label], %w[toggle-spacer tree-label],
                        %w[toggle-spacer tree-label], %w[toggle tree-label], %w[toggle-spacer tree-label],
                        %w[toggle-spacer tree-label]], parts
          spacer = html.at_css('[data-slot="data-table-toggle-spacer"]')
          label = html.at_css("#files-row-1-1-1-label")

          assert_equal ["span", "true", Style.css(:toggle_spacer), ""],
                       [spacer.name, spacer["aria-hidden"], spacer["class"], spacer.text]
          assert_equal ["div", "data-table-tree-label", Style.css(:tree_label), "Q1"],
                       [label.name, label["data-slot"], label["class"], label.text]
          assert_equal(%w[Folder Folder File File Folder File File], cells.map { |_name, kind| kind.text })
        end

        def test_the_tree_column_is_the_first_declared_one_and_keeps_its_own_classes
          html = render_table(rows: files, table_state: state, children: lambda(&:children)) do |t|
            t.with_column("Kind", classes: "w-40", &:kind)
            t.with_column("Name", classes: "w-40", &:name)
          end
          kind, name = body(html).first.css("td")

          assert_equal "Folder", kind.at_css('[data-slot="data-table-tree-label"]').text
          assert_equal "#{Table::Style.css(:cell)} w-40", kind["class"]
          assert_equal ["Docs", 0], [name.text, name.css("[data-slot]").size]
        end

        # Two columns declared alike, with one block between them: the first
        # is the tree column, and the second is a plain column all the same.
        def test_of_two_columns_alike_in_everything_only_the_first_holds_the_chevron
          name = lambda(&:name)
          html = render_table(rows: files, table_state: state, children: lambda(&:children)) do |t|
            t.with_column("Name", &name)
            t.with_column("Name", &name)
          end
          first, second = body(html).first.css("td")

          assert_equal "data-table-tree-cell", first.at_css("> [data-slot]")["data-slot"]
          assert_equal ["Docs", 0], [second.text, second.css("[data-slot]").size]
          assert_equal 3, html.css('[data-slot="data-table-toggle"]').size
        end

        def test_a_table_whose_rows_open_wires_the_tree_controller_and_reads_its_rows_again_after_a_morph
          root = render_tree.at_css('[data-slot="data-table"]')

          assert_equal "poetry--core--table-tree", root["data-controller"]
          assert_equal "turbo:morph-element->poetry--core--table-tree#refresh", root["data-action"]
        end

        def test_a_table_given_no_children_has_no_chevron_no_row_state_and_no_tree_controller
          [render_table, render_table(selectable: lambda(&:title))].each do |html|
            root = html.at_css('[data-slot="data-table"]')

            refute_includes root["data-controller"].to_s, "table-tree"
            refute_includes root["data-action"].to_s, "table-tree"
            assert_empty html.css(TREE_PARTS)
            body(html).each do |row|
              TREE_ROW_ATTRIBUTES.each { |name| refute row.key?(name), name }
            end
          end
        end

        def test_expanded_without_children_is_refused
          error = assert_raises(ArgumentError) { render_table(expanded: ->(_row) { true }) }

          assert_equal "DataTable expanded: needs children: - there are no rows to open", error.message
        end

        # -- what a row is told apart by ------------------------------------------------------

        def record(id, name, children = [])
          Struct.new(:id, :name, :children) do
            def kind = "Folder"
            def to_model = self
            def model_name = ActiveModel::Name.new(self.class, nil, "Folder")
            def to_key = [id]
            def persisted? = true
          end.new(id, name, children)
        end

        def test_a_record_is_told_apart_by_its_dom_id_wherever_it_stands
          rows = [record(7, "Docs", [record(9, "Plans")]), record(4, "Photos")]
          html = render_tree(rows: rows, open: %w[Docs])

          assert_equal [%w[files-row-folder_7 folder_7], %w[files-row-folder_9 folder_9],
                        %w[files-row-folder_4 folder_4]], told_apart(body(html))
          assert_equal "files-row-folder_7-toggle files-row-folder_7-label",
                       html.at_css('[data-slot="data-table-toggle"]')["aria-labelledby"]
        end

        def test_a_selecting_table_tells_its_rows_apart_by_the_id_selectable_gives_records_too
          selecting = ->(rows) { render_tree(rows: rows, open: %w[Docs], selectable: ->(row) { "F #{row.name}" }) }
          plain = body(selecting.call(files))
          records = body(selecting.call([record(7, "Docs", [record(9, "Plans")])]))

          assert_equal [["files-row-f-docs", "F Docs"], ["files-row-f-plans", "F Plans"], ["files-row-f-q1", "F Q1"]],
                       told_apart(plain.first(3))
          assert_equal [["files-row-f-docs", "F Docs"], ["files-row-f-plans", "F Plans"]], told_apart(records)
          assert_equal(["F Docs", "F Plans", "F Q1"],
                       plain.first(3).map { |row| row.at_css('input[data-slot="checkbox-input"]')["value"] })
        end

        def test_a_row_selectable_gives_no_id_falls_back_to_the_record_and_then_to_its_place
          only_q1 = ->(row) { row.name if row.name == "Q1" }
          records = render_tree(rows: [record(7, "Docs", [record(9, "Plans")])], open: %w[Docs], selectable: only_q1)
          plain = render_tree(open: %w[Docs], selectable: only_q1)

          assert_equal [%w[files-row-folder_7 folder_7], %w[files-row-folder_9 folder_9]], told_apart(body(records))
          assert_equal [%w[files-row-1 1], %w[files-row-1-1 1-1], %w[files-row-q1 Q1], %w[files-row-1-2 1-2]],
                       told_apart(body(plain).first(4))
        end

        def test_an_id_with_nothing_a_dom_id_can_hold_keeps_its_value_and_takes_the_rows_place_for_its_id
          rows = [entry("Docs", "Folder", [entry("Budget")])]
          counted = render_tree(rows: rows, selectable: ->(row) { "§#{row.name.size}§" })
          marks = render_tree(rows: rows, selectable: ->(row) { row.children.any? ? "§§" : "§" })

          assert_equal [["files-row-4", "§4§"], ["files-row-6", "§6§"]], told_apart(body(counted))
          assert_equal [%w[files-row-1 §§], %w[files-row-1-1 §]], told_apart(body(marks))
        end

        # A record's id is the usual answer of selectable:, and it is a number.
        def test_an_id_that_is_no_string_is_written_as_one
          ids = { "Docs" => 7, "Plans" => 12, "Q1" => 31, "Budget" => 4, "Photos" => 9, "Harbour" => 2, "Readme" => 1 }
          html = render_tree(open: %w[Docs], selectable: ->(row) { ids.fetch(row.name) })

          assert_equal [%w[files-row-7 7], %w[files-row-12 12], %w[files-row-31 31], %w[files-row-4 4]],
                       told_apart(body(html).first(4))
          assert_equal "files-row-7-toggle files-row-7-label",
                       html.at_css('[data-slot="data-table-toggle"]')["aria-labelledby"]
        end

        def test_two_rows_the_page_could_not_tell_apart_are_refused_by_the_id_they_share
          error = assert_raises(ArgumentError) { render_tree(selectable: lambda(&:kind)) }

          assert_equal 'DataTable rows share the id "folder" - a table whose rows open tells them apart by the id ' \
                       "selectable: gives each, or by the record", error.message
        end

        def test_the_rows_ids_follow_the_tables_id_and_the_filters_does_too
          html = Poetry::Core::StableId.with_seed("tree") do
            render_table(rows: files, table_state: state, children: lambda(&:children)) do |t|
              t.with_column("Name", &:name)
            end
          end
          table = html.at_css('input[name="q"]')["id"].delete_suffix("-filter")

          assert_match(/\Apoetry-data-table-\h{16}\z/, table)
          assert_equal(%W[#{table}-row-1 #{table}-row-1-1], body(html).first(2).map { |row| row["id"] })
          assert_equal "files-filter", render_tree.at_css('input[name="q"]')["id"]
        end

        def test_a_selecting_tree_keeps_a_box_in_every_row_before_the_tree_column_and_both_controllers
          html = render_tree(open: %w[Docs], selectable: lambda(&:name), select_on_row_click: true)
          root = html.at_css('[data-slot="data-table"]')
          first = body(html).first

          assert_equal %w[poetry--core--table-selection poetry--core--table-tree], root["data-controller"].split
          assert_equal(%w[data-table-select-row data-table-tree-cell],
                       first.css("td").first(2).map { |cell| cell.at_css("> [data-slot]")["data-slot"] })
          assert_equal 7, html.css('[data-slot="data-table-select-row"]').size
          assert_equal "click->poetry--core--table-selection#rowClick", first["data-action"]
          assert_equal %w[files-row-docs Docs 1], first.to_h.values_at("id", "data-value", "data-level")
        end

        def test_an_empty_table_whose_rows_open_renders_the_empty_row_and_nothing_of_the_tree
          html = render_tree(rows: [])

          assert_equal ["No results.", "2"], [html.at_css("tbody td").text.strip, html.at_css("tbody td")["colspan"]]
          assert_empty html.css(TREE_PARTS)
          assert_nil body(html).first["data-level"]
        end

        # -- columns a person sizes ---------------------------------------------------------

        RESIZE = "poetry--core--table-resize"

        def handles(html) = html.css('thead th > [data-slot="table-resizer"]')

        HANDLE_FACTS = %w[aria-label data-column data-min-size data-max-size].freeze

        # Each handle: its name, the name the event calls its column by, and its two bounds.
        def sized(html) = handles(html).map { |handle| handle.to_h.values_at(*HANDLE_FACTS) }

        def test_resizable_on_the_table_gives_every_column_a_handle_and_the_table_the_resize_controller
          html = render_table(resizable: true)
          table = html.at_css("table")

          assert_equal RESIZE, table["data-controller"]
          assert_includes table["class"].split, "min-w-full"
          assert_equal [["Resize Title", "title", nil, nil], ["Resize Author", "Author", nil, nil]], sized(html)
          assert_equal Table::Component.resizer_attributes(label: "Title", column: "title").transform_values(&:to_s),
                       handles(html).first.to_h
          assert_equal "", handles(html).first.inner_html
          refute_includes html.at_css('[data-slot="data-table"]')["data-controller"].to_s, "table-resize",
                          "the table inside runs the handles: the data table's root is not wired for them"
        end

        def test_a_columns_handle_comes_after_its_label_or_its_sort_link
          heads = render_table(resizable: true).css("thead th")

          assert_equal(%w[data-table-sort table-resizer],
                       heads.first.element_children.map { |child| child["data-slot"] })
          assert_equal(%w[table-resizer], heads.last.element_children.map { |child| child["data-slot"] })
          assert_equal "Author", heads.last.text.strip
        end

        def test_resizable_on_a_column_sizes_that_column_alone_between_the_bounds_it_gives
          html = render_table do |t|
            t.with_column("Title", key: :title, sortable: true, resizable: true, min_size: 120, max_size: 480, &:title)
            t.with_column("Author", &:author)
          end

          assert_equal RESIZE, html.at_css("table")["data-controller"]
          assert_equal [["Resize Title", "title", "120", "480"]], sized(html)
          assert_empty html.css("thead th").last.css("[data-slot]")
        end

        def test_a_column_can_stay_out_of_a_table_that_is_sized_and_a_table_with_none_in_runs_no_controller
          one = render_table(resizable: true) do |t|
            t.with_column("Title", key: :title, sortable: true, &:title)
            t.with_column("Author", resizable: false, &:author)
          end
          none = render_table(resizable: true) { |t| t.with_column("Title", resizable: false, &:title) }

          assert_equal [["Resize Title", "title", nil, nil]], sized(one)
          assert_equal RESIZE, one.at_css("table")["data-controller"]
          assert_empty handles(none)
          refute none.at_css("table").key?("data-controller")
          assert_equal "cn-table", none.at_css("table")["class"]
        end

        def test_the_select_column_takes_no_handle
          html = render_table(resizable: true, selectable: lambda(&:title))
          heads = html.css("thead th")

          assert_equal 3, heads.size
          assert_empty heads.first.css('[data-slot="table-resizer"]')
          assert_equal 2, handles(html).size
        end

        def test_a_table_given_no_resizable_has_no_handle_and_its_table_no_controller
          html = render_table
          table = html.at_css("table")

          assert_empty html.css('[data-slot="table-resizer"]')
          refute table.key?("data-controller")
          refute table.key?("data-action")
          assert_equal "cn-table", table["class"]
        end

        def test_bounds_on_a_column_no_one_sizes_are_refused
          refused = { { min_size: 120 } => {}, { max_size: 480 } => {},
                      { min_size: 120, resizable: false } => { resizable: true } }

          refused.each do |column, table|
            error = assert_raises(ArgumentError, column.inspect) do
              render_table(**table) { |t| t.with_column("Title", **column, &:title) }
            end

            assert_equal 'DataTable column "Title": min_size: and max_size: bound a column a person sizes - ' \
                         "add resizable: true to the column or to the table", error.message
          end
        end

        def test_a_columns_bounds_are_held_to_what_a_handle_takes
          error = assert_raises(ArgumentError) do
            render_table(resizable: true) { |t| t.with_column("Title", min_size: 500, max_size: 400, &:title) }
          end

          assert_equal 'Table resizer "Title": min_size: 500 is above max_size: 400', error.message
        end

        def test_rows_that_open_and_sized_columns_go_together
          html = render_tree(open: %w[Docs], resizable: true)

          assert_equal [["Resize Name", "Name", nil, nil], ["Resize Kind", "Kind", nil, nil]], sized(html)
          assert_equal "poetry--core--table-tree", html.at_css('[data-slot="data-table"]')["data-controller"]
          assert_equal RESIZE, html.at_css("table")["data-controller"]
          assert_equal "Docs", html.at_css("#files-row-1-label").text
        end

        # -- the preview of columns a person sizes ------------------------------------------

        def test_the_resizable_columns_preview_shows_a_sized_table_with_a_bounded_column_and_one_that_stays_out
          fragment = render_preview(:resizable_columns, from: Preview)

          assert_equal "A list of recent invoices.", fragment.at_css("caption").text.strip
          assert_empty fragment.css('[data-slot="data-table-toolbar"]'), "the preview has no filter"
          assert_equal RESIZE, fragment.at_css("table")["data-controller"]
          assert_equal(%w[Invoice Customer Amount], fragment.css("thead th").map { |head| head.text.strip })
          assert_equal [["Resize Invoice", "number", "120", "480"], ["Resize Customer", "customer", nil, nil]],
                       sized(fragment)
          assert_equal 2, fragment.css('thead [data-slot="data-table-sort"]').size
          assert_equal "ascending", fragment.at_css("thead th")["aria-sort"]
          assert_includes fragment.css("thead th").last["class"].split, "text-right"
          assert_empty fragment.css("thead th").last.css("[data-slot]")
          assert_equal([%w[INV-001 Acme $250.00], %w[INV-002 Globex $1,150.00], %w[INV-003 Initech $420.00]],
                       fragment.css("tbody tr").map { |row| row.css("td").map(&:text) })
        end

        # -- the previews of the invoices ---------------------------------------------------

        INVOICES = [%w[INV-001 Acme $250.00], %w[INV-002 Globex $1,150.00], %w[INV-003 Initech $420.00]].freeze

        # Each body row's cells that hold text.
        def invoices(fragment)
          fragment.css("tbody tr").map { |row| row.css("td").map { |cell| cell.text.strip }.reject(&:empty?) }
        end

        # The three columns every invoice preview declares: two that sort,
        # and an amount set to the right.
        def assert_the_invoice_columns(fragment, sorted:)
          heads = fragment.css("thead th").reject { |head| head.at_css('[role="checkbox"]') }

          assert_equal(%w[Invoice Customer Amount], heads.map { |head| head.text.strip })
          assert_equal(%w[Invoice Customer],
                       fragment.css('thead [data-slot="data-table-sort"]').map { |link| link.text.strip })
          assert_equal(sorted, heads.map { |head| head["aria-sort"] })
          assert_includes heads.last["class"].split, "text-right"
          assert_equal "A list of recent invoices.", fragment.at_css("caption").text.strip
        end

        def test_the_default_preview_shows_three_invoices_sorted_up_by_number
          fragment = render_preview(:default, from: Preview)

          assert_equal INVOICES, invoices(fragment)
          assert_the_invoice_columns(fragment, sorted: ["ascending", nil, nil])
          assert_includes fragment.css("tbody td").last["class"].split, "text-right"
          assert_empty fragment.css('[data-slot="data-table-select-row"]')
          assert_empty fragment.css('[data-slot="pagination"]')
        end

        def test_the_selectable_preview_shows_the_invoices_each_with_a_box_that_posts_its_number
          fragment = render_preview(:selectable, from: Preview)

          assert_equal INVOICES, invoices(fragment)
          assert_the_invoice_columns(fragment, sorted: ["ascending", nil, nil])
          assert fragment.at_css('thead [data-slot="data-table-select-all"]'), "the header box"
          assert_equal(%w[INV-001 INV-002 INV-003],
                       fragment.css('tbody input[data-slot="checkbox-input"]').map { |input| input["value"] })
          assert(fragment.css("tbody tr").none? { |row| row.key?("data-action") }, "a click on a row selects nothing")
        end

        def test_the_select_on_row_click_preview_shows_the_invoices_each_row_taking_a_click_for_its_box
          fragment = render_preview(:select_on_row_click, from: Preview)

          assert_equal INVOICES, invoices(fragment)
          assert_the_invoice_columns(fragment, sorted: ["ascending", nil, nil])
          assert_equal(["click->poetry--core--table-selection#rowClick"] * 3,
                       fragment.css("tbody tr").map { |row| row["data-action"] })
          assert_equal(%w[INV-001 INV-002 INV-003],
                       fragment.css('tbody input[data-slot="checkbox-input"]').map { |input| input["value"] })
        end

        def test_the_filtered_and_paginated_preview_shows_the_first_two_invoices_on_page_two_of_three
          fragment = render_preview(:filtered_and_paginated, from: Preview)
          pages = fragment.at_css('nav[data-slot="pagination"]')

          assert_equal INVOICES.first(2), invoices(fragment)
          assert_the_invoice_columns(fragment, sorted: [nil, "descending", nil])
          assert_equal "inv", fragment.at_css('input[name="q"]')["value"]
          assert_equal "2", pages.at_css('[aria-current="page"]').text.strip
          assert(pages.css("a").any? { |link| link.text.strip == "3" })
          assert(pages.css("a").none? { |link| link.text.strip == "4" })
        end

        def test_the_empty_preview_shows_the_empty_row_under_all_three_columns_and_the_filter_that_found_nothing
          fragment = render_preview(:empty, from: Preview)
          cell = fragment.at_css("tbody td")

          assert_equal ["No results.", "3"], [cell.text.strip, cell["colspan"]]
          assert_equal 1, fragment.css("tbody tr").size
          assert_the_invoice_columns(fragment, sorted: [nil, nil, nil])
          assert_equal "zzz", fragment.at_css('input[name="q"]')["value"]
        end

        # -- the previews of rows that open ---------------------------------------------------

        def test_the_tree_rows_preview_shows_an_open_folder_holding_a_closed_one_and_a_closed_folder_beside_a_file
          fragment = render_preview(:tree_rows, from: Preview)

          assert_equal "Files, in folders that open.", fragment.at_css("caption").text.strip
          assert_empty fragment.css('[data-slot="data-table-toolbar"]'), "the preview has no filter"
          assert_equal(%w[Name Kind Size], fragment.css("th").map { |head| head.text.strip })
          assert_equal PREVIEW_ROWS, shown(fragment)
          assert_equal(PREVIEW_FACTS, body(fragment).map { |row| row.css("td").to_a.last(2).map(&:text) })
          assert_includes body(fragment).first.css("td").last["class"].split, "text-right"
          assert_equal(%w[1 1-1 1-1-1 1-2 1-3 2 2-1 3], body(fragment).map { |row| row["data-value"] })
          assert_empty fragment.css('[data-slot="data-table-select-row"]')
          assert_equal "poetry--core--table-tree", fragment.at_css('[data-slot="data-table"]')["data-controller"]
        end

        def test_the_selectable_tree_rows_preview_shows_the_same_folders_each_row_with_a_box_that_posts_its_name
          fragment = render_preview(:tree_rows_selectable, from: Preview)

          assert_equal "Files, in folders that open.", fragment.at_css("caption").text.strip
          assert_empty fragment.css('[data-slot="data-table-toolbar"]'), "the preview has no filter"
          assert_equal(["", "Name", "Kind", "Size"], fragment.css("th").map { |head| head.text.strip })
          assert_equal PREVIEW_ROWS, shown(fragment)
          assert_equal(PREVIEW_FACTS, body(fragment).map { |row| row.css("td").to_a.last(2).map(&:text) })
          assert_includes body(fragment).first.css("td").last["class"].split, "text-right"
          values = %w[documents contracts lease.pdf budget.xlsx notes.txt photos harbour.jpg readme.md]

          assert_equal(values, body(fragment).map { |row| row["data-value"] })
          assert_equal([["file_ids[]", values]],
                       fragment.css('tbody input[data-slot="checkbox-input"]').group_by { |input| input["name"] }
                               .map { |name, inputs| [name, inputs.map { |input| input["value"] }] })
          assert_equal %w[poetry--core--table-selection poetry--core--table-tree],
                       fragment.at_css('[data-slot="data-table"]')["data-controller"].split
        end
      end
    end
  end
end
