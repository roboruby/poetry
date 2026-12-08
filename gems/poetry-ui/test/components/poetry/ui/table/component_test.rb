# frozen_string_literal: true

require "test_helper"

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
      end
    end
  end
end
