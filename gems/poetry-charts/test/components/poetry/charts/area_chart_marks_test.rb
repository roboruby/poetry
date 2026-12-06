# frozen_string_literal: true

require "test_helper"

module Poetry
  module Charts
    # The area chart's own stroke, axis and live description, by numbers
    # worked out by hand. The box is 610 by 300 under the default margin
    # of 5; with both axes the plot runs from 65 to 596 (the right side
    # grows to 14 to hold half of Mar's label) and from 5 to 265, and b's
    # values of 50, 12.5 and 100 stand at 135, 232.5 and 5.
    class AreaChartMarksTest < ViewComponent::TestCase
      ROWS = [
        { month: "Jan", a: 100, b: 50 }, { month: "Feb", a: 400, b: 12.5 }, { month: "Mar", a: 200, b: 100 }
      ].freeze
      CONFIG = { a: { label: "A" }, b: {} }.freeze

      # The stroke runs along the top curve only, from (65, 135) to
      # (596, 5); the fill follows the same curve and closes along the
      # baseline at 265.
      def test_the_stroke_runs_along_the_top_of_the_fill
        html = render_area do |chart|
          chart.with_x_axis(data_key: :month)
          chart.with_y_axis(tick_formatter: ->(value) { "#{value.to_i}u" })
          chart.with_area(data_key: :b)
        end
        fill = html.css('[data-slot="chart-area"]').first["d"]
        stroke = html.css('[data-slot="chart-area-stroke"]').first["d"]
        ticks = html.css('[data-slot="chart-y-axis"] text').map { |text| [text["y"], text.text] }

        assert_match(/\AM65,135C.*,596,5\z/, stroke)
        assert fill.start_with?("#{stroke}L596,265"), "the fill follows the stroke, then the baseline"
        assert fill.end_with?("65,265Z"), "the fill closes along the baseline"
        assert_equal [%w[265 0u], %w[135 50u], %w[5 100u]], ticks
      end

      # A live area chart with a y axis and no x axis tells the browser of
      # the y axis's three ticks only.
      def test_a_live_area_chart_describes_its_y_axis
        html = render_area(live: true) do |chart|
          chart.with_y_axis
          chart.with_area(data_key: :a)
        end
        live = JSON.parse(html.css('script[data-slot="chart-live-payload"]').first.text)

        assert_equal({ "y" => { "tickCount" => 3 } }, live.dig("spec", "axes"))
      end

      private

      def render_area(**, &)
        render_inline(AreaChart::Component.new(data: ROWS, config: CONFIG, id: "a", width: 610, height: 300,
                                               animate: false, **), &)
      end
    end
  end
end
