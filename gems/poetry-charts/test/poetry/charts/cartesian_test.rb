# frozen_string_literal: true

require "test_helper"

module Poetry
  module Charts
    # The cartesian layout by its numbers: where the plot rectangle lies,
    # where each category and each value lands in it, and what is handed to
    # the tooltip. Every expected number is worked out by hand from the
    # layout's rules (a margin of 5, an axis strip of 30 below or 60 to the
    # left, values scaled over the niced domain) on a box of 610 by 300,
    # where the plot is 600 wide and 260 high and the numbers come out whole.
    class CartesianTest < ActiveSupport::TestCase
      Entry = Struct.new(:key, :stack)

      ROWS = [
        { month: "Jan", desktop: 100, mobile: 200 },
        { month: "Feb", desktop: 400, mobile: 100 },
        { month: "Mar", desktop: 200, mobile: nil }
      ].freeze
      STACKED_ROWS = [
        { month: "Jan", desktop: 100, mobile: 100, tablet: 200 },
        { month: "Feb", desktop: 300, mobile: 100, tablet: 400 },
        { month: "Mar", desktop: 200, mobile: nil, tablet: 100 }
      ].freeze
      FLAT = [Entry.new("desktop", nil), Entry.new("mobile", nil)].freeze
      STACKS = [Entry.new("desktop", "a"), Entry.new("mobile", "a"), Entry.new("tablet", "b")].freeze

      # -- the plot rectangle ---------------------------------------------------

      def test_the_plot_keeps_a_margin_and_a_strip_below_for_the_categories
        assert_equal [5.0, 605.0, 5.0, 265.0], edges(plot)
        assert_equal [5.0, 605.0, 5.0, 295.0], edges(plot(category_axis: false))
      end

      def test_a_value_axis_that_shows_keeps_the_strip_on_the_left
        assert_equal [65.0, 605.0, 5.0, 265.0], edges(plot(value_axis: true))
      end

      # Bars that run sideways: the categories take the strip on the left,
      # and nothing is kept below or for the value axis.
      def test_a_horizontal_plot_keeps_the_left_strip_for_its_categories
        assert_equal [65.0, 605.0, 5.0, 295.0], edges(plot(layout: :horizontal))
        assert_equal [5.0, 605.0, 5.0, 295.0], edges(plot(layout: :horizontal, category_axis: false))
        assert_equal [5.0, 605.0, 5.0, 295.0], edges(plot(layout: :horizontal, category_axis: false, value_axis: true))
        assert_predicate plot(layout: "horizontal"), :horizontal?
        refute_predicate plot, :horizontal?
      end

      def test_a_margin_given_goes_over_the_default_side_by_side
        assert_equal [12.0, 590.0, 5.0, 250.0], edges(plot(margin: { "left" => 12, right: 20, bottom: 20 }))
      end

      def test_a_layout_or_an_offset_that_is_not_one_is_refused
        layout = assert_raises(ArgumentError) { plot(layout: :diagonal) }
        offset = assert_raises(ArgumentError) { plot(offset: :diverging) }

        assert_equal ["unknown layout :diagonal", "unknown offset :diverging"], [layout.message, offset.message]
      end

      # -- the categories -------------------------------------------------------

      def test_categories_are_the_key_named_or_the_rows_counted
        assert_equal %w[Jan Feb Mar], plot.categories
        assert_equal %w[Jan Feb Mar], plot(x_key: :month).categories
        assert_equal [0, 1, 2], plot(x_key: nil).categories
      end

      def test_points_stand_at_the_plots_edges_and_between
        assert_equal [[5.0, 305.0, 605.0], 0], [plot.x_positions, plot.band_width]
        assert_equal [5.0, 305.0, 605.0], plot.x_centers
      end

      def test_bands_share_the_plot_and_are_centered_on_their_middles
        bars = plot(x_scale_type: :band)

        assert_equal [[5.0, 205.0, 405.0], 200.0], [bars.x_positions, bars.band_width]
        assert_equal [105.0, 305.0, 505.0], bars.x_centers
      end

      def test_a_horizontal_plot_runs_its_categories_down_the_side
        assert_equal [5.0, 150.0, 295.0], plot(layout: :horizontal).x_centers
      end

      # -- the values -----------------------------------------------------------

      def test_values_are_scaled_over_the_niced_domain_from_the_bottom_up
        chart = plot

        assert_equal [0.0, 100.0, 200.0, 300.0, 400.0], chart.y_ticks
        assert_equal [0.0, 400.0], chart.y_domain
        assert_equal [265.0, 200.0, 5.0], [chart.y_scale.call(0), chart.y_scale.call(100), chart.y_scale.call(400)]
        assert_equal [265.0], [chart.baseline]
      end

      def test_the_ticks_asked_for_are_the_ticks_answered
        assert_equal [0.0, 200.0, 400.0], plot(y_tick_count: 3).y_ticks
        assert_equal 3, plot(y_tick_count: 3).y_tick_count
      end

      # Unstacked series each stand on the baseline, by their own values.
      def test_a_series_on_its_own_stands_on_the_baseline
        chart = plot

        assert_equal [{ x: 5.0, y0: 265.0, y1: 200.0, value: 100.0 }, { x: 305.0, y0: 265.0, y1: 5.0, value: 400.0 },
                      { x: 605.0, y0: 265.0, y1: 135.0, value: 200.0 }], chart.points(FLAT[0])
        assert_equal [[265.0, 135.0], [265.0, 200.0]], spans(chart, FLAT[1]).first(2)
      end

      def test_a_value_that_is_missing_is_no_number_and_neither_is_its_top
        missing = plot.points(FLAT[1]).last

        assert_equal [605.0, 265.0], missing.values_at(:x, :y0)
        assert_predicate missing[:y1], :nan?
        assert_predicate missing[:value], :nan?
      end

      def test_a_horizontal_plot_runs_its_values_from_the_left
        chart = plot(layout: :horizontal)

        assert_equal [{ y: 5.0, x0: 65.0, x1: 200.0, value: 100.0 }, { y: 150.0, x0: 65.0, x1: 605.0, value: 400.0 },
                      { y: 295.0, x0: 65.0, x1: 335.0, value: 200.0 }], chart.points(FLAT[0])
      end

      # Two series share stack a; the third stands alone in stack b, from
      # the baseline. The domain reaches the highest stack (300 + 100).
      def test_a_stacked_series_stands_on_the_one_below_in_its_own_stack
        chart = plot(data: STACKED_ROWS, series: STACKS)

        assert_equal [0.0, 100.0, 200.0, 300.0, 400.0], chart.y_ticks
        assert_equal [[265.0, 200.0], [265.0, 70.0], [265.0, 135.0]], spans(chart, STACKS[0])
        assert_equal [[200.0, 135.0], [70.0, 5.0]], spans(chart, STACKS[1]).first(2)
        assert_equal [[265.0, 135.0], [265.0, 5.0], [265.0, 200.0]], spans(chart, STACKS[2])
      end

      def test_a_stacked_value_that_is_missing_keeps_its_base
        missing = plot(data: STACKED_ROWS, series: STACKS).points(STACKS[1]).last

        assert_equal [135.0], [missing[:y0]]
        assert_predicate missing[:y1], :nan?
      end

      # Each row's stack is spread over the whole of the plot's height.
      def test_an_expanded_stack_fills_the_plot
        chart = plot(data: STACKED_ROWS, series: STACKS.first(2), offset: "expand")

        assert_equal [0.0, 0.25, 0.5, 0.75, 1.0], chart.y_ticks
        assert_equal [[265.0, 135.0], [265.0, 70.0], [265.0, 5.0]], spans(chart, STACKS[0])
        assert_equal [[135.0, 5.0], [70.0, 5.0]], spans(chart, STACKS[1]).first(2)
        assert_equal :expand, chart.offset
      end

      def test_an_expanded_plot_runs_from_nothing_to_the_whole_whatever_its_values
        assert_equal [0.0, 0.25, 0.5, 0.75, 1.0], plot(offset: :expand).y_ticks
      end

      # -- the domain -----------------------------------------------------------

      def test_series_on_their_own_reach_the_highest_value_not_their_sum
        assert_equal [0.0, 400.0], plot.y_domain
        assert_equal [0.0, 400.0], plot(data: STACKED_ROWS, series: STACKS).y_domain
      end

      # 0 lies a quarter of the way up a domain of -100 to 300.
      def test_values_under_nothing_take_the_domain_under_it_and_the_baseline_up
        chart = plot(data: [{ a: -100 }, { a: 300 }, { a: 100 }], series: [Entry.new("a", nil)])

        assert_equal [[-100.0, 0.0, 100.0, 200.0, 300.0], 200.0], [chart.y_ticks, chart.baseline]
      end

      def test_values_all_under_nothing_hang_from_the_top_of_their_domain
        chart = plot(data: [{ a: -300 }, { a: -100 }, { a: -200 }], series: [Entry.new("a", nil)])

        assert_equal [[-300.0, -250.0, -200.0, -150.0, -100.0], 5.0], [chart.y_ticks, chart.baseline]
      end

      # A stack begins at 0, so 0 is in its domain though no value is.
      def test_a_stack_all_under_nothing_keeps_the_nothing_it_hangs_from
        chart = plot(data: [{ a: -100, b: -100 }], series: [Entry.new("a", "s"), Entry.new("b", "s")])

        assert_equal [[-200.0, -150.0, -100.0, -50.0, 0.0], 5.0], [chart.y_ticks, chart.baseline]
      end

      def test_no_values_at_all_run_from_nothing_to_one
        assert_equal [0.0, 0.25, 0.5, 0.75, 1.0], plot(data: []).y_ticks
        assert_equal [0.0, 0.25, 0.5, 0.75, 1.0], plot(data: [{ month: "Jan" }]).y_ticks
      end

      # -- the tooltip's coordinates --------------------------------------------

      # On a box of 600 the bands are 196.666... wide: everything is
      # rounded to two places.
      def test_coordinates_carry_each_bands_place_and_each_series_tops
        expected = {
          "layout" => "vertical", "categories" => %w[Jan Feb Mar], "x" => [103.33, 300.0, 496.67],
          "series" => { "desktop" => [200.0, 5.0, 135.0], "mobile" => [135.0, 200.0, nil] },
          "values" => { "desktop" => %w[100 400 200], "mobile" => ["200", "100", nil] },
          "band" => { "x" => [5.0, 201.67, 398.33], "width" => 196.67 }
        }

        assert_equal expected, plot(width: 600, x_scale_type: :band).coordinates
      end

      # Four points across 590 stand 196.666... apart, and 100 of 300 lies a
      # third of the way up 260.
      def test_coordinates_of_points_carry_no_band
        expected = {
          "layout" => "vertical", "categories" => %w[Jan Feb Mar Apr], "x" => [5.0, 201.67, 398.33, 595.0],
          "series" => { "desktop" => [178.33, 5.0, 91.67, 265.0] },
          "values" => { "desktop" => %w[100 300 200 0] }
        }
        rows = [100, 300, 200, 0].zip(%w[Jan Feb Mar Apr]).map { |value, month| { month: month, desktop: value } }

        assert_equal expected, plot(data: rows, series: FLAT.first(1), width: 600).coordinates
      end

      def test_coordinates_of_a_horizontal_plot_run_the_other_way
        expected = {
          "layout" => "horizontal", "categories" => %w[Jan Feb Mar], "y" => [5.0, 150.0, 295.0],
          "series" => { "desktop" => [200.0, 605.0, 335.0], "mobile" => [335.0, 200.0, nil] },
          "values" => { "desktop" => %w[100 400 200], "mobile" => ["200", "100", nil] }
        }

        assert_equal expected, plot(layout: :horizontal).coordinates
      end

      private

      def plot(data: ROWS, series: FLAT, width: 610, **)
        Cartesian.new(data: data, series: series, width: width, height: 300, x_key: "month", **)
      end

      def edges(chart)
        [chart.plot_left, chart.plot_right, chart.plot_top, chart.plot_bottom]
      end

      def spans(chart, entry)
        chart.points(entry).map { |point| point.values_at(:y0, :y1) }
      end
    end
  end
end
