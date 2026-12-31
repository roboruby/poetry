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

      # The stand-in root a tester is given: a radio group, where one item
      # is checked at a time, or a table's boxes, each checked by itself.
      class Group
        attr_reader :items, :scrolled, :deaf_to_shift
        attr_accessor :focused

        def initialize(*values, checked: nil, single: true, items: Item, deaf_to_shift: false)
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

        # Only a scroll done at once is done by the time the node's place is asked.
        def execute_script(script, node)
          return @group.scrolled << node.value if script.include?('behavior: "instant"')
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

      # A table's filter, the field and the root in one: Enter asks for the
      # page its form loads, which arrives when the page here says.
      class Filter < Group
        attr_reader :address

        def initialize(arrives:)
          super()
          @arrives = arrives
          @address = "/invoices"
        end

        def [](name) = ("q" if name == "name")

        def find(_selector, **) = self

        def set(text) = @text = text

        def key(_key)
          @asked = "/invoices?q=#{@text}"
          arrive if @arrives == :at_once
        end

        def arrow = key(:enter)

        def arrive = @address = @asked || address
      end

      # A session on a filter's page.
      class FilterSession < KeyedSession
        def current_url = @group.address
      end

      # A browser whose page can be waited for as it loads, and its keyboard.
      Paged = Struct.new(:keyboard, :page)
      # A driver's page that waits for what its block starts to load, as
      # Ferrum names that wait from 1.0 and as it did before.
      LoadingPage = Struct.new(:loading, :watched) do
        def await_navigation(watch:)
          yield
          self.watched = watch
          loading.arrive
        end
      end
      EarlierLoadingPage = Struct.new(:loading, :watched) do
        def wait_for_navigation(watch)
          yield
          self.watched = watch
          loading.arrive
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

      test "a node given as the table is found again on each use, and parsed HTML is read as it is" do
        given = Struct.new(:reload).new("the node on the page that arrived")
        parsed = Capybara.string("<table></table>")

        assert_equal "the node on the page that arrived", poetry_data_table(given, session: nil).root
        assert_same parsed, poetry_data_table(parsed, session: nil).root
      end

      test "a filter waits for the page it loads where the driver can say one is loading" do
        [LoadingPage, EarlierLoadingPage].each do |loading|
          filter = Filter.new(arrives: :when_waited_for)
          keyboard = Keyboard.new(filter)
          page = loading.new(filter)
          table = poetry_data_table(filter, session: FilterSession.new(filter, Driver.new(Paged.new(keyboard, page))))

          assert_same table, Capybara.using_wait_time(0.1) { table.filter("acme") }
          assert_equal [:enter], keyboard.typed
          assert_equal "/invoices?q=acme", filter.address
          assert_in_delta 0.1, page.watched
        end
      end

      test "a filter presses Enter all the same where the driver cannot, and says when no page comes" do
        [Driver.new(Paged.new(nil, Bare.new)), *UNARMED].each do |driver|
          filter = Filter.new(arrives: :at_once)
          poetry_data_table(filter, session: FilterSession.new(filter, driver)).filter("acme")

          assert_equal "/invoices?q=acme", filter.address, driver.inspect
        end
        deaf = Filter.new(arrives: :never)
        error = Capybara.using_wait_time(0.1) do
          assert_raises(Capybara::ExpectationNotMet) do
            poetry_data_table(deaf, session: FilterSession.new(deaf, Bare.new)).filter("acme")
          end
        end

        assert_equal 'the address never carried q="acme" after filtering', error.message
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
      class Row < Item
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

        # With no option in focus yet, an arrow lands on the first.
        def key(key)
          return press(focused) if key == :enter

          at = items.index(focused)
          self.focused = at ? items[at + { down: 1, up: -1 }.fetch(key)] : items.first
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

      test "a select's pick by keyboard of an option its list does not hold types no key and says so" do
        select, _mouse, keyboard = picking(Listbox.new("a", "b", "c", checked: "a"))

        error = assert_raises(Capybara::ElementNotFound) { select.select_option("Z", via: :keyboard) }

        assert_equal 'no option "Z" reached by the arrow keys - options: ["A", "B", "C"]', error.message
        assert_empty keyboard.typed
      end

      test "a select's pick by keyboard goes down from a list with no option highlighted yet" do
        list = Listbox.new("a", "b", "c")
        list.focused = nil
        select, _mouse, keyboard = picking(list)

        assert_same select, select.select_option("B", via: :keyboard)
        assert_equal [%i[down down enter], [false, true, false]], [keyboard.typed, group.items.map(&:checked)]
      end

      # --- a menu's item, by name ---

      # An item of the stand-in menu: its text is every line it shows.
      class MenuItem < Item
        def text = value
      end

      # The stand-in menu, open: its root, its trigger and its list in one.
      # An item it is told of comes once the menu is asked whether it has one.
      class MenuList < Listbox
        def initialize(*lines, late: nil)
          super(*lines, items: MenuItem)
          @late = late
        end

        def find(selector, **) = selector.end_with?(":focus") ? focused : self

        # rubocop:disable-next Naming/PredicatePrefix -- the name a tester asks a node under
        def has_selector?(_selector, text:)
          @late&.then { |line| items << MenuItem.new(line).tap { |item| item.group = self } }
          @late = nil
          items.any? { |item| item.text.include?(text) }
        end
      end

      # The place of the item a menu of these takes by that name, by pointer and by keyboard.
      def taken(name, *lines)
        %i[mouse keyboard].map do |via|
          @group = MenuList.new(*lines)
          armed = Driver.new(Armed.new(Mouse.new(group), Keyboard.new(group)))
          poetry_dropdown_menu(group, session: ListSession.new(group, armed)).choose(name, via: via)
          group.items.index(&:checked)
        end
      end

      test "a menu's choice is the item whose label is the name, not one before it that holds the name" do
        assert_equal [2, 2], taken("Archive", "Rename\nArchive it", "Unarchive", "Archive", "Archive all")
        assert_equal [1, 1], taken("Archive", "Unarchive", "Archive\n⌘A")
        assert_equal [1, 1], taken("Inbox", "Inbox archive\n2", " Inbox \n12")
        assert_equal [1, 1], taken("Archive\n⌘A", "Not Archive\n⌘A", "Archive\n⌘A"),
                     "an item's whole text is a name too"
        assert_equal [0, 0], taken("Archive", "Archive\n⌘A", "Archive\n⌘B"), "two of one label: the first"
        assert_equal [1, 1], taken("Archive", "", "Archive"), "an item with no text has no label"
      end

      test "a menu's choice by part of an item's text is taken where one item holds it, and refused where several do" do
        assert_equal [1, 1], taken("Diaz", "Ben", "AD\nAna Diaz")

        several = ["Archive", "Archive all"]
        { "Arch" => "is part of several menu items and the label of none", "Print" => "is no menu item" }
          .each do |name, why|
            error = assert_raises(Capybara::ElementNotFound) { taken(name, *several) }

            assert_equal "#{name.inspect} #{why} - items: #{several.inspect}", error.message
            assert_empty group.items.select(&:checked)
          end
      end

      test "a menu's choice by pointer waits for an item that comes late" do
        @group = MenuList.new("Rename", late: "Archive")
        armed = Driver.new(Armed.new(Mouse.new(group), nil))
        menu = poetry_dropdown_menu(group, session: ListSession.new(group, armed))

        assert_same menu, menu.choose("Archive")
        assert_equal %w[Archive], group.items.select(&:checked).map(&:value)
      end

      # --- a composer's menu ---

      # The stand-in composer, its field and its open menu in one: it keeps
      # what is typed, and an option is found by its whole name.
      class Suggestions < Group
        attr_reader :typed

        def find(selector, **asked)
          return self unless selector == :element

          items.find { |item| item.value == asked[:"data-label"] } ||
            raise(Capybara::ElementNotFound, "no option #{asked.inspect}")
        end

        def send_keys(*keys) = (@typed ||= []).concat(keys)

        def assert_no_selector(*, **) = nil
      end

      test "a composer's choice is the option with that name, whatever the name holds" do
        ["Siobhán O'Brien", 'Ana "Bee" Diaz', "plan [v2].md"].each do |name|
          @group = Suggestions.new("Ana", name, "Ben")
          mouse = Mouse.new(group)
          composer = poetry_composer(group, session: armed(mouse: mouse))

          assert_same composer, composer.choose("@", name, via: :mouse)
          assert_equal [["@"], [name]], [group.typed, group.items.select(&:checked).map(&:value)]
        end
      end

      # --- a tree whose rows a person moves ---

      # A move button of the stand-in tree: on or off, somewhere on screen,
      # and it tells its tree when it is clicked.
      class MoveButton
        attr_reader :name, :middle, :clicks

        def initialize(tree, name, off:, middle:)
          @tree = tree
          @name = name
          @off = off
          @middle = middle
          @clicks = []
        end

        def [](attribute) = (name if attribute == "data-move")

        def disabled? = @off

        def click(*keys)
          clicks << keys
          @tree.moved(name)
        end
      end

      # A row's grip: where it starts, and its middle.
      Grip = Struct.new(:row, :left, :middle) do
        def name = row.value
      end

      # A row's label.
      Label = Struct.new(:words) do
        def text(*) = " #{words} "
      end

      # A row of the stand-in tree: its value and its label, its move
      # buttons, its grip, its own box, and where the rows under it end.
      class MovableRow
        attr_reader :tree, :value, :buttons, :grip, :top, :bottom, :block_bottom

        def initialize(tree, value, level:, top:, block_bottom: top + 30, off: [], bare: false)
          @tree = tree
          @value = value
          @top = top
          @bottom = top + 30
          @block_bottom = block_bottom
          start = 8 + ((level - 1) * 20)
          @grip = Grip.new(self, start, [start + 10.0, top + 15.0])
          names = bare ? [] : %w[up down outdent indent]
          @buttons = names.each_with_index.map do |name, at|
            MoveButton.new(tree, name, off: off.include?(name), middle: [200.0 + (at * 24), top + 15.0])
          end
        end

        def [](attribute) = (value if attribute == "data-value")

        def all(_selector, **) = buttons

        def find(selector, **) = selector.include?("grip") ? grip : Label.new(value.capitalize)

        def button(name) = buttons.find { |each| each.name == name }
      end

      # The stand-in tree a tester is given as its root. A move makes it
      # say what it was told to say next, and leaves it busy for as many
      # reads as it was told to stay busy (for ever when it is stuck).
      class MovableTree
        attr_reader :rows, :moves, :scrolled
        attr_accessor :said, :says_next, :direction, :busy_reads

        def initialize
          @rows = [
            MovableRow.new(self, "docs", level: 1, top: 100, block_bottom: 220, off: %w[up outdent indent]),
            MovableRow.new(self, "report", level: 2, top: 130, off: %w[up indent]),
            MovableRow.new(self, "budget", level: 2, top: 160),
            MovableRow.new(self, "notes", level: 2, top: 190, bare: true),
            MovableRow.new(self, "photos", level: 1, top: 220, off: %w[down outdent])
          ]
          @moves = []
          @scrolled = []
          @said = ""
          @direction = "ltr"
          @busy_reads = 0
          @after_move = 0
        end

        # How many reads of its busy mark the tree answers busy to after each move.
        def stays_busy(reads) = @after_move = reads

        def [](attribute)
          return unless attribute == "data-busy" && busy_reads.positive?

          self.busy_reads -= 1
          ""
        end

        def all(_selector, **) = rows

        def row(value) = rows.find { |each| each.value == value }

        def moved(what)
          moves << what
          self.said = says_next if says_next
          self.busy_reads = @after_move
        end
      end

      # A mouse of a driver's own for the stand-in tree: a click lands on
      # the move button whose middle it names, and letting go ends a drag.
      class TreeMouse
        attr_reader :calls

        def initialize(tree)
          @tree = tree
          @calls = []
        end

        def click(**at)
          calls << [:click, at]
          button = @tree.rows.flat_map(&:buttons).find { |each| each.middle == at.values_at(:x, :y) }
          @tree.moved(button.name)
        end

        def move(**at) = calls << [:move, at]

        def down = calls << [:down]

        def up
          calls << [:up]
          @tree.moved("drag")
        end
      end

      # A keyboard of a driver's own for the stand-in tree: every chord is a move.
      class TreeKeyboard
        attr_reader :typed

        def initialize(tree)
          @tree = tree
          @typed = []
        end

        def type(key)
          typed << key
          @tree.moved("key")
        end
      end

      # A session that answers what a tree's tester asks of the page: what
      # was announced, which way text runs, and where a node is.
      class TreeSession
        attr_reader :driver, :focused

        def initialize(tree, driver)
          @tree = tree
          @driver = driver
          @focused = []
        end

        def evaluate_script(script, node = nil)
          return @tree.said if script.include?("announce-region")
          return @tree.direction if script.include?("direction")
          return [node.top, node.block_bottom] if script.include?("last.getBoundingClientRect().bottom")
          return node.middle if script.include?("r.y + r.height / 2")
          return node.bottom if script.end_with?("getBoundingClientRect().bottom")

          node.left if script.end_with?("getBoundingClientRect().left")
        end

        def execute_script(script, node)
          return @tree.scrolled << node.name if script.include?('behavior: "instant"')

          @focused << node if script == "arguments[0].focus()"
        end
      end

      def movable = @movable ||= MovableTree.new

      # A tester of the stand-in tree on a driver with this mouse and this keyboard.
      def mover(mouse: nil, keyboard: nil, tree: movable)
        poetry_tree(tree, session: TreeSession.new(tree, Driver.new(Armed.new(mouse, keyboard))))
      end

      # A tester of the stand-in tree on a driver, whatever it holds.
      def mover_on(driver, tree: movable) = poetry_tree(tree, session: TreeSession.new(tree, driver))

      def clicked = movable.rows.flat_map(&:buttons).reject { |button| button.clicks.empty? }.map(&:name)

      test "a tree's move presses the row's own button with the driver's mouse, at its middle" do
        mouse = TreeMouse.new(movable)
        tester = mover(mouse: mouse)

        assert_same tester, tester.move("budget", :down)
        assert_equal [[:click, { x: 224.0, y: 175.0 }]], mouse.calls
        assert_equal %w[down], movable.moves
        assert_equal %w[down], movable.scrolled, "the button is scrolled into view first"
        assert_empty clicked, "the node is not clicked where the driver has a mouse"

        tester.move("Report", :outdent)

        assert_equal [:click, { x: 248.0, y: 145.0 }], mouse.calls.last, "a row is found by its label too"
        assert_equal %w[down outdent], movable.moves
      end

      test "a tree's move is a click on the button where the driver has no mouse, or no browser to ask" do
        UNARMED.each do |driver|
          @movable = nil
          tester = mover_on(driver)

          assert_same tester, tester.move("budget", :indent), driver.inspect
          assert_equal [[]], movable.row("budget").button("indent").clicks
          assert_equal %w[indent], clicked
          assert_equal %w[indent], movable.moves
        end
      end

      test "a tree's move refuses a button that is off and a row that has none, and presses nothing" do
        mouse = TreeMouse.new(movable)
        tester = mover(mouse: mouse)
        off = assert_raises(Capybara::ExpectationNotMet) { tester.move("report", :up) }
        none = assert_raises(Capybara::ExpectationNotMet) { tester.move("notes", :down) }
        by_key = assert_raises(Capybara::ExpectationNotMet) { tester.move("photos", :down, via: :keyboard) }

        assert_equal '"report" cannot move up now (its button is off)', off.message
        assert_equal '"notes" cannot move down now (its button is off)', none.message
        assert_equal '"photos" cannot move down now (its button is off)', by_key.message
        assert_empty mouse.calls
        assert_empty movable.moves
      end

      test "a tree's move from the keyboard gives the row focus and types the move's keys, pressing no button" do
        keyboard = TreeKeyboard.new(movable)
        mouse = TreeMouse.new(movable)
        tester = mover(mouse: mouse, keyboard: keyboard)

        assert_same tester, tester.move("budget", :up, via: :keyboard)
        %i[down outdent indent].each { |move| tester.move("budget", move, via: :keyboard) }

        assert_equal [%i[alt up], %i[alt down], %i[alt shift left], %i[alt shift right]], keyboard.typed
        assert_equal [movable.row("budget")] * 4, tester.session.focused
        assert_empty mouse.calls
        assert_empty clicked
        assert_equal %w[key key key key], movable.moves
      end

      test "where text runs right to left the keys of Indent and Outdent change places" do
        movable.direction = "rtl"
        keyboard = TreeKeyboard.new(movable)
        tester = mover(keyboard: keyboard)
        tester.move("budget", :indent, via: :keyboard).move("budget", :outdent, via: :keyboard)
        tester.move("budget", :up, via: :keyboard)

        assert_equal [%i[alt shift left], %i[alt shift right], %i[alt up]], keyboard.typed
      end

      test "a tree's move returns once the tree is no longer busy, and says so when it stays busy" do
        movable.stays_busy(3)
        tester = mover(mouse: TreeMouse.new(movable))

        assert_same tester, tester.move("budget", :up)
        assert_equal 0, movable.busy_reads, "it read the busy mark until the tree had settled"
        refute_predicate tester, :busy?

        movable.stays_busy(1_000_000)
        error = Capybara.using_wait_time(0.1) do
          assert_raises(Capybara::ExpectationNotMet) { tester.move("budget", :up) }
        end

        assert_equal "the given node still waiting for the server's answer", error.message
        assert_predicate tester, :busy?
      end

      test "a tree reads what was announced since its last move, and nothing where nothing new was said" do
        tester = mover(mouse: TreeMouse.new(movable))

        assert_equal "", Capybara.using_wait_time(0.1) { tester.announced }, "an empty region"

        movable.said = "Report moved up."
        movable.says_next = "Budget moved down."
        tester.move("budget", :down)

        assert_equal "Budget moved down.", tester.announced

        movable.says_next = nil
        tester.move("budget", :up)

        assert_equal "", Capybara.using_wait_time(0.1) { tester.announced }, "the last move's words still stand there"
      end

      test "a tree's drag says so when the driver has no pointer: no browser, or a browser with no mouse" do
        UNARMED.each do |driver|
          error = assert_raises(Capybara::ExpectationNotMet, driver.inspect) do
            mover_on(driver).drag("budget", before: "report")
          end

          assert_equal "drag needs a driver with a raw pointer (Cuprite)", error.message, driver.inspect
        end
        assert_empty movable.moves
      end

      test "a tree's drag takes the row by its grip and lets go two pixels inside the top of the row it lands above" do
        mouse = TreeMouse.new(movable)
        tester = mover(mouse: mouse)

        assert_same tester, tester.drag("budget", before: "docs")
        assert_equal [[:move, { x: 38.0, y: 175.0 }], [:down], [:move, { x: 18.0, y: 102, steps: 12 }], [:up]],
                     mouse.calls
        assert_equal %w[budget], movable.scrolled, "the grip is scrolled into view first"
        assert_equal %w[drag], movable.moves
      end

      test "a tree's drag lands below a row inside the last row under it, as far sideways as the grips stand apart" do
        mouse = TreeMouse.new(movable)
        tester = mover(mouse: mouse)
        tester.drag("photos", after: "docs")
        tester.drag("photos", after: "Report")
        tester.drag("report", after: "photos")

        assert_equal [{ x: 18.0, y: 218, steps: 12 }, { x: 38.0, y: 158, steps: 12 }, { x: 18.0, y: 248, steps: 12 }],
                     mouse.calls.select { |name, at| name == :move && at.key?(:steps) }.map(&:last)
        assert_equal [{ x: 18.0, y: 235.0 }, { x: 18.0, y: 235.0 }, { x: 38.0, y: 145.0 }],
                     mouse.calls.select { |name, at| name == :move && !at.key?(:steps) }.map(&:last)
      end

      test "a tree's drag onto a row lets go over the middle of that row's own box, with no sideways travel" do
        mouse = TreeMouse.new(movable)
        tester = mover(mouse: mouse)

        assert_same tester, tester.drag("budget", onto: "docs")
        assert_equal [[:move, { x: 38.0, y: 175.0 }], [:down], [:move, { x: 38.0, y: 115, steps: 12 }], [:up]],
                     mouse.calls
      end

      test "a tree's drag waits for the tree to settle, and marks what was announced before it" do
        movable.said = "Report moved up."
        movable.stays_busy(2)
        tester = mover(mouse: TreeMouse.new(movable))
        tester.drag("budget", before: "report")

        assert_equal 0, movable.busy_reads
        assert_equal "", Capybara.using_wait_time(0.1) { tester.announced }, "the drag announced nothing new"

        movable.says_next = "Budget moved before Report."
        tester.drag("budget", before: "report")

        assert_equal "Budget moved before Report.", tester.announced

        movable.stays_busy(1_000_000)
        error = Capybara.using_wait_time(0.1) do
          assert_raises(Capybara::ExpectationNotMet) { tester.drag("budget", onto: "docs") }
        end

        assert_equal "the given node still waiting for the server's answer", error.message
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

      # A row of a stand-in reorderable list, thirty high: its key, its
      # label, its grip and its four move buttons, two of them off at each end.
      ListRow = Struct.new(:tree, :value, :top, :off) do
        def [](attribute) = { "data-key" => value, "data-label" => value.capitalize }[attribute]

        def buttons
          @buttons ||= %w[top up down bottom].each_with_index.map do |name, at|
            MoveButton.new(tree, name, off: off.include?(name), middle: [200.0 + (at * 24), top + 15.0])
          end
        end

        def all(_selector, **) = buttons

        def button(name) = buttons.find { |each| each.name == name }

        def middle = [100.0, top + 15.0, 30.0]

        def find(_selector, **) = Grip.new(self, 10, [18.0, top + 15.0])
      end

      # The stand-in list, given as the tester's root.
      class MovableList < MovableTree
        def initialize
          super
          ends = { "intro" => %w[top up], "pricing" => %w[down bottom] }
          @rows = %w[intro demo pricing].each_with_index.map do |key, at|
            ListRow.new(self, key, 100 + (at * 30), ends.fetch(key, []))
          end
        end

        def all(*, **) = rows
      end

      def list = @list ||= MovableList.new

      # A tester of the stand-in list on a driver, whatever it holds.
      def lister_on(driver) = poetry_reorderable_list(list, session: TreeSession.new(list, driver))

      def lister(mouse: nil, keyboard: nil) = lister_on(Driver.new(Armed.new(mouse, keyboard)))

      test "a list's move presses the row's own button with the driver's mouse, at its middle" do
        mouse = TreeMouse.new(list)
        tester = lister(mouse: mouse)

        assert_same tester, tester.move("demo", :down)
        tester.move("Pricing", :top)

        assert_equal [[:click, { x: 248.0, y: 145.0 }], [:click, { x: 200.0, y: 175.0 }]], mouse.calls
        assert_equal %w[down top], list.moves
        assert_equal %w[down top], list.scrolled, "the button is scrolled into view first"
        assert_empty tester.session.focused, "a press gives no focus of its own"
      end

      test "a list's move is a click on the button where the driver has no mouse, or no browser to ask" do
        UNARMED.each do |driver|
          @list = nil
          tester = lister_on(driver)

          assert_same tester, tester.move("demo", :bottom), driver.inspect
          assert_equal [[]], list.row("demo").button("bottom").clicks
          assert_equal %w[bottom], list.moves
        end
      end

      test "a list's move from the keyboard gives the button focus and presses Enter" do
        keyboard = TreeKeyboard.new(list)
        mouse = TreeMouse.new(list)
        tester = lister(mouse: mouse, keyboard: keyboard)

        assert_same tester, tester.move("demo", :up, via: :keyboard)
        assert_equal %i[enter], keyboard.typed
        assert_equal [list.row("demo").button("up")], tester.session.focused
        assert_empty mouse.calls
      end

      test "a list's move returns once the list is no longer busy, and says so when it stays busy" do
        list.stays_busy(3)
        tester = lister(mouse: TreeMouse.new(list))

        assert_same tester, tester.move("demo", :up)
        assert_equal 0, list.busy_reads, "it read the busy mark until the list had settled"
        refute_predicate tester, :busy?

        list.stays_busy(1_000_000)
        error = Capybara.using_wait_time(0.1) do
          assert_raises(Capybara::ExpectationNotMet) { tester.move("demo", :up) }
        end

        assert_equal "the given node still waiting for the server's answer", error.message
        assert_predicate tester, :busy?
      end

      test "a list reads what was announced since its last move, and nothing where nothing new was said" do
        tester = lister(mouse: TreeMouse.new(list))

        assert_equal "", Capybara.using_wait_time(0.1) { tester.announced }, "an empty region"

        list.said = "Intro moved down."
        list.says_next = "Demo moved up."
        tester.move("demo", :up)

        assert_equal "Demo moved up.", tester.announced

        list.says_next = nil
        tester.move("demo", :up)

        assert_equal "", Capybara.using_wait_time(0.1) { tester.announced }, "the last move's words still stand there"
      end

      test "a list's drag says so when the driver has no pointer: no browser, or a browser with no mouse" do
        UNARMED.each do |driver|
          error = assert_raises(Capybara::ExpectationNotMet, driver.inspect) do
            lister_on(driver).drag("demo", before: "intro")
          end

          assert_equal "drag needs a driver with a raw pointer (Cuprite)", error.message, driver.inspect
        end
        assert_empty list.moves
      end

      test "a list's drag lands below a row inside its bottom edge" do
        mouse = TreeMouse.new(list)
        lister(mouse: mouse).drag("intro", after: "Pricing")

        assert_equal [[:move, { x: 18.0, y: 115.0 }], [:down], [:move, { x: 18.0, y: 188.0, steps: 12 }], [:up]],
                     mouse.calls
      end

      test "a list's drag waits for the list to settle, and marks what was announced before it" do
        list.said = "Intro moved down."
        list.stays_busy(2)
        tester = lister(mouse: TreeMouse.new(list))
        tester.drag("demo", before: "intro")

        assert_equal 0, list.busy_reads
        assert_equal "", Capybara.using_wait_time(0.1) { tester.announced }, "the drag announced nothing new"

        list.says_next = "Demo moved before Intro."
        tester.drag("demo", before: "intro")

        assert_equal "Demo moved before Intro.", tester.announced
      end

      test "a list's drag scrolls to the row's grip, takes the row by it and lets go inside the edge it lands at" do
        mouse = TreeMouse.new(list)
        tester = lister(mouse: mouse)

        assert_same tester, tester.drag("pricing", before: "Intro")
        assert_equal %w[pricing], list.scrolled
        assert_equal [[:move, { x: 18.0, y: 175.0 }], [:down], [:move, { x: 18.0, y: 102.0, steps: 12 }], [:up]],
                     mouse.calls
      end
    end
  end
end
