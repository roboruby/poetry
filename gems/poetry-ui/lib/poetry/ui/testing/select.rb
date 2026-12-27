# frozen_string_literal: true

module Poetry
  module Ui
    module Testing
      # The Select interaction contract, executable: open lands focus on
      # the SELECTED option (unlike the menu family, which moves
      # data-highlighted), committing syncs the native <select> and closes
      # with focus back on the trigger, and the closed trigger typeaheads
      # without opening (native parity). Asserts ride
      # data-open/aria-expanded/the native
      # value - the public attribute contract, not markup internals.
      #
      # A select that takes several values (multiple: true) stays open when
      # an option is pressed: select_option adds an option to its list and
      # deselect_option takes one out, each leaving alone an option that is
      # already as asked, and value answers the list.
      #
      # CONTENT RESOLVES THROUGH THE ID PAIR, document-wide: portal-on-open
      # moves the open listbox to body (docs/portal-on-open.md), so root
      # scoping stops holding for content and its items - the trigger's
      # aria-controls id is the production controllers' own resolution
      # rule, and id-anchored selectors keep Capybara's waiting semantics.
      #
      # @example Committing an option through the real keyboard path
      #   select = poetry_select("#plan")
      #   select.select_option("Pro", via: :keyboard)
      #   assert_equal "pro", select.value
      #
      # @example Several values
      #   pets = poetry_select("#pets")
      #   pets.select_option("Cat").select_option("Dog").deselect_option("Cat")
      #   assert_equal %w[dog], pets.value
      class Select < Tester
        # Whether the listbox is currently open.
        #
        # @param wait [Numeric] seconds to wait for the state before answering
        # @return [Boolean]
        def open?(wait: 0)
          session.has_selector?("[data-open]", id: content_id, visible: :all, wait: wait)
        rescue Capybara::ElementNotFound
          false
        end

        # Opens the listbox (no-op when already open). via: :keyboard
        # focuses the trigger and presses ArrowDown; :mouse presses it.
        #
        # @param via [Symbol] :mouse presses the trigger, :keyboard focuses it and presses the key that opens
        # @return [Select] self
        def open(via: :mouse)
          return self if open?

          case via
          when :keyboard
            focus(trigger)
            keys(:down)
          else
            press(trigger)
          end

          session.assert_selector("[data-slot='select-content'][data-open][data-side]", id: content_id)
          self
        end

        # Escape-closes the open listbox and waits for the closed state.
        #
        # @return [Select] self
        def close
          keys(:escape) if open?
          session.assert_selector("[data-closed]", id: content_id, visible: :all)
          self
        end

        # Opens first when closed; exact visible-text match; waits for the
        # commit to land on the native select before returning. A select
        # that takes several values stays open: the option joins its list,
        # and one already in it is left alone.
        #
        # @param text [String] the option's exact visible text
        # @param via [Symbol] :mouse presses the trigger, :keyboard focuses it and presses the key that opens
        # @return [Select] self
        def select_option(text, via: :mouse)
          self.open(via: via)
          return settle(text, via, true) if multiple?

          pick(text, via)
          session.assert_selector("[data-closed]", id: content_id, visible: :all)
          self
        end

        # Takes an option out of the list of a select that takes several
        # values, opening it first when closed; an option that is not in
        # the list is left alone. The select stays open.
        #
        # @param text [String] the option's exact visible text
        # @param via [Symbol] :mouse presses the trigger, :keyboard focuses it and presses the key that opens
        # @return [Select] self
        # @raise [Capybara::ExpectationNotMet] on a select that takes one value, which lets none go
        def deselect_option(text, via: :mouse)
          unless multiple?
            raise Capybara::ExpectationNotMet,
                  "the select takes one value and lets none go - select another option in its place"
          end

          self.open(via: via)
          settle(text, via, false)
        end

        # Whether the select takes several values.
        #
        # @return [Boolean]
        def multiple?
          hidden_part("select-native").multiple?
        end

        # The submitted value - the native <select> is the serialization
        # truth, so this is what the server would receive. A select that
        # takes several values answers their list, in its options' order.
        #
        # @return [String, Array<String>]
        def value
          hidden_part("select-native").value
        end

        # The trigger's visible value text.
        #
        # @return [String]
        def text
          part("select-value").text
        end

        # The visible option texts (opens the listbox first when closed).
        #
        # @return [Array<String>]
        def options
          open
          content.all("[data-slot='select-item']").map(&:text)
        end

        private

        # Activates an option of the open list: by a press, or by walking
        # the highlight to it and pressing Enter.
        def pick(text, via)
          if via == :keyboard
            walk_highlight_to(text)
            keys(:enter)
          else
            press(option(text))
          end
        end

        # Brings an option of a select that takes several to chosen or
        # not: a press toggles it, so one already as asked is left alone.
        def settle(text, via, chosen)
          pick(text, via) unless chosen?(text) == chosen
          self
        end

        # Whether an option of the open list says it is chosen.
        def chosen?(text)
          option(text)["aria-selected"] == "true"
        end

        # Bounded highlight walk: a missing/mistyped label, or an option the
        # arrows pass over, raises instead of arrowing forever.
        def walk_highlight_to(text)
          texts = content.all("[data-slot='select-item']").map(&:text)
          walk_highlight(texts, texts.index(text), text) { highlighted_text }
        end

        # The trigger button.
        def trigger
          part("select-trigger")
        end

        # The trigger's aria-controls names the listbox wherever it sits.
        def content_id
          @content_id ||= trigger["aria-controls"]
        end

        # The listbox node.
        def content
          session.find(:id, content_id, visible: :all)
        end

        # An option by its exact text.
        def option(text)
          content.find("[data-slot='select-item']", text: text, exact_text: true)
        end

        # Select's active option is REAL FOCUS (the menu family marks
        # data-highlighted instead).
        def highlighted_text
          content.find("[data-slot='select-item']:focus", wait: 1).text
        rescue Capybara::ElementNotFound
          nil
        end
      end
    end
  end
end
