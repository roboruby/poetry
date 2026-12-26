# frozen_string_literal: true

require "test_helper"

module Poetry
  module Ui
    # Which side a Table's head and cells take, held per theme. Each theme
    # named the left and the right, so where text runs right to left a
    # table was not the mirror of itself:
    #
    # 1. A heading's text. Pinned to the left, it sat at the far side of
    #    its column from the cells under it, which follow the direction.
    # 2. The padding a head or a cell drops when it holds a checkbox, so
    #    the select column is no wider than its box needs. Dropped on the
    #    right, it was dropped on the side a row starts from: the boxes
    #    stood against the table's edge.
    #
    # The pictures are drawn left to right and never saw either, and the
    # transcription-fidelity gate records a difference from the source
    # without knowing what it is for. Both were measured in Chrome under
    # dir="rtl", in each theme: with text-start a heading starts where its
    # column's cells start, with pe-0 a box keeps its distance from the
    # side its row starts from, and left to right not a pixel moves.
    # `rake test:testers` reads both in a browser, in the theme the
    # previews are built with.
    class ThemeTableRulesTest < ActiveSupport::TestCase
      THEMES = Dir[File.expand_path("../../../themes/*.css", __dir__)]
      BOX_HOLDERS = %w[.cn-table-head .cn-table-cell].freeze
      BOX_PADDING = "[&:has([role=checkbox])]:pe-0"

      def rule(css, selector)
        body = css[/^#{Regexp.escape(selector)} \{\n  @apply ([^\n]*);\n\}/, 1] or flunk "#{selector} missing"
        body.split
      end

      test "the theme roster is present" do
        assert_equal 9, THEMES.size
      end

      THEMES.each do |path|
        theme = File.basename(path, ".css")

        test "#{theme}: a .cn-table-head starts its text on the side text starts from" do
          head = rule(File.read(path), ".cn-table-head")

          assert_includes head, "text-start", "#{theme}: a heading has to follow the direction, as its cells do"
          refute_includes head, "text-left", "#{theme}: the left is the far side of a column read right to left"
        end

        test "#{theme}: a .cn-table-cell names no side for its text, so it follows the direction" do
          cell = rule(File.read(path), ".cn-table-cell")

          assert_empty cell.grep(/\Atext-(left|right|start|end|center)\z/), "#{theme}: a cell's text side is the page's"
        end

        BOX_HOLDERS.each do |selector|
          test "#{theme}: a #{selector} that holds a checkbox drops its padding on the side its row ends" do
            words = rule(File.read(path), selector)

            assert_includes words, BOX_PADDING, "#{theme}: the select column's box keeps the padding of the start side"
            refute_includes words, "[&:has([role=checkbox])]:pr-0",
                            "#{theme}: the right is the side a row starts from where text runs right to left"
          end
        end
      end
    end
  end
end
