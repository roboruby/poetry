# frozen_string_literal: true

require "test_helper"

module Poetry
  module Ui
    # What a day button looks like when it is in two states at once, held
    # per theme. The day's states ride one rule (.cn-calendar-day-button),
    # and where two of them set the same property the build's order, or a
    # selector's weight, decides which shows. The pairs a person meets are
    # decided here on purpose: each names both states in one selector, so
    # it outweighs either state's own rule whatever order they are written in.
    class ThemeCalendarRulesTest < ActiveSupport::TestCase
      THEMES = Dir[File.expand_path("../../../themes/*.css", __dir__)]

      def rule(css, selector)
        css[/^#{Regexp.escape(selector)} \{\n  @apply ([^\n]*);\n\}/, 1] or flunk "#{selector} missing"
      end

      test "the theme roster is present" do
        assert_equal 9, THEMES.size
      end

      THEMES.each do |path|
        theme = File.basename(path, ".css")

        # A chosen day is drawn again where it fills a neighbouring month's
        # first or last week: with several months, in the grid beside its
        # own. The outside rule's muted text on the chosen fill falls short
        # of 4.5:1 in light and in dark, and the accessibility walk says so.
        test "#{theme}: a chosen day that fills a neighbouring month's week keeps the chosen fill's text" do
          utilities = rule(File.read(path), ".cn-calendar-day-button").split

          assert_includes utilities, "data-outside:data-[selected]:text-primary-foreground"
          assert_includes utilities, "data-outside:text-muted-foreground"
          assert_includes utilities, "data-selected:bg-primary"
        end
      end
    end
  end
end
