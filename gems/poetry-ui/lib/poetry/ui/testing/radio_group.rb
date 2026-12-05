# frozen_string_literal: true

module Poetry
  module Ui
    module Testing
      # The RadioGroup interaction contract: the group is one Tab stop,
      # the arrow keys move focus and the choice with it (selection
      # follows focus), a press chooses the pressed item, and aria-checked
      # on each item is the state. One native radio per item carries the
      # form value. The root you hand this tester is the group itself, or
      # any element holding one (a Field, a fieldset).
      #
      # @example Choosing a density from the keyboard
      #   density = poetry_radio_group("#settings_density")
      #   density.choose("compact", via: :keyboard)
      #   assert_equal "compact", density.value
      class RadioGroup < Tester
        # Every item's value, in order.
        #
        # @return [Array<String>]
        def values
          items.map { |item| item["data-value"].to_s }
        end

        # The chosen item's value.
        #
        # @return [String, nil] nil while nothing is chosen
        def value
          items.find { |item| item["aria-checked"] == "true" }&.[]("data-value")
        end

        # Whether an item is disabled (its own switch, or the group's).
        #
        # @param value [String, Symbol] which item, by the value it submits
        # @return [Boolean]
        def disabled?(value)
          !item(value)["data-disabled"].nil?
        end

        # Chooses an item by its value (no-op when it is the choice
        # already). via: :keyboard focuses the group's Tab stop and arrows
        # to the item, which chooses each item it passes, as it does for a
        # person; :mouse presses the item.
        #
        # @param value [String, Symbol] which item to choose, by the value it submits
        # @param via [Symbol] :mouse or :keyboard
        # @return [RadioGroup] self
        def choose(value, via: :mouse)
          wanted = value.to_s
          target = item(wanted)
          return self if self.value == wanted
          raise Capybara::ExpectationNotMet, "#{wanted.inspect} is disabled and cannot be chosen" if disabled?(wanted)

          via == :keyboard ? arrow_to(wanted) : press(target)
          wait_until("the group did not choose #{wanted.inspect} (it holds #{self.value.inspect})") do
            self.value == wanted
          end
          self
        end

        # What the form submits for the group right now: the checked
        # native radio's value, nil when nothing is chosen or the choice
        # is disabled.
        #
        # @return [String, nil]
        def submitted
          input = group.all("input[type='radio']", visible: :all).find(&:checked?)
          input["value"] if input && !input.disabled?
        end

        private

        # The group: the root when it is one, else the first under it.
        def group
          node = root
          return node if node["role"] == "radiogroup"

          node.find("[role='radiogroup']", match: :first)
        rescue Capybara::ElementNotFound
          raise Capybara::ElementNotFound,
                "no [role=radiogroup] under #{describe_root} - is this the right component root?"
        end

        # Every item, in order.
        def items
          group.all("[data-slot='radio-group-item']")
        end

        # One item by its value; the error lists the values there are.
        def item(value)
          items.find { |candidate| candidate["data-value"] == value.to_s } ||
            raise(Capybara::ElementNotFound, "no radio with value #{value.to_s.inspect} - values: #{values.inspect}")
        end

        # Bounded arrow walk from the group's Tab stop: at most one pass,
        # so a value the arrows cannot reach raises.
        def arrow_to(wanted)
          list = items
          focus(list.find { |candidate| candidate["tabindex"] == "0" } || list.first)
          list.size.times do
            keys(:down)
            return if value == wanted
          end
          raise Capybara::ExpectationNotMet, "ArrowDown never reached #{wanted.inspect} - values: #{values.inspect}"
        end
      end
    end
  end
end
