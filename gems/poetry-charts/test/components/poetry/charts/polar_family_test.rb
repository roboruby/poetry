# frozen_string_literal: true

require "test_helper"

module Poetry
  module Charts
    # What the polar families share, read off a pie: where the center
    # lies, and what the tooltip is told. Worked out by hand on a box of
    # 310 by 210, where a margin of 5 leaves a plot of 300 by 200 centered
    # on 155, 105, a pie's radius is eight tenths of half the shorter side
    # (80), and 1 of 7 sweeps 51.4286 degrees.
    class PolarFamilyTest < ViewComponent::TestCase
      ROWS = [
        { browser: "chrome", visitors: 1, sessions: 2, fill: "var(--color-chrome)" },
        { browser: "safari", visitors: 6, sessions: 2, fill: "var(--color-safari)" }
      ].freeze
      CONFIG = {
        visitors: { label: "Visitors" },
        sessions: { label: "Sessions" },
        chrome: { label: "Chrome", color: "var(--chart-1)" },
        safari: { color: "var(--chart-2)" }
      }.freeze

      def test_the_center_is_the_middle_of_the_box
        assert_equal ["155 105 0 80 0 51.4286", "155 105 0 80 51.4286 360"], sweeps(pie)
      end

      # 15 on the left leaves 290 across, centered on 160. 25 on top
      # leaves 180 down, centered on 115, and a radius of 72.
      def test_a_margin_given_moves_the_center_and_narrows_the_plot
        assert_equal "160 105 0 80 0 51.4286", sweeps(pie(margin: { "left" => 15 })).first
        assert_equal "155 115 0 72 0 51.4286", sweeps(pie(margin: { top: 25 })).first
      end

      # A sector's tooltip stands halfway out along the middle of its
      # sweep: 40 from the center at 25.714 degrees, whose cosine is
      # 0.90097 and sine 0.43388, and straight across from it for the rest.
      def test_the_tooltip_is_told_each_sectors_name_color_place_and_value
        expected = {
          "layout" => "polar", "categories" => %w[Chrome safari], "names" => %w[Chrome safari],
          "colors" => ["var(--color-chrome)", "var(--color-safari)"],
          "anchors" => [[191.04, 87.64], [118.96, 122.36]],
          "values" => { "visitors" => %w[1 6] }
        }

        assert_equal expected, told(pie(&:with_tooltip))
      end

      def test_the_first_series_speaks_for_the_tooltip
        html = pie do |chart|
          chart.with_tooltip
          chart.with_pie(data_key: :sessions, name_key: :browser)
        end

        assert_equal ["visitors"], told(html)["values"].keys
        assert_equal ["visitors"], html.css('[data-slot="chart-tooltip-item"]').pluck("data-key")
      end

      # A tooltip needs a series to speak for it, and says so.
      def test_a_chart_with_no_series_tells_nothing_and_takes_no_tooltip
        empty = -> { PieChart::Component.new(data: ROWS, config: CONFIG, id: "polar") }
        error = assert_raises(ArgumentError) { render_inline(empty.call, &:with_tooltip) }

        assert_empty told(render_inline(empty.call))
        assert_equal "tooltip_layer requires series_keys:", error.message
      end

      # The sector's own name is the row's, so the tooltip has no label.
      def test_the_tooltip_shows_its_dot_and_no_label
        layer = pie(&:with_tooltip).css('[data-slot="chart-tooltip"]').first

        assert_equal 1, layer.css('[data-slot="chart-tooltip-indicator"]').length
        assert_empty layer.css('[data-slot="chart-tooltip-label"]')
      end

      private

      def pie(**, &block)
        chart = PieChart::Component.new(data: ROWS, config: CONFIG, id: "polar", width: 310, height: 210, **)
        render_inline(chart) do |polar|
          polar.with_pie(data_key: :visitors, name_key: :browser)
          block&.call(polar)
        end
      end

      def sweeps(html)
        html.css('[data-slot="chart-pie-sector"]').pluck("data-motion-sector")
      end

      def told(html)
        JSON.parse(html.css('script[data-slot="chart-coordinates"]').first.text)
      end
    end
  end
end
