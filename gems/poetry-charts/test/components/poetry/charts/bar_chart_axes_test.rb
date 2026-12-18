# frozen_string_literal: true

require "test_helper"

module Poetry
  module Charts
    # The bar chart's own axes, labels and live description, by numbers
    # worked out by hand. The box is 610 by 300 under the default margin
    # of 5; an x axis takes 30 under the plot and a y axis 60 on its left.
    # Three months (100, 400, 200) give bands of a third of the plot, each
    # bar trimmed by a tenth of its band on both sides, and a value domain
    # of 0 to 400.
    class BarChartAxesTest < ViewComponent::TestCase
      ROWS = [{ month: "Jan", a: 100 }, { month: "Feb", a: 400 }, { month: "Mar", a: 200 }].freeze
      CONFIG = { a: { label: "A" } }.freeze
      # A row given as an object that answers to_h, as a query's result can be.
      Row = Data.define(:month, :a)

      # Only an x axis: the plot keeps 30 under it (5 to 265) and runs the
      # whole width, so the bands are 200 wide and the bars 160.
      def test_a_column_chart_with_only_an_x_axis_keeps_room_under_the_plot
        html = render_bars { |chart| chart.with_x_axis(data_key: :month) }

        assert_equal ["M25,200L185,200L185,265L25,265Z", "M225,5L385,5L385,265L225,265Z",
                      "M425,135L585,135L585,265L425,265Z"], paths(html)
        assert_equal [%w[105 273 Jan], %w[305 273 Feb], %w[505 273 Mar]], texts(html, "x-axis", "x", "y")
      end

      # Only a y axis: the plot keeps 60 on its left and runs to the bottom
      # (5 to 295), and the axis shows its three ticks: 0, 200 and 400.
      def test_a_column_chart_with_only_a_y_axis_keeps_room_on_the_left
        html = render_bars(&:with_y_axis)

        assert_equal ["M83,222.5L227,222.5L227,295L83,295Z", "M263,5L407,5L407,295L263,295Z",
                      "M443,150L587,150L587,295L443,295Z"], paths(html)
        assert_equal [%w[57 295 0], %w[57 150 200], %w[57 5 400]], texts(html, "y-axis", "x", "y")
      end

      # Each axis's ticks go through its formatter when it has one: the
      # months as given, the values as the numbers they are.
      def test_the_axes_write_their_ticks_through_their_formatters
        html = render_bars do |chart|
          chart.with_x_axis(data_key: :month, tick_formatter: lambda(&:upcase))
          chart.with_y_axis(tick_formatter: ->(value) { format("$%d", value) })
        end

        assert_equal %w[JAN FEB MAR], html.css('[data-slot="chart-x-axis"] text').map(&:text)
        assert_equal %w[$0 $200 $400], html.css('[data-slot="chart-y-axis"] text').map(&:text)
        assert_equal ["M83,200L227,200L227,265L83,265Z"], paths(html).first(1)
      end

      # Sideways the y axis holds the months and the values run along x,
      # from 65 to 605, in five ticks: the y axis's own count of three is
      # for values, which it does not show here. Bands of 290 / 3, bars
      # rounded to 77.
      def test_sideways_bars_run_along_x_from_the_months_on_the_left
        html = render_bars(orientation: :horizontal) do |chart|
          chart.with_y_axis(data_key: :month)
          chart.with_grid(vertical: true, horizontal: false)
        end

        assert_equal ["M65,14.67L200,14.67L200,91.67L65,91.67Z", "M65,111.33L605,111.33L605,188.33L65,188.33Z",
                      "M65,208L335,208L335,285L65,285Z"], paths(html)
        assert_equal [%w[57 53.33 Jan], %w[57 150 Feb], %w[57 246.67 Mar]], texts(html, "y-axis", "x", "y")
        assert_equal %w[65 200 335 470 605], html.css('[data-slot="chart-grid"] line').pluck("x1")
      end

      # The category strip widens to the longest label, at 6.4 a character
      # plus the tick margin of 8, up to 40% of the width (244 here): a
      # label of 37 needs 244.8, so the strip takes 244, the plot starts at
      # 249, and a label keeps (244 - 8) / 6.4, 36 characters. One of 36
      # stays whole; one of 37 keeps 35 and an ellipsis.
      def test_the_category_strip_fits_the_longest_label_and_cuts_past_its_share
        long = [{ month: "x" * 36, a: 1 }, { month: "y" * 37, a: 2 }]
        html = render_bars(rows: long, orientation: :horizontal) do |chart|
          chart.with_y_axis(data_key: :month)
        end

        assert_equal [["241", "x" * 36], ["241", "#{"y" * 35}…"]], texts(html, "y-axis", "x")
      end

      # Column labels are cut to their band: bands of 200 keep 200 / 6.4,
      # 31 characters, less one for the space between neighbours, so a label
      # of 30 stays whole and one of 31 keeps 29 and an ellipsis.
      def test_a_column_label_is_cut_to_the_band_under_its_bar
        long = [{ month: "x" * 30, a: 1 }, { month: "y" * 31, a: 2 }, { month: "Mar", a: 3 }]
        html = render_bars(rows: long) { |chart| chart.with_x_axis(data_key: :month) }

        assert_equal ["x" * 30, "yyyyyyyyyyyyyyyyyyyyyyyyyyyyy…", "Mar"], texts(html, "x-axis").map(&:last)
      end

      # Forty columns have bands of 15, too narrow for more than a letter: a
      # label keeps its first and the ellipsis, never less.
      def test_a_column_label_keeps_two_characters_however_narrow_its_band
        rows = Array.new(40) { |i| { month: "Jan", a: i } }
        html = render_bars(rows: rows) { |chart| chart.with_x_axis(data_key: :month) }

        assert_equal ["J…"], texts(html, "x-axis").map(&:last).uniq
      end

      # The cut follows the axis's formatter: it is the formatted text that
      # must fit.
      def test_a_column_label_is_cut_after_its_formatter
        rows = [{ month: "x" * 20, a: 1 }, { month: "Feb", a: 2 }, { month: "Mar", a: 3 }]
        html = render_bars(rows: rows) do |chart|
          chart.with_x_axis(data_key: :month, tick_formatter: ->(month) { "#{month} #{month}" })
        end

        assert_equal ["xxxxxxxxxxxxxxxxxxxx xxxxxxxx…", "Feb Feb", "Mar Mar"], texts(html, "x-axis").map(&:last)
      end

      # Rows given as objects are read by their fields: a label of 20 needs
      # 136, 76 more than the 60 the strip has, so the plot starts at 141.
      def test_rows_given_as_objects_size_the_strip_by_their_labels
        html = render_bars(rows: [Row.new(month: "a" * 20, a: 1), Row.new(month: "Feb", a: 2)],
                           orientation: :horizontal) do |chart|
          chart.with_y_axis(data_key: :month)
        end

        assert_equal [["133", "a" * 20], %w[133 Feb]], texts(html, "y-axis", "x")
      end

      # A bar is filled by its series' color variable; a label shows the
      # value, a whole number without its decimals.
      def test_a_bar_is_filled_by_its_series_and_labelled_by_its_value
        html = render_bars(rows: [{ month: "Jan", a: 100 }, { month: "Feb", a: 12.5 }], series: false) do |chart|
          chart.with_bar(data_key: :a, labels: true)
        end

        assert_equal ["var(--color-a)"] * 2, html.css('[data-slot="chart-bar"]').pluck("fill")
        assert_equal %w[100 12.5], html.css('[data-slot="chart-labels"] text').map(&:text)
      end

      def test_the_picture_is_named_as_a_bar_chart
        assert_equal "Bar chart: A", render_bars.css('[data-slot="chart-svg"]').first["aria-label"]
      end

      # What a live chart tells the browser to redraw by: its series and
      # stacks, the key each axis reads and the value axis's tick count,
      # and whether it draws its categories.
      def test_a_live_column_chart_describes_its_axes
        live = live_payload do |chart|
          chart.with_x_axis(data_key: :month)
          chart.with_y_axis
          chart.with_bar(data_key: :a, stack: :total)
        end

        assert_equal [{ "key" => "a", "dataKey" => "a", "stack" => "total" }], live.dig("spec", "series")
        assert_equal({ "x" => { "dataKey" => "month" }, "y" => { "tickCount" => 3 } }, live.dig("spec", "axes"))
        assert live.dig("frame", "categoryAxis")

        only_x = live_payload { |chart| chart.with_x_axis(data_key: :month) && chart.with_bar(data_key: :a) }

        assert_equal({ "x" => { "dataKey" => "month" } }, only_x.dig("spec", "axes"))
        assert only_x.dig("frame", "categoryAxis")

        bare = live_payload { |chart| chart.with_bar(data_key: :a) }

        assert_equal [{ "key" => "a", "dataKey" => "a" }], bare.dig("spec", "series")
        assert_empty bare.dig("spec", "axes").to_h
        refute bare.dig("frame", "categoryAxis")
      end

      def test_a_live_sideways_chart_describes_its_category_axis
        live = live_payload(orientation: :horizontal) do |chart|
          chart.with_y_axis(data_key: :month)
          chart.with_bar(data_key: :a)
        end

        assert_equal({ "y" => { "dataKey" => "month" } }, live.dig("spec", "axes"))
        assert live.dig("frame", "categoryAxis")

        bare = live_payload(orientation: :horizontal) { |chart| chart.with_bar(data_key: :a) }

        assert_empty bare.dig("spec", "axes").to_h
        refute bare.dig("frame", "categoryAxis")
      end

      private

      # The bar chart over the rows, with one series a unless series:
      # false leaves the series to the block.
      def render_bars(rows: ROWS, series: true, **)
        render_inline(BarChart::Component.new(data: rows, config: CONFIG, id: "b", width: 610, height: 300,
                                              animate: false, **)) do |chart|
          yield chart if block_given?
          chart.with_bar(data_key: :a) if series
        end
      end

      def live_payload(**, &)
        html = render_inline(BarChart::Component.new(data: ROWS, config: CONFIG, id: "b", live: true, **), &)
        JSON.parse(html.css('script[data-slot="chart-live-payload"]').first.text)
      end

      def paths(html)
        html.css('[data-slot="chart-bar"]').pluck("d")
      end

      def texts(html, axis, *attributes)
        html.css(%([data-slot="chart-#{axis}"] text)).map { |text| attributes.map { |name| text[name] } << text.text }
      end
    end
  end
end
