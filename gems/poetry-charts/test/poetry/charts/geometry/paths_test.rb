# frozen_string_literal: true

require "test_helper"
require_relative "fixtures_helper"

module Poetry
  module Charts
    module Geometry
      # Line and Area path strings, BYTE-EQUAL to d3-shape across every
      # curve the shadcn blocks use (linear, step x3, natural, monotoneX),
      # including defined-gap subpaths. String equality is the whole point:
      # rounding (JS Math.round at 3 digits) and number formatting (bare
      # integers, shortest floats) are part of the ported contract.
      class PathsTest < ActiveSupport::TestCase
        include FixturesHelper

        GAP = ->(_d, i) { i != 2 }

        def points(name)
          fixtures["point_sets"].fetch(name)
        end

        def test_line_paths_are_byte_equal_to_d3
          fixtures["line_paths"].each do |kase|
            actual = Line.new(curve: kase["curve"]).path(points(kase["points"]))

            assert_equal kase["expected"], actual, "line #{kase["curve"]} over #{kase["points"]}"
          end
        end

        def test_line_paths_with_defined_gaps_are_byte_equal_to_d3
          fixtures["line_paths_gap"].each do |kase|
            actual = Line.new(curve: kase["curve"], defined: GAP).path(points(kase["points"]))

            assert_equal kase["expected"], actual, "gap line #{kase["curve"]}"
          end
        end

        def test_area_paths_are_byte_equal_to_d3
          fixtures["area_paths"].each do |kase|
            actual = Area.new(y0: 120, y1: ->(d, _i) { d[1] }, curve: kase["curve"]).path(points(kase["points"]))

            assert_equal kase["expected"], actual, "area #{kase["curve"]} over #{kase["points"]}"
          end
        end

        def test_area_paths_with_defined_gaps_are_byte_equal_to_d3
          fixtures["area_paths_gap"].each do |kase|
            actual = Area.new(y0: 120, y1: ->(d, _i) { d[1] }, curve: kase["curve"], defined: GAP)
                         .path(points(kase["points"]))

            assert_equal kase["expected"], actual, "gap area #{kase["curve"]}"
          end
        end

        # An area asked for nothing: its baseline is 0 and its top each
        # point's y.
        def test_an_area_as_it_comes_is_byte_equal_to_d3
          fixtures["area_paths_default"].each do |kase|
            actual = Area.new(curve: kase["curve"]).path(points(kase["points"]))

            assert_equal kase["expected"], actual, "area #{kase["curve"]} over #{kase["points"]}"
          end
        end

        def test_an_area_whose_top_has_an_x_of_its_own_is_byte_equal_to_d3
          fixtures["area_paths_x1"].each do |kase|
            actual = Area.new(x1: ->(d, _i) { d[0] + 10 }, y0: 120, curve: kase["curve"]).path(points(kase["points"]))

            assert_equal kase["expected"], actual, "area #{kase["curve"]} over #{kase["points"]}"
          end
        end

        def test_empty_data_returns_nil
          assert_nil Line.new.path([])
          assert_nil Area.new.path([])
        end

        def test_symbol_accessors_read_hashes
          data = [{ x: 0, y: 10 }, { x: 50, y: 20 }]
          actual = Line.new(x: :x, y: :y).path(data)

          assert_equal "M0,10L50,20", actual
        end

        def test_an_accessor_of_one_argument_is_given_the_datum_alone
          data = [{ x: 0, y: 10 }, { x: 50, y: 20 }]

          assert_equal "M0,10L50,20", Line.new(x: ->(d) { d[:x] }, y: ->(d) { d[:y] }).path(data)
          assert_equal "M0,10L50,20L50,5L0,5Z", Area.new(x: ->(d) { d[:x] }, y0: 5, y1: ->(d) { d[:y] }).path(data)
        end

        # The top's own x, named as a key: 10 to the right of the baseline's.
        def test_an_areas_second_x_is_an_accessor_like_the_others
          data = [{ x: 0, right: 10, y: 10 }, { x: 50, right: 60, y: 20 }]

          assert_equal "M10,10L60,20L50,5L0,5Z", Area.new(x: :x, x1: :right, y0: 5, y1: :y).path(data)
        end

        def test_an_accessor_that_is_none_of_the_kinds_is_refused
          error = assert_raises(ArgumentError) { Line.new(x: [0]) }

          assert_equal "bad accessor [0]", error.message
        end

        def test_data_is_anything_that_can_be_walked
          pairs = [[0, 10], [50, 20]]

          assert_equal "M0,10L50,20", Line.new.path(pairs.each)
          assert_equal "M0,10L50,20L50,0L0,0Z", Area.new.path(pairs.each)
        end
      end
    end
  end
end
