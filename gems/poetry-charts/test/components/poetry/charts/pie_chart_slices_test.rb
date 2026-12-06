# frozen_string_literal: true

require "test_helper"

module Poetry
  module Charts
    # The pie chart's slices, fills and labels, by numbers worked out by
    # hand. The box is 210 by 210 under the default margin of 5, so the
    # center is 105, 105, the largest radius 100 and the rim 80. Values of
    # 300, 0 and 100 make a slice of three quarters and one of a quarter;
    # the slice with no value is left out.
    class PieChartSlicesTest < ViewComponent::TestCase
      ROWS = [{ name: "a", v: 300 }, { name: "b", v: 0 }, { name: "c", v: 100 }].freeze
      CONFIG = { a: { label: "A", color: "#f00" }, c: { label: "C" } }.freeze

      # The slices keep their places (0 and 2) and run from 3 o'clock: a to
      # 6 o'clock the long way round, c back to 3 o'clock. a takes its
      # flat config color; c has none, so the series color.
      def test_a_slice_with_no_value_is_left_out_and_the_others_keep_their_places
        sectors = render_pie { |chart| chart.with_pie(data_key: :v) }.css('[data-slot="chart-pie-sector"]')
        drawn = sectors.map { |sector| [sector["data-index"], sector["fill"], sector["d"]] }

        assert_equal [["0", "#f00", "M185,105A80,80,0,1,0,105,185L105,105Z"],
                      ["2", "var(--color-v)", "M105,185A80,80,0,0,0,185,105L105,105Z"]], drawn
      end

      # A slice whose name has a themed config entry paints the variable
      # the chart writes for both themes, here and in the tooltip.
      def test_a_themed_slice_paints_its_own_variable
        themed = { a: { label: "A", theme: { light: "#f00", dark: "#900" } },
                   c: { label: "C", theme: { light: "#00f", dark: "#009" } } }
        html = render_pie(config: themed) do |chart|
          chart.with_pie(data_key: :v)
          chart.with_tooltip
        end

        assert_equal %w[var(--color-a) var(--color-c)], html.css('[data-slot="chart-pie-sector"]').pluck("fill")
        assert_equal %w[var(--color-a) var(--color-c)], coordinates(html)["colors"]
      end

      def test_a_slice_whose_name_is_not_in_the_config_paints_the_series_color
        html = render_pie(rows: [{ name: "a", v: 1 }, { name: "zz", v: 1 }]) { |chart| chart.with_pie(data_key: :v) }

        assert_equal %w[#f00 var(--color-v)], html.css('[data-slot="chart-pie-sector"]').pluck("fill")
      end

      # The labels stand halfway between the hole and the rim, at the
      # middle of their slice (135 and 315 degrees): 40 from the center in
      # a pie, 105 -/+ 40 cos 45 = 76.72 and 133.28; 60 in a donut with a
      # hole of 40, 62.57 and 147.43. Without label_key: they show the
      # value, whole.
      def test_the_value_labels_stand_at_the_middle_radius
        pie = render_pie { |chart| chart.with_pie(data_key: :v, labels: :list) }
        donut = render_pie(rows: [{ name: "a", v: 187.5 }, { name: "c", v: 62.5 }]) do |chart|
          chart.with_pie(data_key: :v, inner_radius: 40, labels: :list)
        end

        assert_equal [%w[76.72 76.72 300], %w[133.28 133.28 100]], labels(pie)
        assert_equal [%w[62.57 62.57 187], %w[147.43 147.43 62]], labels(donut)
      end

      # A rim given as nil is the default one, four fifths of the largest
      # radius: a single slice is the whole ring at 80.
      def test_a_rim_given_as_nil_is_the_default_one
        html = render_pie(rows: [{ name: "a", v: 100 }]) { |chart| chart.with_pie(data_key: :v, outer_radius: nil) }

        assert_equal ["M185,105A80,80,0,1,0,185,105.0014L105,105Z"],
                     html.css('[data-slot="chart-pie-sector"]').pluck("d")
      end

      def test_a_pie_with_no_rows_draws_no_slices
        html = render_pie(rows: nil) { |chart| chart.with_pie(data_key: :v) }

        assert_empty html.css('[data-slot="chart-pie-sector"]')
        assert_equal "Pie chart: A, C", html.css('[data-slot="chart-svg"]').first["aria-label"]
      end

      private

      def render_pie(rows: ROWS, config: CONFIG, &)
        render_inline(PieChart::Component.new(data: rows, config: config, id: "p", width: 210, height: 210,
                                              animate: false), &)
      end

      def labels(html)
        html.css('[data-slot="chart-labels"] text').map { |text| [text["x"], text["y"], text.text] }
      end

      def coordinates(html)
        JSON.parse(html.css('script[data-slot="chart-coordinates"]').first.text)
      end
    end
  end
end
