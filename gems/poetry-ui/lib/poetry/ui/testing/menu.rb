# frozen_string_literal: true

module Poetry
  module Ui
    module Testing
      # The DropdownMenu interaction contract: trigger toggles, open lands
      # focus in the menu, arrows move focus from row to row, Enter
      # activates the item in focus, Escape closes with focus returned to
      # the trigger.
      #
      # CONTENT RESOLVES THROUGH THE ID PAIR, document-wide: portal-on-open
      # moves the open menu to body (docs/portal-on-open.md), so root
      # scoping stops holding for the content and its items - the trigger's
      # aria-controls id is the production controllers' own resolution
      # rule, and id-anchored selectors keep Capybara's waiting semantics.
      #
      # @example Activating a menu item
      #   menu = poetry_dropdown_menu("#row-actions")
      #   menu.choose("Archive", via: :keyboard)
      class Menu < Tester
        # Whether the menu is currently open.
        #
        # @param wait [Numeric] seconds to wait for the state before answering
        # @return [Boolean]
        def open?(wait: 0)
          session.has_selector?("[data-open]", id: content_id, visible: :all, wait: wait)
        rescue Capybara::ElementNotFound
          false
        end

        # Opens the menu (no-op when already open). via: :keyboard focuses
        # the trigger and presses ArrowDown; :mouse presses it.
        #
        # @param via [Symbol] :mouse presses the trigger, :keyboard focuses it and presses the key that opens
        # @return [Menu] self
        def open(via: :mouse)
          return self if open?

          case via
          when :keyboard
            focus(trigger)
            keys(:down)
          else
            press(trigger)
          end

          session.assert_selector("[data-slot='dropdown-menu-content'][data-open][data-side]", id: content_id)
          self
        end

        # Escape-closes the open menu and waits for the closed state.
        #
        # @return [Menu] self
        def close
          keys(:escape) if open?
          session.assert_selector("[data-closed]", id: content_id, visible: :all)
          self
        end

        # Opens first when closed, then activates the item of that name: the
        # one whose label it is, whatever stands beside the label (a
        # shortcut, a badge) or under it (a description). A part of an
        # item's text does where only that item holds it.
        #
        # @param text [String] the item's label
        # @param via [Symbol] :mouse presses the trigger, :keyboard focuses it and presses the key that opens
        # @return [Menu] self
        # @raise [Capybara::ElementNotFound] when no item holds the text, or several do and it is the label of none
        def choose(text, via: :mouse)
          self.open(via: via)

          if via == :keyboard
            walk_highlight_to(text)
            keys(:enter)
          else
            press(item(text))
          end

          self
        end

        # The visible item texts (opens the menu first when closed).
        #
        # @return [Array<String>]
        def items
          open
          rows.map(&:text)
        end

        private

        # Bounded walk of the focus to the item the pointer would press: a
        # missing/mistyped label, or an item the arrows pass over, raises
        # instead of arrowing forever.
        def walk_highlight_to(text)
          texts = rows.map(&:text)
          walk_highlight(texts, place_of(text, texts), text) { highlighted_text }
        end

        # The trigger button.
        def trigger
          part("dropdown-menu-trigger")
        end

        # The trigger's aria-controls names the menu wherever it sits.
        def content_id
          @content_id ||= trigger["aria-controls"]
        end

        # The menu node.
        def content
          session.find(:id, content_id, visible: :all)
        end

        # Every item showing, in order.
        def rows
          content.all("[data-slot='dropdown-menu-item']")
        end

        # The item of that name, once an item that holds it is there.
        def item(text)
          content.has_selector?("[data-slot='dropdown-menu-item']", text: text)
          found = rows
          found[place_of(text, found.map(&:text))]
        end

        # Which of the items' texts a name means: the one it is the whole
        # of, else the one whose label it is, else the only one holding it.
        # Items legitimately carry more than their label (a shortcut, a
        # badge, a description), each on a line after it.
        def place_of(text, texts)
          named = texts.index(text) || texts.index { |item| item.lines.first.to_s.strip == text }
          return named if named

          held, *others = texts.each_index.select { |at| texts[at].include?(text) }
          return held if held && others.empty?

          why = held ? "is part of several menu items and the label of none" : "is no menu item"
          raise Capybara::ElementNotFound, "#{text.inspect} #{why} - items: #{texts.inspect}"
        end

        # The text of the item in focus, or nil while a row of another
        # kind has it: a menu moves focus, it marks no item highlighted.
        def highlighted_text
          content.find("[data-slot='dropdown-menu-item']:focus", wait: 1).text
        rescue Capybara::ElementNotFound
          nil
        end
      end
    end
  end
end
