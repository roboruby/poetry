# frozen_string_literal: true

require "test_helper"

module Poetry
  module Charts
    # What every chart family has of its own: the scope its colors are
    # keyed by, and the name a screen reader gives the picture.
    class ChartFamilyTest < ViewComponent::TestCase
      ROWS = [{ month: "Jan", a: 100, b: 200 }, { month: "Feb", a: 400, b: 100 }].freeze
      CONFIG = { a: { label: "A", color: "var(--chart-1)" }, b: { color: "var(--chart-2)" } }.freeze

      def test_a_chart_given_an_id_is_scoped_by_it
        assert_equal "chart-sales", scope(chart(id: "sales"))
      end

      def test_a_chart_given_no_id_takes_a_scope_of_its_own
        assert_match(/\Achart-\w+\z/, scope(chart))
      end

      # Two charts on a page must not share an id: what a chart names inside
      # its picture is named from the scope it took.
      def test_the_ids_inside_the_picture_are_written_from_its_scope
        html = render_inline(ComposedChart::Component.new(data: ROWS, config: CONFIG)) do |composed|
          composed.with_area(data_key: :a)
        end

        assert_equal "#{scope(html)}-reveal", html.css("clipPath").first["id"]
        assert_equal "url(##{scope(html)}-reveal)", html.css('[data-slot="chart-areas"]').first["clip-path"]
      end

      # A series with no label goes by its key.
      def test_the_picture_is_named_by_its_label_or_by_its_series
        assert_equal "Sales by month", picture(chart(label: "Sales by month"))["aria-label"]
        assert_equal "Line chart: A, b", picture(chart)["aria-label"]
      end

      private

      def chart(**)
        render_inline(LineChart::Component.new(data: ROWS, config: CONFIG, **)) do |line|
          line.with_line(data_key: :a)
          line.with_line(data_key: :b)
        end
      end

      def scope(html)
        html.css("[data-chart]").first["data-chart"]
      end

      def picture(html)
        html.css('[data-slot="chart-svg"]').first
      end
    end
  end
end
