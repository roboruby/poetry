# frozen_string_literal: true

require "test_helper"

module Poetry
  module Charts
    # The whiskers by their numbers: a cap, a stem and a cap about each
    # point that has an error. Worked out by hand on a box of 610 by 300
    # with an x axis, where the plot runs from 5 to 605 and from 5 to 265
    # and a domain of 0 to 400 puts 50 at y 232.5, 150 at 167.5, 300 at 70
    # and 400 at 5. Both sides are set to the default 5, so the room the
    # end labels get when a side is left out does not move the plot.
    class ErrorBarsTest < ViewComponent::TestCase
      ROWS = [
        { month: "Jan", a: 100, err: 50 },
        { month: "Feb", a: 400, err: [100, 0] },
        { month: "Mar", a: 200 }
      ].freeze
      CONFIG = { a: { label: "A", color: "var(--chart-1)" } }.freeze

      # One number reaches as far below as above; a pair is below, then
      # above. March has no error and no whisker. A line's points stand at
      # 5, 305 and 605, and a cap is 5 wide.
      def test_a_lines_whisker_is_a_cap_a_stem_and_a_cap_about_its_point
        whiskers = whiskers_of(LineChart::Component) { |chart| chart.with_line(data_key: :a, error_key: :err) }

        assert_equal ["M2.5,232.5H7.5M5,232.5V167.5M2.5,167.5H7.5", "M302.5,70H307.5M305,70V5M302.5,5H307.5"], whiskers
      end

      def test_the_caps_are_as_wide_as_asked
        wide = whiskers_of(LineChart::Component) do |chart|
          chart.with_line(data_key: :a, error_key: :err, error_width: 20)
        end

        assert_equal "M-5,232.5H15M5,232.5V167.5M-5,167.5H15", wide.first
      end

      # A band of 200 holds a bar from 25 to 185: its middle is 105.
      def test_a_bars_whisker_stands_on_the_bars_middle
        whiskers = whiskers_of(BarChart::Component) { |chart| chart.with_bar(data_key: :a, error_key: :err) }

        assert_equal ["M102.5,232.5H107.5M105,232.5V167.5M102.5,167.5H107.5", "M302.5,70H307.5M305,70V5M302.5,5H307.5"],
                     whiskers
      end

      private

      def whiskers_of(family, &)
        html = render_inline(family.new(data: ROWS, config: CONFIG, id: "whiskers", width: 610, height: 300,
                                        margin: { left: 5, right: 5 })) do |chart|
          chart.with_x_axis(data_key: :month)
          yield(chart)
        end
        html.css('g[data-slot="chart-error-bars"] path').pluck("d")
      end
    end
  end
end
