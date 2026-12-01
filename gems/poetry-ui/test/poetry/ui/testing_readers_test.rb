# frozen_string_literal: true

require "test_helper"
require "capybara"
require "poetry/ui/testing"

module Poetry
  module Ui
    # What the testers read of a page the server rendered, before any
    # script has run: values, labels, what is chosen, open or selected,
    # and the errors that name what is there. Their interaction is proven
    # in a browser (rake test:testers); this holds the reading half, and
    # the no-op when a component is already as asked, in the default gate.
    class TestingReadersTest < ActiveSupport::TestCase
      include Poetry::Ui::Testing

      def page
        @page ||= Capybara::Session.new(:rack_test, Rails.application)
      end

      def visit(component, example = "default")
        page.visit("/previews/poetry/ui/#{component}/#{example}")
        "[data-component='#{component}']"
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
    end
  end
end
