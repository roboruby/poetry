# frozen_string_literal: true

require "test_helper"

module Poetry
  module Charts
    # What the area chart takes from the parts it shares with the other
    # cartesian charts, by numbers worked out by hand: the reference marks
    # with their defaults, and the live wiring. The area chart is the chart
    # the shared parts' declarations are tried through when mutation
    # testing guards the others (tools/mutation/gems/poetry-charts.yml).
    #
    # The box is 610 by 300 under the default margin of 5; an x axis takes
    # 30 under the plot, and each side grows to 14 to hold half of Jan's
    # and Mar's labels, so the plot runs from 14 to 596 and from 5 to 265,
    # over values of 0 to 400. The months stand at 14, 305 and 596.
    class AreaChartSharedPartsTest < ViewComponent::TestCase
      ROWS = [{ month: "Jan", a: 100 }, { month: "Feb", a: 400 }, { month: "Mar", a: 200 }].freeze
      CONFIG = { a: { label: "A" } }.freeze
      REFRESH = "poetry--charts--live:updated->poetry--charts--tooltip#refresh"

      # A line at a value runs across the plot (200 at 135), one at a month
      # down it (Feb at 305), both dashed 3 3 by default; a band between two
      # months takes the plot's height, one between two values its width
      # (100 to 300, from 200 up to 70), at 0.15 by default; a dot is 8
      # across by default. None is labelled unless asked.
      def test_the_reference_marks_take_their_defaults
        group = render_area do |chart|
          chart.with_reference_line(y: 200)
          chart.with_reference_line(x: "Feb")
          chart.with_reference_area(x1: "Jan", x2: "Feb")
          chart.with_reference_area(y1: 100, y2: 300)
          chart.with_reference_dot(x: "Mar", y: 200)
        end.at_css('g[data-slot="chart-reference"]')

        assert_equal [["14", "596", "135", "135", "3 3"], ["305", "305", "5", "265", "3 3"]],
                     marks(group, "line", "x1", "x2", "y1", "y2", "stroke-dasharray")
        assert_equal [%w[14 5 291 260 0.15], %w[14 70 582 130 0.15]],
                     marks(group, "rect", "x", "y", "width", "height", "fill-opacity")
        assert_equal [%w[596 135 8]], marks(group, "circle", "cx", "cy", "r")
        assert_empty group.css("text")
      end

      def test_a_reference_line_with_neither_x_nor_y_is_refused
        error = assert_raises(ArgumentError) { render_area { |chart| chart.with_reference_line(label: "where?") } }

        assert_equal "a reference line needs x: or y:", error.message
      end

      # The tooltip re-reads its rows when a live chart updates: only a
      # chart that is both live and has a tooltip wires that.
      def test_the_tooltip_refreshes_on_a_live_update_only_when_both_are_on
        assert_includes frame_actions(live: true, tooltip: true), REFRESH
        refute_includes frame_actions(live: true, tooltip: false), REFRESH
        refute_includes frame_actions(live: false, tooltip: true), REFRESH
      end

      private

      def render_area(**)
        render_inline(AreaChart::Component.new(data: ROWS, config: CONFIG, id: "a", width: 610, height: 300,
                                               animate: false, **)) do |chart|
          chart.with_x_axis(data_key: :month)
          chart.with_area(data_key: :a)
          yield chart if block_given?
        end
      end

      def marks(group, name, *attributes)
        group.css(name).map { |mark| attributes.map { |attribute| mark[attribute] } }
      end

      def frame_actions(live:, tooltip:)
        html = render_area(live: live) { |chart| chart.with_tooltip if tooltip }
        html.at_css("[data-controller]")["data-action"].to_s
      end
    end
  end
end
