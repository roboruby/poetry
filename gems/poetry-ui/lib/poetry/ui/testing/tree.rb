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
      # A reorderable tree holds, in every row, a grip and four buttons
      # that send a move to the server: Up and Down for the row's place
      # among its siblings, Outdent and Indent for its level. While a
      # move waits for its answer the tree is busy; when the server's
      # order is back the rows on the page are that order, a refused move
      # says so on the status row, and the move is announced. Each move
      # here returns once the tree is no longer busy, so the rows read
      # next are the server's.
      #
      # @example Selecting a run of files
      #   files = poetry_tree("#files")
      #   files.select_range("report", "contract")
      #   assert_equal %w[report budget contract], files.selected
      #
      # @example Moving a row from the keyboard, then by dragging
      #   files = poetry_tree("#files")
      #   files.move("Budget", :up, via: :keyboard)
      #   assert_equal %w[Documents Budget Report], files.rows
      #   files.drag("Report", before: "Budget")
      #   assert_equal %w[Documents Report Budget], files.rows
      #
      # @example Moving a row to another folder
      #   files = poetry_tree("#files")
      #   files.drag("Budget", onto: "Archive")
      #   files.move("Report", :indent, via: :keyboard)
      #   assert_equal 2, files.level("Budget")
      class Tree < Tester
        # The moves a row's buttons make in a reorderable tree.
        MOVES = %i[up down outdent indent].freeze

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

        # The moves a row's buttons can make now, in a reorderable tree
        # (the first of its siblings has no Up).
        #
        # @param row [String, Symbol] the row's value or label
        # @return [Array<Symbol>]
        def moves(row)
          move_buttons(row).reject(&:disabled?).map { |button| button["data-move"].to_sym }
        end

        # Whether a move is waiting for the server's answer.
        #
        # @return [Boolean]
        def busy?
          !root["data-busy"].nil?
        end

        # The status row's text: what a refused move says, empty otherwise.
        #
        # @return [String]
        def status
          part("tree-status-text", visible: :all).text(:all).strip
        end

        # What the page announced to assistive technology, waiting a moment
        # for the last move's announcement to land: it is written a little
        # after the tree stops being busy. Empty when nothing is announced.
        #
        # @return [String]
        def announced
          text = ""
          wait_until("nothing was announced") { !(text = announcement).empty? && text != @said_before }
          text
        rescue Capybara::ExpectationNotMet
          ""
        end

        # Moves a row with one of its buttons, then waits for the server's
        # order. via: :keyboard focuses the row and presses the move's
        # keys (Alt with Up or Down; Alt and Shift with the arrow that
        # points out of or into the indent); :mouse presses the button.
        #
        # @param row [String, Symbol] the row's value or label
        # @param move [Symbol] :up, :down, :outdent or :indent
        # @param via [Symbol] :mouse or :keyboard
        # @return [Tree] self
        # @raise [ArgumentError] for a move that is not one of the four
        # @raise [Capybara::ExpectationNotMet] when the button is off, or the tree stays busy
        def move(row, move, via: :mouse)
          raise ArgumentError, "move must be one of #{MOVES.inspect}, got #{move.inspect}" unless MOVES.include?(move)

          button = move_buttons(row).find { |each| each["data-move"] == move.to_s }
          if button.nil? || button.disabled?
            raise Capybara::ExpectationNotMet, "#{row.to_s.inspect} cannot move #{move} now (its button is off)"
          end

          @said_before = announcement
          if via == :keyboard
            focus(item(row))
            keys(move_chord(item(row), move))
          else
            press(button)
          end
          settle_move
        end

        # Drags a row by its grip with a real pointer, then waits for the
        # server's order: to just before or just after another row, as
        # that row's sibling under its parent, or onto a row, to go under
        # it as its last. The pointer travels sideways as far as the two
        # rows' grips stand apart, which is how a person chooses the level
        # where a folder ends.
        #
        # @param row [String, Symbol] the row's value or label
        # @param before [String, Symbol, nil] the row it should land above, as its sibling
        # @param after [String, Symbol, nil] the row it should land below, as its sibling, under the rows
        #   showing under that row
        # @param onto [String, Symbol, nil] the row it should go under
        # @return [Tree] self
        # @raise [ArgumentError] unless exactly one of before:, after: and onto: is given
        # @raise [Capybara::ExpectationNotMet] when the driver has no pointer to drag with
        def drag(row, before: nil, after: nil, onto: nil)
          given = [before, after, onto].compact
          raise ArgumentError, "drag takes one of before:, after: or onto:" unless given.size == 1

          mouse = pointer
          grip = item(row).find("[data-slot='tree-item-grip']", visible: :all)
          grip.scroll_to(grip) if grip.respond_to?(:scroll_to)
          from_x, from_y = center(grip)
          to_x, to_y = landing(row, from_x, before: before, after: after, onto: onto)
          @said_before = announcement
          mouse.move(x: from_x, y: from_y)
          mouse.down
          mouse.move(x: to_x, y: to_y, steps: 12)
          mouse.up
          settle_move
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

        # A row's move buttons.
        def move_buttons(row)
          item(row).all("[data-move]", visible: :all)
        end

        # The keys of a move: Alt with Up or Down, and Alt and Shift with
        # the arrow that opens a row (Indent) or the one that closes it
        # (Outdent).
        def move_chord(row, move)
          return [:alt, move] if %i[up down].include?(move)

          [:alt, :shift, arrow(row, open: move == :indent)]
        end

        # Where the pointer lets go for a drag: over the middle of the row
        # to go under, with no sideways travel; else two pixels inside the
        # top of the row to land above, or inside the bottom of the last
        # row showing under the row to land below, as far sideways as the
        # row's grip stands from the dragged row's.
        def landing(row, from_x, before:, after:, onto:)
          target = item(before || after || onto)
          top, bottom = block(target)
          return [from_x, top + ((own_bottom(target) - top) / 2)] if onto

          [from_x + grip_start(target) - grip_start(item(row)), before ? top + 2 : bottom - 2]
        end

        # Where a row's grip starts on screen.
        def grip_start(node)
          session.evaluate_script("arguments[0].getBoundingClientRect().left",
                                  node.find("[data-slot='tree-item-grip']", visible: :all))
        end

        # The bottom of a row's own box on screen.
        def own_bottom(node)
          session.evaluate_script("arguments[0].getBoundingClientRect().bottom", node)
        end

        # Whether text runs right to left where a row is.
        def rtl?(node)
          session.evaluate_script("getComputedStyle(arguments[0]).direction", node) == "rtl"
        end

        # Waits until the tree is no longer busy: the server's order is on
        # the page.
        def settle_move
          wait_until("#{describe_root} still waiting for the server's answer") { !busy? }
          self
        end

        # The polite live region's text now.
        def announcement
          session.evaluate_script("document.querySelector('[data-poetry-announce-region=polite]')?.textContent || ''")
        end

        # The raw pointer (Cuprite's mouse), which a drag needs.
        def pointer
          mouse = session.driver.respond_to?(:browser) && session.driver.browser.respond_to?(:mouse) &&
                  session.driver.browser.mouse
          mouse || raise(Capybara::ExpectationNotMet, "drag needs a driver with a raw pointer (Cuprite)")
        end

        # A node's center on screen.
        def center(node)
          session.evaluate_script(<<~JS, node)
            (() => { const r = arguments[0].getBoundingClientRect();
                     return [r.x + r.width / 2, r.y + r.height / 2]; })()
          JS
        end

        # Where a row's block starts and ends on screen: the row's top, and
        # the bottom of the last row showing under it.
        def block(node)
          session.evaluate_script(<<~JS, node)
            (() => { const row = arguments[0], level = Number(row.getAttribute("aria-level"));
                     let last = row;
                     for (let each = row.nextElementSibling;
                          each && each.matches("[data-slot='tree-item']") && Number(each.getAttribute("aria-level")) > level;
                          each = each.nextElementSibling) { if (!each.hidden) last = each; }
                     return [row.getBoundingClientRect().top, last.getBoundingClientRect().bottom]; })()
          JS
        end

        # The arrow that opens or closes: Right opens where text runs left
        # to right, Left where it runs right to left.
        def arrow(row, open:)
          open == rtl?(row) ? :left : :right
        end
      end
    end
  end
end
