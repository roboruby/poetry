# frozen_string_literal: true

module Poetry
  module Ui
    module Testing
      # The Combobox interaction contract, both modes: open, FILTER by
      # typing into the command input, commit an option; single-select
      # closes on commit and the native select serializes, multiple keeps
      # the popover open, grows chips, and serializes name[] through a
      # native select-multiple.
      #
      # CONTENT RESOLVES THROUGH THE ID PAIR, document-wide: portal-on-open
      # moves the open popup to body (docs/portal-on-open.md), so root
      # scoping stops holding for the content and its items. The trigger
      # (single) or the chips inline input (multiple) carries aria-controls
      # naming the listbox; the content wrapper is its ancestor -
      # id-anchored selectors keep Capybara's waiting semantics.
      #
      # @example Filtering, then committing
      #   combo = poetry_combobox("#assignee")
      #   combo.filter("Ada").select_option("Ada Lovelace")
      #   assert_equal "ada", combo.value
      class Combobox < Tester
        # Whether the popup is currently open.
        #
        # @param wait [Numeric] seconds to wait for the state before answering
        # @return [Boolean]
        def open?(wait: 0)
          session.has_selector?("[data-open]", id: content_id, visible: :all, wait: wait)
        rescue Capybara::ElementNotFound
          false
        end

        # Opens the popup (no-op when already open). via: :keyboard focuses
        # the trigger and presses ArrowDown; :mouse presses it.
        #
        # @param via [Symbol] :mouse presses the trigger, :keyboard focuses it and presses the key that opens
        # @return [Combobox] self
        def open(via: :mouse)
          return self if open?

          case via
          when :keyboard
            focus(trigger)
            keys(:down)
          else
            press(trigger)
          end

          session.assert_selector("[data-slot='combobox-content'][data-open][data-side]", id: content_id)
          self
        end

        # Escape-closes the open popup and waits for the closed state.
        #
        # @return [Combobox] self
        def close
          keys(:escape) if open?
          session.assert_selector("[data-closed]", id: content_id, visible: :all)
          self
        end

        # Type into the filter input (opens first when closed). Single mode
        # keeps the input inside the (portaled) popup; multiple keeps it
        # inline in the chips field at home.
        #
        # @param query [String] the text to type into the filter
        # @return [Combobox] self
        def filter(query)
          open
          filter_input.set(query)
          self
        end

        # Commit by exact visible text; single-select waits for the close,
        # multiple leaves the popover up (assert on values/chips instead).
        #
        # @param text [String] the option's exact visible text
        # @param via [Symbol] :mouse presses the trigger, :keyboard focuses it and presses the key that opens
        # @return [Combobox] self
        def select_option(text, via: :mouse)
          self.open(via: via)

          if via == :keyboard
            walk_highlight_to(text)
            keys(:enter)
          else
            press(option(text))
          end

          self
        end

        # Single: the committed value. Multiple: the committed value list.
        #
        # @return [String, Array<String>]
        def value
          native = hidden_part("combobox-native")
          native.multiple? ? native.value : native.value.to_s
        end

        # The visible chip texts (multiple mode).
        #
        # @return [Array<String>]
        def chips
          parts("combobox-chip").map(&:text)
        end

        # Remove a chip by its exact visible text (multiple mode).
        #
        # @param text [String] the chip's exact visible text
        # @return [Combobox] self
        # @raise [Capybara::ElementNotFound] when no chip has that text
        def remove_chip(text)
          press(chip(text).find("button"))
          self
        end

        private

        # Bounded highlight walk over the options the filter shows: a
        # missing/mistyped label, or an option the arrows pass over, raises
        # instead of arrowing forever.
        def walk_highlight_to(text)
          texts = content.all("[data-slot='combobox-item']").map(&:text)
          walk_highlight(texts, texts.index(text), text) { highlighted_text }
        end

        # A chip by its exact text.
        def chip(text)
          root.find("[data-slot='combobox-chip']", text: text, exact_text: true)
        rescue Capybara::Ambiguous
          raise
        rescue Capybara::ElementNotFound
          raise Capybara::ElementNotFound, "no chip #{text.inspect} - chips: #{chips.inspect}"
        end

        # What opens the popup and names its list, at HOME in both modes:
        # the trigger button (single) or the chips frame's inline input
        # (multiple).
        def trigger
          root.first(
            "[data-slot='combobox-trigger'], [data-slot='combobox-chips'] [data-slot='combobox-chip-input']",
            minimum: 1, visible: :all
          )
        end

        # The id of the list the opener controls.
        def list_id
          @list_id ||= trigger["aria-controls"]
        end

        # The popup's id, found through the list.
        def content_id
          @content_id ||= session.find(:id, list_id, visible: :all)
                                 .ancestor("[data-slot='combobox-content']", visible: :all)[:id]
        end

        # The popup node.
        def content
          session.find(:id, content_id, visible: :all)
        end

        # The filter input: inside the popup (single), or the chips' inline input (multiple).
        def filter_input
          content.first("[data-slot='combobox-input']", minimum: 0, visible: :all) || part("combobox-chip-input")
        end

        # An option by its exact text.
        def option(text)
          content.find("[data-slot='combobox-item']", text: text, exact_text: true)
        end

        # The highlighted option's text, or nil.
        def highlighted_text
          content.find("[data-slot='combobox-item'][data-highlighted]", wait: 1).text
        rescue Capybara::ElementNotFound
          nil
        end
      end
    end
  end
end
