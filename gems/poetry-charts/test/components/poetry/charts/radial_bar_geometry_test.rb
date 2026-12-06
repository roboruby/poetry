# frozen_string_literal: true

require "test_helper"

module Poetry
  module Charts
    # The radial bar chart's own geometry, by numbers worked out by hand.
    # The box is 210 by 210 under the default margin of 5, so the center is
    # 105, 105 and the largest radius 100: the rings run from 20 to 80, and
    # three rows give bands of 20 trimmed by 2 on each side (22-38, 42-58,
    # 62-78, centerlines 30, 50 and 70). A bar's sector reads
    # "cx cy inner outer start end" in degrees, counterclockwise from 3
    # o'clock.
    class RadialBarGeometryTest < ViewComponent::TestCase
      ROWS = [{ name: "a", v: 100, w: 50 }, { name: "b", v: 50, w: 25 }, { name: "c", v: 25, w: 100 }].freeze
      CONFIG = { v: { label: "Visits", color: "var(--chart-1)" }, w: { label: "W" } }.freeze
      HALF = { start_angle: 180, end_angle: 0 }.freeze
      SPOKE_ENDS = %w[x1 y1 x2 y2].freeze
      # A row given as an object that answers to_h, as a query's result can be.
      Row = Data.define(:name, :v)

      # The largest value closes the span; the others sweep in proportion.
      def test_each_row_is_a_ring_swept_by_its_value
        assert_equal ["105 105 22 38 0 360", "105 105 42 58 0 180", "105 105 62 78 0 90"], sectors(bars(:v))
      end

      # Rows given as objects are read by their fields, as hashes are.
      def test_rows_given_as_objects_draw_the_same_rings
        rows = ROWS.map { |row| Row.new(name: row[:name], v: row[:v]) }

        assert_equal ["105 105 22 38 0 360", "105 105 42 58 0 180", "105 105 62 78 0 90"],
                     sectors(render_chart(rows:) { |chart| chart.with_radial_bar(data_key: :v) })
      end

      # A radius passed as nil is the default one: a fifth and four fifths
      # of the largest radius.
      def test_radii_given_as_nil_are_the_default_ones
        assert_equal ["105 105 22 38 0 360", "105 105 42 58 0 180", "105 105 62 78 0 90"],
                     sectors(bars(:v, inner_radius: nil, outer_radius: nil))
      end

      def test_max_value_is_the_value_that_closes_the_span
        assert_equal ["105 105 22 38 0 180", "105 105 42 58 0 90", "105 105 62 78 0 45"],
                     sectors(bars(:v, max_value: 200))
      end

      # From 180 to 0: a half gauge, swept clockwise over the top.
      def test_a_half_gauge_sweeps_from_its_start_toward_its_end
        assert_equal ["105 105 22 38 180 0", "105 105 42 58 180 90", "105 105 62 78 180 135"],
                     sectors(bars(:v, **HALF))
      end

      # 100 over a max_value of 50 would sweep twice the span: it fills the
      # span and no more, whichever way the span runs.
      def test_a_value_over_max_value_stops_at_the_end_of_the_span
        assert_equal ["105 105 22 38 180 0", "105 105 42 58 180 0", "105 105 62 78 180 90"],
                     sectors(bars(:v, max_value: 50, **HALF))
        assert_equal ["105 105 22 38 0 360", "105 105 42 58 0 360", "105 105 62 78 0 180"],
                     sectors(bars(:v, max_value: 50))
      end

      # The second series of a stack starts where the first ended on the
      # same ring, and stops at the end of the span.
      def test_a_stack_continues_each_ring_and_stops_at_the_end
        html = render_chart(max_value: 100) do |chart|
          chart.with_radial_bar(data_key: :v, stack: :total)
          chart.with_radial_bar(data_key: :w, stack: :total)
        end

        assert_equal ["105 105 22 38 0 360", "105 105 42 58 0 180", "105 105 62 78 0 90",
                      "105 105 22 38 360 360", "105 105 42 58 180 270", "105 105 62 78 90 360"], sectors(html)
      end

      # Without a stack each series starts at the beginning of the span, on
      # the largest value of any series (here 100).
      def test_series_without_a_stack_each_start_at_the_beginning
        html = render_chart do |chart|
          chart.with_radial_bar(data_key: :v)
          chart.with_radial_bar(data_key: :w)
        end

        assert_equal ["105 105 22 38 0 180", "105 105 42 58 0 90", "105 105 62 78 0 360"], sectors(html).last(3)
      end

      # The track is the whole half gauge behind each ring: from the outer
      # edge at 180 (67, 105) over the top to 0 (143, 105), in to the inner
      # edge (127, 105) and back over it to (83, 105).
      def test_a_background_is_the_whole_span_behind_its_ring
        html = render_chart(**HALF) { |chart| chart.with_radial_bar(data_key: :v, background: true) }

        assert_equal ["M67,105A38,38,0,0,1,143,105L127,105A22,22,0,0,0,83,105Z",
                      "M47,105A58,58,0,0,1,163,105L147,105A42,42,0,0,0,63,105Z",
                      "M27,105A78,78,0,0,1,183,105L167,105A62,62,0,0,0,43,105Z"],
                     html.css('[data-slot="chart-radial-background"]').pluck("d")
      end

      # A row's color_key value first, then the series' color in the config,
      # then the series' color variable, for a series the config names
      # without a color or does not name at all.
      def test_a_ring_is_filled_by_its_row_then_its_config_then_its_variable
        html = render_chart(rows: [{ name: "a", v: 1, w: 1, u: 1, fill: "#abc" }]) do |chart|
          chart.with_radial_bar(data_key: :v, color_key: nil)
          chart.with_radial_bar(data_key: :w, color_key: nil)
          chart.with_radial_bar(data_key: :u, color_key: nil)
          chart.with_radial_bar(data_key: :v)
        end

        assert_equal ["var(--chart-1)", "var(--color-w)", "var(--color-u)", "#abc"],
                     html.css('[data-slot="chart-radial-bar"]').pluck("fill")
      end

      def test_a_row_color_that_could_break_out_of_its_attribute_is_refused
        error = assert_raises(ArgumentError) do
          render_chart(rows: [{ name: "a", v: 1, fill: "red;}x{" }]) { |chart| chart.with_radial_bar(data_key: :v) }
        end

        assert_equal 'radial fill "red;}x{" is not CSS-safe', error.message
      end

      # A label stands 9 along its ring's centerline from where the bar
      # starts, turned along the sweep; where that would read upside down
      # it is turned half round and ends at that point instead. From 0 the
      # labels run up the right side (turned from about -107 to 73); from
      # 90 along the top (from about 163 to -17); on a half gauge from 180
      # up the left side, which reads as it is.
      def test_inside_start_labels_follow_the_sweep_and_stay_upright
        assert_equal [%w[133.66 96.13 end 72.81], %w[154.19 96.05 end 79.69], %w[174.42 96.02 end 82.63]],
                     labels(labelled)
        assert_equal [%w[96.13 76.34 end -17.19], %w[96.05 55.81 end -10.31], %w[96.02 35.58 end -7.37]],
                     labels(labelled(start_angle: 90))
        assert_equal [%w[76.34 96.13 start -72.81], %w[55.81 96.05 start -79.69], %w[35.58 96.02 start -82.63]],
                     labels(labelled(**HALF))
      end

      # The grid's circles ride the ring centerlines; its spokes stand at
      # the value ticks, ten steps to the largest value of 100: tick 0 at
      # 0 degrees, 10 at 36, 20 at 72, each from radius 20 to 80.
      def test_the_grid_spokes_stand_at_the_value_ticks
        html = render_chart do |chart|
          chart.with_radial_bar(data_key: :v)
          chart.with_polar_grid
        end

        assert_equal %w[30 50 70], html.css('[data-slot="chart-polar-grid"] circle').pluck("r")
        assert_equal 11, spokes(html).length
        assert_equal [%w[125 105 185 105], %w[121.18 93.24 169.72 57.98], %w[111.18 85.98 129.72 28.92]],
                     spokes(html).first(3)
      end

      # On a half gauge the first tick is at 180, the middle one (50) at 90
      # and the last (100) at 0.
      def test_a_half_gauge_spokes_run_from_its_start
        html = render_chart(**HALF) do |chart|
          chart.with_radial_bar(data_key: :v)
          chart.with_polar_grid
        end

        assert_equal [%w[85 105 25 105], %w[105 85 105 25], %w[125 105 185 105]], spokes(html).values_at(0, 5, 10)
      end

      # The ticks step by 1, 2 or 5 times a power of ten, so that about ten
      # steps reach the maximum: 80 by 10 (9 spokes), 50 by 5 (11), 20 by 2
      # (11). A tenth of the maximum that is exactly the square root of 50,
      # 10 or 2 takes the larger step: 10*sqrt(50) by 10 (0 to 70, 8
      # spokes), 10*sqrt(10) by 5 (0 to 30, 7), 10*sqrt(2) by 2 (0 to 14, 8).
      def test_the_spokes_step_by_one_two_or_five
        counts = [80, 50, 20, Math.sqrt(50) * 10, Math.sqrt(10) * 10, Math.sqrt(2) * 10].map do |max|
          html = render_chart(max_value: max) do |chart|
            chart.with_radial_bar(data_key: :v)
            chart.with_polar_grid
          end
          spokes(html).length
        end

        assert_equal [9, 11, 11, 8, 7, 8], counts
      end

      # No bars: the grid still stands, its spokes over a maximum of 1.
      def test_a_chart_with_no_bars_still_draws_its_grid
        html = render_chart(&:with_polar_grid)

        assert_equal %w[30 50 70], html.css('[data-slot="chart-polar-grid"] circle').pluck("r")
        assert_equal 11, spokes(html).length
        assert_equal %w[121.18 93.24 169.72 57.98], spokes(html)[1]
      end

      # The tooltip points at the middle of each bar: half way across its
      # ring and half way along its sweep. On the half gauge: 30 at 90,
      # 50 at 135, 70 at 157.5.
      def test_the_tooltip_points_at_the_middle_of_each_bar
        html = render_chart(**HALF) do |chart|
          chart.with_radial_bar(data_key: :v)
          chart.with_tooltip
        end

        assert_equal [[105.0, 75.0], [69.64, 69.64], [40.33, 78.21]], coordinates(html)["anchors"]
      end

      def test_the_picture_is_named_as_a_radial_bar_chart
        assert_equal "Radial bar chart: Visits, W", bars(:v).css('[data-slot="chart-svg"]').first["aria-label"]
      end

      private

      def render_chart(rows: ROWS, **, &)
        render_inline(RadialBarChart::Component.new(data: rows, config: CONFIG, id: "r", width: 210, height: 210,
                                                    **), &)
      end

      def bars(key, **)
        render_chart(**) { |chart| chart.with_radial_bar(data_key: key) }
      end

      def labelled(**)
        render_chart(**) { |chart| chart.with_radial_bar(data_key: :v, labels: :inside_start) }
      end

      def sectors(html)
        html.css('[data-slot="chart-radial-bar"]').pluck("data-motion-sector")
      end

      def labels(html)
        html.css('[data-slot="chart-labels"] text').map do |text|
          [text["x"], text["y"], text["text-anchor"], text["transform"][/\Arotate\(([^,]+),/, 1]]
        end
      end

      def spokes(html)
        html.css('[data-slot="chart-polar-grid"] line').map { |line| SPOKE_ENDS.map { |name| line[name] } }
      end

      def coordinates(html)
        JSON.parse(html.css('script[data-slot="chart-coordinates"]').first.text)
      end
    end
  end
end
