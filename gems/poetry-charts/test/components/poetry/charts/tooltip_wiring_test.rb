# frozen_string_literal: true

require "test_helper"

module Poetry
  module Charts
    # What a tooltip adds to a chart, by what is drawn: the cursor, the
    # hidden markers and the rows. Worked out by hand on a box of 610 by
    # 300 with an x axis, where the plot runs from 5 to 605 and from 5 to
    # 265, a line's three points stand at 5, 305 and 605, and a domain of
    # 0 to 400 puts 100 at y 200, 200 at 135 and 400 at 5. Both sides are
    # set to the default 5, so the room the end labels get when a side is
    # left out does not move the plot.
    class TooltipWiringTest < ViewComponent::TestCase
      ROWS = [
        { month: "Jan", a: 100, b: 200 },
        { month: "Feb", a: 400, b: 100 },
        { month: "Mar", a: 200, b: nil }
      ].freeze
      CONFIG = { a: { label: "A", color: "var(--chart-1)" }, b: { label: "B", color: "var(--chart-2)" } }.freeze

      def test_a_chart_with_no_tooltip_is_a_picture_and_draws_no_cursor
        html = lines

        assert_equal ["img", nil], read(picture(html), "role", "tabindex")
        assert_empty html.css('[data-slot="chart-cursor"], [data-slot="chart-tooltip"]')
      end

      def test_a_chart_with_a_tooltip_takes_the_keys_and_draws_a_hidden_rule_down_the_plot
        html = lines(&:with_tooltip)
        cursor = html.css('[data-slot="chart-cursor"]').first

        assert_equal %w[application 0], read(picture(html), "role", "tabindex")
        assert_equal %w[line true 0 0 5 265 none],
                     [cursor.name, *read(cursor, "aria-hidden", "x1", "x2", "y1", "y2", "display")]
      end

      # Told to follow the pointer, the tooltip's controller is told so;
      # by default it is told nothing and the box sits beside the column.
      def test_a_tooltip_told_to_follow_the_pointer_tells_its_controller
        value = "data-poetry--charts--tooltip-follow-pointer-value"
        following = lines { |chart| chart.with_tooltip(follow_pointer: true) }
        frame = picture(following).parent

        assert_equal "true", frame[value]
        assert_includes frame["data-controller"].split, "poetry--charts--tooltip"
        assert_nil picture(lines(&:with_tooltip)).parent[value]
        assert_nil picture(lines { |chart| chart.with_tooltip(follow_pointer: false) }).parent[value]

        upright = bars do |chart|
          chart.with_x_axis(data_key: :month)
          chart.with_tooltip(follow_pointer: true, indicator: :line)
        end

        assert_equal "true", picture(upright).parent[value]
      end

      def test_a_tooltip_told_to_draw_no_cursor_draws_none
        assert_empty lines { |chart| chart.with_tooltip(cursor: false) }.css('[data-slot="chart-cursor"]')
      end

      def test_bars_take_a_hidden_band_as_high_as_the_plot
        upright = bars do |chart|
          chart.with_x_axis(data_key: :month)
          chart.with_tooltip
        end
        cursor = upright.css('[data-slot="chart-cursor"]').first

        assert_equal %w[rect true 5 5 0 260 none],
                     [cursor.name, *read(cursor, "aria-hidden", "x", "y", "width", "height", "display")]
      end

      # On a box 310 high with the categories' strip of 60 on the left, the
      # plot runs from 65 to 605.
      def test_bars_that_run_sideways_take_a_band_as_wide_as_the_plot
        sideways = bars(orientation: :horizontal, height: 310, margin: { left: 5 }) do |chart|
          chart.with_y_axis(data_key: :month)
          chart.with_tooltip
        end
        cursor = sideways.css('[data-slot="chart-cursor"]').first

        assert_equal %w[rect true 65 0 540 0 none],
                     [cursor.name, *read(cursor, "aria-hidden", "x", "y", "width", "height", "display")]
      end

      # March has no b, and no marker for it.
      def test_a_hidden_marker_stands_on_each_point_that_has_a_value
        markers = lines(&:with_tooltip).css('[data-slot="chart-active-dot"]')

        assert_equal([%w[a 0 5 200 none], %w[a 1 305 5 none], %w[a 2 605 135 none], %w[b 0 5 135 none],
                      %w[b 1 305 200 none]],
                     markers.map { |marker| read(marker, "data-key", "data-index", "cx", "cy", "display") })
      end

      def test_the_tooltip_has_a_row_for_each_series_with_its_dot_under_a_label
        layer = lines(&:with_tooltip).css('[data-slot="chart-tooltip"]').first

        assert_equal %w[a b], layer.css('[data-slot="chart-tooltip-item"]').pluck("data-key")
        assert_equal 2, layer.css('[data-slot="chart-tooltip-indicator"]').length
        assert_equal 1, layer.css('[data-slot="chart-tooltip-label"]').length
      end

      def test_the_tooltip_drops_its_dots_and_its_label_when_told_to
        bare = lines { |chart| chart.with_tooltip(hide_indicator: true, hide_label: true) }

        assert_equal 2, bare.css('[data-slot="chart-tooltip-item"]').length
        assert_empty bare.css('[data-slot="chart-tooltip-indicator"], [data-slot="chart-tooltip-label"]')
      end

      # A pie has no live mode at all, so its legend can never toggle.
      def test_a_legend_that_toggles_is_refused_by_a_chart_that_cannot_be_live
        rows = [{ browser: "chrome", visitors: 1 }, { browser: "safari", visitors: 6 }]
        config = { chrome: { label: "Chrome", color: "var(--chart-1)" },
                   safari: { label: "Safari", color: "var(--chart-2)" } }
        error = assert_raises(ArgumentError) do
          render_inline(PieChart::Component.new(data: rows, config: config, id: "wiring")) do |chart|
            chart.with_pie(data_key: :visitors, name_key: :browser)
            chart.with_legend(toggle: true)
          end
        end

        assert_equal "with_legend toggle: true needs live: true - the toggle recomputes the domain client-side",
                     error.message
      end

      private

      def lines(&block)
        render_inline(LineChart::Component.new(data: ROWS, config: CONFIG, id: "wiring", width: 610,
                                               height: 300, margin: { left: 5, right: 5 })) do |chart|
          chart.with_x_axis(data_key: :month)
          block&.call(chart)
          chart.with_line(data_key: :a)
          chart.with_line(data_key: :b)
        end
      end

      def bars(**, &)
        chart = BarChart::Component.new(data: ROWS, config: CONFIG, id: "wiring", width: 610, height: 300, **)
        render_inline(chart) do |bar|
          yield(bar)
          bar.with_bar(data_key: :a)
        end
      end

      def picture(html)
        html.css('[data-slot="chart-svg"]').first
      end

      def read(node, *names)
        names.map { |name| node[name] }
      end
    end
  end
end
