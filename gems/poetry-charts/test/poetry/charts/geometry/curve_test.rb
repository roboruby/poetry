# frozen_string_literal: true

require "test_helper"
require_relative "fixtures_helper"

module Poetry
  module Charts
    module Geometry
      # The curves driven verb by verb, as a caller of one may drive them
      # and the line and area generators never do: a line with no point, one
      # point alone, a line after an area has ended, a third line inside one
      # area, whole numbers for coordinates. Every expected path is what the
      # d3 curve of the same name wrote for the same verbs.
      class CurveTest < ActiveSupport::TestCase
        include FixturesHelper

        def test_each_curve_writes_what_d3_writes_for_the_same_verbs
          fixtures["curve_scripts"].each do |kase|
            buffer = Path.new
            output = Curve.build(kase["curve"], buffer)
            kase["calls"].each { |verb, *arguments| output.public_send(verb, *arguments) }

            assert_equal kase["expected"], buffer.to_s, "#{kase["script"]}, #{kase["curve"]}"
          end
        end

        def test_a_curve_that_is_not_one_is_refused_with_the_ones_there_are
          error = assert_raises(ArgumentError) { Curve.build(:wobbly, Path.new) }

          assert_equal "unknown curve :wobbly (one of linear, step, step_before, step_after, natural, monotone_x)",
                       error.message
        end

        # JavaScript's `1 - line`: what is undefined or not a number stays
        # not a number, and 0 and 1 change places.
        def test_a_line_state_flips_as_javascript_subtracts
          assert_predicate Curve.js_flip(nil), :nan?
          assert_predicate Curve.js_flip(Float::NAN), :nan?
          assert_equal [1, 0, 0.0], [Curve.js_flip(0), Curve.js_flip(1), Curve.js_flip(1.0)]
        end
      end
    end
  end
end
