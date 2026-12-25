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
      # An unavailable day, alone.
      UNAVAILABLE = %w[data-unavailable:text-muted-foreground data-unavailable:line-through
                       data-unavailable:pointer-events-none].freeze
      # An unavailable day that is in a second state with a fill of its own.
      UNAVAILABLE_ON_A_FILL = %w[data-today:data-unavailable:text-foreground
                                 data-range-middle:data-unavailable:text-foreground
                                 data-range-start:data-unavailable:text-primary-foreground
                                 data-range-end:data-unavailable:text-primary-foreground
                                 data-[selected]:data-unavailable:text-primary-foreground].freeze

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

        # An unavailable day keeps focus, so its text has to stay readable:
        # the muted colour on the page, struck through, at full strength,
        # and no pointer, so it never takes the hover fill of a day that
        # can be picked. The pointer rule lives here and not in the
        # dictionary: a class for it would sit on every day of every calendar.
        test "#{theme}: an unavailable day is muted and struck through, and takes no pointer" do
          utilities = rule(File.read(path), ".cn-calendar-day-button").split

          assert_empty UNAVAILABLE - utilities
          assert_empty(utilities.grep(/\Adata-unavailable:(opacity|bg)-/), "no fade and no fill of its own")
        end

        # On a day that already has a fill, muted text falls under 4.5:1
        # (on the muted fill of today and of a range's middle) or cannot be
        # read at all (on the primary fill of a chosen day and of a range's
        # ends): the text keeps that fill's own colour and the strike says
        # unavailable. A day that is disabled as well keeps the disabled
        # rule's half strength, and needs no rule here.
        test "#{theme}: an unavailable day that has a fill keeps that fill's text colour" do
          utilities = rule(File.read(path), ".cn-calendar-day-button").split

          assert_empty UNAVAILABLE_ON_A_FILL - utilities
        end
      end
    end
  end
end
