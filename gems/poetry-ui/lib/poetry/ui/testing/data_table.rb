# frozen_string_literal: true

require "uri"

module Poetry
  module Ui
    module Testing
      # The DataTable interaction contract, in its two halves. Sorting and
      # filtering are the server's: a sortable header is a link and the
      # filter is a GET form, so this tester follows the one and submits
      # the other, and waits until the page's address carries what was
      # asked. Selection is the page's: a checkbox per row (Poetry's
      # Checkbox, a button whose aria-checked is its state, its native
      # input beside it) carries the form value (selected_ids[]), the
      # header's checkbox selects every row and stands mixed over some of
      # them, a Shift press selects the rows between, and aria-selected on
      # a row mirrors its box. A row is named by the id its checkbox
      # submits.
      #
      # @example Selecting a range of invoices
      #   invoices = poetry_data_table("#invoices")
      #   invoices.select_range("INV-001", "INV-003")
      #   assert_equal %w[INV-001 INV-002 INV-003], invoices.selected
      class DataTable < Tester
        # What aria-sort says on the heading a table is sorted by.
        DIRECTIONS = %w[ascending descending].freeze

        # The table's root, found again on every access, a node too: sorting
        # and filtering each load a page, and the node a tester was given
        # belongs to the page that is gone. A node of parsed HTML has no page
        # to be found in again, and is read as it is.
        #
        # @return [Capybara::Node::Element]
        def root
          node = super
          node.respond_to?(:reload) ? node.reload : node
        end

        # The column headings, without the selection column.
        #
        # @return [Array<String>]
        def headers
          table.all("thead th").reject { |head| selection_cell?(head) }.map { |head| head.text.strip }
        end

        # The body rows, each as its cells' text, without the selection cell.
        #
        # @return [Array<Array<String>>]
        def rows
          table.all("tbody tr").map do |row|
            row.all("td").reject { |cell| selection_cell?(cell) }.map { |cell| cell.text.strip }
          end
        end

        # The sorted column and its direction, as the headings say it.
        #
        # @return [Array(String, String), nil] the heading and "ascending" or "descending"; nil when none is sorted
        def sorted
          head = table.all("thead th").find { |candidate| DIRECTIONS.include?(candidate["aria-sort"]) }
          [head.text.strip, head["aria-sort"]] if head
        end

        # Follows a sortable heading's link and waits for the address it
        # names. The first press sorts ascending, the next descending.
        #
        # @param heading [String] the column's visible heading
        # @return [DataTable] self
        def sort_by(heading)
          link = table.all("thead [data-slot='data-table-sort']").find { |candidate| candidate.text.strip == heading }
          unless link
            raise Capybara::ElementNotFound, "no sortable column #{heading.inspect} - columns: #{headers.inspect}"
          end

          wanted = query_of(link["href"])
          press(link)
          wait_until("the address never carried #{wanted.inspect} after sorting by #{heading.inspect}") do
            query_of(session.current_url) == wanted
          end
          self
        end

        # Types into the filter and submits it with Enter, then waits for
        # the address to carry the text. A page the form loads is waited for
        # as the page a heading's link loads is, however late it comes.
        #
        # @param text [String] what to filter by ("" clears the filter)
        # @return [DataTable] self
        def filter(text)
          field = part("data-table-filter").find("input:not([type='hidden'])")
          name = field["name"].to_s
          field.set(text)
          focus(field)
          through_a_page_load { keys(:enter) }
          wait_until("the address never carried #{name}=#{text.inspect} after filtering") do
            query_of(session.current_url)[name].to_s == text.to_s
          end
          self
        end

        # The ids of the selected rows, top to bottom.
        #
        # @return [Array<String>]
        def selected
          boxes.select { |box| checked?(box) }.map { |box| submits(box) }
        end

        # The header checkbox's state.
        #
        # @return [String] "true" over every row, "false" over none, "mixed" over some
        def all_state
          all_box["aria-checked"].to_s
        end

        # Selects rows by id (a row already selected is left alone).
        #
        # @param ids [Array<String>] the ids the rows' checkboxes submit
        # @param via [Symbol] :mouse presses each box, :keyboard focuses it and presses Space
        # @return [DataTable] self
        def select(*ids, via: :mouse)
          ids.each { |id| toggle(box(id), via: via) unless checked?(box(id)) }
          settle(ids, true)
        end

        # Deselects rows by id (a row not selected is left alone).
        #
        # @param ids [Array<String>] the ids the rows' checkboxes submit
        # @param via [Symbol] :mouse or :keyboard
        # @return [DataTable] self
        def deselect(*ids, via: :mouse)
          ids.each { |id| toggle(box(id), via: via) if checked?(box(id)) }
          settle(ids, false)
        end

        # Selects every row from one to another the way a person does: a
        # press on the first, then a Shift press on the last.
        #
        # @param from [String] the id of the row pressed first
        # @param to [String] the id of the row pressed with Shift held
        # @return [DataTable] self
        def select_range(from, to)
          deselect(from)
          press(box(from))
          press(box(to), shift: true)
          wait_until("the rows from #{from.inspect} to #{to.inspect} were not all selected") do
            (selected & [from.to_s, to.to_s]).size == 2
          end
          self
        end

        # Selects every row through the header's checkbox.
        #
        # @param via [Symbol] :mouse or :keyboard
        # @return [DataTable] self
        def select_all(via: :mouse)
          toggle(all_box, via: via) unless all_state == "true"
          wait_until("the header checkbox did not select every row") { all_state == "true" }
          self
        end

        # Clears the selection through the header's checkbox.
        #
        # @param via [Symbol] :mouse or :keyboard
        # @return [DataTable] self
        def deselect_all(via: :mouse)
          # Over some rows the header's box is unchecked and mixed: one
          # press selects them all, the next clears them.
          2.times { toggle(all_box, via: via) unless selected.empty? }
          wait_until("the header checkbox did not clear the selection") { selected.empty? }
          self
        end

        private

        # The table element.
        def table
          root.find("table")
        end

        # Every row's checkbox, top to bottom.
        def boxes
          root.all("[data-slot='data-table-select-row']")
        end

        # One row's checkbox by the id it submits.
        def box(id)
          all = boxes
          all.find { |candidate| submits(candidate) == id.to_s } ||
            raise(Capybara::ElementNotFound,
                  "no selectable row #{id.to_s.inspect} - rows: #{all.map { |candidate| submits(candidate) }.inspect}")
        end

        # Whether a row's checkbox is checked (its aria-checked).
        def checked?(node)
          node["aria-checked"] == "true"
        end

        # The id a row's checkbox submits: the value of the native input
        # beside the button.
        def submits(node)
          node.first(:xpath, "following-sibling::input[@type='checkbox']", visible: :all, minimum: 0)&.[]("value").to_s
        end

        # The header's checkbox.
        def all_box
          part("data-table-select-all")
        end

        # Whether a cell is the one holding a selection checkbox.
        def selection_cell?(cell)
          cell.has_selector?("[data-slot='data-table-select-row'], [data-slot='data-table-select-all']", wait: 0)
        end

        # One press or one Space on a checkbox.
        def toggle(node, via:)
          if via == :keyboard
            focus(node)
            keys(:space)
          else
            press(node)
          end
        end

        # Waits for the rows' boxes to hold the state asked for.
        def settle(ids, checked)
          wanted = ids.map(&:to_s)
          wait_until("the rows #{wanted.inspect} are not #{checked ? "selected" : "deselected"}") do
            checked ? (wanted - selected).empty? : !selected.intersect?(wanted)
          end
          self
        end

        # An address's query as a Hash.
        def query_of(address)
          URI.decode_www_form(URI.parse(address.to_s).query.to_s).to_h
        end
      end
    end
  end
end
