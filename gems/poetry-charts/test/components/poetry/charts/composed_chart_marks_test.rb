# frozen_string_literal: true

require "test_helper"

module Poetry
  module Charts
    # The composed chart's own marks and axes, by numbers worked out by
    # hand. The box is 610 by 300 under the default margin of 5; an x axis
    # takes 30 under the plot and a y axis 60 on its left. Three months
    # give bands of a third of the plot, each trimmed by a tenth of its
    # band on both sides.
    class ComposedChartMarksTest < ViewComponent::TestCase
      ROWS = [
        { month: "Jan", a: 100, b: 50 }, { month: "Feb", a: 400, b: 100 }, { month: "Mar", a: 200, b: nil }
      ].freeze
      CONFIG = { a: { label: "A" }, b: {} }.freeze

      # Two bars without a stack stand side by side in the band: 160 less a
      # gap of 4, so 78 each, a from 25 and b from 107. The plot runs from 5
      # to 295 over 0 to 400.
      def test_bars_without_a_stack_stand_side_by_side
        html = render_composed do |chart|
          chart.with_bar(data_key: :a)
          chart.with_bar(data_key: :b)
        end

        assert_equal ["M25,222.5L103,222.5L103,295L25,295Z", "M107,258.75L185,258.75L185,295L107,295Z"],
                     paths(html).values_at(0, 3)
      end

      # Two bars of one stack share the whole slot, b on a: the totals
      # reach 500, so the domain runs to 600.
      def test_bars_of_one_stack_share_the_slot
        html = render_composed do |chart|
          chart.with_bar(data_key: :a, stack: :total)
          chart.with_bar(data_key: :b, stack: :total)
        end

        assert_equal ["M25,246.67L185,246.67L185,295L25,295Z", "M25,222.5L185,222.5L185,246.67L25,246.67Z"],
                     paths(html).values_at(0, 3)
      end

      def test_the_margin_given_moves_the_plot
        html = render_composed(margin: { left: 25 }) { |chart| chart.with_bar(data_key: :a) }

        assert_equal "M44.33,222.5L199.33,222.5L199.33,295L44.33,295Z", paths(html).first
      end

      # A y axis shows its own count of ticks: three by default over the
      # line's 0 to 100, five when asked. A line's dots stand on its points
      # at the band centers (155, 335, 515) and skip a month with no value.
      def test_the_y_axis_ticks_and_the_line_dots
        html = render_composed do |chart|
          chart.with_x_axis(data_key: :month)
          chart.with_y_axis
          chart.with_line(data_key: :b, dots: true)
        end

        ticks = html.css('[data-slot="chart-y-axis"] text').map { |text| [text["x"], text["y"], text.text] }
        dots = html.css('[data-slot="chart-dot"]').map { |dot| [dot["cx"], dot["cy"]] }

        assert_equal [%w[57 265 0], %w[57 135 50], %w[57 5 100]], ticks
        assert_equal [%w[155 135], %w[335 5]], dots
      end

      # Each axis's ticks go through its formatter when it has one.
      def test_the_axes_write_their_ticks_through_their_formatters
        html = render_composed do |chart|
          chart.with_x_axis(data_key: :month, tick_formatter: lambda(&:upcase))
          chart.with_y_axis(tick_count: 5, tick_formatter: ->(value) { format("%dk", value / 100) })
          chart.with_area(data_key: :a)
        end

        assert_equal %w[JAN FEB MAR], html.css('[data-slot="chart-x-axis"] text').map(&:text)
        assert_equal %w[0k 1k 2k 3k 4k], html.css('[data-slot="chart-y-axis"] text').map(&:text)
      end

      # An area with gradient: fills through its own gradient, named from
      # the chart's scope; one without, through its color variable.
      def test_an_area_fills_through_its_gradient_or_its_color
        html = render_composed do |chart|
          chart.with_area(data_key: :a, gradient: true)
          chart.with_area(data_key: :b)
        end

        assert_equal ["chart-c-fill-a"], html.css("linearGradient").pluck("id")
        assert_equal ["url(#chart-c-fill-a)", "var(--color-b)"], html.css('[data-slot="chart-area"]').pluck("fill")
      end

      def test_an_unknown_curve_is_refused
        error = assert_raises(ArgumentError) do
          render_composed { |chart| chart.with_line(data_key: :a, curve: :wiggly) }
        end

        assert_equal "unknown curve :wiggly", error.message
      end

      def test_the_picture_is_named_as_a_composed_chart
        html = render_composed do |chart|
          chart.with_area(data_key: :a)
          chart.with_bar(data_key: :b)
        end

        assert_equal "Composed chart: A, b", html.css('[data-slot="chart-svg"]').first["aria-label"]
      end

      private

      def render_composed(**, &)
        render_inline(ComposedChart::Component.new(data: ROWS, config: CONFIG, id: "c", width: 610, height: 300,
                                                   animate: false, **), &)
      end

      def paths(html)
        html.css('[data-slot="chart-bar"]').pluck("d")
      end
    end
  end
end
