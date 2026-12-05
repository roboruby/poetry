# frozen_string_literal: true

module Poetry
  module Charts
    module Geometry
      module Scale
        # A linear scale reduced to the closed poetry surface: a
        # two-point numeric domain/range with bimap normalization
        # (descending domains supported), ticks via Geometry::Ticks, and
        # the nice() domain extension. Degenerate domains map every
        # input to the range midpoint.
        #
        # @example Map a value into an inverted pixel range
        #   Poetry::Charts::Geometry::Scale::Linear
        #     .new(domain: [0, 100], range: [300, 5]).call(50)
        class Linear
          attr_reader :domain, :range

          # A linear scale from the domain to the range.
          # @param domain [Array<Numeric>] the two-point input interval
          # @param range [Array<Numeric>] the two-point output interval
          def initialize(domain: [0.0, 1.0], range: [0.0, 1.0])
            @domain = domain.map(&:to_f)
            @range = range.map(&:to_f)
          end

          # The range value for a domain value.
          #
          # @param value [Numeric]
          # @return [Float]
          def call(value)
            bimap(value.to_f, domain, range)
          end
          alias [] call

          # The domain value for a range value - the inverse map.
          #
          # @param value [Numeric]
          # @return [Float]
          def invert(value)
            bimap(value.to_f, range, domain)
          end

          # Float-exact ticks across the domain.
          #
          # @param count [Integer] the ticks wanted
          # @return [Array<Float>]
          def ticks(count = 10)
            Ticks.ticks(domain.first, domain.last, count)
          end

          # Extends the domain to tick-increment boundaries, iterating
          # until the increment is stable. Returns a NEW scale (poetry
          # immutability).
          #
          # @param count [Integer] the ticks the nice step is chosen for
          # @return [Linear]
          def nice(count = 10)
            d = domain.dup
            i0 = 0
            i1 = d.length - 1
            start = d[i0]
            stop = d[i1]
            prestep = nil
            max_iter = 10

            if stop < start
              start, stop = stop, start
              i0, i1 = i1, i0
            end

            while max_iter.positive?
              max_iter -= 1
              step = Ticks.tick_increment(start, stop, count)
              if step == prestep
                d[i0] = start
                d[i1] = stop
                break
              end
              # An increment that is no finite number (a span of nothing, no
              # ticks asked for, an end that is none): JS churns it into NaN
              # and leaves the domain as it was; so does this.
              break unless step.finite?

              if step.positive?
                start = (start / step).floor * step
                stop = (stop / step).ceil * step
              else
                start = (start * step).ceil / step
                stop = (stop * step).floor / step
              end
              prestep = step
            end

            self.class.new(domain: d, range: range)
          end

          private

          # d3's bimap: a descending source swaps both sides, then the
          # value's share of the source interval is taken of the target
          # one, blended as d3 blends (a * (1 - t) + b * t: the same
          # arithmetic, so the same float to the last digit).
          def bimap(value, source, target)
            s0, s1 = source
            t0, t1 = target
            if s1 < s0
              s0, s1 = s1, s0
              t0, t1 = t1, t0
            end

            t = normalize(value, s0, s1)
            (t0 * (1 - t)) + (t1 * t)
          end

          # A degenerate (zero-span) interval maps everything to t = 0.5.
          def normalize(value, from, to)
            span = to - from
            return 0.5 if span.zero?

            (value - from) / span
          end
        end
      end
    end
  end
end
