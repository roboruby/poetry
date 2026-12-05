# frozen_string_literal: true

require "test_helper"
require_relative "fixtures_helper"

module Poetry
  module Charts
    module Geometry
      # d3-array ticks / tickIncrement / tickStep against the d3 oracle,
      # out to the edges: no ticks asked for, a span of nothing, an end
      # that is no number.
      class TicksTest < ActiveSupport::TestCase
        include FixturesHelper

        def test_ticks_match_d3
          fixtures["ticks"].each do |kase|
            assert_numbers_equal kase["expected"], Ticks.ticks(*kase["args"]), "ticks(#{kase["args"].join(", ")})"
          end
        end

        def test_tick_increment_matches_d3
          fixtures["tick_increment"].each do |kase|
            assert_number_equal kase["expected"], Ticks.tick_increment(*kase["args"]),
                                "tick_increment(#{kase["args"].join(", ")})"
          end
        end

        def test_tick_step_matches_d3
          fixtures["tick_step"].each do |kase|
            assert_number_equal kase["expected"], Ticks.tick_step(*kase["args"]),
                                "tick_step(#{kase["args"].join(", ")})"
          end
        end

        # JS turns what it is given into numbers of one kind; a whole number
        # comes back as the float it is.
        def test_a_tick_is_a_float
          kinds = [Ticks.ticks(5, 5, 5), Ticks.ticks(0, 10, 1)].map { |run| run.map(&:class) }

          assert_equal [[Float], [Float, Float]], kinds
        end
      end
    end
  end
end
