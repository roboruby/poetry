# frozen_string_literal: true

require "test_helper"
require "capybara"
require "poetry/ui/testing"
require "support/click_count"

module Poetry
  module Ui
    # What the testers do on a session with no browser, where no script
    # runs: what they read of a page the server rendered (values, labels,
    # what is chosen, open or selected), the errors that name what is
    # there, that a component already as asked is left alone, and what a
    # tester says when it pressed and nothing answered. Their moves on a
    # live page are proven in a browser (rake test:testers).
    class TestingReadersTest < ActiveSupport::TestCase
      include Poetry::Ui::Testing

      def page
        @page ||= Capybara::Session.new(:rack_test, Rails.application)
      end

      def visit(component, example = "default")
        page.visit("/previews/poetry/ui/#{component}/#{example}")
        "[data-component='#{component}']"
      end

      setup { ClickCount.clicks.clear }

      # What the session was asked to click since the test began, by slot.
      def clicks = ClickCount.clicks

      # A tester that pressed and saw nothing answer (no script runs here)
      # says so with a message of its own, once its wait is over.
      def unanswered(&) = Capybara.using_wait_time(0.1) { assert_raises(Capybara::ExpectationNotMet, &) }

      # A page of the test's own, for markup no preview renders.
      def written(html)
        app = ->(_env) { [200, { "content-type" => "text/html" }, ["<html><body>#{html}</body></html>"]] }
        Capybara::Session.new(:rack_test, app).tap { |session| session.visit("/") }
      end

      test "a radio group reads its values, its choice and what the form submits" do
        group = poetry_radio_group(visit("radio_group"))

        assert_equal %w[default comfortable compact], group.values
        assert_equal "comfortable", group.value
        assert_equal "comfortable", group.submitted
        refute group.disabled?(:compact)
        assert_same group, group.choose("comfortable"), "the choice it already holds is left alone"
        error = assert_raises(Capybara::ElementNotFound) { group.choose("nowhere") }
        assert_includes error.message, group.values.inspect
      end

      test "a radio group is found under an element that holds one, and refuses a disabled item" do
        page.visit("/previews/poetry/ui/radio_group/disabled_item")
        group = poetry_radio_group("body")
        locked = group.values.find { |value| group.disabled?(value) }

        assert locked, "the preview has a disabled item"
        assert_raises(Capybara::ExpectationNotMet) { group.choose(locked) }
        error = assert_raises(Capybara::ElementNotFound) { poetry_radio_group("head").values }
        assert_includes error.message, "no [role=radiogroup]"
      end

      test "tabs read their labels, the active tab and its panel, by value or by label" do
        tabs = poetry_tabs(visit("tabs"))

        assert_equal %w[Account Password], tabs.labels
        assert_equal %w[account password], tabs.values
        assert_equal "account", tabs.active
        assert_includes tabs.panel_text, "account"
        refute tabs.disabled?("Password")
        assert_same tabs, tabs.activate("Account"), "the active tab is left alone"
        error = assert_raises(Capybara::ElementNotFound) { tabs.activate("Billing") }
        assert_includes error.message, tabs.labels.inspect
      end

      test "tabs refuse a disabled tab, and a list with no panels says so" do
        tabs = poetry_tabs(visit("tabs", "vertical_with_disabled"))
        locked = tabs.values.find { |value| tabs.disabled?(value) }

        assert_raises(Capybara::ExpectationNotMet) { tabs.activate(locked) }
        error = assert_raises(Capybara::ElementNotFound) { poetry_tabs(visit("tabs", "list_only")).panel }
        assert_includes error.message, "no panel"
      end

      test "a tree reads the rows that are showing, their depth and which are open" do
        tree = poetry_tree(visit("tree"))

        assert_equal %w[docs guides README.md src LICENSE], tree.rows
        assert tree.parent?("docs")
        assert tree.expanded?("docs")
        refute tree.expanded?("src")
        refute tree.showing?("main.rb"), "a row under a closed parent is found by its label and is not showing"
        refute tree.parent?("LICENSE")
        assert_equal [1, 2, 3], [tree.level("docs"), tree.level("guides"), tree.level("intro")]
        assert_same tree, tree.expand("docs"), "an open parent is left alone"
        assert_same tree, tree.collapse("src"), "a closed parent is left alone"
        leaf = assert_raises(Capybara::ExpectationNotMet) { tree.expand("LICENSE") }

        assert_includes leaf.message, "no rows under it"
        assert_includes assert_raises(Capybara::ElementNotFound) { tree.level("nowhere") }.message, "rows showing"
      end

      test "an accordion reads its items, which are open and an open panel's text" do
        accordion = poetry_accordion(visit("accordion"))

        assert_equal %w[shipping returns warranty], accordion.values
        assert_equal 3, accordion.labels.size
        assert_equal %w[shipping], accordion.open
        assert accordion.open?("shipping")
        refute accordion.open?(accordion.labels.last), "an item is named by its header's label too"
        assert_predicate accordion.panel_text("shipping"), :present?
        assert_same accordion, accordion.expand("shipping"), "an open item is left alone"
        assert_same accordion, accordion.collapse("returns"), "a closed item is left alone"
        assert_includes assert_raises(Capybara::ElementNotFound) { accordion.open?("billing") }.message,
                        accordion.labels.inspect
      end

      test "a data table reads its headings, its rows, how it is sorted and what is selected" do
        table = poetry_data_table(visit("data_table", "selectable"))

        assert_equal %w[Invoice Customer Amount], table.headers, "the selection column is left out"
        assert_equal ["INV-001", "Acme", "$250.00"], table.rows.first
        assert_equal 3, table.rows.size
        assert_equal %w[Invoice ascending], table.sorted
        assert_empty table.selected
        assert_same table, table.deselect("INV-001"), "a row that is not selected is left alone"
        assert_includes assert_raises(Capybara::ElementNotFound) { table.select("INV-999") }.message, "INV-001"
        assert_includes assert_raises(Capybara::ElementNotFound) { table.sort_by("Amount") }.message,
                        "no sortable column"
      end

      test "a data table with no selection reads the same, and follows a heading's link" do
        table = poetry_data_table(visit("data_table"))

        assert_equal %w[Invoice Customer Amount], table.headers
        assert_empty table.selected
        table.sort_by("Customer")

        assert_includes page.current_url, "sort=customer"
        assert_includes page.current_url, "dir=asc"
      end

      # --- a press, and what a tester says when nothing answers ---

      test "a radio group presses the item asked for once, and says what it holds when nothing answers" do
        group = poetry_radio_group(visit("radio_group"))
        error = unanswered { group.choose("default") }

        assert_equal 'the group did not choose "default" (it holds "comfortable")', error.message
        assert_equal %w[radio-group-item], clicks
      end

      test "a radio group presses nothing for the choice it holds or for a disabled item" do
        page.visit("/previews/poetry/ui/radio_group/disabled_item")
        group = poetry_radio_group("body")
        error = assert_raises(Capybara::ExpectationNotMet) { group.choose("pro") }
        group.choose("free")

        assert_equal '"pro" is disabled and cannot be chosen', error.message
        assert_empty clicks
      end

      test "a radio group with no choice holds nothing, and a disabled group submits nothing" do
        none = poetry_radio_group(visit("radio_group", "none_checked"))

        assert_equal [nil, nil], [none.value, none.submitted]
        disabled = poetry_radio_group(visit("radio_group", "disabled_group"))

        assert_equal ["yearly", nil], [disabled.value, disabled.submitted]
      end

      test "tabs press the tab asked for once, and say which is active when nothing answers" do
        tabs = poetry_tabs(visit("tabs"))
        error = unanswered { tabs.activate("Password") }

        assert_equal 'the tab "Password" did not become active ("account" is)', error.message
        assert_equal %w[tabs-trigger], clicks
      end

      test "tabs press nothing for the active tab or for a disabled one" do
        tabs = poetry_tabs(visit("tabs", "vertical_with_disabled"))
        locked = tabs.values.find { |value| tabs.disabled?(value) }
        error = assert_raises(Capybara::ExpectationNotMet) { tabs.activate(locked) }
        tabs.activate(tabs.active)

        assert_equal "the tab #{locked.inspect} is disabled", error.message
        assert_empty clicks
      end

      test "tabs with no tab selected have no active tab and no panel" do
        html = '<div data-component="tabs"><div data-slot="tabs-list">' \
               '<button data-slot="tabs-trigger" data-value="a" aria-selected="false">A</button></div></div>'
        tabs = poetry_tabs("[data-component='tabs']", session: written(html))

        assert_nil tabs.active
        assert_includes assert_raises(Capybara::ElementNotFound) { tabs.panel }.message, "controls no panel"
      end

      test "a tree presses a parent's toggle once, and says what did not happen when nothing answers" do
        tree = poetry_tree(visit("tree"))

        assert_equal 'the row "src" did not open', unanswered { tree.expand("src") }.message
        assert_equal 'the row "docs" did not close', unanswered { tree.collapse("docs") }.message
        assert_equal %w[tree-item-toggle tree-item-toggle], clicks
      end

      test "a tree says which rows are showing, and presses nothing for a parent already as asked" do
        tree = poetry_tree(visit("tree"))
        tree.expand("docs").collapse("src")

        assert_equal [true, false], [tree.showing?("docs"), tree.showing?("intro")]
        assert_empty clicks
      end

      test "an accordion presses a header once, and says what did not happen when nothing answers" do
        accordion = poetry_accordion(visit("accordion"))

        opened = unanswered { accordion.expand("returns") }

        assert_equal 'the item "returns" did not open (is it disabled?)', opened.message
        assert_equal 'the item "shipping" did not close - a single accordion keeps its open item open unless it is ' \
                     "collapsible", unanswered { accordion.collapse("shipping") }.message
        assert_equal %w[accordion-trigger accordion-trigger], clicks
      end

      test "an accordion reads an open panel's text alone, and presses nothing for an item already as asked" do
        accordion = poetry_accordion(visit("accordion"))
        accordion.expand("shipping").collapse("returns")

        assert_equal "Free over $50, worldwide.", accordion.panel_text("shipping")
        assert_empty clicks
      end

      # The boxes are Poetry Checkboxes, which only a script toggles: a
      # browser proves the selection itself (rake test:testers).
      test "a data table presses each row's box once however the ids are given, and says so when none answers" do
        table = poetry_data_table(visit("data_table", "selectable"))

        assert_equal 'the rows ["INV-001", "INV-002"] are not selected',
                     unanswered { table.select(:"INV-001", "INV-002") }.message
        assert_equal %w[data-table-select-row] * 2, clicks
        assert_empty table.selected
      end

      test "a data table reads a box's state from aria-checked and its id from the input beside it" do
        box = lambda do |value, checked|
          %(<button type="button" role="checkbox" aria-checked="#{checked}" data-slot="data-table-select-row">) +
            %(</button><input type="checkbox" class="sr-only" value="#{value}"#{" checked" if checked}>)
        end
        html = '<div data-component="data_table"><table><tbody>' \
               "<tr><td>#{box.call(1, false)}</td><td>One</td></tr>" \
               "<tr><td>#{box.call(2, true)}</td><td>Two</td></tr></tbody></table></div>"
        table = poetry_data_table("[data-component='data_table']", session: written(html))

        assert_equal %w[2], table.selected
        assert_equal 'the rows ["1"] are not selected', unanswered { table.select(1) }.message
        assert_equal 'the rows ["2"] are not deselected', unanswered { table.deselect(2) }.message
      end

      # A box with no input beside it submits nothing, and a row is not
      # found by it.
      test "a data table presses no box already selected, and names a box that submits nothing" do
        button = '<button type="button" role="checkbox" data-slot="data-table-select-row" aria-checked='
        html = '<div data-component="data_table"><table><tbody>' \
               "<tr><td>#{button}\"true\"></button><input type=\"checkbox\" value=\"1\" checked></td></tr>" \
               "<tr><td>#{button}\"false\"></button></td></tr></tbody></table></div>"
        table = poetry_data_table("[data-component='data_table']", session: written(html))

        assert_same table, table.select(1), "a selected row is left alone"
        assert_empty clicks
        assert_equal 'no selectable row "2" - rows: ["1", ""]',
                     assert_raises(Capybara::ElementNotFound) { table.select(2) }.message
      end

      test "a data table with no sorted column reads none, and sorting waits for the address" do
        html = '<div data-component="data_table"><table><thead><tr><th>' \
               '<span data-slot="data-table-sort" href="/rows?sort=name">Name</span></th></tr></thead></table></div>'
        stuck = poetry_data_table("[data-component='data_table']", session: written(html))
        table = poetry_data_table(visit("data_table"))

        assert_nil stuck.sorted
        assert_equal "the address never carried #{{ "sort" => "name" }.inspect} after sorting by \"Name\"",
                     unanswered { stuck.sort_by("Name") }.message
        assert_same table, table.sort_by("Customer")
      end

      test "a radio group under a root that holds two reads the first" do
        item = '<button data-slot="radio-group-item"'
        html = "<div role=\"radiogroup\">#{item} data-value=\"a\" aria-checked=\"true\">A</button></div>" \
               "<div role=\"radiogroup\">#{item} data-value=\"z\">Z</button></div>"

        assert_equal %w[a], poetry_radio_group("body", session: written(html)).values
      end

      test "a tree reads a row by its label alone, and refuses a parent that is not showing" do
        html = '<div data-component="tree"><div data-slot="tree-item" data-value="src" aria-expanded="false">' \
               '<span data-slot="tree-item-label">src</span><span>3 files</span></div><div hidden>' \
               '<div data-slot="tree-item" data-value="lib" aria-expanded="false">' \
               '<span data-slot="tree-item-label">lib</span></div></div></div>'
        tree = poetry_tree("[data-component='tree']", session: written(html))
        error = assert_raises(Capybara::ExpectationNotMet) { tree.expand("lib") }

        assert_equal %w[src], tree.rows
        assert_equal 'the row "lib" is not showing', error.message
      end

      # --- a tree whose rows a person moves ---

      test "a tree reads the moves each row can make now, in the order of its buttons, and an empty status row" do
        tree = poetry_tree(visit("tree", "reorderable"))

        assert_equal %i[down], tree.moves("documents")
        assert_equal %i[down outdent], tree.moves("Weekly Report")
        assert_equal %i[up down outdent indent], tree.moves("budget")
        assert_equal %i[up outdent indent], tree.moves("contract")
        assert_equal %i[up down indent], tree.moves("archive")
        assert_equal %i[outdent], tree.moves("archive-2024"), "a row that is not showing"
        assert_equal %i[up indent], tree.moves("notes")
        assert_equal "", tree.status
        refute_predicate tree, :busy?
        assert_empty poetry_tree(visit("tree")).moves("docs"), "a tree that is not reorderable"
      end

      test "a tree reads what a refused move says from its status row, showing or not, and that it is busy" do
        html = '<div data-component="tree" data-busy><div data-slot="tree-item" data-value="a">' \
               '<span data-slot="tree-item-label">A</span></div><div data-slot="tree-status" hidden>' \
               '<span data-slot="tree-status-text"> A could not be moved. </span></div></div>'
        tree = poetry_tree("[data-component='tree']", session: written(html))

        assert_equal "A could not be moved.", tree.status
        assert_predicate tree, :busy?
      end

      test "a tree refuses a move it does not have, and a move a row cannot make now" do
        tree = poetry_tree(visit("tree", "reorderable"))
        unknown = assert_raises(ArgumentError) { tree.move("budget", :top) }
        off = assert_raises(Capybara::ExpectationNotMet) { tree.move("Documents", :up) }
        none = assert_raises(Capybara::ExpectationNotMet) { poetry_tree(visit("tree")).move("docs", :up) }

        assert_equal "move must be one of [:up, :down, :outdent, :indent], got :top", unknown.message
        assert_equal '"Documents" cannot move up now (its button is off)', off.message
        assert_equal '"docs" cannot move up now (its button is off)', none.message, "a tree that is not reorderable"
      end

      test "a tree's drag takes one place to land, and says when the driver has no pointer to drag with" do
        tree = poetry_tree(visit("tree", "reorderable"))

        [{}, { before: "budget", after: "report" }, { before: "budget", onto: "report" },
         { after: "budget", onto: "report" }].each do |given|
          error = assert_raises(ArgumentError, given.inspect) { tree.drag("contract", **given) }

          assert_equal "drag takes one of before:, after: or onto:", error.message
        end
        [{ before: "budget" }, { after: "budget" }, { onto: "budget" }].each do |given|
          error = assert_raises(Capybara::ExpectationNotMet, given.inspect) { tree.drag("contract", **given) }

          assert_equal "drag needs a driver with a raw pointer (Cuprite)", error.message
        end
      end

      # --- a list whose rows a person moves ---

      test "a list reads its rows in order, by label and by key, and the moves each can make now" do
        list = poetry_reorderable_list(visit("reorderable_list"))

        assert_equal ReorderableList::Preview::STEPS, list.labels
        assert_equal %w[step-1 step-2 step-3 step-4], list.row_keys
        assert_equal %i[down bottom], list.moves("step-1")
        assert_equal %i[top up down bottom], list.moves("Record the demo"), "a row is named by its label too"
        assert_equal %i[top up], list.moves("step-4")
        assert_equal "", list.status
        refute_predicate list, :busy?
      end

      test "a list reads its own rows, not those of one inside it, its refusal, shown or not, and its busy mark" do
        row = lambda do |key, inner = ""|
          %(<li data-slot="reorderable-list-item" data-key="#{key}" data-label="#{key.upcase}">#{inner}</li>)
        end
        items = ->(rows) { %(<ol data-slot="reorderable-list-items">#{rows}</ol>) }
        nested = %(<div data-slot="reorderable-list">#{items.call(row.call("inner"))}</div>)
        status = '<p data-slot="reorderable-list-status" hidden> A could not be moved. </p>'
        rows = items.call(row.call("a", nested) + row.call("b"))
        list = poetry_reorderable_list("#outer", session: written(%(<div id="outer" data-busy>#{rows}#{status}</div>)))

        assert_equal %w[a b], list.row_keys
        assert_equal "A could not be moved.", list.status
        assert_predicate list, :busy?
      end

      test "a list refuses a move it does not have, one a row cannot make now, and a row that is not there" do
        list = poetry_reorderable_list(visit("reorderable_list"))
        unknown = assert_raises(ArgumentError) { list.move("step-2", :sideways) }
        off = assert_raises(Capybara::ExpectationNotMet) { list.move("step-1", :up) }
        missing = assert_raises(Capybara::ElementNotFound) { list.move("appendix", :up) }
        none = assert_raises(Capybara::ExpectationNotMet) do
          poetry_reorderable_list(visit("reorderable_list", "read_only")).move("step-1", :down)
        end

        assert_equal "move must be one of [:top, :up, :down, :bottom], got :sideways", unknown.message
        assert_equal '"step-1" cannot move up now (its button is off)', off.message
        assert_equal %(no row "appendix" in "[data-component='reorderable_list']" - rows: #{list.labels.inspect}),
                     missing.message
        assert_equal '"step-1" cannot move down now (its button is off)', none.message, "a list that is only read"
      end

      test "a list's drag takes one place to land" do
        list = poetry_reorderable_list(visit("reorderable_list"))

        [{}, { before: "step-1", after: "step-3" }].each do |given|
          error = assert_raises(ArgumentError, given.inspect) { list.drag("step-2", **given) }

          assert_equal "drag takes one of before: or after:", error.message
        end
      end

      # --- a tree that selects ---

      # The boxes are Poetry Checkboxes, which only a script toggles: a
      # browser proves the selection itself (rake test:testers).
      test "a tree reads the selected rows by their values, hidden ones too, and a row by its value or its label" do
        tree = poetry_tree(visit("tree", "selection"))

        assert_equal %w[report budget archive-2024 notes template], tree.selected
        assert_equal [true, true, false, false, true],
                     [tree.selected?("budget"), tree.selected?("Weekly Report"), tree.selected?(:contract),
                      tree.selected?("Shared"), tree.selected?("2024")]
        assert_empty poetry_tree(visit("tree")).selected
      end

      test "a tree leaves a row already as asked alone, and presses each other row's box once" do
        tree = poetry_tree(visit("tree", "selection"))

        assert_same tree, tree.select("report", :budget)
        assert_same tree, tree.deselect("contract", "Documents")
        assert_empty clicks
        assert_equal 'the rows ["contract", "report", "Archive"] are not selected',
                     unanswered { tree.select(:contract, "report", "Archive") }.message
        assert_equal 'the rows ["report", "documents", "notes"] are not deselected',
                     unanswered { tree.deselect("report", "documents", :notes) }.message
        assert_equal %w[tree-item-checkbox] * 4, clicks
      end

      test "a tree waits for every row asked for, whichever comes first" do
        tree = poetry_tree(visit("tree", "selection"))
        said = [%w[report contract], %w[contract report]].flat_map do |rows|
          [unanswered { tree.select(*rows) }.message, unanswered { tree.deselect(*rows) }.message]
        end

        assert_equal ['the rows ["report", "contract"] are not selected',
                      'the rows ["report", "contract"] are not deselected',
                      'the rows ["contract", "report"] are not selected',
                      'the rows ["contract", "report"] are not deselected'], said
      end

      test "a tree refuses a row it cannot press: one that is hidden, disabled, or in a tree that does not select" do
        tree = poetry_tree(visit("tree", "selection"))
        refused = ->(&move) { assert_raises(Capybara::ExpectationNotMet, &move).message }

        assert_equal ['the row "archive-2024" is not showing', 'the row "shared" is disabled',
                      'the row "Template.docx" is disabled'],
                     [refused.call { tree.deselect("archive-2024") }, refused.call { tree.select("shared") },
                      refused.call { tree.deselect("Template.docx") }]
        assert_equal ['the row "shared" is disabled', 'the row "2024" is not showing'],
                     [refused.call { tree.select(:shared, via: :keyboard) },
                      refused.call { tree.deselect("2024", via: :keyboard) }]
        assert_includes assert_raises(Capybara::ElementNotFound) { tree.select("nowhere") }.message, "rows showing"
        assert_equal('the row "docs" has no checkbox - the tree has no selection mode',
                     refused.call { poetry_tree(visit("tree")).select("docs") })
        assert_empty clicks
      end

      test "a tree's range lets its first row go before it presses it, and refuses a last row it cannot press" do
        tree = poetry_tree(visit("tree", "selection"))

        assert_equal 'the rows ["report"] are not deselected',
                     unanswered { tree.select_range("report", "notes") }.message
        assert_equal %w[tree-item-checkbox], clicks
        assert_equal 'the row "shared" is disabled',
                     assert_raises(Capybara::ExpectationNotMet) { tree.select_range("contract", "shared") }.message
        assert_equal %w[tree-item-checkbox] * 2, clicks
      end

      test "a tree reads a row's selection from aria-selected alone, and its checkbox by its slot" do
        row = lambda do |value, selected|
          %(<div data-slot="tree-item" data-value="#{value}" aria-selected="#{selected}" data-selected>) +
            %(<input type="checkbox" checked><span data-slot="tree-item-label">#{value}</span></div>)
        end
        html = %(<div data-component="tree">#{row.call(1, true)}#{row.call(2, false)}</div>)
        tree = poetry_tree("[data-component='tree']", session: written(html))

        assert_equal %w[1], tree.selected
        assert_equal 'the row "2" has no checkbox - the tree has no selection mode',
                     assert_raises(Capybara::ExpectationNotMet) { tree.select(2) }.message
      end

      # --- by keyboard ---

      test "a move by keyboard gives the node focus through the driver first, which no browser means it cannot" do
        moves = {
          "radio group" => -> { poetry_radio_group(visit("radio_group")).choose("default", via: :keyboard) },
          "tabs" => -> { poetry_tabs(visit("tabs")).activate("Password", via: :keyboard) },
          "tree" => -> { poetry_tree(visit("tree")).expand("src", via: :keyboard) },
          "tree selection" => -> { poetry_tree(visit("tree", "selection")).select("contract", via: :keyboard) },
          "accordion" => -> { poetry_accordion(visit("accordion")).expand("returns", via: :keyboard) },
          "data table" => -> { poetry_data_table(visit("data_table", "selectable")).select("INV-001", via: :keyboard) },
          "checkbox" => -> { poetry_checkbox(visit("checkbox")).toggle(via: :keyboard) },
          "dialog" => -> { poetry_dialog(visit("dialog")).open(via: :keyboard) }
        }
        moves.each do |name, move|
          error = assert_raises(Capybara::NotSupportedByDriverError, name, &move)

          assert_includes error.message, "execute_script", name
        end
        assert_empty clicks
      end

      # --- a checkbox ---

      test "a checkbox reads its state and what the form submits, whatever it is" do
        read = lambda do |example|
          poetry_checkbox(visit("checkbox", example)).then { |box| [box.state, box.checked?, box.mixed?, box.value] }
        end

        assert_equal ["false", false, false, "0"], read.call("default")
        assert_equal ["true", true, false, "1"], read.call("checked")
        assert_equal ["mixed", false, true, "0"], read.call("indeterminate")
        assert_equal ["false", false, false, nil], read.call("disabled")
        assert_equal ["true", true, false, nil], read.call("disabled_checked")
        assert_equal ["true", true, false, nil], read.call("visual_only")
      end

      test "an unchecked box submits what the hidden field before its input holds, when that field is its own" do
        box = lambda do |hidden|
          html = "<button role=\"checkbox\" aria-checked=\"false\"></button>#{hidden}" \
                 '<input type="checkbox" name="news" value="1">'
          poetry_checkbox("body", session: written(html)).value
        end

        assert_equal "0", box.call('<input type="hidden" name="news" value="0">')
        assert_nil box.call('<input type="hidden" name="other" value="0">')
        assert_nil box.call("")
      end

      test "a checkbox presses its control once and says its state when nothing answers; one as asked is left alone" do
        box = poetry_checkbox(visit("checkbox"))

        assert_equal 'the control did not toggle from aria-checked="false"', unanswered { box.check }.message
        assert_same box, box.uncheck
        assert_equal 1, clicks.size
        checked = poetry_checkbox(visit("checkbox", "checked"))

        assert_same checked, checked.check
        assert_equal 'the control did not toggle from aria-checked="true"', unanswered { checked.uncheck }.message
        assert_equal 2, clicks.size
      end

      test "a checkbox is found under a root that holds one, is the root itself, or is said to be missing" do
        page.visit("/previews/poetry/ui/checkbox/in_a_field")

        assert_equal %w[true true], [poetry_checkbox("body").state, poetry_checkbox("[role='checkbox']").state]
        page.visit("/previews/poetry/ui/tabs/default")
        error = assert_raises(Capybara::ElementNotFound) { poetry_checkbox("body").state }

        assert_equal 'no [role=checkbox] or [role=switch] under "body" - is this the right component root?',
                     error.message
      end

      # --- a dialog ---

      test "a dialog reads whether it is open and its title, and says what it looked for when nothing opens" do
        dialog = poetry_dialog(visit("dialog"))
        error = unanswered { dialog.open }

        assert_equal [false, "Edit profile"], [dialog.open?, dialog.title]
        assert_includes error.message, "[data-slot='dialog-content'][data-open]"
        assert_equal 1, clicks.size
        assert_same dialog, dialog.close
      end

      test "an open dialog is left alone by open, and is closed through the keyboard" do
        html = '<div data-component="dialog"><button data-action="click->poetry--core--dialog#open">Open</button>' \
               '<div data-slot="dialog-content" data-open><h2 data-slot="dialog-title">Rename</h2></div></div>'
        dialog = poetry_dialog("[data-component='dialog']", session: written(html))
        error = assert_raises(Capybara::NotSupportedByDriverError) { dialog.close }

        assert_equal [true, "Rename"], [dialog.open?, dialog.title]
        assert_same dialog, dialog.open
        assert_empty clicks
        assert_includes error.message, "send_keys"
      end

      test "a dialog is open only when its panel is showing and says it is open" do
        open = lambda do |panel|
          poetry_dialog("body", session: written("<div data-slot=\"dialog-content\"#{panel}>Rename</div>")).open?
        end

        absent = poetry_dialog("body", session: written("<p>No dialog here</p>")).open?

        assert_equal [true, false, false], [open.call(" data-open"), open.call(""), open.call(" data-open hidden")]
        assert_equal [false], [absent]
      end

      test "a popup whose root is not on the page is not open" do
        page.visit("/previews/poetry/ui/tabs/default")
        open = Capybara.using_wait_time(0.1) do
          [poetry_dialog("#nowhere"), poetry_select("#nowhere"), poetry_dropdown_menu("#nowhere"),
           poetry_combobox("#nowhere")].map(&:open?)
        end

        assert_equal [false, false, false, false], open
      end

      test "a dialog that is neither open nor marked closed is not taken for closed" do
        dialog = poetry_dialog("body", session: written('<div data-slot="dialog-content">Rename</div>'))

        assert_includes unanswered { dialog.close }.message, "[data-slot='dialog-content'][data-closed]"
      end

      # --- what the server rendered of the others ---

      test "a composer reads whether a reply is running, being stopped, or neither" do
        status = ->(example) { poetry_composer(visit("composer", example)).status }

        assert_equal %i[idle running stopping], %w[default running stopping].map(&status)
      end

      test "a composer says whether it is idle or running, yes or no" do
        says = lambda do |example|
          poetry_composer(visit("composer", example)).then { |composer| [composer.idle?, composer.running?] }
        end

        assert_equal [[true, false], [false, true]], [says.call("default"), says.call("running")]
      end

      test "a composer with no files, no references and no menu open reads none of each" do
        composer = poetry_composer(visit("composer"))

        assert_equal [[], [], []], [composer.attachments, composer.references, composer.options]
      end

      # A row of chips whose remove buttons are told apart by their slots.
      def chips(slot, *names)
        chips = names.each_with_index.map do |name, at|
          "<div data-slot='attachment'><span data-slot='attachment-title'>#{name}</span><p>plan.pdf, 2 KB</p>" \
            "<div data-slot='attachment-actions'><button hidden>Retry</button>" \
            "<button type='button' data-slot='remove-#{at}'>Remove</button></div></div>"
        end
        "<div data-slot='#{slot}'#{" hidden" if names.empty?}>#{chips.join}</div>"
      end

      test "a composer presses the Remove of the chip whose whole name is the one given" do
        html = chips("composer-attachments", "old plan.pdf", "plan.pdf") +
               chips("composer-references", "Roadmap.md.bak", "Roadmap.md")
        composer = poetry_composer("body", session: written(html))

        assert_equal '"plan.pdf" is still attached', unanswered { composer.remove_attachment("plan.pdf") }.message
        assert_equal '"Roadmap.md" is still referenced', unanswered { composer.remove_reference("Roadmap.md") }.message
        assert_equal %w[remove-1 remove-1], clicks
      end

      # A page whose Remove, a form's button here, answers with one chip less.
      def losing_a_chip(slot, *names)
        left = names.dup
        app = lambda do |env|
          left.shift if env["REQUEST_METHOD"] == "POST"
          html = chips(slot, *left).gsub("type='button'", "type='submit'")
          [200, { "content-type" => "text/html" }, ["<html><body><form method='post'>#{html}</form></body></html>"]]
        end
        Capybara::Session.new(:rack_test, app).tap { |session| session.visit("/") }
      end

      test "a composer with two chips of one name takes one away and keeps the other" do
        names = %w[plan.pdf notes.pdf plan.pdf]
        attached = poetry_composer("body", session: losing_a_chip("composer-attachments", *names))
        referenced = poetry_composer("body", session: losing_a_chip("composer-references", *names))

        assert_same attached, attached.remove_attachment("plan.pdf")
        assert_equal %w[notes.pdf plan.pdf], attached.attachments
        assert_same referenced, referenced.remove_reference("plan.pdf")
        assert_equal %w[notes.pdf plan.pdf], referenced.references
      end

      test "a composer with no chip of the name given presses nothing and says which chips there are" do
        html = chips("composer-attachments", "old plan.pdf", "plan.pdf.bak") + chips("composer-references")
        composer = poetry_composer("body", session: written(html))
        said = lambda do |move, name|
          Capybara.using_wait_time(0) { assert_raises(Capybara::ElementNotFound) { composer.public_send(move, name) } }
        end

        assert_equal 'no chip "plan.pdf" - chips: ["old plan.pdf", "plan.pdf.bak"]',
                     said.call(:remove_attachment, "plan.pdf").message
        assert_equal 'no chip "Roadmap.md" - chips: []', said.call(:remove_reference, "Roadmap.md").message
        assert_empty clicks
      end

      # --- a select of one value, and of several ---

      test "a select says whether it takes several, and reads one value as text and several as a list" do
        read = lambda do |example|
          poetry_select(visit("select", example)).then { |select| [select.multiple?, select.value, select.text] }
        end

        assert_equal [false, "banana", "Banana"], read.call("valued")
        assert_equal [true, %w[cat dog], "Dog, Cat"], read.call("multiple")
        assert_equal [true, %w[cat kangaroo], "Cat, Kangaroo"], read.call("multiple_open")
      end

      # No script runs here, so a press changes nothing: what is read is
      # which options the tester pressed, and which it left alone.
      test "a select of several leaves alone an option already as asked, and presses one that is not" do
        select = poetry_select(visit("select", "multiple_open"))

        assert_same select, select.select_option("Cat"), "an option in the list is left alone"
        assert_same select, select.deselect_option("Dog"), "an option out of the list is left alone"
        assert_empty clicks
        assert_same select, select.select_option("Dog"), "the list stays open, so nothing is waited for"
        assert_same select, select.deselect_option("Kangaroo")
        assert_equal %w[select-item select-item], clicks
      end

      test "a closed select of several is opened before an option is added or let go" do
        select = poetry_select(visit("select", "multiple"))

        assert_includes unanswered { select.deselect_option("Dog") }.message, "[data-open]"
        assert_includes unanswered { select.select_option("Kangaroo") }.message, "[data-open]"
        assert_equal %w[select-trigger select-trigger], clicks
      end

      test "a select of one value presses the option it already holds and waits to close, and lets none go" do
        select = poetry_select(visit("select", "open"))

        assert_includes unanswered { select.select_option("Apple") }.message, "[data-closed]"
        assert_equal %w[select-item], clicks
        refused = assert_raises(Capybara::ExpectationNotMet) { select.deselect_option("Apple") }

        assert_equal "the select takes one value and lets none go - select another option in its place",
                     refused.message
        assert_equal %w[select-item], clicks, "and it pressed nothing to say so"
      end

      test "a combobox reads one value as text and several as a list" do
        value = ->(example) { poetry_combobox(visit("combobox", example)).value }

        assert_equal "", value.call("default")
        assert_kind_of String, value.call("valued")
        assert_predicate value.call("valued"), :present?
        assert_kind_of Array, value.call("multiple")
        assert_equal [], value.call("multiple_empty")
      end

      test "a combobox presses the button of the chip whose whole text is the one given, and names the chips" do
        chip = ->(text, at) { "<div data-slot='combobox-chip'>#{text}<button data-slot='remove-#{at}'></button></div>" }
        texts = ["Not Remix", "Remix", "Astro", "Astro"]
        combobox = poetry_combobox("body", session: written(texts.each_with_index.map(&chip).join))
        refused = lambda do |text|
          Capybara.using_wait_time(0) { assert_raises(Capybara::ElementNotFound) { combobox.remove_chip(text) } }
        end

        assert_equal "no chip \"Rem\" - chips: #{texts.inspect}", refused.call("Rem").message
        assert_kind_of Capybara::Ambiguous, refused.call("Astro"), "two chips of one text: neither is taken"
        assert_empty clicks
        assert_same combobox, combobox.remove_chip("Remix")
        assert_equal %w[remove-1], clicks
      end

      test "a combobox under a root that holds two is the first" do
        box = lambda do |name, state|
          "<div><button data-slot=\"combobox-trigger\" aria-controls=\"list-#{name}\">Pick</button>" \
            "<div data-slot=\"combobox-content\" id=\"content-#{name}\"#{state}>" \
            "<div id=\"list-#{name}\"></div></div></div>"
        end
        open = ->(html) { poetry_combobox("body", session: written(html)).open? }

        assert_equal [false, true], [open.call(box.call("a", "") + box.call("b", " data-open")),
                                     open.call(box.call("a", " data-open") + box.call("b", ""))]
      end

      test "a combobox with nothing to choose from holds the empty text" do
        html = '<div data-component="combobox"><select data-slot="combobox-native"></select></div>'

        assert_equal "", poetry_combobox("[data-component='combobox']", session: written(html)).value
      end

      # --- ids a selector has to quote ---

      # Ids an app writes that are not one word: a record's path, a form
      # field's name, a namespace, a number first, and every mark at once.
      IDS = ["user.plan", "user[plan]", "account:plan", "1st", "o'neil \"b\" c\\d"].freeze

      # A page holding what the ERB renders, where `given` is the id.
      def rendered(erb, given)
        written(ApplicationController.render(inline: erb, locals: { given: given }))
      end

      # The three popups a trigger names by id, closed or open, on a page each.
      def popups(open, given)
        items = "{ |box| box.with_item(value: 'free') { 'Free' } }"
        menu = "{ |box| box.with_trigger { 'Open' }; box.with_item { 'Free' } }"
        page = lambda do |call, rows|
          rendered("<%= #{call}(id: given, open: #{open}, 'aria-label': 'Plan') #{rows} %>", given)
        end
        [poetry_select("body", session: page.call("poetry_select", items)),
         poetry_combobox("body", session: page.call("poetry_combobox", items)),
         poetry_dropdown_menu("body", session: page.call("poetry_dropdown_menu", menu))]
      end

      test "a select, a combobox and a menu are found whatever id they were given" do
        IDS.each do |given|
          closed = popups(false, given)
          open = popups(true, given)

          assert_empty closed.select(&:open?), given
          assert_equal closed, closed.map(&:close), "#{given}: a closed one is left alone"
          assert_empty open.reject(&:open?), given
          assert_equal [%w[Free], %w[Free]], [open.first.options, open.last.items], given
          assert_same open.second, open.second.select_option("Free"), "#{given}: an option is found and pressed"
        end
      end

      test "tabs read the active panel whatever id the set and its value were given" do
        erb = "<%= poetry_tabs(id: given, label: 'Plan', default: given) { |tabs| " \
              "tabs.with_tab('Free', value: 'free') { 'Nothing to pay' }; " \
              "tabs.with_tab('Pro', value: given) { 'Ten a month' } } %>"
        read = IDS.map { |given| poetry_tabs("body", session: rendered(erb, given)).panel_text }

        assert_equal ["Ten a month"], read.uniq
      end

      # The popup is named by its own id: another one on the page, open or
      # closed, never answers for it.
      test "a popup beside the one asked for does not answer for it" do
        { "select" => "select", "combobox" => "combobox", "dropdown_menu" => "dropdown-menu" }.each do |name, slot|
          popup = lambda do |id, state|
            controlled = name == "combobox" ? "#{id}-list" : id
            "<div id=\"#{id}-root\"><button data-slot=\"#{slot}-trigger\" aria-controls=\"#{controlled}\">" \
              "Pick</button><div data-slot=\"#{slot}-content\" id=\"#{id}\" #{state}>" \
              "<div id=\"#{id}-list\"></div></div></div>"
          end
          beside = lambda do |mine, other|
            public_send(:"poetry_#{name}", "#mine-root",
                        session: written(popup.call("mine", mine) + popup.call("other", other)))
          end
          closed = beside.call("data-closed", "data-open data-side=\"bottom\"")

          refute_predicate closed, :open?, name
          assert_includes unanswered { closed.open }.message, "[data-slot='#{slot}-content'][data-open][data-side]"
          assert_includes unanswered { beside.call("", "data-closed").close }.message, "[data-closed]"
        end
      end

      # --- the registration guard ---

      # A session whose page answers the guard's script with what it is given.
      class Answering
        attr_reader :scripts

        def initialize(answer)
          @answer = answer
          @scripts = []
        end

        def evaluate_script(script)
          scripts << script
          @answer
        end
      end

      test "the guard lists the poetry controllers a page uses that the application named has not registered" do
        session = Answering.new({ "missing" => %w[poetry--core--menu], "registered" => 12 })

        assert_equal %w[poetry--core--menu], poetry_unregistered_controllers(session: session)
        assert_includes session.scripts.last, "const application = window.Stimulus;"
        assert_equal %w[poetry--core--menu],
                     poetry_unregistered_controllers(session: session, application: "window.App")
        assert_includes session.scripts.last, "const application = window.App;"
        assert_includes session.scripts.last, "no Stimulus application at window.App"
        assert_equal 2, session.scripts.last.scan('startsWith("poetry--")').size
        assert_raises(Capybara::NotSupportedByDriverError) { poetry_unregistered_controllers }
      end

      test "the guard stops on a page with no application, in the page's own words" do
        session = Answering.new({ "error" => "no Stimulus application at window.Stimulus" })
        error = assert_raises(RegistrationError) { poetry_unregistered_controllers(session: session) }

        assert_equal "no Stimulus application at window.Stimulus", error.message
      end

      test "the assertion passes with none missing, and fails the test with the count, the names and the fix" do
        missing = Answering.new({ "missing" => %w[poetry--core--menu poetry--core--tabs], "registered" => 12 })
        failure = assert_raises(Minitest::Assertion) { assert_poetry_controllers_registered(session: missing) }

        passed = assert_poetry_controllers_registered(session: Answering.new({ "missing" => [], "registered" => 12 }))

        assert_equal [true], [passed]
        assert_equal "2 poetry controller(s) on the page are not registered on the Stimulus application: " \
                     "poetry--core--menu, poetry--core--tabs (12 poetry controllers are). Check the importmap pins " \
                     "and that every poetry gem's register call runs in controllers/index.js.", failure.message
        assert_includes missing.scripts.last, "const application = window.Stimulus;"
        assert_raises(Capybara::NotSupportedByDriverError) { assert_poetry_controllers_registered }
      end

      test "the assertion fails on a page with no application, and raises where there is no test to fail" do
        absent = Answering.new({ "error" => "no Stimulus application at window.App", "missing" => [] })
        failure = assert_raises(Minitest::Assertion) do
          assert_poetry_controllers_registered(session: absent, application: "window.App")
        end
        host = Object.new.extend(Poetry::Ui::Testing)
        error = assert_raises(RegistrationError) { host.assert_poetry_controllers_registered(session: absent) }

        assert_equal "no Stimulus application at window.App", failure.message
        assert_includes absent.scripts.first, "const application = window.App;"
        assert_equal "no Stimulus application at window.App", error.message
      end

      test "the assertion fails a test whose flunk is private too" do
        host = Object.new.extend(Poetry::Ui::Testing)
        host.define_singleton_method(:flunk) { |message| raise ArgumentError, "flunked: #{message}" }
        host.singleton_class.send(:private, :flunk)
        error = assert_raises(ArgumentError) do
          host.assert_poetry_controllers_registered(session: Answering.new({ "error" => "no application" }))
        end

        assert_equal "flunked: no application", error.message
      end

      # --- the root, and the session ---

      test "a part that is not there is named, with the root as it was given" do
        page.visit("/previews/poetry/ui/tabs/default")
        by_text = assert_raises(Capybara::ElementNotFound) { poetry_select("body").text }
        by_node = assert_raises(Capybara::ElementNotFound) { poetry_select(page.find("body")).text }

        assert_equal 'no [data-slot=select-value] under "body" - is this the right component root?', by_text.message
        assert_equal "no [data-slot=select-value] under the given node - is this the right component root?",
                     by_node.message
      end

      test "a tester works on the session it is given, in place of the test's own" do
        other = Capybara::Session.new(:rack_test, Rails.application)
        root = lambda do |component, example = "default"|
          other.visit("/previews/poetry/ui/#{component}/#{example}")
          "[data-component='#{component}']"
        end

        assert_equal "comfortable", poetry_radio_group(root.call("radio_group"), session: other).value
        assert_equal "account", poetry_tabs(root.call("tabs"), session: other).active
        assert_equal 5, poetry_tree(root.call("tree"), session: other).rows.size
        assert_equal %w[shipping], poetry_accordion(root.call("accordion"), session: other).open
        assert_equal 3, poetry_data_table(root.call("data_table"), session: other).rows.size
        assert_equal "Select a fruit", poetry_select(root.call("select"), session: other).text
        assert_equal "true", poetry_checkbox(root.call("checkbox", "checked"), session: other).state
        assert_equal "Edit profile", poetry_dialog(root.call("dialog"), session: other).title
        assert_equal [true], [poetry_dropdown_menu(root.call("dropdown_menu", "open"), session: other).open?]
        assert_equal "", poetry_combobox(root.call("combobox"), session: other).value
        assert_equal :idle, poetry_composer(root.call("composer"), session: other).status
        assert_equal [false], [poetry_reorderable_list(root.call("reorderable_list"), session: other).busy?]
      end

      test "each of those testers reads the test's own page when it is given no session" do
        assert_equal "true", poetry_checkbox(visit("checkbox", "checked")).state
        assert_equal "Edit profile", poetry_dialog(visit("dialog")).title
        assert_equal [false], [poetry_dropdown_menu(visit("dropdown_menu")).open?]
        assert_equal "", poetry_combobox(visit("combobox")).value
        assert_equal :idle, poetry_composer(visit("composer")).status
        assert_equal [false], [poetry_reorderable_list(visit("reorderable_list")).busy?]
      end

      test "a host with no page of its own is read through Capybara's current session" do
        host = Object.new.extend(Poetry::Ui::Testing)
        app = Capybara.app
        Capybara.app = Rails.application
        Capybara.current_session.visit("/previews/poetry/ui/tabs/default")

        assert_equal "account", host.poetry_tabs("[data-component='tabs']").active
      ensure
        Capybara.reset_sessions!
        Capybara.app = app
      end
    end
  end
end
