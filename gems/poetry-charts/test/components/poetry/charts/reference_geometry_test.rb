# frozen_string_literal: true

require "test_helper"

module Poetry
  module Charts
    # The reference marks by their numbers. Worked out by hand on a box of
    # 610 by 300 with an x axis: the plot runs from 5 to 605 and from 5 to
    # 265, a line's three categories stand at 5, 305 and 605, and a domain
    # of 0 to 400 puts 100 at y 200, 200 at 135 and 300 at 70. Both sides
    # are set to the default 5, so the room the end labels get when a side
    # is left out does not move the plot.
    class ReferenceGeometryTest < ViewComponent::TestCase
      ROWS = [{ month: "Jan", a: 100 }, { month: "Feb", a: 400 }, { month: "Mar", a: 200 }].freeze
      CONFIG = { a: { label: "A", color: "var(--chart-1)" } }.freeze

      # -- lines ----------------------------------------------------------------

      # Named 4 in from its right end and 6 above it.
      def test_a_rule_at_a_value_crosses_the_plot_and_is_named_above_its_right_end
        group = marks { |chart| chart.with_reference_line(y: 200, label: "avg") }
        text = group.css("text").first

        assert_equal "true", group["aria-hidden"]
        assert_equal ["5", "605", "135", "135", "3 3"],
                     read(group.css("line").first, "x1", "x2", "y1", "y2", "stroke-dasharray")
        assert_equal %w[avg 601 129 end], [text.text, *read(text, "x", "y", "text-anchor")]
      end

      def test_a_rule_at_a_category_runs_the_plots_height
        group = marks do |chart|
          chart.with_reference_line(x: "Feb", stroke_dasharray: "1 2")
          chart.with_reference_line(x: "Mar", label: "last")
        end

        assert_equal ["305", "305", "5", "265", "1 2"],
                     read(group.css("line").first, "x1", "x2", "y1", "y2", "stroke-dasharray")
        assert_equal 1, group.css("text").length
      end

      # The plot's top is at 5: a name 6 above it would stand outside the
      # picture, which cuts it off. It stands 14 under the top, 4 beside
      # the rule, on the side with more room: the right up to the plot's
      # middle (305), the left past it.
      def test_a_rule_at_a_category_is_named_beside_it_under_the_plots_top
        group = marks do |chart|
          chart.with_reference_line(x: "Jan", label: "first")
          chart.with_reference_line(x: "Feb", label: "middle")
          chart.with_reference_line(x: "Mar", label: "last")
        end
        names = group.css("text").map { |text| [text.text, *read(text, "x", "y", "text-anchor")] }

        assert_equal [%w[first 9 19 start], %w[middle 309 19 start], %w[last 601 19 end]], names
      end

      # 400 is the plot's top: the rule's name goes under it, 14 down.
      def test_a_rule_at_the_top_of_the_plot_is_named_under_it
        text = marks { |chart| chart.with_reference_line(y: 400, label: "most") }.css("text").first

        assert_equal %w[most 601 19 end], [text.text, *read(text, "x", "y", "text-anchor")]
      end

      def test_a_rule_given_neither_a_category_nor_a_value_is_refused
        error = assert_raises(ArgumentError) { marks(&:with_reference_line) }

        assert_equal "a reference line needs x: or y:", error.message
      end

      # -- areas ----------------------------------------------------------------

      # An edge not given is the plot's own, and the edges may come in
      # either order.
      def test_an_area_reaches_the_plots_edge_where_no_edge_is_given
        group = marks do |chart|
          chart.with_reference_area(y1: 100, y2: 300)
          chart.with_reference_area(x1: "Feb", x2: "Jan")
          chart.with_reference_area(x1: "Feb", y2: 100, fill_opacity: "0.5")
        end
        areas = group.css("rect").map { |rect| read(rect, "x", "y", "width", "height", "fill-opacity") }

        assert_equal [%w[5 70 600 130 0.15], %w[5 5 300 260 0.15], %w[305 200 300 65 0.5]], areas
        assert_empty group.css("text")
      end

      # Values of -100 to 300 put 0 at y 200 and 200 at 70.
      def test_an_areas_missing_bottom_is_the_plots_and_not_the_zero_line
        rows = [{ month: "Jan", a: -100 }, { month: "Feb", a: 300 }, { month: "Mar", a: 100 }]
        area = marks(rows: rows) { |chart| chart.with_reference_area(y2: 200) }.css("rect").first

        assert_equal %w[5 70 600 195], read(area, "x", "y", "width", "height")
      end

      # From 305 to 605 and from 200 to 265: named at 455, 14 under 200.
      def test_an_area_is_named_in_its_middle_under_its_top_edge
        group = marks { |chart| chart.with_reference_area(x1: "Feb", y2: 100, label: "late") }
        text = group.css("text").first

        assert_equal %w[late 455 214 middle], [text.text, *read(text, "x", "y", "text-anchor")]
        assert_equal 1, group.css("rect").length
      end

      # -- dots -----------------------------------------------------------------

      # Named 6 above the dot's top: 70 - 8 - 6.
      def test_a_dot_stands_at_its_category_and_value_and_is_named_above_itself
        group = marks do |chart|
          chart.with_reference_dot(x: "Feb", y: 300, label: "top")
          chart.with_reference_dot(x: "Jan", y: 100, r: "3")
        end
        names = group.css("text").map { |text| [text.text, *read(text, "x", "y", "text-anchor")] }

        assert_equal([%w[305 70 8], %w[5 200 3]], group.css("circle").map { |dot| read(dot, "cx", "cy", "r") })
        assert_equal [%w[top 305 56 middle]], names
      end

      # A dot at 400 stands on the plot's top (5): its name goes 14 under
      # it, at 5 + 8 + 14. One of radius 47 at 300 has its top 18 under
      # the plot's (70 - 47 = 23), just room for a name 12 high and 6 off.
      def test_a_dot_with_no_room_above_it_is_named_under_it
        group = marks do |chart|
          chart.with_reference_dot(x: "Feb", y: 400, label: "peak")
          chart.with_reference_dot(x: "Mar", y: 300, r: 47, label: "wide")
        end
        names = group.css("text").map { |text| [text.text, *read(text, "x", "y")] }

        assert_equal [%w[peak 305 27], %w[wide 605 17]], names
      end

      # -- bars -----------------------------------------------------------------

      # A band of 200: January's middle is 105.
      def test_a_rule_on_bars_stands_on_the_bands_middle
        group = marks(BarChart::Component, :with_bar) { |chart| chart.with_reference_line(x: "Jan") }

        assert_equal %w[105 105 5 265], read(group.css("line").first, "x1", "x2", "y1", "y2")
      end

      def test_bars_that_run_sideways_refuse_reference_marks
        sideways = BarChart::Component.new(data: ROWS, config: CONFIG, id: "marks", orientation: :horizontal)
        error = assert_raises(ArgumentError) do
          render_inline(sideways) do |chart|
            chart.with_y_axis(data_key: :month)
            chart.with_bar(data_key: :a)
            chart.with_reference_line(x: "Jan")
          end
        end

        assert_equal "reference marks support vertical layouts only", error.message
      end

      private

      def marks(family = LineChart::Component, series = :with_line, rows: ROWS, &block)
        html = render_inline(family.new(data: rows, config: CONFIG, id: "marks", width: 610, height: 300,
                                        margin: { left: 5, right: 5 })) do |chart|
          chart.with_x_axis(data_key: :month)
          chart.public_send(series, data_key: :a)
          yield(chart)
        end
        html.css('g[data-slot="chart-reference"]').first
      end

      def read(node, *names)
        names.map { |name| node[name] }
      end
    end
  end
end
