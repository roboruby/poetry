# frozen_string_literal: true

require "test_helper"
require "capybara"
require "poetry/ui/testing"

module Poetry
  module Ui
    # Which door a tester's press and its keys take into a driver: a real
    # mouse and a real keyboard where the driver has them, the node and the
    # session where it has not. No browser runs here. The page is a
    # stand-in whose items answer a click and an arrow key as a radio
    # group's or a table's boxes do, so what is held is the door, not the
    # component.
    class TestingDriverTest < ActiveSupport::TestCase
      include Poetry::Ui::Testing

      # An item of the stand-in page: a radio, or a row's box.
      class Item
        attr_reader :value, :clicks, :sent
        attr_accessor :checked, :tabindex, :group

        def initialize(value)
          @value = value
          @clicks = []
          @sent = []
          @tabindex = "-1"
        end

        def [](name)
          { "data-value" => value, "value" => value, "aria-checked" => checked.to_s, "aria-selected" => checked.to_s,
            "tabindex" => tabindex }[name]
        end

        def checked? = checked

        # The native input a Poetry checkbox keeps beside its button, which
        # holds the value a table's box submits: here the item answers for it.
        def first(*, **) = self

        def text = value.capitalize

        def click(*keys)
          clicks << keys
          group.press(self) unless group.deaf_to_shift && keys.any?
        end

        def send_keys(*keys)
          sent.concat(keys)
          keys.each { group.arrow }
        end
      end

      # An item of a driver that scrolls a node into view.
      class ScrollingItem < Item
        def scroll_to(node) = group.scrolled << node.value
      end

      # The stand-in root a tester is given: a radio group, where one item
      # is checked at a time, or a table's boxes, each checked by itself.
      class Group
        attr_reader :items, :scrolled, :deaf_to_shift
        attr_accessor :focused

        def initialize(*values, checked: nil, single: true, items: ScrollingItem, deaf_to_shift: false)
          @items = values.map { |value| items.new(value) }
          @single = single
          @deaf_to_shift = deaf_to_shift
          @scrolled = []
          @items.each { |item| item.group = self }
          press(@items.find { |item| item.value == checked }) if checked
        end

        def [](name) = ("radiogroup" if name == "role")

        def all(_selector, **) = items

        def press(pressed)
          return pressed.checked = !pressed.checked unless @single

          items.each { |item| item.checked = item.equal?(pressed) }
        end

        # The next item is chosen, as ArrowDown does in a radio group.
        def arrow = press(items[(items.index(&:checked) + 1) % items.size])

        # What a key does here: any key is the arrow.
        def key(_key) = arrow
      end

      # The stand-in list of tabs: a tester's root and its list in one. An
      # arrow moves focus to the next tab, and activates it too where the
      # list follows focus; Enter activates the tab with focus.
      class TabList < Group
        def initialize(*values, checked:, axis: "horizontal", follows_focus: false)
          super(*values, checked: checked)
          @axis = axis
          @follows_focus = follows_focus
        end

        def [](name) = (@axis if name == "aria-orientation")

        def find(_selector, **) = self

        def key(key)
          return press(focused) if key == :enter

          self.focused = items[(items.index(focused) + 1) % items.size] if key == (@axis == "vertical" ? :down : :right)
          press(focused) if @follows_focus
        end
      end

      # A mouse of a driver's own: a click lands on the item whose middle it names.
      class Mouse
        attr_reader :clicks

        def initialize(group)
          @group = group
          @clicks = []
        end

        def click(**at)
          clicks << at
          @group.press(@group.items[(at.fetch(:x) / 10).to_i])
        end
      end

      # A keyboard of a driver's own.
      class Keyboard
        attr_reader :typed

        def initialize(group)
          @group = group
          @typed = []
        end

        def type(key)
          typed << key
          @group.key(key)
        end
      end

      # A browser that holds a mouse and a keyboard, and one that holds neither.
      Armed = Struct.new(:mouse, :keyboard)
      Bare = Struct.new(:nothing)
      # A driver with a browser to ask.
      Driver = Struct.new(:browser)

      # A session that knows where a node is and which has focus, and takes no keys itself.
      class Session
        attr_reader :driver, :focused

        def initialize(group, driver)
          @group = group
          @driver = driver
          @focused = []
        end

        # A node's middle is ten wide for each item before it; the node with focus is the last given it.
        def evaluate_script(script, node = nil)
          return [(@group.items.index(node) * 10) + 5.0, 3.5] if script.include?("getBoundingClientRect")
          return @group.focused&.value if script.include?("getAttribute('data-value')")

          @focused.last if script == "document.activeElement"
        end

        def execute_script(script, node)
          return unless script == "arguments[0].focus()"

          @focused << node
          @group.focused = node
        end
      end

      # A session that takes keys itself.
      class KeyedSession < Session
        attr_reader :sent

        def send_keys(*keys)
          (@sent ||= []).concat(keys)
          keys.each { @group.arrow }
        end
      end

      # Drivers with no mouse and no keyboard: a browser that has none, and no browser to ask.
      UNARMED = [Driver.new(Bare.new), Driver.new(Armed.new(nil, nil)), Bare.new].freeze

      def group = @group ||= Group.new("a", "b", "c", checked: "a")

      def item(value) = group.items.find { |candidate| candidate.value == value }

      def radio(session) = poetry_radio_group(group, session: session)

      def armed(mouse: nil, keyboard: nil) = Session.new(group, Driver.new(Armed.new(mouse, keyboard)))

      test "a press is the driver's own mouse at the middle of the node, scrolled into view first" do
        mouse = Mouse.new(group)
        tester = radio(armed(mouse: mouse))

        assert_same tester, tester.choose("b")
        assert_equal [{ x: 15.0, y: 3.5 }], mouse.clicks
        assert_equal ["b"], group.scrolled
        assert_empty item("b").clicks
        assert item("b").checked
      end

      test "a node that cannot be scrolled to is pressed where it is" do
        @group = Group.new("a", "b", checked: "a", items: Item)
        mouse = Mouse.new(group)
        radio(armed(mouse: mouse)).choose("b")

        assert_equal [{ x: 15.0, y: 3.5 }], mouse.clicks
      end

      test "a press is a click on the node where the driver has no mouse, or no browser to ask" do
        UNARMED.each do |driver|
          @group = nil
          radio(Session.new(group, driver)).choose("c")

          assert_equal [[]], item("c").clicks, driver.inspect
          assert_empty group.scrolled
        end
      end

      test "a range holds Shift through its second press, on the mouse and on the node" do
        @group = Group.new("1", "2", "3", single: false)
        mouse = Mouse.new(group)
        table = poetry_data_table(group, session: armed(mouse: mouse))

        assert_same table, table.select_range(1, 3)
        assert_equal [{ x: 5.0, y: 3.5 }, { x: 25.0, y: 3.5, modifiers: 8 }], mouse.clicks
        @group = Group.new("1", "2", "3", single: false)
        poetry_data_table(group, session: Session.new(group, Bare.new)).select_range(1, 3)

        assert_equal [[[]], [], [[:shift]]], group.items.map(&:clicks)
      end

      test "a range starts from a row that is not selected, and one that does not take says which rows" do
        @group = Group.new("1", "2", "3", checked: "1", single: false)
        poetry_data_table(group, session: Session.new(group, Bare.new)).select_range(1, 3)

        assert_equal [[[], []], [], [[:shift]]], group.items.map(&:clicks)
        assert_equal [true, true], [item("1").checked, item("3").checked]
        @group = Group.new("1", "2", "3", single: false, deaf_to_shift: true)
        error = Capybara.using_wait_time(0.1) do
          assert_raises(Capybara::ExpectationNotMet) do
            poetry_data_table(group, session: Session.new(group, Bare.new)).select_range(1, 3)
          end
        end

        assert_equal "the rows from 1 to 3 were not all selected", error.message
      end

      # --- a tree that selects ---

      # A row of the stand-in tree: it shows, and answers for its own box.
      class Row < ScrollingItem
        def visible? = true
      end

      # The stand-in tree: each row selected by itself, and Space selects
      # the row with focus. A stuck row takes no press.
      class Rows < Group
        def initialize(*values, stuck: nil, **)
          @stuck = stuck
          super(*values, single: false, items: Row, **)
        end

        def press(pressed) = (super unless pressed.value == @stuck)

        def key(key) = (press(focused) if key == :space)
      end

      test "a tree's range holds Shift through its second press, on the mouse and on the node" do
        @group = Rows.new("1", "2", "3")
        mouse = Mouse.new(group)
        tree = poetry_tree(group, session: armed(mouse: mouse))

        assert_same tree, tree.select_range(1, "3")
        assert_equal [{ x: 5.0, y: 3.5 }, { x: 25.0, y: 3.5, modifiers: 8 }], mouse.clicks
        assert_equal %w[1 3], tree.selected
        @group = Rows.new("1", "2", "3")
        poetry_tree(group, session: Session.new(group, Bare.new)).select_range(1, 3)

        assert_equal [[[]], [], [[:shift]]], group.items.map(&:clicks)
      end

      test "a tree's range starts from a row that is not selected, and one that does not take says which rows" do
        @group = Rows.new("1", "2", "3", checked: "1")
        poetry_tree(group, session: Session.new(group, Bare.new)).select_range(1, 3)

        assert_equal [[[], []], [], [[:shift]]], group.items.map(&:clicks)
        assert_equal [true, true], [item("1").checked, item("3").checked]
        @group = Rows.new("1", "2", "3", deaf_to_shift: true)
        error = Capybara.using_wait_time(0.1) do
          assert_raises(Capybara::ExpectationNotMet) do
            poetry_tree(group, session: Session.new(group, Bare.new)).select_range(1, 3)
          end
        end

        assert_equal 'the rows from "1" to "3" were not all selected', error.message
        assert_equal [true, nil], [item("1").checked, item("3").checked]
      end

      test "a tree's range that took its last row and not its first is not taken for one that held" do
        @group = Rows.new("1", "2", "3", stuck: "1")
        error = Capybara.using_wait_time(0.1) do
          assert_raises(Capybara::ExpectationNotMet) do
            poetry_tree(group, session: Session.new(group, Bare.new)).select_range("1", "3")
          end
        end

        assert_equal 'the rows from "1" to "3" were not all selected', error.message
        assert_equal [nil, true], [item("1").checked, item("3").checked]
      end

      test "a tree selects by keyboard with Space on the row it gave focus, and by mouse with a press on its box" do
        @group = Rows.new("1", "2", "3", checked: "2")
        keyboard = Keyboard.new(group)
        session = armed(keyboard: keyboard)
        tree = poetry_tree(group, session: session)

        assert_same tree, tree.select("3", "2", via: :keyboard).deselect("2", via: :keyboard)
        assert_equal [%i[space space], %w[3 2], %w[3]], [keyboard.typed, session.focused.map(&:value), tree.selected]
        assert_empty group.items.flat_map(&:clicks)

        tree.deselect("3").select("1")

        assert_equal [[[]], [], [[]]], group.items.map(&:clicks)
        assert_equal %w[1], tree.selected
      end

      # --- a select's option, by keyboard and by pointer ---

      # The stand-in select, open: a tester's root, its trigger, its native
      # select and its list in one. An arrow moves focus one option down or
      # up, and Enter does to the option with focus what a press on an
      # option does: it chooses it, or in a select of several toggles it.
      class Listbox < Group
        def initialize(*values, several: false, **)
          @several = several
          super(*values, single: !several, **)
          self.focused = items.first
        end

        def [](name) = ("list" if name == "aria-controls")

        def multiple? = @several

        # Every part but an option is the stand-in itself. An option is
        # found by its whole text, and the one with focus by :focus.
        def find(selector, text: nil, **)
          return self unless selector.include?("select-item")

          found = selector.end_with?(":focus") ? focused : items.find { |item| item.text == text }
          found || raise(Capybara::ElementNotFound, "no #{selector} #{text}")
        end

        def key(key)
          return press(focused) if key == :enter

          self.focused = items[items.index(focused) + { down: 1, up: -1 }.fetch(key)]
        end
      end

      # A session over the open stand-in select: the list is open and every
      # wait holds, since each move lands at once, and the list is found by its id.
      class ListSession < Session
        # rubocop:disable-next Naming/PredicatePrefix -- the name a tester asks a session under
        def has_selector?(*, **) = true

        def assert_selector(*, **) = nil

        def find(*, **) = @group
      end

      # The select's tester on a session whose driver holds both a mouse and a keyboard.
      def picking(list)
        @group = list
        mouse = Mouse.new(list)
        keyboard = Keyboard.new(list)
        [poetry_select(list, session: ListSession.new(list, Driver.new(Armed.new(mouse, keyboard)))), mouse, keyboard]
      end

      test "a select's pick by keyboard walks the highlight to the option and types Enter, and presses nothing" do
        select, mouse, keyboard = picking(Listbox.new("a", "b", "c", checked: "a", several: true))

        assert_same select, select.select_option("C", via: :keyboard)
        assert_equal [%i[down down enter], [true, nil, true]], [keyboard.typed, group.items.map(&:checked)]
        assert_same select, select.deselect_option("A", via: :keyboard)
        assert_equal [%i[down down enter up up enter], [false, nil, true]], [keyboard.typed, group.items.map(&:checked)]

        one, one_mouse, one_keyboard = picking(Listbox.new("a", "b", "c", checked: "a"))

        assert_same one, one.select_option("B", via: :keyboard)
        assert_equal [%i[down enter], [false, true, false]], [one_keyboard.typed, group.items.map(&:checked)]
        assert_empty mouse.clicks + one_mouse.clicks
      end

      test "a select's pick by pointer presses the option where it is, and types no key" do
        select, mouse, keyboard = picking(Listbox.new("a", "b", "c", checked: "a", several: true))

        assert_same select, select.select_option("C")
        assert_same select, select.deselect_option("A")
        assert_equal [{ x: 25.0, y: 3.5 }, { x: 5.0, y: 3.5 }], mouse.clicks
        assert_equal [false, nil, true], group.items.map(&:checked)

        one, one_mouse, one_keyboard = picking(Listbox.new("a", "b", "c", checked: "a"))

        assert_same one, one.select_option("B")
        assert_equal [[{ x: 15.0, y: 3.5 }], [false, true, false]], [one_mouse.clicks, group.items.map(&:checked)]
        assert_empty keyboard.typed + one_keyboard.typed
      end

      # --- tabs, by keyboard ---

      def tabs(list, keyboard) = poetry_tabs(list, session: Session.new(list, Driver.new(Armed.new(nil, keyboard))))

      test "tabs walk to a tab with the arrow of the list's axis, and press Enter where the arrow does not activate" do
        row = TabList.new("a", "b", "c", checked: "a")
        column = TabList.new("a", "b", "c", checked: "a", axis: "vertical", follows_focus: true)
        keys = [row, column].map do |list|
          keyboard = Keyboard.new(list)
          tester = tabs(list, keyboard)

          assert_same tester, tester.activate("C", via: :keyboard)
          keyboard.typed
        end

        active = [row, column].map { |list| list.items.find(&:checked).value }

        assert_equal [%i[right right enter], %i[down down]], keys
        assert_equal %w[c c], active
      end

      test "tabs give focus to the tab that holds the tab stop, or to the first with none" do
        focused = [nil, "b"].map do |stop|
          list = TabList.new("a", "b", "c", checked: "a")
          list.items.find { |tab| tab.value == stop }&.tabindex = "0"
          session = Session.new(list, Driver.new(Armed.new(nil, Keyboard.new(list))))
          poetry_tabs(list, session: session).activate("c", via: :keyboard)
          session.focused.map(&:value)
        end

        assert_equal [%w[a], %w[b]], focused
      end

      test "a tab the arrows never reach is said after one press for each tab" do
        list = TabList.new("a", "b", "c", checked: "a")
        keyboard = Keyboard.new(Group.new("x", checked: "x"))
        error = assert_raises(Capybara::ExpectationNotMet) { tabs(list, keyboard).activate("c", via: :keyboard) }

        assert_equal 'the arrow keys never reached the tab "c"', error.message
        assert_equal %i[right right right], keyboard.typed
      end

      # --- a radio group, by keyboard ---

      test "keys go to the driver's own keyboard one at a time, after the item that holds the tab stop takes focus" do
        keyboard = Keyboard.new(group)
        item("b").tabindex = "0"
        session = armed(keyboard: keyboard)
        radio(session).choose("c", via: :keyboard)

        assert_equal %i[down down], keyboard.typed
        assert_equal [item("b")], session.focused
        assert_empty item("c").clicks
      end

      test "keys go to the session where the driver has no keyboard, and the first item takes focus with no tab stop" do
        UNARMED.each do |driver|
          @group = nil
          session = KeyedSession.new(group, driver)
          radio(session).choose("b", via: :keyboard)

          assert_equal [:down], session.sent, driver.inspect
          assert_equal [item("a")], session.focused
        end
      end

      test "keys go to the element with focus where neither the driver nor the session takes them" do
        radio(Session.new(group, Driver.new(Bare.new))).choose("c", via: :keyboard)

        assert_equal %i[down down], item("a").sent
      end

      test "a choice the arrow never reaches is said after one press for each item" do
        keyboard = Keyboard.new(Group.new("x", checked: "x"))
        error = assert_raises(Capybara::ExpectationNotMet) { radio(armed(keyboard: keyboard)).choose("c", via: :keyboard) }

        assert_equal 'ArrowDown never reached "c" - values: ["a", "b", "c"]', error.message
        assert_equal %i[down down down], keyboard.typed
      end
    end
  end
end
