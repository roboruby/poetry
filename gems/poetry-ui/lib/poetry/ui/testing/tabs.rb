# frozen_string_literal: true

module Poetry
  module Ui
    module Testing
      # The Tabs interaction contract: the tab list is one Tab stop, the
      # arrow keys move between tabs and activate as they go (a set on
      # manual activation waits for Enter), a press activates, and
      # aria-selected on a tab with its panel shown is the state. A tab is
      # named by its value or by its visible label.
      #
      # @example Opening a tab from the keyboard
      #   settings = poetry_tabs("#settings")
      #   settings.activate("Password", via: :keyboard)
      #   assert_equal "password", settings.active
      #   assert_includes settings.panel_text, "Change your password"
      class Tabs < Tester
        # Every tab's visible label, in order.
        #
        # @return [Array<String>]
        def labels
          triggers.map { |trigger| trigger.text.strip }
        end

        # Every tab's value, in order.
        #
        # @return [Array<String>]
        def values
          triggers.map { |trigger| trigger["data-value"].to_s }
        end

        # The active tab's value.
        #
        # @return [String, nil]
        def active
          triggers.find { |trigger| trigger["aria-selected"] == "true" }&.[]("data-value")
        end

        # Whether a tab is disabled.
        #
        # @param tab [String, Symbol] the tab's value or label
        # @return [Boolean]
        def disabled?(tab)
          !trigger(tab)["data-disabled"].nil?
        end

        # Activates a tab (no-op when it is the active one). via:
        # :keyboard focuses the active tab and arrows along the list to
        # the one asked for, then presses Enter if the set waits for it;
        # :mouse presses the tab.
        #
        # @param tab [String, Symbol] the tab's value or label
        # @param via [Symbol] :mouse or :keyboard
        # @return [Tabs] self
        def activate(tab, via: :mouse)
          target = trigger(tab)
          wanted = target["data-value"].to_s
          return self if active == wanted
          raise Capybara::ExpectationNotMet, "the tab #{tab.to_s.inspect} is disabled" if disabled?(tab)

          via == :keyboard ? arrow_to(wanted) : press(target)
          wait_until("the tab #{tab.to_s.inspect} did not become active (#{active.inspect} is)") { active == wanted }
          self
        end

        # The panel of the active tab.
        #
        # @return [Capybara::Node::Element]
        # @raise [Capybara::ElementNotFound] when the set has no panels (list_only:)
        def panel
          current = triggers.find { |trigger| trigger["aria-selected"] == "true" }
          id = current && current["aria-controls"]
          raise Capybara::ElementNotFound, "the active tab controls no panel (a list-only tab set)" if id.to_s.empty?

          session.find("##{id}")
        end

        # The active panel's visible text.
        #
        # @return [String]
        def panel_text
          panel.text
        end

        private

        # The tab list.
        def list
          part("tabs-list")
        end

        # Every tab, in order: the list's own, so a tab set nested in a
        # panel keeps its tabs to itself.
        def triggers
          list.all("[data-slot='tabs-trigger']")
        end

        # One tab by value, else by its exact label.
        def trigger(tab)
          name = tab.to_s
          all = triggers
          all.find { |candidate| candidate["data-value"] == name } ||
            all.find { |candidate| candidate.text.strip == name } ||
            raise(Capybara::ElementNotFound, "no tab #{name.inspect} - tabs: #{labels.inspect}")
        end

        # Bounded arrow walk from the active tab along the list's axis: at
        # most one pass, so a tab the arrows cannot reach raises.
        def arrow_to(wanted)
          all = triggers
          focus(all.find { |candidate| candidate["tabindex"] == "0" } || all.first)
          key = list["aria-orientation"] == "vertical" ? :down : :right
          all.size.times do
            keys(key)
            next unless focused_value == wanted

            keys(:enter) unless active == wanted
            return
          end
          raise Capybara::ExpectationNotMet, "the arrow keys never reached the tab #{wanted.inspect}"
        end

        # The value of the tab holding focus, or nil.
        def focused_value
          session.evaluate_script("document.activeElement && document.activeElement.getAttribute('data-value')")
        end
      end
    end
  end
end
