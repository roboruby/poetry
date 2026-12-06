# frozen_string_literal: true

require "test_helper"

module Poetry
  module Charts
    # The scatter chart's own geometry and tooltip, by numbers worked out by
    # hand. The box is 610 by 300 under the default margin of 5: the y axis
    # takes 60 on the left and the x axis 30 at the bottom, so the plot runs
    # from 65 to 605 and from 5 to 265. The right side is set to the
    # default 5, so the room the last tick label gets when it is left out
    # does not move the plot.
    class ScatterGeometryTest < ViewComponent::TestCase
      ROWS = [{ x: -50, y: 100, z: 1 }, { x: 100, y: 400, z: 3 }].freeze
      CONFIG = { s: { label: "S", color: "var(--chart-1)" }, t: {} }.freeze

      # x from -50 to 150 in 540 (2.7 a unit), y from 0 to 400 in 260: the
      # domain reaches below zero when a value does.
      def test_points_stand_on_two_numeric_scales_that_reach_below_zero
        html = scatter

        assert_equal([%w[65 200], %w[470 5]], points(html).map { |point| [point["cx"], point["cy"]] })
        assert_equal [%w[65 -50], %w[200 0], %w[335 50], %w[470 100], %w[605 150]], ticks(html, "x")
        assert_equal([%w[265 0], %w[200 100], %w[135 200], %w[70 300], %w[5 400]],
                     html.css('[data-slot="chart-y-axis"] text').map { |text| [text["y"], text.text] })
      end

      def test_the_margin_given_moves_the_plot
        assert_equal %w[85 -50], ticks(scatter(margin: { left: 25 }), "x").first
      end

      # A query that found nothing: the axes still run, from 0 to 1.
      def test_a_scatter_with_no_rows_draws_its_axes_from_zero_to_one
        assert_equal [%w[65 0], %w[200 0.25], %w[335 0.5], %w[470 0.75], %w[605 1]], ticks(scatter(rows: []), "x")
      end

      # A series that brings no rows, on a chart that has none, draws
      # nothing beside the series that do.
      def test_a_series_with_no_rows_draws_no_points
        html = render_scatter(data: nil) do |chart|
          chart.with_scatter(key: :s)
          chart.with_scatter(key: :t, data: [{ x: 4, y: 4 }])
        end

        assert_equal([%w[t 605 5]], points(html).map { |point| [point["data-key"], point["cx"], point["cy"]] })
      end

      # The z axis maps its values onto the marker's AREA: 1 to 3 over 64 to
      # 144 gives areas of 64 and 144, radii sqrt(64/pi) and sqrt(144/pi).
      # Points of one z value all take the range's first area.
      def test_a_z_axis_sizes_the_points_by_area
        assert_equal %w[4.51 6.77], points(scatter(z_range: [64, 144])).pluck("r")
        level = ROWS.map { |row| row.merge(z: 2) }

        assert_equal %w[4.51 4.51], points(scatter(rows: level, z_range: [64, 144])).pluck("r")
      end

      def test_a_scatter_needs_both_axes
        { x: :with_y_axis, y: :with_x_axis }.each do |missing, axis|
          error = assert_raises(ArgumentError, "without #{missing}") do
            render_inline(ScatterChart::Component.new(data: ROWS, config: CONFIG)) do |chart|
              chart.public_send(axis, data_key: :x)
              chart.with_scatter(key: :s)
            end
          end

          assert_equal "a scatter chart needs with_x_axis(data_key:) and with_y_axis(data_key:)", error.message
        end
      end

      # What the browser is told about each point: where it is, its series'
      # name and color (the config's, else the series' variable), and its
      # values as written.
      def test_the_tooltip_is_told_each_point
        html = scatter(z_range: [64, 144]) do |chart|
          chart.with_scatter(key: :t, data: [{ x: 0, y: 0, z: 2 }])
          chart.with_scatter(key: :q, data: [{ x: 0, y: 0, z: 2 }])
        end
        payload = JSON.parse(html.css('script[data-slot="chart-coordinates"]').first.text)

        assert_equal %w[S S t q], payload["categories"]
        assert_equal ["var(--chart-1)", "var(--chart-1)", "var(--color-t)", "var(--color-q)"], payload["colors"]
        assert_equal [[65.0, 200.0], [470.0, 5.0], [200.0, 265.0], [200.0, 265.0]], payload["anchors"]
        assert_equal({ "x" => %w[-50 100 0 0], "y" => %w[100 400 0 0], "z" => %w[1 3 2 2] }, payload["values"])
      end

      # One row for each axis, named by its name: or its data key, the z
      # axis by its data key; the label and the indicators show unless
      # hidden.
      def test_the_tooltip_rows_are_the_axes
        html = scatter(z_range: [64, 144], x_name: "Height", tooltip: {})

        assert_equal %w[Height y z], html.css('[data-slot="chart-tooltip-name"]').map(&:text)
        assert_equal 1, html.css('[data-slot="chart-tooltip-label"]').length
        assert_equal 3, html.css('[data-slot="chart-tooltip-indicator"]').length
        assert_equal %w[x y], scatter(tooltip: {}).css('[data-slot="chart-tooltip-name"]').map(&:text)

        # Keys that are not the axes' own letters: the y row is named by
        # its data key, the z row by its.
        keyed = render_inline(ScatterChart::Component.new(data: [{ w: 1, h: 2, size: 3 }], config: CONFIG)) do |chart|
          chart.with_x_axis(data_key: :w, name: "Weight")
          chart.with_y_axis(data_key: :h)
          chart.with_z_axis(data_key: :size)
          chart.with_scatter(key: :s)
          chart.with_tooltip
        end

        assert_equal %w[Weight h size], keyed.css('[data-slot="chart-tooltip-name"]').map(&:text)

        hidden = scatter(tooltip: { hide_label: true, hide_indicator: true })

        assert_empty hidden.css('[data-slot="chart-tooltip-label"]')
        assert_empty hidden.css('[data-slot="chart-tooltip-indicator"]')
      end

      # Named by its label, else by its series: the config's label, else the
      # series' key, for a series the config names without a label or does
      # not name at all.
      def test_the_picture_is_named_by_its_label_or_its_series
        html = scatter do |chart|
          chart.with_scatter(key: :t, data: [])
          chart.with_scatter(key: :q, data: [])
        end

        assert_equal "Scatter chart: S, t, q", html.css('[data-slot="chart-svg"]').first["aria-label"]
        assert_equal "Heights", scatter(label: "Heights").css('[data-slot="chart-svg"]').first["aria-label"]
      end

      private

      def render_scatter(data: ROWS, margin: {}, **, &)
        render_inline(ScatterChart::Component.new(data:, config: CONFIG, id: "s", width: 610, height: 300,
                                                  margin: { right: 5 }.merge(margin), **)) do |chart|
          chart.with_x_axis(data_key: :x)
          chart.with_y_axis(data_key: :y)
          yield chart
        end
      end

      # The plain scatter: series s over the rows, with the axes, a z axis
      # over the range given and a tooltip with the options given.
      def scatter(rows: ROWS, z_range: nil, x_name: nil, tooltip: nil, **options)
        margin = { right: 5 }.merge(options.delete(:margin) || {})
        render_inline(ScatterChart::Component.new(data: rows, config: CONFIG, id: "s", width: 610, height: 300,
                                                  margin:, **options)) do |chart|
          chart.with_x_axis(data_key: :x, name: x_name)
          chart.with_y_axis(data_key: :y)
          chart.with_z_axis(data_key: :z, range: z_range) if z_range
          chart.with_scatter(key: :s)
          yield chart if block_given?
          chart.with_tooltip(**tooltip) if tooltip
        end
      end

      def points(html)
        html.css('[data-slot="chart-scatter-point"]')
      end

      def ticks(html, axis)
        html.css(%([data-slot="chart-#{axis}-axis"] text)).map { |text| [text[axis], text.text] }
      end
    end
  end
end
