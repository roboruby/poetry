# frozen_string_literal: true

require "test_helper"
require "support/recorded_markup"

module Poetry
  module Ui
    module Table
      # The Table: a real semantic <table> in an overflow container,
      # composed with the part helpers. Contract = the data-slot vocabulary
      # on real thead/tbody/tr/th/td + the selected-row hook. Part helpers
      # run through a real view flow (capture needs it); orphan table cells
      # are asserted on the raw string (HTML5 fragment parsing drops a <td>
      # outside a <table>).
      class ComponentTest < ViewComponent::TestCase
        def erb(source, **locals)
          ApplicationController.renderer.render(inline: source, locals: locals, layout: false)
        end

        def test_the_component_wraps_a_real_table_in_an_overflow_container
          fragment = render_inline(Component.new) { "rows" }
          container = fragment.css('[data-slot="table-container"]').first

          assert_includes container["class"], "cn-table-container"
          table = container.css('table[data-slot="table"]').first

          assert table, "a real <table> inside the container"
          assert_includes table["class"], "cn-table"
        end

        def test_the_part_helpers_stamp_data_slots_onto_semantic_elements
          # A full table context, so HTML5 parsing keeps the table elements.
          html = erb(<<~ERB)
            <%= poetry_table do %><%= poetry_table_header do %><%= poetry_table_row do %><%= poetry_table_head do %>H<% end %><% end %><% end %><% end %>
          ERB
          fragment = Nokogiri::HTML5.fragment(html)

          assert_predicate fragment.css('thead[data-slot="table-header"]'), :any?
          assert_predicate fragment.css('tr[data-slot="table-row"]'), :any?
          assert_equal "H", fragment.css('th[data-slot="table-head"]').first.text
        end

        def test_a_cell_is_a_td_and_takes_extra_attributes
          html = erb(%(<%= poetry_table_cell(colspan: 2, class: "text-right") { "Total" } %>))

          assert_match(/<td\b/, html)
          assert_includes html, 'colspan="2"'
          assert_includes html, "text-right"
          assert_includes html, "cn-table-cell" # the Style entry survives the extra class
          assert_includes html, 'data-slot="table-cell"'
        end

        def test_a_row_carries_the_selected_hook
          html = erb(%(<%= poetry_table_row(data: { selected: "" }) { "x" } %>))

          assert_includes html, "data-selected", "the Base UI selected vocabulary, not a bespoke class"
          assert_includes html, 'data-slot="table-row"'
        end

        def test_an_empty_cell_renders
          html = erb(%(<%= poetry_table_cell %>))

          assert_includes html, "<td" # no block = an empty cell, not a crash
          assert_includes html, 'data-slot="table-cell"'
        end

        def test_key_is_identity_on_a_row_and_consumed_everywhere_else
          record = Struct.new(:id) do
            def to_model = self
            def model_name = ActiveModel::Name.new(self.class, nil, "Invoice")
            def to_key = [id]
            def persisted? = true
          end.new(7)
          html = erb(%(<%= poetry_table_row(key: record) { "r" } %><%= poetry_table_cell(key: "x") { "c" } %>) +
                     %(<%= poetry_table_row(key: "draft", id: "mine") { "r" } %>), record: record)

          assert_match(/<tr[^>]*id="table-row-invoice_7"/, html, "a keyed row derives its id from the record")
          assert_match(/<tr[^>]*id="mine"/, html, "an explicit id wins")
          refute_match(/\skey=/, html, "key: never renders as an attribute")
          refute_match(/<td[^>]*id=/, html, "a keyed cell mints nothing")
        end

        def test_sticky_header_adds_the_scroll_mechanism_and_merges_the_container_cap
          fragment = render_inline(Component.new(sticky_header: true, container_class: "max-h-56",
                                                 scroll_label: "Invoices")) { "rows" }
          container = fragment.css('[data-slot="table-container"]').first

          assert_includes container["class"], "overflow-y-auto"
          assert_includes container["class"], "[&_thead]:sticky"
          assert_includes container["class"], "max-h-56", "container_class caps the scroll container"
          assert_equal "0", container["tabindex"], "a scroll region a keyboard can't reach fails WCAG"
          assert_equal "region", container["role"]
          assert_equal "Invoices", container["aria-label"]
        end

        def test_sticky_header_without_a_scroll_label_raises
          error = assert_raises(ArgumentError) do
            render_inline(Component.new(sticky_header: true)) { "rows" }
          end

          assert_match(/scroll_label/, error.message)
        end

        def test_without_sticky_header_the_container_stays_the_plain_overflow_wrapper
          fragment = render_inline(Component.new) { "rows" }
          container = fragment.css('[data-slot="table-container"]').first

          refute_includes container["class"], "overflow-y-auto"
          refute_includes container["class"], "sticky"
        end

        def test_a_table_needs_its_sections
          error = assert_raises(ArgumentError) { render_inline(Component.new) }

          assert_equal "Table requires a content block (the table sections (poetry_table_* helpers))", error.message
        end

        # Without a sticky header the container is no scroll region.
        def test_a_plain_container_is_no_region
          container = render_inline(Component.new) { "rows" }.at_css('[data-slot="table-container"]')

          %w[tabindex role aria-label].each { |name| refute container.key?(name), name }
        end

        # -- the markup a table had before its columns could be sized ---------------------

        # A table given none of the options added since renders what it did
        # before them, byte for byte: each file under
        # test/fixtures/markup/table is that render, recorded before the
        # options existed (RecordedMarkup says how the two are compared).
        include RecordedMarkup

        COMPOSED = <<~ERB
          <%= poetry_table(**options) do %>
            <%= poetry_table_caption { "Invoices" } %>
            <%= poetry_table_header do %>
              <%= poetry_table_row do %>
                <%= poetry_table_head { "Invoice" } %>
                <%= poetry_table_head(class: "text-right") { "Amount" } %>
              <% end %>
            <% end %>
            <%= poetry_table_body do %>
              <%= poetry_table_row(key: "inv-1", data: { selected: "" }) do %>
                <%= poetry_table_cell { "INV001" } %>
                <%= poetry_table_cell(class: "text-right") { "$250.00" } %>
              <% end %>
            <% end %>
            <%= poetry_table_footer do %>
              <%= poetry_table_row do %>
                <%= poetry_table_cell { "Total" } %>
                <%= poetry_table_cell(class: "text-right") { "$250.00" } %>
              <% end %>
            <% end %>
          <% end %>
        ERB

        PLAIN_TABLES = {
          "plain" => {},
          "sticky" => { sticky_header: true, container_class: "max-h-56", scroll_label: "Invoices" }
        }.freeze

        PLAIN_TABLES.each do |name, options|
          define_method(:"test_a_#{name}_table_given_no_newer_option_renders_the_markup_it_did_before_them") do
            html = Poetry::Core::StableId.with_seed("table-#{name}") { erb(COMPOSED, options: options) }

            assert_markup_recorded("table/#{name}", html)
          end
        end

        def test_resizable_false_is_the_table_that_passes_nothing
          assert_equal erb(COMPOSED, options: {}), erb(COMPOSED, options: { resizable: false })
        end

        # -- columns a person sizes ---------------------------------------------------------

        RESIZE = "poetry--core--table-resize"

        def test_a_resizable_table_runs_the_resize_controller_keeps_its_widths_through_a_morph_and_words_a_width
          table = render_inline(Component.new(resizable: true)) { "rows" }.at_css("table")

          assert_equal RESIZE, table["data-controller"]
          assert_equal "turbo:before-morph-attribute->#{RESIZE}#keep turbo:morph-element->#{RESIZE}#refresh",
                       table["data-action"]
          assert_equal I18n.t("poetry.table.resizer_value"), table["data-#{RESIZE}-text-value"]
          assert_match(/\A%\{width\} \w+\z/, table["data-#{RESIZE}-text-value"])
        end

        def test_a_resizable_table_wears_the_sized_look_after_its_own_class_and_before_the_callers
          sized = render_inline(Component.new(resizable: true, class: "text-xs")) { "rows" }.at_css("table")
          plain = render_inline(Component.new(class: "text-xs")) { "rows" }.at_css("table")

          assert_equal "cn-table #{Style.css(:resizable)} text-xs", sized["class"]
          assert_equal "cn-table text-xs", plain["class"]
          assert_includes Style.css(:resizable).split, "min-w-full"
        end

        def test_a_table_that_is_not_resizable_runs_no_controller
          table = render_inline(Component.new) { "rows" }.at_css("table")

          %w[data-controller data-action].each { |name| refute table.key?(name), name }
          assert_equal "cn-table", table["class"]
          assert(table.attribute_nodes.none? { |attribute| attribute.name.include?("table-resize") })
        end

        def test_the_width_a_handle_says_is_worded_by_the_translations
          table = I18n.with_locale(:en) do
            I18n.t("poetry.table.resize", column: "x") # read one first: the locale files load on the first read
            I18n.backend.store_translations(:en, poetry: { table: { resizer_value: "as wide as drawn" } })
            render_inline(Component.new(resizable: true)) { "rows" }.at_css("table")
          ensure
            I18n.backend.reload!
          end

          assert_equal "as wide as drawn", table["data-#{RESIZE}-text-value"]
        end

        def test_a_resizer_is_a_focusable_separator_named_after_its_column_with_the_bounds_no_one_gave_it
          actions = "pointerdown->#{RESIZE}#dragStart pointermove->#{RESIZE}#dragMove pointerup->#{RESIZE}#dragEnd " \
                    "pointercancel->#{RESIZE}#dragEnd keydown->#{RESIZE}#keydown dblclick->#{RESIZE}#reset"

          assert_equal({ "role" => "separator", "tabindex" => "0", "aria-orientation" => "vertical",
                         "aria-label" => "Resize Name", "aria-valuenow" => 48, "aria-valuemin" => 48,
                         "aria-valuemax" => 800, "data-slot" => "table-resizer", "class" => Style.css(:resizer),
                         "data-action" => actions }, Component.resizer_attributes(label: "Name"))
        end

        def test_a_resizer_names_its_column_and_writes_each_bound_it_is_given
          bounds = %w[data-column data-min-size data-max-size aria-valuenow aria-valuemin aria-valuemax]
          both = Component.resizer_attributes(label: "Name", column: :name, min_size: 120, max_size: 480)
          floor = Component.resizer_attributes(label: "Name", column: "the name", min_size: 120.5)
          ceiling = Component.resizer_attributes(label: "Name", max_size: 480)

          assert_equal ["name", 120, 480, 120, 120, 480], both.values_at(*bounds)
          assert_equal ["the name", 120.5, nil, 120.5, 120.5, 800], floor.values_at(*bounds)
          assert_equal [nil, nil, 480, 48, 48, 480], ceiling.values_at(*bounds)
          refute floor.key?("data-max-size")
          refute ceiling.key?("data-min-size")
          refute ceiling.key?("data-column")
          refute Component.resizer_attributes(label: "Name", column: "").key?("data-column")
        end

        def test_a_floor_may_meet_its_ceiling_and_may_not_pass_it
          fixed = Component.resizer_attributes(label: "Name", min_size: 200, max_size: 200)

          assert_equal [200, 200, 200], fixed.values_at("aria-valuenow", "aria-valuemin", "aria-valuemax")
          { { min_size: 500, max_size: 400 } => "min_size: 500 is above max_size: 400",
            { min_size: 900 } => "min_size: 900 is above max_size: 800",
            { max_size: 40 } => "min_size: 48 is above max_size: 40" }.each do |given, said|
            error = assert_raises(ArgumentError) { Component.resizer_attributes(label: "Name", **given) }

            assert_equal "Table resizer \"Name\": #{said}", error.message
          end
        end

        def test_a_bound_that_is_no_positive_number_is_refused_by_its_name
          [0, -5, "120", true].each do |bad|
            low = assert_raises(ArgumentError, bad.inspect) { Component.resizer_attributes(label: "N", min_size: bad) }
            high = assert_raises(ArgumentError, bad.inspect) { Component.resizer_attributes(label: "N", max_size: bad) }

            assert_equal "Table resizer min_size: takes a positive number of pixels, got #{bad.inspect}", low.message
            assert_equal "Table resizer max_size: takes a positive number of pixels, got #{bad.inspect}", high.message
          end
        end

        def test_a_resizer_without_a_label_is_refused
          [nil, "", "  "].each do |blank|
            error = assert_raises(ArgumentError, blank.inspect) { Component.resizer_attributes(label: blank) }

            assert_equal "Table resizer requires label: (the column it sizes names the handle)", error.message
          end
        end

        def test_the_resizer_takes_its_word_from_the_translations
          handle = I18n.with_locale(:en) do
            I18n.t("poetry.table.resize", column: "x") # read one first: the locale files load on the first read
            I18n.backend.store_translations(:en, poetry: { table: { resize: "Size the %<column>s column, please" } })
            Component.resizer_attributes(label: "Name")
          ensure
            I18n.backend.reload!
          end

          assert_equal "Size the Name column, please", handle["aria-label"]
        end

        # -- the previews of the invoices ----------------------------------------------------

        def test_the_default_preview_shows_four_invoices_the_first_selected_under_a_caption_with_a_total
          fragment = render_preview(:default, from: Preview)
          rows = fragment.css("tbody tr")

          assert_equal ["A list of your recent invoices.", "cn-table-caption"],
                       [fragment.at_css("caption").text, fragment.at_css("caption")["class"]]
          assert_equal(%w[Invoice Status Amount], fragment.css("thead th").map(&:text))
          assert_equal(["cn-table-head", "cn-table-head", "cn-table-head text-right"],
                       fragment.css("thead th").map { |head| head["class"] })
          assert_equal([%w[INV001 Paid $250.00], %w[INV002 Pending $150.00], %w[INV003 Unpaid $350.00],
                        %w[INV004 Paid $500.00]], rows.map { |row| row.css("td").map(&:text) })
          assert_equal([true, false, false, false], rows.map { |row| row.key?("data-selected") })
          assert_equal(%w[table-row] * 4, rows.map { |row| row["data-slot"] })
          assert_equal [["Total", "$1,250.00"], "2"],
                       [fragment.css("tfoot td").map(&:text), fragment.at_css("tfoot td")["colspan"]]
          refute fragment.at_css("table").key?("data-controller")
        end

        def test_the_sticky_preview_shows_twelve_invoices_in_a_capped_region_a_keyboard_reaches
          fragment = render_preview(:sticky, from: Preview)
          container = fragment.at_css('[data-slot="table-container"]')
          rows = fragment.css("tbody tr").map { |row| row.css("td").map(&:text) }

          assert_equal ["region", "0", "Recent invoices"], container.to_h.values_at("role", "tabindex", "aria-label")
          assert_includes container["class"].split, "overflow-y-auto"
          assert_includes container["class"].split, "max-h-56"
          assert_equal(%w[Invoice Status Amount], fragment.css("thead th").map(&:text))
          assert_equal 12, rows.size
          assert_equal [%w[INV001 Pending $150.00], %w[INV002 Unpaid $250.00], %w[INV003 Paid $350.00]], rows.first(3)
          assert_equal %w[INV012 Paid $1250.00], rows.last
          assert_empty fragment.css("caption")
        end

        # -- the preview of columns a person sizes ------------------------------------------

        def test_the_resizable_preview_shows_three_sized_columns_the_first_held_between_two_widths
          fragment = render_preview(:resizable, from: Preview)
          table = fragment.at_css("table")
          handles = fragment.css('thead th > [data-slot="table-resizer"]')

          assert_equal [RESIZE, "A list of your recent invoices."],
                       [table["data-controller"], fragment.at_css("caption").text.strip]
          assert_includes table["class"].split, "min-w-full"
          assert_equal(%w[Invoice Status Amount], fragment.css("thead th").map { |head| head.text.strip })
          assert_includes fragment.css("thead th").last["class"].split, "text-right"
          assert_equal [["Resize Invoice", "invoice", "96", "480", "96", "480"],
                        ["Resize Status", "status", nil, nil, "48", "800"],
                        ["Resize Amount", "amount", nil, nil, "48", "800"]],
                       (handles.map do |handle|
                         handle.to_h.values_at("aria-label", "data-column", "data-min-size", "data-max-size",
                                               "aria-valuemin", "aria-valuemax")
                       end)
          assert_equal 4, fragment.css("tbody tr").size
          assert_equal %w[INV001 Paid $250.00], fragment.css("tbody tr").first.css("td").map(&:text)
          assert_empty fragment.css("tfoot"), "the preview has no footer"
        end
      end
    end
  end
end
