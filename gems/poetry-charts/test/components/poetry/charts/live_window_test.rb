# frozen_string_literal: true

require "test_helper"

module Poetry
  module Charts
    # The live window by its numbers: the brush strip, the zoom's parts,
    # and what the browser is told of the plot. Worked out by hand on a box
    # of 610 by 300 with an x axis, where the plot runs from 5 to 605 and
    # from 5 to 265. A brush of 30 takes its height and a gap of 8 from the
    # plot, which then ends at 227, and lies over the bottom margin from
    # 265 to 295. Both sides are set to the default 5, so the room the end
    # labels are given when a side is left out does not move the plot.
    class LiveWindowTest < ViewComponent::TestCase
      ROWS = [
        { month: "Jan", a: 100, b: 200, err: 10 },
        { month: "Feb", a: 400, b: 100, err: 10 },
        { month: "Mar", a: 200, b: 300, err: 10 }
      ].freeze
      CONFIG = { a: { label: "A", color: "var(--chart-1)" }, b: { label: "B", color: "var(--chart-2)" } }.freeze

      # -- the brush ------------------------------------------------------------

      # A handle is 6 wide and stands astride its end of the strip.
      def test_a_brush_lies_under_the_axis_as_wide_as_the_plot
        html = live(&:with_brush)
        strip = %w[chart-brush-track chart-brush-window].map { |slot| place(html.css(%([data-slot="#{slot}"])).first) }

        assert_equal [%w[5 265 600 30 4], %w[5 265 600 30 4]], strip
        assert_equal([%w[2 265 6 30 2], %w[602 265 6 30 2]],
                     html.css('[data-slot="chart-brush-handle"]').map { |handle| place(handle) })
      end

      def test_the_plot_gives_the_brush_its_height_and_a_gap
        html = live(&:with_brush)

        assert_equal ["[5.0,605.0,5.0,227.0]", "[5.0,265.0,600.0,30.0]"], rects(html)
        assert_equal({ "top" => 5, "right" => 5, "bottom" => 43.0, "left" => 5 }, frame(html)["margin"])
      end

      # 20 under a brush of 40: the plot ends at 300 - 20 - 40 - 8 - 30, and
      # the brush lies from 240 to 280.
      def test_a_bottom_margin_given_stays_under_the_brush
        html = live(margin: { "bottom" => 20 }) { |chart| chart.with_brush(height: 40) }

        assert_equal ["[5.0,605.0,5.0,202.0]", "[5.0,240.0,600.0,40.0]"], rects(html)
        assert_in_delta(68.0, frame(html)["margin"]["bottom"])
      end

      def test_a_brush_alone_makes_a_window_and_draws_nothing_of_the_zoom
        html = live(&:with_brush)

        assert_includes wrapper(html)["data-controller"].split, "poetry--charts--window"
        assert_equal 1, html.css('[data-slot="chart-window-status"]').length
        assert_empty html.css('[data-slot="chart-zoom-selection"], [data-slot="chart-zoom-controls"]')
      end

      # -- the zoom -------------------------------------------------------------

      def test_a_zoom_draws_a_hidden_selection_as_high_as_the_plot
        selection = live(zoom: true).css('[data-slot="chart-zoom-selection"]').first

        assert_equal %w[true 0 5 0 260 none], read(selection, "aria-hidden", "x", "y", "width", "height", "display")
      end

      # Three buttons of 24 with 6 between them, the last 6 short of the
      # plot's right edge, all 6 under its top.
      def test_the_zoom_buttons_stand_in_the_plots_top_right_corner
        places = live(zoom: true).css('[data-slot="chart-zoom-button"]').pluck("transform")

        assert_equal ["translate(515 11)", "translate(545 11)", "translate(575 11)"], places
      end

      # -- what the browser is told ---------------------------------------------

      def test_the_frame_says_whether_a_value_axis_shows
        assert_equal [false, "none"], frame(live).values_at("valueAxis", "offset")
        assert frame(live(&:with_y_axis))["valueAxis"]
      end

      # Sideways, the y axis holds the categories: no value axis shows.
      def test_the_frame_of_sideways_bars_has_no_value_axis_and_says_how_stacks_are_laid
        sideways = BarChart::Component.new(data: ROWS, config: CONFIG, id: "window", live: true,
                                           orientation: :horizontal, offset: :expand)
        html = render_inline(sideways) do |chart|
          chart.with_y_axis(data_key: :month)
          chart.with_bar(data_key: :a)
        end

        assert_equal [false, "expand", "horizontal"], frame(html).values_at("valueAxis", "offset", "layout")
      end

      # -- the tooltip of a live chart ------------------------------------------

      # The chart says when it has drawn its new numbers, and its tooltip
      # reads them again. A chart with no tooltip has no one to tell.
      def test_a_live_charts_tooltip_reads_again_when_the_chart_has_redrawn
        refresh = "poetry--charts--live:updated->poetry--charts--tooltip#refresh"

        assert_includes wrapper(live(&:with_tooltip))["data-action"].split, refresh
        refute_includes wrapper(live)["data-action"].split, refresh
        refute_includes wrapper(live)["data-controller"].split, "poetry--charts--tooltip"
      end

      def test_a_tooltip_on_a_chart_that_is_not_live_is_told_nothing
        still = render_inline(LineChart::Component.new(data: ROWS, config: CONFIG, id: "window")) do |line|
          line.with_tooltip
          line.with_line(data_key: :a)
        end

        assert_nil wrapper(still)["data-action"]
      end

      # -- what a live chart cannot carry ---------------------------------------

      def test_a_formatter_on_the_value_axis_is_refused
        error = assert_raises(ArgumentError) { live { |chart| chart.with_y_axis(tick_formatter: lambda(&:to_s)) } }

        assert_match(/cannot serialize tick_formatter lambdas/, error.message)
      end

      def test_error_bars_on_one_series_of_two_are_refused
        error = assert_raises(ArgumentError) { live { |chart| chart.with_line(data_key: :b, error_key: :err) } }

        assert_match(/do not support error bars yet/, error.message)
      end

      def test_labels_on_one_series_of_two_are_refused
        error = assert_raises(ArgumentError) { live { |chart| chart.with_line(data_key: :b, labels: true) } }

        assert_match(/do not support labels yet/, error.message)
      end

      private

      def live(margin: {}, **, &block)
        chart = LineChart::Component.new(data: ROWS, config: CONFIG, id: "window", width: 610, height: 300, live: true,
                                         margin: { left: 5, right: 5 }.merge(margin), **)
        render_inline(chart) do |line|
          line.with_x_axis(data_key: :month)
          line.with_line(data_key: :a)
          block&.call(line)
        end
      end

      def wrapper(html)
        html.css('[data-slot="chart-svg"]').first.parent
      end

      def rects(html)
        read(wrapper(html), "data-poetry--charts--window-plot-value", "data-poetry--charts--window-brush-value")
      end

      def frame(html)
        JSON.parse(html.css('script[data-slot="chart-live-payload"]').first.text).fetch("frame")
      end

      def place(node)
        read(node, "x", "y", "width", "height", "rx")
      end

      def read(node, *names)
        names.map { |name| node[name] }
      end
    end
  end
end
