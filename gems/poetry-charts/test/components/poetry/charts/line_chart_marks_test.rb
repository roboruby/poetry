# frozen_string_literal: true

require "test_helper"

module Poetry
  module Charts
    # The line chart's own marks, axes and live description, by numbers
    # worked out by hand. The box is 610 by 300 under the default margin
    # of 5; an x axis takes 30 under the plot and a y axis 60 on its left.
    # Three months stand at the plot's two ends and its middle.
    class LineChartMarksTest < ViewComponent::TestCase
      ROWS = [
        { month: "Jan", a: 100, b: 50 }, { month: "Feb", a: 400, b: 12.5 }, { month: "Mar", a: 200, b: 100 }
      ].freeze
      CONFIG = { a: { label: "A" }, b: {} }.freeze

      # Lines never stack: b's points stand at its own values over 0 to
      # 400 on a plot from 5 to 295, 258.75, 285.94 and 222.5, at x 5, 305
      # and 605. Its labels stand 12 above them, whole numbers bare.
      def test_lines_stand_at_their_own_values_and_label_them
        html = render_line do |chart|
          chart.with_line(data_key: :a)
          chart.with_line(data_key: :b, dots: true, labels: true)
        end
        dots = html.css('[data-slot="chart-dot"]').map { |dot| [dot["cx"], dot["cy"]] }
        labels = html.css('[data-slot="chart-labels"] text').map { |text| [text["x"], text["y"], text.text] }

        assert_equal [%w[5 258.75], %w[305 285.94], %w[605 222.5]], dots
        assert_equal [%w[5 246.75 50], %w[305 273.94 12.5], %w[605 210.5 100]], labels
      end

      # With both axes the plot runs from 65 to 596 (the right side grows
      # to 14 to hold half of MAR's label) and from 5 to 265; the
      # y axis shows three ticks of b's 0 to 100 by default.
      def test_the_axes_ticks_and_their_formatters
        html = render_line do |chart|
          chart.with_x_axis(data_key: :month, tick_formatter: lambda(&:upcase))
          chart.with_y_axis
          chart.with_line(data_key: :b)
        end
        formatted = render_line do |chart|
          chart.with_y_axis(tick_formatter: ->(value) { "#{value.to_i}u" })
          chart.with_line(data_key: :b)
        end

        x_ticks = html.css('[data-slot="chart-x-axis"] text').map { |text| [text["x"], text.text] }
        y_ticks = html.css('[data-slot="chart-y-axis"] text').map { |text| [text["x"], text["y"], text.text] }

        assert_equal [%w[65 JAN], %w[330.5 FEB], %w[596 MAR]], x_ticks
        assert_equal [%w[57 265 0], %w[57 135 50], %w[57 5 100]], y_ticks
        assert_equal %w[0u 50u 100u], formatted.css('[data-slot="chart-y-axis"] text').map(&:text)
      end

      def test_the_picture_is_named_as_a_line_chart
        html = render_line do |chart|
          chart.with_line(data_key: :a)
          chart.with_line(data_key: :b)
        end

        assert_equal "Line chart: A, b", html.css('[data-slot="chart-svg"]').first["aria-label"]
      end

      # What a live chart tells the browser to redraw by: its series and
      # curve, the axes it has, a point scale, and whether it shows a
      # category axis.
      def test_a_live_line_chart_describes_its_series_and_axes
        live = live_payload do |chart|
          chart.with_x_axis(data_key: :month)
          chart.with_y_axis
          chart.with_line(data_key: :a)
        end
        bare = live_payload { |chart| chart.with_line(data_key: :a) }

        assert_equal [{ "key" => "a", "dataKey" => "a", "curve" => "natural" }], live.dig("spec", "series")
        assert_equal({ "x" => { "dataKey" => "month" }, "y" => { "tickCount" => 3 } }, live.dig("spec", "axes"))
        assert_equal ["point", true], live["frame"].values_at("xScaleType", "categoryAxis")
        assert_empty(bare.dig("spec", "axes"))
        assert_equal ["point", false], bare["frame"].values_at("xScaleType", "categoryAxis")
      end

      private

      def render_line(**, &)
        render_inline(LineChart::Component.new(data: ROWS, config: CONFIG, id: "l", width: 610, height: 300,
                                               animate: false, **), &)
      end

      def live_payload(&)
        JSON.parse(render_line(live: true, &).css('script[data-slot="chart-live-payload"]').first.text)
      end
    end
  end
end
