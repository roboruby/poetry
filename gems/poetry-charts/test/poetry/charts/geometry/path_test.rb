# frozen_string_literal: true

require "test_helper"

module Poetry
  module Charts
    module Geometry
      # The path buffer the generators write into, and the two JavaScript
      # habits its numbers keep: rounding by floor(x + 0.5), and printing a
      # whole number bare.
      class PathTest < ActiveSupport::TestCase
        def test_each_verb_writes_its_letter_and_its_numbers
          path = Path.new
          path.move_to(0, 0)
          path.line_to(10, 20.5)
          path.quadratic_curve_to(1, 2, 3, 4)
          path.bezier_curve_to(5, 6, 7, 8, 9, 10)
          path.close_path

          assert_equal "M0,0L10,20.5Q1,2,3,4C5,6,7,8,9,10Z", path.to_s
        end

        def test_numbers_are_rounded_to_the_digits_asked_for
          thousandths = written(digits: 3) { |path| path.move_to(1.2345, -1.2345) && path.line_to(0.0005, 0.0004) }

          assert_equal "M1.235,-1.234L0.001,0", thousandths
          assert_equal "M1.3,2", written(digits: 1) { |path| path.move_to(1.25, 1.95) }
          assert_equal "M1,3", written(digits: 0) { |path| path.move_to(0.5, 2.5) }
        end

        # With no digits a number is written whole, and one that is not a
        # float is written as the float it stands for.
        def test_with_no_digits_a_number_is_written_as_it_is
          half = ->(count) { Rational(count, 2) }
          whole = lambda do |path|
            path.move_to(half[3], half[5])
            path.line_to(Rational(1, 8), Rational(5, 4))
            path.quadratic_curve_to(half[1], half[7], half[9], half[11])
            path.bezier_curve_to(half[13], half[15], half[17], half[19], half[21], half[23])
          end

          assert_equal "M1.5,2.5L0.125,1.25Q0.5,3.5,4.5,5.5C6.5,7.5,8.5,9.5,10.5,11.5", written(digits: nil, &whole)
          assert_equal "M1.23456789,0.5", written(digits: nil) { |path| path.move_to(1.23456789, BigDecimal("0.5")) }
        end

        def test_a_path_with_nothing_drawn_has_nothing_to_close
          assert_equal "", written(&:close_path)
          assert_predicate Path.new, :empty?
          refute_predicate Path.new.tap { |path| path.move_to(0, 0) }, :empty?
        end

        # Closing takes the pen back to where the subpath began. A subpath
        # that began with no move has nowhere to go back to, so it closes
        # once and then has no point left to close from.
        def test_a_subpath_closes_from_any_verb_and_once_when_it_began_with_no_move
          twice = ->(path) { 2.times { path.close_path } }
          drawn = {
            "M1,1Z" => ->(path) { path.move_to(1, 1) && path.close_path },
            "M1,1ZZ" => ->(path) { path.move_to(1, 1) && twice[path] },
            "L1,1Z" => ->(path) { path.line_to(1, 1) && twice[path] },
            "Q1,1,2,2Z" => ->(path) { path.quadratic_curve_to(1, 1, 2, 2) && twice[path] },
            "C1,1,2,2,3,3Z" => ->(path) { path.bezier_curve_to(1, 1, 2, 2, 3, 3) && twice[path] }
          }

          drawn.each { |expected, drawing| assert_equal expected, written(&drawing) }
        end

        def test_a_number_rounds_as_javascript_rounds
          assert_equal([3, -2, 0, 1, -1], [2.5, -2.5, -0.5, 0.5, -0.6].map { |value| Geometry.js_round(value) })
        end

        def test_a_number_prints_as_javascript_prints_it
          printed = [80.0, 80, -3.0, 0.0, -0.0, 1.5, -0.125, 1e20, 0.1 + 0.2].map { |value| Geometry.js_number(value) }

          assert_equal ["80", "80", "-3", "0", "0", "1.5", "-0.125", "100000000000000000000", "0.30000000000000004"],
                       printed
        end

        # Ruby writes a float under 0.0001 with an exponent; JavaScript
        # waits until it is under 0.000001. Such a number is written out in
        # decimals, twelve at most.
        def test_a_small_number_prints_in_decimals
          printed = [0.00001, 0.000015, -0.00002, 1.0e-12, 1.0e-13].map { |value| Geometry.js_number(value) }

          assert_equal ["0.00001", "0.000015", "-0.00002", "0.000000000001", "0"], printed
        end

        def test_a_flag_is_true_as_javascript_reads_it
          flags = [nil, Float::NAN, 0, 0.0, 1, -2.5].map { |value| Geometry.js_truthy?(value) }

          assert_equal [false, false, false, false, true, true], flags
        end

        private

        def written(digits: 3, &)
          Path.new(digits: digits).tap(&).to_s
        end
      end
    end
  end
end
