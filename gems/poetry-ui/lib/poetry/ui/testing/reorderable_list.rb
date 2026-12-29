# frozen_string_literal: true

module Poetry
  module Ui
    module Testing
      # The ReorderableList interaction contract: each row has four move
      # buttons (to the top, up, down, to the bottom) that send a move to the
      # server, and a grip a pointer drags it by. While a move waits for its
      # answer the list is busy; when the server's order is back the rows on
      # the page are that order, a refused move says so on the status line,
      # and the move is announced. Every action here returns once the list
      # is no longer busy, so the order read next is the server's. A row is
      # named by its label or its key.
      #
      # @example Moving a row from the keyboard, then by dragging
      #   slides = poetry_reorderable_list("#slides")
      #   slides.move("Pricing", :up, via: :keyboard)
      #   assert_equal ["Pricing", "Intro", "Demo"], slides.labels
      #   slides.drag("Demo", before: "Pricing")
      #   assert_equal ["Demo", "Pricing", "Intro"], slides.labels
      class ReorderableList < Tester
        # The four moves a row's buttons make.
        MOVES = %i[top up down bottom].freeze

        # Every row's label, in order.
        #
        # @return [Array<String>]
        def labels
          rows.map { |row| row["data-label"] }
        end

        # Every row's key (the id a move names), in order. Named apart from
        # the base's keys, which types on the keyboard.
        #
        # @return [Array<String>]
        def row_keys
          rows.map { |row| row["data-key"] }
        end

        # The moves a row's buttons can make now (the first row has no Up).
        #
        # @param row [String] the row's label or key
        # @return [Array<Symbol>]
        def moves(row)
          buttons(row).reject(&:disabled?).map { |button| button["data-move"].to_sym }
        end

        # Whether a move is waiting for the server's answer.
        #
        # @return [Boolean]
        def busy?
          !root["data-busy"].nil?
        end

        # The status line's text: what a refused move says, empty otherwise.
        #
        # @return [String]
        def status
          part("reorderable-list-status", visible: :all).text(:all).strip
        end

        # What the page announced to assistive technology, waiting a moment
        # for the last move's announcement to land: it is written a little after the
        # list stops being busy (a region a morph took out is made again
        # and warms up first). Empty when nothing is announced.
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
        # order. via: :keyboard focuses the button and presses Enter;
        # :mouse presses it.
        #
        # @param row [String] the row's label or key
        # @param move [Symbol] :top, :up, :down or :bottom
        # @param via [Symbol] :mouse or :keyboard
        # @return [ReorderableList] self
        # @raise [ArgumentError] for a move that is not one of the four
        # @raise [Capybara::ExpectationNotMet] when the button is off, or the list stays busy
        def move(row, move, via: :mouse)
          raise ArgumentError, "move must be one of #{MOVES.inspect}, got #{move.inspect}" unless MOVES.include?(move)

          button = buttons(row).find { |each| each["data-move"] == move.to_s }
          if button.nil? || button.disabled?
            raise Capybara::ExpectationNotMet, "#{row.inspect} cannot move #{move} now (its button is off)"
          end

          @said_before = announcement
          if via == :keyboard
            focus(button)
            keys(:enter)
          else
            press(button)
          end
          settle
        end

        # Drags a row by its grip to just before or just after another row
        # with a real pointer, then waits for the server's order.
        #
        # @param row [String] the row's label or key
        # @param before [String, nil] the row it should land above
        # @param after [String, nil] the row it should land below
        # @return [ReorderableList] self
        # @raise [ArgumentError] unless exactly one of before: and after: is given
        # @raise [Capybara::ExpectationNotMet] when the driver has no pointer to drag with
        def drag(row, before: nil, after: nil)
          raise ArgumentError, "drag takes one of before: or after:" unless [before, after].compact.size == 1

          mouse = pointer
          grip = find_row(row).find("[data-slot=reorderable-list-grip]", visible: :all)
          bring_into_view(grip)
          from_x, from_y = center(grip)
          _, target_y, height = middle(find_row(before || after))
          to_y = before ? target_y - (height / 2) + 2 : target_y + (height / 2) - 2
          @said_before = announcement
          mouse.move(x: from_x, y: from_y)
          mouse.down
          mouse.move(x: from_x, y: to_y, steps: 12)
          mouse.up
          settle
        end

        private

        # The rows of this list, not of a list nested in one. An XPath from
        # the root says so in every driver: the one with no browser does not
        # read the :scope of a CSS selector.
        def rows
          root.all(:xpath, "./*[@data-slot='reorderable-list-items']/*[@data-slot='reorderable-list-item']")
        end

        # A row by its label or key.
        def find_row(name)
          rows.find { |row| [row["data-label"], row["data-key"]].include?(name.to_s) } or
            raise Capybara::ElementNotFound, "no row #{name.inspect} in #{describe_root} - rows: #{labels.inspect}"
        end

        # A row's four move buttons.
        def buttons(row)
          find_row(row).all("[data-move]", visible: :all)
        end

        # Waits until the list is no longer busy: the server's order is on
        # the page.
        def settle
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

        # A node's horizontal center, vertical middle and height on screen.
        def middle(node)
          session.evaluate_script(<<~JS, node)
            (() => { const r = arguments[0].getBoundingClientRect();
                     return [r.x + r.width / 2, r.y + r.height / 2, r.height]; })()
          JS
        end
      end
    end
  end
end
