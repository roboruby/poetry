# frozen_string_literal: true

module Poetry
  module Ui
    module Testing
      # The Accordion interaction contract: each header is a button, a
      # press on it (or Enter or Space while it holds focus) opens its
      # panel or closes it, a single accordion closes the others as one
      # opens, and aria-expanded on the header is the state. An item is
      # named by its value or by its header's visible label.
      #
      # @example Opening an answer from the keyboard
      #   faq = poetry_accordion("#faq")
      #   faq.expand("returns", via: :keyboard)
      #   assert_equal %w[returns], faq.open
      class Accordion < Tester
        # Every item's value, in order.
        #
        # @return [Array<String>]
        def values
          items.map { |item| item["data-value"].to_s }
        end

        # Every header's visible label, in order.
        #
        # @return [Array<String>]
        def labels
          items.map { |item| trigger_of(item).text.strip }
        end

        # The values of the open items, in order.
        #
        # @return [Array<String>]
        def open
          items.select { |item| trigger_of(item)["aria-expanded"] == "true" }.map { |item| item["data-value"].to_s }
        end

        # Whether an item is open.
        #
        # @param item [String, Symbol] the item's value or header label
        # @return [Boolean]
        def open?(item)
          trigger_of(find_item(item))["aria-expanded"] == "true"
        end

        # Opens an item (no-op when open). via: :keyboard focuses its
        # header and presses Enter; :mouse presses the header.
        #
        # @param item [String, Symbol] the item's value or header label
        # @param via [Symbol] :mouse or :keyboard
        # @return [Accordion] self
        def expand(item, via: :mouse)
          set(item, open: true, via: via)
        end

        # Closes an item (no-op when closed). A single accordion that is
        # not collapsible keeps its open item open, and this raises there.
        #
        # @param item [String, Symbol] the item's value or header label
        # @param via [Symbol] :mouse or :keyboard
        # @return [Accordion] self
        def collapse(item, via: :mouse)
          set(item, open: false, via: via)
        end

        # An item's panel text (empty while the item is closed).
        #
        # @param item [String, Symbol] the item's value or header label
        # @return [String]
        def panel_text(item)
          find_item(item).find("[data-slot='accordion-content']", visible: :all).text
        end

        private

        # Every item, in order.
        def items
          root.all("[data-slot='accordion-item']")
        end

        # One item by value, else by its header's exact label.
        def find_item(item)
          name = item.to_s
          all = items
          all.find { |candidate| candidate["data-value"] == name } ||
            all.find { |candidate| trigger_of(candidate).text.strip == name } ||
            raise(Capybara::ElementNotFound, "no accordion item #{name.inspect} - items: #{labels.inspect}")
        end

        # An item's header button.
        def trigger_of(item)
          item.find("[data-slot='accordion-trigger']")
        end

        # Opens or closes an item and waits for aria-expanded.
        def set(item, open:, via:)
          return self if open?(item) == open

          trigger = trigger_of(find_item(item))
          if via == :keyboard
            focus(trigger)
            keys(:enter)
          else
            press(trigger)
          end
          wait_until(unchanged(item, open)) { open?(item) == open }
          self
        end

        # Why an item may not have changed.
        def unchanged(item, open)
          return "the item #{item.to_s.inspect} did not open (is it disabled?)" if open

          "the item #{item.to_s.inspect} did not close - a single accordion keeps its open item open " \
            "unless it is collapsible"
        end
      end
    end
  end
end
