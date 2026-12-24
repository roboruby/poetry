# frozen_string_literal: true

module Poetry
  module Ui
    module Testing
      # The Tree interaction contract: the tree is one Tab stop, Up and
      # Down move between the rows that are showing, Right opens a closed
      # parent and Left closes an open one, a press on a row's toggle does
      # either, and aria-expanded on the row is the state. A row is named
      # by its value or by its visible label.
      #
      # A tree with a selection mode holds a checkbox in every row
      # (Poetry's Checkbox, its native input the form value). A press on
      # the box, or Space on the row, selects the row or lets it go; a
      # Shift press selects the rows between; and aria-selected on a row
      # is the state. A selected row is read by its value, which is what
      # it posts.
      #
      # @example Opening a folder from the keyboard
      #   files = poetry_tree("#files")
      #   files.expand("src", via: :keyboard)
      #   assert_includes files.rows, "main.rb"
      #
      # @example Selecting a run of files
      #   files = poetry_tree("#files")
      #   files.select_range("report", "contract")
      #   assert_equal %w[report budget contract], files.selected
      class Tree < Tester
        # The labels of the rows that are showing, top to bottom.
        #
        # @return [Array<String>]
        def rows
          root.all("[data-slot='tree-item']").map { |row| label_of(row) }
        end

        # Whether a row is showing (every parent above it is open).
        #
        # @param row [String, Symbol] the row's value or label
        # @return [Boolean]
        def showing?(row)
          item(row).visible?
        end

        # Whether a row has rows under it.
        #
        # @param row [String, Symbol] the row's value or label
        # @return [Boolean]
        def parent?(row)
          !item(row)["aria-expanded"].nil?
        end

        # Whether a parent row is open.
        #
        # @param row [String, Symbol] the row's value or label
        # @return [Boolean]
        def expanded?(row)
          item(row)["aria-expanded"] == "true"
        end

        # A row's depth, 1 for a root row.
        #
        # @param row [String, Symbol] the row's value or label
        # @return [Integer]
        def level(row)
          item(row)["aria-level"].to_i
        end

        # Opens a parent row (no-op when open). via: :keyboard focuses the
        # row and presses the arrow that opens; :mouse presses its toggle.
        #
        # @param row [String, Symbol] the row's value or label
        # @param via [Symbol] :mouse or :keyboard
        # @return [Tree] self
        def expand(row, via: :mouse)
          set(row, open: true, via: via)
        end

        # Closes a parent row (no-op when closed). via: :keyboard focuses
        # the row and presses the arrow that closes; :mouse presses its
        # toggle.
        #
        # @param row [String, Symbol] the row's value or label
        # @param via [Symbol] :mouse or :keyboard
        # @return [Tree] self
        def collapse(row, via: :mouse)
          set(row, open: false, via: via)
        end

        # The values of the selected rows, top to bottom, the rows a closed
        # parent hides among them.
        #
        # @return [Array<String>]
        def selected
          every_row.select { |row| picked?(row) }.map { |row| row["data-value"] }
        end

        # Whether a row is selected.
        #
        # @param row [String, Symbol] the row's value or label
        # @return [Boolean]
        def selected?(row)
          picked?(item(row))
        end

        # Selects rows (a row already selected is left alone). via: :mouse
        # presses each row's checkbox; :keyboard focuses the row and
        # presses Space.
        #
        # @param rows [Array<String, Symbol>] the rows' values or labels
        # @param via [Symbol] :mouse or :keyboard
        # @return [Tree] self
        def select(*rows, via: :mouse)
          rows.each { |row| toggle(row, via: via) unless selected?(row) }
          settle(rows, true)
        end

        # Deselects rows (a row not selected is left alone).
        #
        # @param rows [Array<String, Symbol>] the rows' values or labels
        # @param via [Symbol] :mouse or :keyboard
        # @return [Tree] self
        def deselect(*rows, via: :mouse)
          rows.each { |row| toggle(row, via: via) if selected?(row) }
          settle(rows, false)
        end

        # Selects every showing row from one to another the way a person
        # does: a press on the first, then a Shift press on the last. The
        # tree has to take several rows (selection_mode: :multiple).
        #
        # @param from [String, Symbol] the row pressed first
        # @param to [String, Symbol] the row pressed with Shift held
        # @return [Tree] self
        def select_range(from, to)
          deselect(from)
          press(box(from))
          press(box(to), shift: true)
          wait_until("the rows from #{from.to_s.inspect} to #{to.to_s.inspect} were not all selected") do
            selected?(from) && selected?(to)
          end
          self
        end

        private

        # Every row, showing or not.
        def every_row
          root.all("[data-slot='tree-item']", visible: :all)
        end

        # One row by value, else by its exact label, showing or not.
        def item(row)
          name = row.to_s
          all = every_row
          all.find { |candidate| candidate["data-value"] == name } ||
            all.find { |candidate| label_of(candidate) == name } ||
            raise(Capybara::ElementNotFound, "no tree row #{name.inspect} - rows showing: #{rows.inspect}")
        end

        # A row's label, read whether or not the row is showing.
        def label_of(row)
          row.find("[data-slot='tree-item-label']", visible: :all).text(:all).strip
        end

        # Opens or closes a parent row and waits for aria-expanded.
        def set(row, open:, via:)
          target = item(row)
          raise Capybara::ExpectationNotMet, "the row #{row.to_s.inspect} has no rows under it" unless parent?(row)
          raise Capybara::ExpectationNotMet, "the row #{row.to_s.inspect} is not showing" unless target.visible?
          return self if expanded?(row) == open

          if via == :keyboard
            focus(target)
            keys(arrow(target, open: open))
          else
            press(target.find("[data-slot='tree-item-toggle']"))
          end
          wait_until("the row #{row.to_s.inspect} did not #{open ? "open" : "close"}") { expanded?(row) == open }
          self
        end

        # Whether a row's node says it is selected.
        def picked?(node)
          node["aria-selected"] == "true"
        end

        # A row's selection checkbox, for a row that can be pressed: one
        # that is showing, not disabled, in a tree that selects.
        def box(row)
          target = item(row)
          name = row.to_s.inspect
          raise Capybara::ExpectationNotMet, "the row #{name} is not showing" unless target.visible?
          raise Capybara::ExpectationNotMet, "the row #{name} is disabled" if target["aria-disabled"] == "true"

          target.first("[data-slot='tree-item-checkbox']", minimum: 0) ||
            raise(Capybara::ExpectationNotMet, "the row #{name} has no checkbox - the tree has no selection mode")
        end

        # One press on a row's checkbox, or Space on the row.
        def toggle(row, via:)
          checkbox = box(row)
          return press(checkbox) unless via == :keyboard

          focus(item(row))
          keys(:space)
        end

        # Waits for the rows to be as asked.
        def settle(rows, wanted)
          names = rows.map(&:to_s)
          wait_until("the rows #{names.inspect} are not #{wanted ? "selected" : "deselected"}") do
            rows.all? { |row| selected?(row) == wanted }
          end
          self
        end

        # The arrow that opens or closes: Right opens where text runs left
        # to right, Left where it runs right to left.
        def arrow(row, open:)
          rtl = session.evaluate_script("getComputedStyle(arguments[0]).direction", row) == "rtl"
          open == rtl ? :left : :right
        end
      end
    end
  end
end
