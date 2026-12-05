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
      # @example Opening a folder from the keyboard
      #   files = poetry_tree("#files")
      #   files.expand("src", via: :keyboard)
      #   assert_includes files.rows, "main.rb"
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
