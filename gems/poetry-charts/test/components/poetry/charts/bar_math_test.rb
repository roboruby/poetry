# frozen_string_literal: true

require "test_helper"

module Poetry
  module Charts
    # The bars by their numbers, read off the rendered chart: where each
    # bar stands in its band, how wide it is, how its corners are rounded.
    # Every expected path is worked out by hand on a box of 610 by 300 with
    # an x axis, where the plot runs from 5 to 605 and from 5 to 265, three
    # categories have bands of 200, and a domain of 0 to 400 puts 100 at
    # y 200, 200 at 135 and 400 at 5.
    class BarMathTest < ViewComponent::TestCase
      ROWS = [
        { month: "Jan", a: 100, b: 200, c: 300 },
        { month: "Feb", a: 400, b: 100, c: 200 },
        { month: "Mar", a: 200, b: 300, c: 100 }
      ].freeze
      CONFIG = {
        a: { label: "A", color: "var(--chart-1)" },
        b: { label: "B", color: "var(--chart-2)" },
        c: { label: "C", color: "var(--chart-3)" }
      }.freeze

      # A band of 200 loses a tenth on each side: one bar is 160 wide.
      def test_one_series_fills_its_band_but_for_the_trim
        expected = ["M25,200L185,200L185,265L25,265Z", "M225,5L385,5L385,265L225,265Z",
                    "M425,135L585,135L585,265L425,265Z"]

        assert_equal expected, paths(bars { |chart| chart.with_bar(data_key: :a) })
      end

      def test_a_trim_given_as_a_bare_number_is_pixels
        thin = bars(bar_category_gap: "90") { |chart| chart.with_bar(data_key: :a) }

        assert_equal "M95,200L115,200L115,265L95,265Z", paths(thin).first
      end

      # (160 - 100) / 2 = 30 each, the second 130 along.
      def test_two_series_share_the_band_with_the_gap_between
        pair = bars(bar_gap: 100) { |chart| chart.with_bar(data_key: :a) && chart.with_bar(data_key: :b) }

        assert_equal ["M25,200L55,200L55,265L25,265Z", "M155,135L185,135L185,265L155,265Z"], paths(pair).values_at(0, 3)
      end

      # A gap of 160 would leave the two bars no width: they stand side by
      # side with none, 80 each.
      def test_a_gap_that_leaves_no_room_is_dropped
        pair = bars(bar_gap: 160) { |chart| chart.with_bar(data_key: :a) && chart.with_bar(data_key: :b) }

        assert_equal ["M25,200L105,200L105,265L25,265Z", "M105,135L185,135L185,265L105,265Z"],
                     paths(pair).values_at(0, 3)
      end

      # (160 - 8) / 3 = 50.67, drawn as 51.
      def test_a_bars_width_is_rounded_to_whole_pixels
        three = bars do |chart|
          chart.with_bar(data_key: :a) && chart.with_bar(data_key: :b) && chart.with_bar(data_key: :c)
        end

        assert_equal ["M25,200L76,200L76,265L25,265Z", "M80,135L131,135L131,265L80,265Z",
                      "M135,70L186,70L186,265L135,265Z"], paths(three).values_at(0, 3, 6)
      end

      # On a box of 13 the bands are 1 wide and a bar 0.8: rounding it
      # would take it to 1, the whole band.
      def test_a_bar_under_a_pixel_wide_is_left_as_it_is
        assert_equal "M5.1,200L5.9,200L5.9,265L5.1,265Z", paths(bars(width: 13) { |chart|
          chart.with_bar(data_key: :a)
        }).first
      end

      def test_a_value_that_is_missing_has_no_bar
        rows = [{ month: "Jan", a: 100 }, { month: "Feb", a: nil }, { month: "Mar", a: 200 }]
        drawn = bars(data: rows) { |chart| chart.with_bar(data_key: :a) }

        assert_equal %w[0 2], drawn.pluck("data-index")
        assert_equal ["M25,135L185,135L185,265L25,265Z", "M425,5L585,5L585,265L425,265Z"], paths(drawn)
      end

      # Stacked, the two share one slot: 100 then 200 on a domain of 0 to
      # 600, where 100 lies a sixth of the way up 260.
      def test_stacked_series_stand_in_one_slot
        stacked = bars { |chart| chart.with_bar(data_key: :a, stack: :s) && chart.with_bar(data_key: :b, stack: :s) }

        assert_equal ["M25,221.67L185,221.67L185,265L25,265Z", "M25,135L185,135L185,221.67L25,221.67Z"],
                     paths(stacked).values_at(0, 3)
      end

      # -- the corners ----------------------------------------------------------

      # The first bar, from 25 to 185 and from 200 to 265, with corners of
      # 2, 4, 6 and 8 from its top left round to its bottom left.
      CORNERED = "M25,202A2,2,0,0,1,27,200L181,200A4,4,0,0,1,185,204" \
                 "L185,259A6,6,0,0,1,179,265L33,265A8,8,0,0,1,25,257Z"

      def test_each_corner_takes_its_own_radius
        cornered = bars { |chart| chart.with_bar(data_key: :a, radius: [2, 4, 6, 8]) }

        assert_equal CORNERED, paths(cornered).first
      end

      # A radius read off a form arrives as text, one corner or four.
      def test_a_radius_given_as_text_is_read_as_its_number
        four = bars { |chart| chart.with_bar(data_key: :a, radius: %w[2 4 6 8]) }
        one = bars { |chart| chart.with_bar(data_key: :a, radius: "4") }

        assert_equal CORNERED, paths(four).first
        assert_equal "M25,204A4,4,0,0,1,29,200L181,200A4,4,0,0,1,185,204" \
                     "L185,261A4,4,0,0,1,181,265L29,265A4,4,0,0,1,25,261Z", paths(one).first
      end

      # The first bar is 160 by 65 and takes 32.5; the second, 160 by 260,
      # takes all 40.
      def test_a_radius_is_held_to_half_the_shorter_side
        round = paths(bars { |chart| chart.with_bar(data_key: :a, radius: 40) })

        assert_equal "M25,232.5A32.5,32.5,0,0,1,57.5,200L152.5,200A32.5,32.5,0,0,1,185,232.5" \
                     "L185,232.5A32.5,32.5,0,0,1,152.5,265L57.5,265A32.5,32.5,0,0,1,25,232.5Z", round[0]
        assert_equal "M225,45A40,40,0,0,1,265,5L345,5A40,40,0,0,1,385,45L385,225A40,40,0,0,1,345,265" \
                     "L265,265A40,40,0,0,1,225,225Z", round[1]
      end

      # A bar 20 wide and 260 high: its width is the shorter side.
      def test_a_narrow_bars_radius_is_held_by_its_width
        narrow = bars(bar_category_gap: "90") { |chart| chart.with_bar(data_key: :a, radius: 40) }

        assert_equal "M295,15A10,10,0,0,1,305,5L305,5A10,10,0,0,1,315,15L315,255A10,10,0,0,1,305,265" \
                     "L305,265A10,10,0,0,1,295,255Z", paths(narrow)[1]
      end

      # Two categories have bands of 300, and a domain of -100 to 300 puts
      # 0 at y 200. The bar under it hangs from there, its square corners
      # below, and grows from the top.
      def test_a_bar_under_nothing_hangs_from_the_zero_line_with_square_corners_where_asked
        rows = [{ month: "Jan", a: -100 }, { month: "Feb", a: 300 }]
        drawn = bars(data: rows) { |chart| chart.with_bar(data_key: :a, radius: [4, 4, 0, 0]) }

        assert_equal ["M35,204A4,4,0,0,1,39,200L271,200A4,4,0,0,1,275,204L275,265L35,265Z",
                      "M335,9A4,4,0,0,1,339,5L571,5A4,4,0,0,1,575,9L575,200L335,200Z"], paths(drawn)
        assert_equal %w[top bottom], drawn.pluck("data-motion-origin")
      end

      # -- sideways -------------------------------------------------------------

      # On a box 310 high with the categories' strip of 60 on the left, the
      # plot runs from 65 to 605 and from 5 to 305: bands of 100 down the
      # side, bars 80 high, and 100 of 400 a quarter of the way along 540.
      def test_horizontal_bars_run_from_the_left_down_the_side
        sideways = render_inline(chart(orientation: :horizontal, height: 310, margin: { left: 5 })) do |chart|
          chart.with_y_axis(data_key: :month)
          chart.with_bar(data_key: :a)
        end.css('[data-slot="chart-bar"]')

        assert_equal ["M65,15L200,15L200,95L65,95Z", "M65,115L605,115L605,195L65,195Z",
                      "M65,215L335,215L335,295L65,295Z"], paths(sideways)
        assert_equal %w[left left left], sideways.pluck("data-motion-origin")
      end

      private

      def chart(data: ROWS, **)
        BarChart::Component.new(data: data, config: CONFIG, id: "bars", width: 610, height: 300, **)
      end

      def bars(**, &)
        render_inline(chart(**)) do |chart|
          chart.with_x_axis(data_key: :month)
          yield(chart)
        end.css('[data-slot="chart-bar"]')
      end

      def paths(drawn)
        drawn.pluck("d")
      end
    end
  end
end
