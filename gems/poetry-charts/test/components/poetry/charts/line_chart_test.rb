# frozen_string_literal: true

require "test_helper"

module Poetry
  module Charts
    # The line family render contracts - stroked curves only
    # (no fills), stroke-width 2 defaults, the dots variants (series color
    # and per-point colors), and point labels.
    class LineChartTest < ViewComponent::TestCase
      DATA = [
        { month: "January", desktop: 186, mobile: 80 },
        { month: "February", desktop: 305, mobile: 200 },
        { month: "March", desktop: 237, mobile: 120 },
        { month: "April", desktop: 73, mobile: 190 },
        { month: "May", desktop: 209, mobile: 130 },
        { month: "June", desktop: 214, mobile: 140 }
      ].freeze

      CONFIG = {
        desktop: { label: "Desktop", color: "var(--chart-1)" },
        mobile: { label: "Mobile", color: "var(--chart-2)" }
      }.freeze

      MARGIN = { left: 12, right: 12 }.freeze

      def render_chart(id: "test", **)
        render_inline(LineChart::Component.new(data: DATA, config: CONFIG, id: id,
                                               margin: MARGIN, **)) do |chart|
          chart.with_grid
          chart.with_x_axis(data_key: :month, tick_formatter: ->(v) { v[0, 3] })
          yield chart
        end
      end

      def test_lines_are_stroked_curves_with_no_fill
        html = render_chart { |chart| chart.with_line(data_key: :desktop) }

        path = html.css('[data-slot="chart-line"]').first

        assert_equal "none", path["fill"]
        assert_equal "var(--color-desktop)", path["stroke"]
        assert_equal "2", path["stroke-width"], "the shadcn block default"
        assert path["d"].start_with?("M")
        assert_empty html.css('[data-slot="chart-area"]'), "lines never fill"
      end

      def test_the_path_matches_the_geometry_oracle
        html = render_chart { |chart| chart.with_line(data_key: :desktop, curve: :natural) }

        cartesian = Cartesian.new(
          data: DATA, width: 640, height: 360, x_key: "month", margin: MARGIN,
          series: [LineChart::Component::Series.new(key: "desktop", curve: :natural, stroke_width: 2,
                                                    dots: false, dot_radius: 3, dot_color_key: nil,
                                                    labels: false, error_key: nil, error_width: 5)]
        )
        entry = cartesian.instance_variable_get(:@series).first
        expected = Geometry::Line.new(
          x: ->(p, _i) { p[:x] }, y: ->(p, _i) { p[:y1] },
          curve: :natural, defined: ->(p, _i) { !p[:value].nan? }
        ).path(cartesian.points(entry))

        assert_equal expected, html.css('[data-slot="chart-line"]').first["d"]
      end

      def test_multiple_lines_render_independently
        html = render_chart do |chart|
          chart.with_line(data_key: :desktop)
          chart.with_line(data_key: :mobile)
        end

        assert_equal(%w[desktop mobile], html.css('[data-slot="chart-line"]').map { |p| p["data-key"] })
      end

      def test_dots_render_solid_series_colored_circles
        html = render_chart { |chart| chart.with_line(data_key: :desktop, dots: true) }

        dots = html.css('[data-slot="chart-dot"]')

        assert_equal DATA.length, dots.length
        assert_equal "3", dots.first["r"]
        assert_equal "var(--color-desktop)", dots.first["fill"]
        assert_nil dots.first["stroke"], "a solid dot has no ring"
      end

      def test_hollow_dots_are_rings_of_the_series_color_as_wide_as_the_line
        html = render_chart do |chart|
          chart.with_line(data_key: :desktop, dots: true, dot_radius: 4, dot_style: :hollow)
          chart.with_line(data_key: :mobile, dots: true, stroke_width: 3, dot_style: "hollow")
        end
        desktop, mobile = %w[desktop mobile].map do |key|
          html.css(%([data-slot="chart-dots"][data-key="#{key}"] circle))
        end

        assert_equal DATA.length, desktop.length
        assert_equal(%w[4 var(--background) var(--color-desktop) 2],
                     %w[r fill stroke stroke-width].map { |name| desktop.first[name] })
        assert_equal(%w[var(--color-mobile) 3], %w[stroke stroke-width].map { |name| mobile.first[name] })
      end

      def test_hollow_dots_take_their_per_point_colors_as_rings
        data = [{ browser: "chrome", visitors: 275, fill: "var(--color-chrome)" }]
        html = render_inline(LineChart::Component.new(data: data, config: CONFIG, id: "rings")) do |chart|
          chart.with_line(data_key: :visitors, dots: true, dot_color_key: :fill, dot_style: :hollow)
        end
        dot = html.css('[data-slot="chart-dot"]').first

        assert_equal %w[var(--background) var(--color-chrome)], [dot["fill"], dot["stroke"]]
      end

      def test_an_unknown_dot_style_raises
        error = assert_raises(ArgumentError) do
          render_chart { |chart| chart.with_line(data_key: :desktop, dots: true, dot_style: :ring) }
        end

        assert_equal "unknown dot_style :ring (filled or hollow)", error.message
      end

      def test_per_point_dot_colors_read_the_data_key
        data = [
          { browser: "chrome", visitors: 275, fill: "var(--color-chrome)" },
          { browser: "safari", visitors: 200, fill: "var(--color-safari)" }
        ]
        html = render_inline(LineChart::Component.new(data: data, config: CONFIG, id: "colors")) do |chart|
          chart.with_line(data_key: :visitors, dots: true, dot_radius: 5, dot_color_key: :fill)
        end

        dots = html.css('[data-slot="chart-dot"]')

        assert_equal(%w[var(--color-chrome) var(--color-safari)], dots.map { |d| d["fill"] })
        assert_equal "5", dots.first["r"]
      end

      def test_unsafe_dot_colors_raise
        data = [{ visitors: 1, fill: "red;}body{display:none" }]

        assert_raises(ArgumentError) do
          render_inline(LineChart::Component.new(data: data, config: CONFIG, id: "evil")) do |chart|
            chart.with_line(data_key: :visitors, dots: true, dot_color_key: :fill)
          end
        end
      end

      def test_labels_stamp_values_above_points
        html = render_chart { |chart| chart.with_line(data_key: :desktop, labels: true) }

        labels = html.css('[data-slot="chart-labels"] text')

        assert_equal DATA.map { |d| d[:desktop].to_s }, labels.map(&:text)
        coordinates = JSON.parse(html.css('[data-slot="chart-coordinates"]').first.text)

        assert_in_delta coordinates["series"]["desktop"][0] - 12, Float(labels.first["y"]), 0.02
      end

      def test_missing_values_gap_the_line_and_skip_markers
        data = DATA.map(&:dup)
        data[2][:desktop] = nil
        html = render_inline(LineChart::Component.new(data: data, config: CONFIG, id: "gap", margin: MARGIN)) do |chart|
          chart.with_line(data_key: :desktop, curve: :linear, dots: true)
        end

        d = html.css('[data-slot="chart-line"]').first["d"]

        assert_operator d.scan("M").length, :>=, 2, "a nil value splits the line into subpaths"
        assert_equal DATA.length - 1, html.css('[data-slot="chart-dot"]').length, "no dot for the missing point"
      end

      WEEKS = (1..8).map { |week| { week: "W#{week}", visits: week * 10 } }.freeze

      def weekly(**)
        render_inline(LineChart::Component.new(data: WEEKS, config: { visits: { label: "Visits" } }, id: "w",
                                               **)) do |chart|
          chart.with_x_axis(data_key: :week)
          yield chart if block_given?
          chart.with_line(data_key: :visits)
        end
      end

      def x_ticks(html)
        html.css('[data-slot="chart-x-axis"] text').map { |text| [text.text, text["x"].to_f] }
      end

      # The first and last categories sit on the plot's edges with their
      # labels centred there. Left out of margin:, each side holds half its
      # end label ("W8": 2 characters at 9 units, halved, 9), so the last
      # label is whole inside the 640 box, as the first is.
      def test_the_end_labels_have_room_inside_the_chart
        ticks = x_ticks(weekly)

        assert_equal ["W1", 9.0], ticks.first
        assert_equal ["W8", 631.0], ticks.last
        assert_operator ticks.last.last + 9, :<=, 640
      end

      # A value axis already leaves its strip on the left; only the right
      # end grows.
      def test_a_value_axis_keeps_its_strip_and_the_right_end_still_grows
        ticks = x_ticks(weekly(&:with_y_axis))

        assert_in_delta(65.0, ticks.first.last)
        assert_in_delta(631.0, ticks.last.last)
      end

      # A side the caller sets is theirs, even one too slim for the label.
      def test_a_side_given_in_margin_is_kept
        ticks = x_ticks(weekly(margin: { left: 2, right: 3 }))

        assert_in_delta(2.0, ticks.first.last)
        assert_in_delta(637.0, ticks.last.last)
        assert_in_delta(631.0, x_ticks(weekly(margin: { top: 20 })).last.last, 0.001,
                        "a margin without the side still grows it")
      end

      # Short labels within the default margin leave it as it was.
      def test_labels_within_the_default_margin_change_nothing
        html = render_inline(LineChart::Component.new(data: WEEKS.map { |row| row.merge(week: "W") },
                                                      config: { visits: { label: "Visits" } }, id: "w")) do |chart|
          chart.with_x_axis(data_key: :week)
          chart.with_line(data_key: :visits)
        end

        assert_equal [5.0, 635.0], [x_ticks(html).first.last, x_ticks(html).last.last]
      end

      # A live chart can bring any label to an end, so both ends hold its
      # longest; the browser's recompute is told the same margin.
      def test_a_live_chart_reckons_with_its_longest_label_and_tells_the_browser
        rows = [{ week: "W1", visits: 1 }, { week: "Week 10", visits: 2 }, { week: "W3", visits: 3 }]
        html = render_inline(LineChart::Component.new(data: rows, config: { visits: { label: "Visits" } }, id: "w",
                                                      live: true)) do |chart|
          chart.with_x_axis(data_key: :week)
          chart.with_line(data_key: :visits)
        end
        frame = JSON.parse(html.css('script[data-slot="chart-live-payload"]').first.text).fetch("frame")

        assert_equal [32, 32], frame["margin"].values_at("left", "right"), "7 characters at 9, halved, rounded up"
        assert_equal [32.0, 608.0], [x_ticks(html).first.last, x_ticks(html).last.last]
      end

      # A chart that is not live keeps its categories in place, so each end
      # holds its own label, never the longest: "W1" needs 9 on the left
      # and "Wk 3" 18 on the right, though "Week 10" between them would
      # need 32.
      def test_a_still_chart_gives_each_end_the_room_of_its_own_label
        rows = [{ week: "W1", visits: 1 }, { week: "Week 10", visits: 2 }, { week: "Wk 3", visits: 3 }]
        html = render_inline(LineChart::Component.new(data: rows, config: { visits: { label: "Visits" } },
                                                      id: "w")) do |chart|
          chart.with_x_axis(data_key: :week)
          chart.with_line(data_key: :visits)
        end

        assert_equal [["W1", 9.0], ["Wk 3", 622.0]], [x_ticks(html).first, x_ticks(html).last]
      end

      # Outside local environments a chart given no rows logs the misuse
      # and still draws (as every Poetry component does), its x axis bare:
      # with no label at either end there is no room to make.
      class Lenient < LineChart::Component
        private

        def strict_passthrough? = false
      end

      def test_a_chart_with_no_rows_still_draws_outside_local_environments
        html = render_inline(Lenient.new(data: [], config: { visits: { label: "Visits" } }, id: "w")) do |chart|
          chart.with_x_axis(data_key: :week)
          chart.with_line(data_key: :visits)
        end

        assert_equal 1, html.css('[data-slot="chart-svg"] [data-slot="chart-x-axis"]').length
        assert_empty x_ticks(html)
      end

      # The hollow-dots example draws its line under a grid and the months,
      # with a ring of the series color at every point.
      def test_the_hollow_dots_example_rings_every_point
        html = render_preview(:dots_hollow, from: LineChart::Preview)
        dots = html.css('[data-slot="chart-dots"][data-key="desktop"] [data-slot="chart-dot"]')

        refute_empty html.css('[data-slot="chart-grid"] line')
        assert_equal %w[Jan Feb Mar Apr May Jun], x_ticks(html).map(&:first)
        assert_equal 6, dots.length
        assert_equal [%w[var(--background) var(--color-desktop)]], dots.map { |dot| [dot["fill"], dot["stroke"]] }.uniq
      end

      # The follow-pointer example draws both series under a grid and the
      # months, and tells its tooltip to ride beside the pointer.
      def test_the_follow_pointer_example_draws_both_lines_and_a_following_tooltip
        html = render_preview(:tooltip_follows_pointer, from: LineChart::Preview)
        follow = "data-poetry--charts--tooltip-follow-pointer-value"

        refute_empty html.css('[data-slot="chart-grid"] line')
        assert_equal %w[Jan Feb Mar Apr May Jun], x_ticks(html).map(&:first)
        assert_equal %w[desktop mobile], html.css('[data-slot="chart-line"]').pluck("data-key")
        assert_equal ["true"], html.css("[#{follow}]").pluck(follow)
      end

      def test_the_dispatcher_routes_line
        html = vc_test_controller.view_context.poetry_chart(:line, data: DATA, config: CONFIG, id: "via") do |chart|
          chart.with_line(data_key: :desktop)
        end

        assert_includes html, "chart-line"
      end
    end
  end
end
