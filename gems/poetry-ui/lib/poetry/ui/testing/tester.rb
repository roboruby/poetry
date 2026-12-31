# frozen_string_literal: true

module Poetry
  module Ui
    module Testing
      # The tester base: root resolution, part lookup by data-slot (the
      # contract surface - never CSS classes), and Capybara-native waiting.
      # Subclasses encode one component's real interaction sequences.
      class Tester
        # The session driving the browser.
        # @return [Capybara::Session] the session driving the browser
        attr_reader :session

        # A tester over one component root.
        #
        # @param root [String, Capybara::Node::Element] the component's root: a CSS locator or the node itself
        # @param session [Capybara::Session] the session driving the browser
        def initialize(root, session:)
          @session = session
          @root_locator = root
        end

        # The component root node. A CSS locator is found again on every
        # access, so a re-render never leaves the tester holding a stale
        # element. A node given in its place is kept: Capybara finds it
        # again when a lookup under it fails, and not before.
        #
        # @return [Capybara::Node::Element]
        def root
          case @root_locator
          when String then session.find(@root_locator)
          else @root_locator
          end
        end

        # Shift in the DevTools protocol's modifier bitfield.
        SHIFT = 8
        # Seconds a key has to start loading a page, as a press has in Ferrum.
        PAGE_STARTS_WITHIN = 0.1
        private_constant :SHIFT, :PAGE_STARTS_WITHIN

        private

        # A part under the root, by its data-slot name. The error names
        # the missing slot so a wrong root reads as "not a poetry_select",
        # not as an opaque Capybara timeout.
        def part(slot, **)
          root.find(slot_selector(slot), **)
        rescue Capybara::ElementNotFound
          raise Capybara::ElementNotFound,
                "no [data-slot=#{slot}] under #{describe_root} - is this the right component root?"
        end

        # Whether the root has a part.
        def part?(slot, **)
          root.has_selector?(slot_selector(slot), **)
        end

        # Every matching part under the root.
        def parts(slot, **)
          root.all(slot_selector(slot), **)
        end

        # Overlay content PORTALS to body while open (portal-on-open,
        # docs/portal-on-open.md) - root-scoped lookups only hold for
        # closed content and non-overlay parts. Component testers resolve
        # open content document-wide through the trigger's aria-controls
        # id (the production controllers' own rule); visibility flips via
        # hidden/data-open, so look through visibility for closed content.
        def hidden_part(slot)
          root.find(slot_selector(slot), visible: :all)
        end

        # The selector for a data-slot.
        def slot_selector(slot)
          "[data-slot='#{slot}']"
        end

        # The root as text for messages.
        def describe_root
          @root_locator.is_a?(String) ? @root_locator.inspect : "the given node"
        end

        # Real keyboard focus WITHOUT a press (the Tab-arrival reality the
        # keyboard path simulates) - a click would run the pointer seams.
        def focus(node)
          session.execute_script("arguments[0].focus()", node)
        end

        # Brings a node to the top of the window, at once: the raw mouse is
        # given a place in the window, and one read while a page still
        # scrolls smoothly is passed by. The scroll's own answer, a promise
        # in Chrome, is left unread, so no version of the driver waits on it.
        def bring_into_view(node)
          session.execute_script(<<~JS.strip, node)
            arguments[0].scrollIntoView({ block: "start", inline: "nearest", behavior: "instant" })
          JS
        end

        # A real pointer press. Under Cuprite the raw mouse is driven at
        # the element's LIVE center (Cuprite's cached quads can disagree
        # with the settled layout and hit-test the wrong point) - still a
        # genuine CDP pointerdown/up/click sequence, never a synthetic
        # dispatch. Other drivers take Capybara's own click. shift: holds
        # Shift through the press.
        def press(node, shift: false)
          mouse = session.driver.respond_to?(:browser) && session.driver.browser.respond_to?(:mouse) &&
                  session.driver.browser.mouse

          if mouse
            bring_into_view(node)
            x, y = session.evaluate_script(<<~JS, node)
              (() => { const r = arguments[0].getBoundingClientRect();
                       return [r.x + r.width / 2, r.y + r.height / 2]; })()
            JS
            mouse.click(x: x, y: y, **(shift ? { modifiers: SHIFT } : {}))
          elsif shift
            node.click(:shift)
          else
            node.click
          end
        end

        # Walks a list's highlight to one of its options with the arrow
        # keys: down from where it stands, and up when the option stands
        # before it (an open list starts on the chosen option, and does not
        # wrap). At most one press for each option and one more: an option
        # the arrows pass over is not arrowed to forever.
        #
        # @param texts [Array<String>] the options' texts, in order
        # @param wanted [Integer, nil] the place of the option wanted
        # @param text [String] the option as it was asked for
        # @yieldreturn [String, nil] the text of the option highlighted now
        # @raise [Capybara::ElementNotFound] when the list has no such option, or the arrows never reach it
        def walk_highlight(texts, wanted, text)
          presses = wanted ? texts.size + 1 : 0
          presses.times do
            at = texts.index(yield)
            return if at == wanted

            keys(at && at > wanted ? :up : :down)
          end

          raise Capybara::ElementNotFound,
                "no option #{text.inspect} reached by the arrow keys - options: #{texts.inspect}"
        end

        # Keys go to whatever HAS focus (the keyboard reality). Under
        # Cuprite the raw Ferrum keyboard types - pure key events with
        # Ferrum's own simple names (:down, :enter, :escape); a Capybara
        # NODE#send_keys would click-to-focus first, which runs the
        # pointer seams the keyboard path exists to avoid.
        def keys(*sequence)
          keyboard = session.driver.respond_to?(:browser) &&
                     session.driver.browser.respond_to?(:keyboard) &&
                     session.driver.browser.keyboard

          if keyboard
            sequence.each { |key| keyboard.type(key) }
          elsif session.respond_to?(:send_keys)
            session.send_keys(*sequence)
          else
            active_element.send_keys(*sequence)
          end
        end

        # Runs the block and, where it starts to load a page, waits for that
        # page to have loaded. A driver does so by itself after a press, up to
        # its own limit for a page; after a key it answers at once, and a key
        # that submits a form then had only Capybara's wait for the whole of
        # the next page. Where nothing loads (a form Turbo takes), or the driver
        # cannot say, the caller's own wait does the rest. Ferrum 1.0 names
        # its wait await_navigation, and earlier versions wait_for_navigation.
        def through_a_page_load(&)
          page = session.driver.respond_to?(:browser) && session.driver.browser.respond_to?(:page) &&
                 session.driver.browser.page
          if page.respond_to?(:await_navigation)
            page.await_navigation(watch: PAGE_STARTS_WITHIN, &)
          elsif page.respond_to?(:wait_for_navigation)
            page.wait_for_navigation(PAGE_STARTS_WITHIN, &)
          else
            yield
          end
        end

        # The focused element.
        def active_element
          session.evaluate_script("document.activeElement")
        end

        # Waits for the block to be truthy, failing with the message.
        def wait_until(message)
          Timeout.timeout(Capybara.default_max_wait_time) do
            sleep 0.05 until yield
          end
        rescue Timeout::Error
          raise Capybara::ExpectationNotMet, message
        end
      end
    end
  end
end
