# frozen_string_literal: true

require "test_helper"

module Poetry
  module Charts
    # The radar chart's own geometry, by numbers worked out by hand. The
    # box is 210 by 210 under the default margin of 5, so the center is
    # 105, 105 and the largest radius 100; the rim is at 80. Four
    # categories stand at 12, 3, 6 and 9 o'clock, and values of 100 to 400
    # over a domain of 0 to 400 sit 20, 40, 60 and 80 from the center.
    class RadarChartGeometryTest < ViewComponent::TestCase
      ROWS = [{ skill: "N", a: 100 }, { skill: "E", a: 200 }, { skill: "S", a: 300 }, { skill: "W", a: 400 }].freeze
      CONFIG = { a: { label: "A" } }.freeze
      # A row given as an object that answers to_h, as a query's result can be.
      Row = Data.define(:skill, :a)

      def test_the_polygon_runs_through_each_value_clockwise_from_twelve
        assert_equal "M105,85L145,105L105,165L25,105Z", polygon(render_radar(&:with_tooltip))
      end

      def test_rows_given_as_objects_draw_the_same_polygon
        rows = ROWS.map { |row| Row.new(**row) }

        assert_equal "M105,85L145,105L105,165L25,105Z", polygon(render_radar(rows:))
      end

      # The grid's rings stand at the nonzero ticks, 20 to 80 from the
      # center, as squares through the four spokes or as circles; the
      # spokes run to the rim.
      def test_the_grid_rings_stand_at_the_ticks_and_the_spokes_reach_the_rim
        html = render_radar(&:with_grid)

        assert_equal ["M105,85L125,105L105,125L85,105Z", "M105,65L145,105L105,145L65,105Z",
                      "M105,45L165,105L105,165L45,105Z", "M105,25L185,105L105,185L25,105Z"],
                     html.css('[data-slot="chart-polar-grid"] path').pluck("d")
        spoke_ends = html.css('[data-slot="chart-polar-grid"] line').map { |line| [line["x2"], line["y2"]] }

        assert_equal [%w[105 25], %w[185 105], %w[105 185], %w[25 105]], spoke_ends
        assert_equal %w[20 40 60 80], circles(render_radar { |chart| chart.with_grid(type: :circle) })
      end

      # A rim given as nil is the default one: four fifths of the largest
      # radius.
      def test_a_rim_given_as_nil_is_the_default_one
        html = render_radar(outer_radius: nil) { |chart| chart.with_grid(type: :circle) }

        assert_equal %w[20 40 60 80], circles(html)
      end

      # No series: the grid still stands, over a domain of 0 to 1 in
      # quarters.
      def test_a_radar_with_no_series_still_draws_its_grid
        assert_equal %w[20 40 60 80], circles(render_radar(series: false) { |chart| chart.with_grid(type: :circle) })
      end

      def test_a_grid_fill_that_is_not_a_series_key_is_refused
        error = assert_raises(ArgumentError) { render_radar { |chart| chart.with_grid(fill: "red;}x{") } }

        assert_equal 'grid fill "red;}x{" is not a series key', error.message
      end

      # The labels stand 10 past the rim, anchored by their side: the top
      # and bottom in the middle, the right at their start, the left at
      # their end; through the axis's formatter when it has one.
      def test_the_rim_labels_stand_past_the_rim_and_anchor_by_side
        html = render_radar { |chart| chart.with_angle_axis(data_key: :skill) }

        labels = html.css('[data-slot="chart-angle-axis"] text').map do |text|
          [text["x"], text["y"], text["text-anchor"], text.text]
        end

        assert_equal [%w[105 15 middle N], %w[195 105 start E], %w[105 195 middle S], %w[15 105 end W]], labels
        formatted = render_radar { |chart| chart.with_angle_axis(data_key: :skill, tick_formatter: lambda(&:downcase)) }

        assert_equal %w[n e s w], formatted.css('[data-slot="chart-angle-axis"] text').map(&:text)
      end

      # Each category's hover wedge runs from the center to the rim, 45 on
      # either side of its spoke: the top one from 45 (161.57, 48.43) to
      # 135 (48.43, 48.43).
      def test_each_hover_wedge_is_a_quarter_round_its_spoke
        assert_equal ["M161.5685,48.4315A80,80,0,0,0,48.4315,48.4315L105,105Z",
                      "M161.5685,161.5685A80,80,0,0,0,161.5685,48.4315L105,105Z",
                      "M48.4315,161.5685A80,80,0,0,0,161.5685,161.5685L105,105Z",
                      "M48.4315,48.4315A80,80,0,0,0,48.4315,161.5685L105,105Z"],
                     render_radar(&:with_tooltip).css('[data-slot="chart-hit-wedge"]').pluck("d")
      end

      # The tooltip points at each category 56 from the center (seven
      # tenths of the rim), named by the angle axis, else by its place.
      def test_the_tooltip_is_told_each_category
        named = coordinates(render_radar do |chart|
          chart.with_angle_axis(data_key: :skill)
          chart.with_tooltip
        end)

        assert_equal %w[N E S W], named["categories"]
        assert_equal [[105.0, 49.0], [161.0, 105.0], [105.0, 161.0], [49.0, 105.0]], named["anchors"]
        assert_equal({ "a" => %w[100 200 300 400] }, named["values"])
        assert_equal %w[0 1 2 3], coordinates(render_radar(&:with_tooltip))["categories"]
      end

      # Three categories stand at 12, 4 and 8 o'clock, where the anchors
      # fall between pixels: 56 * cos 30 = 48.497, so 153.5 and 56.5, at
      # 105 + 56 / 2 = 133. The payload rounds them to two places.
      def test_the_tooltip_anchors_are_rounded_to_two_places
        assert_equal [[105.0, 49.0], [153.5, 133.0], [56.5, 133.0]],
                     coordinates(render_radar(rows: ROWS.first(3), &:with_tooltip))["anchors"]
      end

      def test_the_picture_is_named_as_a_radar_chart
        assert_equal "Radar chart: A", render_radar.css('[data-slot="chart-svg"]').first["aria-label"]
      end

      private

      # The radar over the rows, with series a unless series: false.
      def render_radar(rows: ROWS, series: true, **)
        render_inline(RadarChart::Component.new(data: rows, config: CONFIG, id: "r", width: 210, height: 210,
                                                animate: false, **)) do |chart|
          yield chart if block_given?
          chart.with_radar(data_key: :a) if series
        end
      end

      def polygon(html)
        html.css('[data-slot="chart-radar"]').first["d"]
      end

      def circles(html)
        html.css('[data-slot="chart-polar-grid"] circle').pluck("r")
      end

      def coordinates(html)
        JSON.parse(html.css('script[data-slot="chart-coordinates"]').first.text)
      end
    end
  end
end
