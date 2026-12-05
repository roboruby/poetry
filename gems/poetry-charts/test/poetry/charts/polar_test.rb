# frozen_string_literal: true

require "test_helper"

module Poetry
  module Charts
    # The polar math, characterized against recharts' semantics: angles
    # counterclockwise from 3 o'clock (negated into SVG's y-down plane),
    # pies sweep 0 -> 360, sectors clamp at 359.999 so full circles never
    # collapse, zero slices vanish without padding.
    class PolarTest < ActiveSupport::TestCase
      def test_polar_to_cartesian_is_counterclockwise_from_three_oclock
        x, y = Polar.polar_to_cartesian(0, 0, 100, 0)

        assert_in_delta 100, x, 1e-9
        assert_in_delta 0, y, 1e-9

        x, y = Polar.polar_to_cartesian(0, 0, 100, 90)

        assert_in_delta 0, x, 1e-9
        assert_in_delta(-100, y, 1e-9, "90deg points UP (SVG y-down negation)")
      end

      def test_a_corner_too_big_for_the_sweep_falls_back_to_the_plain_sector
        args = { cx: 100, cy: 100, inner_radius: 0, outer_radius: 100, start_angle: 0, end_angle: 30 }

        assert_equal Polar.sector_path(**args), Polar.sector_path_with_corners(**args, corner_radius: 40),
                     "two 40px corners need more than 30 degrees of arc"
        assert_equal Polar.sector_path(**args), Polar.sector_path_with_corners(**args, corner_radius: 0)
      end

      def test_a_ring_with_corners_rounds_all_four_and_a_wedge_closes_at_the_center
        ring = Polar.sector_path_with_corners(cx: 100, cy: 100, inner_radius: 40, outer_radius: 100,
                                              start_angle: 0, end_angle: 120, corner_radius: 8)
        wedge = Polar.sector_path_with_corners(cx: 100, cy: 100, inner_radius: 0, outer_radius: 100,
                                               start_angle: 0, end_angle: 120, corner_radius: 8)

        assert_equal 6, ring.count("A"), "three arcs out, three arcs back"
        assert ring.end_with?("Z")
        assert_equal 3, wedge.count("A")
        assert wedge.end_with?("L100,100Z")
      end

      def test_pie_sectors_split_proportionally_over_the_full_circle
        sectors = Polar.pie_sectors([1, 1, 2])

        assert_equal([0, 90, 180], sectors.map { |s| s[:start_angle] })
        assert_equal([90, 180, 360], sectors.map { |s| s[:end_angle] })
        assert_in_delta 0.25, sectors[0][:percent], 1e-9
        assert_in_delta 45, sectors[0][:mid_angle], 1e-9
      end

      def test_zero_values_collapse_without_consuming_padding
        sectors = Polar.pie_sectors([1, 0, 1], padding_angle: 10)

        assert_equal sectors[1][:start_angle], sectors[1][:end_angle], "zero slices have no sweep"
        # Full circle with 2 non-zero slices: 2 paddings, 340 degrees split evenly.
        assert_in_delta 170, sectors[0][:end_angle] - sectors[0][:start_angle], 1e-9
      end

      def test_sector_path_shapes
        wedge = Polar.sector_path(cx: 100, cy: 100, inner_radius: 0, outer_radius: 50,
                                  start_angle: 0, end_angle: 90)

        assert wedge.start_with?("M150,100"), "starts at 3 o'clock on the outer radius"
        assert_includes wedge, "A50,50,0,0,0,"
        assert wedge.end_with?("L100,100Z"), "wedges close through the center"

        ring = Polar.sector_path(cx: 100, cy: 100, inner_radius: 30, outer_radius: 50,
                                 start_angle: 0, end_angle: 180)

        assert_equal 2, ring.scan("A").length, "rings arc both radii"
        assert_includes ring, "A30,30,0,0,1,", "the inner arc sweeps back"
      end

      def test_full_circle_endpoints_never_coincide
        path = Polar.sector_path(cx: 0, cy: 0, inner_radius: 0, outer_radius: 10,
                                 start_angle: 0, end_angle: 360)

        assert_includes path, "A10,10,0,1,0,", "the large-arc flag engages"
        assert_includes path, "10,0.0002", "359.999 keeps the endpoints measurably apart at 4dp"
      end

      def test_percent_values_resolve
        assert_in_delta 140, Polar.percent_value("80%", 175), 1e-9
        assert_in_delta 60, Polar.percent_value(60, 175), 1e-9
        assert_in_delta 999, Polar.percent_value(nil, 175, 999), 1e-9
      end

      def test_a_sign_is_one_of_three
        assert_equal [-1, 0, 0, 1], [Polar.sign(-3), Polar.sign(0), Polar.sign(0.0), Polar.sign(2.5)]
      end

      def test_the_largest_radius_is_half_the_shorter_side
        assert_equal [100.0, 100.0], [Polar.max_radius(300, 200), Polar.max_radius(200, 300)]
      end

      def test_a_value_that_is_no_number_takes_no_slice
        assert_equal [[0.0, 360.0], [360.0, 360.0], [360.0, 360.0]], angles(Polar.pie_sectors([1, "5", nil]))
      end

      def test_values_that_sum_to_nothing_make_no_slices
        assert_equal([[], [], [], []], [[], [0, 0], [-1, 1], [-2, 1]].map { |values| Polar.pie_sectors(values) })
      end

      def test_slices_run_clockwise_when_the_end_is_below_the_start
        sectors = Polar.pie_sectors([1, 1], start_angle: 90, end_angle: -30)

        assert_equal [[90.0, 30.0], [30.0, -30.0]], angles(sectors)
        assert_equal [60.0, 0.0], sectors.pluck(:mid_angle)
      end

      def test_a_sweep_is_one_full_turn_at_most
        assert_equal [[0.0, 180.0], [180.0, 360.0]], angles(Polar.pie_sectors([1, 1], end_angle: 720))
        assert_equal [[0.0, -180.0], [-180.0, -360.0]], angles(Polar.pie_sectors([1, 1], end_angle: -720))
      end

      # Half a circle with three slices has two gaps between them and none
      # after the last: 160 degrees are left to share out.
      def test_a_part_circle_pads_between_its_slices_only
        sectors = Polar.pie_sectors([1, 1, 2], end_angle: 180, padding_angle: 10)

        assert_equal [[0.0, 40.0], [50.0, 90.0], [100.0, 180.0]], angles(sectors)
      end

      # A full circle pads after its last slice too, and a slice of zero
      # stands where the slice before it ended, with no gap of its own.
      def test_a_full_circle_pads_after_every_slice_that_has_a_value
        sectors = Polar.pie_sectors([1, 0, 1], padding_angle: 10)

        assert_equal [[0.0, 170.0], [170.0, 170.0], [180.0, 350.0]], angles(sectors)
      end

      # With a smallest angle of 10, each slice that has a value takes 10
      # first and the 340 left are shared by value: 10 + 3.4 and 10 + 336.6.
      def test_a_slice_under_the_smallest_angle_gives_every_slice_that_much_first
        assert_angles [[0, 13.4], [13.4, 360]], Polar.pie_sectors([1, 99], min_angle: 10)
        assert_angles [[0, 0], [0, 13.4], [13.4, 360]], Polar.pie_sectors([0, 1, 99], min_angle: 10)
      end

      def test_the_smallest_angle_counts_only_when_a_slice_with_a_value_is_under_it
        assert_angles [[0, 90], [90, 360]], Polar.pie_sectors([1, 3], min_angle: 10)
        assert_angles [[0, 90], [90, 360]], Polar.pie_sectors([1, 3], min_angle: 90),
                      "a slice of just that much is not under it"
        assert_angles [[0, 0], [0, 90], [90, 360]], Polar.pie_sectors([0, 1, 3], min_angle: 10),
                      "a slice of zero is not"
        assert_equal Polar.pie_sectors([-1, 3]), Polar.pie_sectors([-1, 3], min_angle: -10),
                     "nor is any, under an angle below zero"
      end

      # A corner of 10 inside an arc of 30 is a circle whose centre is 20
      # out, so it touches the arc asin(10 / 20) = 30 degrees round from the
      # edge, and touches the edge 20 * cos(30) out.
      def test_a_corner_inside_an_arc_touches_the_arc_and_the_edge
        up = Polar.tangent_circle(cx: 0, cy: 0, radius: 30, angle: 0, sign: 1, corner_radius: 10)
        down = Polar.tangent_circle(cx: 0, cy: 0, radius: 30, angle: 0, sign: -1, corner_radius: 10)

        assert_in_delta 30, up[:theta], 1e-9
        assert_point [25.98076211, -15], up[:circle_tangency]
        assert_point [17.32050808, 0], up[:line_tangency]
        assert_point [25.98076211, 15], down[:circle_tangency]
      end

      # Outside an arc of 10 the same corner's centre is again 20 out, and
      # it touches the arc at its own radius of 10.
      def test_a_corner_outside_an_arc_touches_it_from_the_far_side
        corner = Polar.tangent_circle(cx: 0, cy: 0, radius: 10, angle: 0, sign: 1, corner_radius: 10, external: true)

        assert_in_delta 30, corner[:theta], 1e-9
        assert_point [8.66025404, -5], corner[:circle_tangency]
        assert_point [17.32050808, 0], corner[:line_tangency]
      end

      # A ring from 20 to 50 with corners of 5: the outer corners' centres
      # are 45 out and the inner ones' 25, so they touch their arcs
      # asin(5 / 45) = 6.38 and asin(5 / 25) = 11.54 degrees in from each edge.
      def test_a_rounded_ring_is_drawn_point_by_point
        ring = { cx: 100, cy: 100, inner_radius: 20, outer_radius: 50, corner_radius: 5 }

        assert_equal "M144.7214,100A5,5,0,0,0,149.6904,94.4444A50,50,0,0,0,79.9661,54.1891A5,5,0,0,0,77.6393,61.2702" \
                     "L87.7526,78.7868A5,5,0,0,0,93.6661,81.0294A20,20,0,0,1,119.5959,96A5,5,0,0,0,124.4949,100Z",
                     Polar.sector_path_with_corners(**ring, start_angle: 0, end_angle: 120)
        assert_equal "M100,55.2786A5,5,0,0,1,105.5556,50.3096A50,50,0,0,1,145.8109,120.0339" \
                     "A5,5,0,0,1,138.7298,122.3607L121.2132,112.2474A5,5,0,0,1,118.9706,106.3339" \
                     "A20,20,0,0,0,104,80.4041A5,5,0,0,1,100,75.5051Z",
                     Polar.sector_path_with_corners(**ring, start_angle: 90, end_angle: -30), "clockwise"
        assert_equal "M144.7214,100A5,5,0,0,0,149.6904,94.4444A50,50,0,1,0,94.4444,149.6904A5,5,0,0,0,100,144.7214" \
                     "L100,124.4949A5,5,0,0,0,96,119.5959A20,20,0,1,1,119.5959,96A5,5,0,0,0,124.4949,100Z",
                     Polar.sector_path_with_corners(**ring, start_angle: 0, end_angle: 270), "past half a turn"
        assert_equal "M100,55.2786A5,5,0,0,1,105.5556,50.3096A50,50,0,1,1,50.3096,105.5556A5,5,0,0,1,55.2786,100" \
                     "L75.5051,100A5,5,0,0,1,80.4041,104A20,20,0,1,0,104,80.4041A5,5,0,0,1,100,75.5051Z",
                     Polar.sector_path_with_corners(**ring, start_angle: 90, end_angle: -180),
                     "clockwise past half a turn"
      end

      # A sweep of 190 leaves each arc under half a turn once its two
      # corners are taken off: 177.2 degrees outside, 166.9 inside.
      def test_an_arc_is_large_by_what_is_left_between_its_corners
        ring = { cx: 100, cy: 100, inner_radius: 20, outer_radius: 50, corner_radius: 5 }

        assert_equal "M144.7214,100A5,5,0,0,0,149.6904,94.4444A50,50,0,0,0,50.0998,103.1575" \
                     "A5,5,0,0,0,55.9581,107.7658L75.8772,104.2535A5,5,0,0,0,80.0072,99.4636" \
                     "A20,20,0,0,1,119.5959,96A5,5,0,0,0,124.4949,100Z",
                     Polar.sector_path_with_corners(**ring, start_angle: 0, end_angle: 190)
      end

      # A ring from 10 to 30 with corners of 10 has corners of 30 degrees
      # inside and out, so a sweep of 240 leaves both arcs half a turn.
      def test_an_arc_of_half_a_turn_is_not_large
        assert_equal "M117.3205,100A10,10,0,0,0,125.9808,85A30,30,0,0,0,74.0192,115A10,10,0,0,0,91.3397,115" \
                     "L91.3397,115A10,10,0,0,0,91.3397,105A10,10,0,0,1,108.6603,95A10,10,0,0,0,117.3205,100Z",
                     Polar.sector_path_with_corners(cx: 100, cy: 100, inner_radius: 10, outer_radius: 30,
                                                    corner_radius: 10, start_angle: 0, end_angle: 240)
      end

      def test_a_rounded_wedge_is_drawn_point_by_point
        wedge = { cx: 100, cy: 100, inner_radius: 0, outer_radius: 50, corner_radius: 5 }

        assert_equal "M144.7214,100A5,5,0,0,0,149.6904,94.4444A50,50,0,0,0,79.9661,54.1891" \
                     "A5,5,0,0,0,77.6393,61.2702L100,100Z",
                     Polar.sector_path_with_corners(**wedge, start_angle: 0, end_angle: 120)
        assert_equal "M144.7214,100A5,5,0,0,0,149.6904,94.4444A50,50,0,1,0,94.4444,149.6904" \
                     "A5,5,0,0,0,100,144.7214L100,100Z",
                     Polar.sector_path_with_corners(**wedge, start_angle: 0, end_angle: 270), "past half a turn"
      end

      def test_a_full_turn_has_no_corners_to_round
        ring = { cx: 100, cy: 100, inner_radius: 20, outer_radius: 50, start_angle: -180, end_angle: 180 }

        assert_equal Polar.sector_path(**ring), Polar.sector_path_with_corners(**ring, corner_radius: 5)
      end

      def test_a_plain_sector_is_drawn_point_by_point
        ring = { cx: 100, cy: 100, inner_radius: 20, outer_radius: 50 }

        assert_equal "M100,50A50,50,0,0,1,143.3013,125L117.3205,110A20,20,0,0,0,100,80Z",
                     Polar.sector_path(**ring, start_angle: 90, end_angle: -30), "clockwise"
        assert_equal "M100,50A50,50,0,0,1,143.3013,125L100,100Z",
                     Polar.sector_path(**ring, inner_radius: 0, start_angle: 90, end_angle: -30), "a clockwise wedge"
        assert_equal "M150,100A50,50,0,1,0,100,150L100,120A20,20,0,1,1,120,100Z",
                     Polar.sector_path(**ring, start_angle: 0, end_angle: 270), "past half a turn"
        assert_equal "M135.3553,64.6447A50,50,0,0,0,135.3553,64.6447L114.1421,85.8579A20,20,0,0,1,114.1421,85.8579Z",
                     Polar.sector_path(**ring, start_angle: 45, end_angle: 45), "no sweep: out and back on one line"
        assert_equal Polar.sector_path(**ring, start_angle: 0, end_angle: 360),
                     Polar.sector_path(**ring, start_angle: 0, end_angle: 720), "two turns are drawn as one"
      end

      private

      def angles(sectors)
        sectors.map { |sector| [sector[:start_angle], sector[:end_angle]] }
      end

      def assert_angles(expected, sectors, message = nil)
        assert_equal expected.length, sectors.length, message
        expected.flatten.zip(angles(sectors).flatten).each { |want, got| assert_in_delta want, got, 1e-9, message }
      end

      def assert_point(expected, point)
        expected.zip(point).each { |want, got| assert_in_delta want, got, 1e-7 }
      end
    end
  end
end
