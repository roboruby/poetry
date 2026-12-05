# frozen_string_literal: true

module Poetry
  module Charts
    module Geometry
      # The curve state machines - including the `_line`
      # undefined/0/1/NaN dance that decides where subpaths close (JS
      # truthiness via Geometry.js_truthy?; `1 - undefined` becomes NaN
      # via js_flip). The set matches the families' curve: whitelist:
      # linear, step (+before/after), natural, and monotone_x.
      #
      # @example Build a curve writing into a fresh path buffer
      #   Poetry::Charts::Geometry::Curve.build(:natural, Path.new)
      module Curve
        # Curve name -> builder for its state machine.
        REGISTRY = {
          linear: ->(context) { Linear.new(context) },
          step: ->(context) { Step.new(context, 0.5) },
          step_before: ->(context) { Step.new(context, 0.0) },
          step_after: ->(context) { Step.new(context, 1.0) },
          natural: ->(context) { Natural.new(context) },
          monotone_x: ->(context) { MonotoneX.new(context) }
        }.freeze

        module_function

        # A curve state machine writing into the given path context.
        #
        # @param name [Symbol] the curve name
        # @param context [Path] the path context the curve writes into
        def build(name, context)
          builder = REGISTRY[name.to_sym] or
            raise ArgumentError, "unknown curve #{name.inspect} (one of #{REGISTRY.keys.join(", ")})"
          builder.call(context)
        end

        # JS `1 - line` where line may be undefined (nil) or NaN.
        #
        # @param line [Numeric, nil] the line state flag
        def self.js_flip(line)
          line.nil? ? Float::NAN : 1 - line
        end

        # Shared area/line bookkeeping (identical across all four curves).
        # @api private
        module LineState
          # Marks the start of an area: the next segment opens a subpath.
          def area_start
            @line = 0
          end

          # Marks the end of an area.
          def area_end
            @line = Float::NAN
          end

          private

          # Whether the line state reads as true the way the source's JavaScript does.
          def line_truthy?
            Geometry.js_truthy?(@line)
          end

          # JS: this._line || (this._line !== 0 && <extra>)
          def close_on_line_end?(extra)
            line_truthy? || (@line != 0 && extra)
          end

          # Flips the line state between its two values.
          def flip_line
            @line = Curve.js_flip(@line)
          end
        end

        # Straight segments between points.
        # @api private
        class Linear
          include LineState

          # A linear curve writing into the path context.
          def initialize(context)
            @context = context
            @line = nil
          end

          # Resets the point count for a new line.
          def line_start
            @point = 0
          end

          # Closes the path when the line state asks for it, then flips the state.
          def line_end
            @context.close_path if close_on_line_end?(@point == 1)
            flip_line
          end

          # Adds a point: a move for the first, a line for the rest.
          def point(x, y)
            x = x.to_f
            y = y.to_f
            case @point
            when 0
              @point = 1
              line_truthy? ? @context.line_to(x, y) : @context.move_to(x, y)
            else
              @point = 2
              @context.line_to(x, y)
            end
          end
        end

        # Right-angle steps between points; t places the riser (0 before,
        # 0.5 midway, 1 after).
        # @api private
        class Step
          include LineState

          # A step curve writing into the path context, stepping at fraction t.
          def initialize(context, t)
            @context = context
            @t = t
            @line = nil
          end

          # Resets the pending point for a new line.
          def line_start
            @x = @y = Float::NAN
            @point = 0
          end

          # Draws the pending step, closes the path when asked, and mirrors the step for the return leg.
          def line_end
            @context.line_to(@x, @y) if @t.positive? && @t < 1 && @point == 2
            @context.close_path if close_on_line_end?(@point == 1)
            # JS: if (this._line >= 0) - false for undefined and NaN.
            return if @line.nil? || @line.to_f.nan?

            @t = 1 - @t
            @line = 1 - @line
          end

          # Adds a point, drawing the horizontal and vertical legs of the step from the previous one.
          def point(x, y)
            x = x.to_f
            y = y.to_f
            case @point
            when 0
              @point = 1
              line_truthy? ? @context.line_to(x, y) : @context.move_to(x, y)
            else
              @point = 2
              if @t <= 0
                @context.line_to(@x, y)
                @context.line_to(x, y)
              else
                x1 = (@x * (1 - @t)) + (x * @t)
                @context.line_to(x1, @y)
                @context.line_to(x1, y)
              end
            end
            @x = x
            @y = y
          end
        end

        # A natural cubic spline through every point.
        # @api private
        class Natural
          include LineState

          # A natural cubic spline writing into the path context.
          def initialize(context)
            @context = context
            @line = nil
          end

          # Starts collecting the points of a new line.
          def line_start
            @xs = []
            @ys = []
          end

          # Draws the collected points as a natural cubic spline.
          def line_end
            x = @xs
            y = @ys
            n = x.length

            if n.positive?
              line_truthy? ? @context.line_to(x[0], y[0]) : @context.move_to(x[0], y[0])
              if n == 2
                @context.line_to(x[1], y[1])
              elsif n > 2
                px = Natural.control_points(x)
                py = Natural.control_points(y)
                (0...(n - 1)).each do |i0|
                  i1 = i0 + 1
                  @context.bezier_curve_to(px[0][i0], py[0][i0], px[1][i0], py[1][i0], x[i1], y[i1])
                end
              end
            end

            @context.close_path if close_on_line_end?(n == 1)
            flip_line
          end

          # Collects a point for the spline.
          def point(x, y)
            @xs << x.to_f
            @ys << y.to_f
          end

          # The tridiagonal control-point solve
          # (https://www.particleincell.com/2012/bezier-splines/).
          def self.control_points(x)
            n = x.length - 1
            a = Array.new(n)
            b = Array.new(n)
            r = Array.new(n)

            a[0] = 0.0
            b[0] = 2.0
            r[0] = x[0] + (2 * x[1])
            (1...(n - 1)).each do |i|
              a[i] = 1.0
              b[i] = 4.0
              r[i] = (4 * x[i]) + (2 * x[i + 1])
            end
            a[n - 1] = 2.0
            b[n - 1] = 7.0
            r[n - 1] = (8 * x[n - 1]) + x[n]

            (1...n).each do |i|
              m = a[i] / b[i - 1]
              b[i] -= m
              r[i] -= m * r[i - 1]
            end

            a[n - 1] = r[n - 1] / b[n - 1]
            (n - 2).downto(0) { |i| a[i] = (r[i] - a[i + 1]) / b[i] }
            b[n - 1] = (x[n] + a[n - 1]) / 2
            (0...(n - 1)).each { |i| b[i] = (2 * x[i + 1]) - a[i + 1] }

            [a, b]
          end
        end

        # A cubic that preserves monotonicity in x - no overshoot between
        # points.
        # @api private
        class MonotoneX
          include LineState

          # A monotone-in-x cubic curve writing into the path context.
          def initialize(context)
            @context = context
            @line = nil
          end

          # Resets the previous points and tangent for a new line.
          def line_start
            @x0 = @x1 = @y0 = @y1 = @t0 = Float::NAN
            @point = 0
          end

          # Draws the last segment, closes the path when asked, and flips the state.
          def line_end
            case @point
            when 2 then @context.line_to(@x1, @y1)
            when 3 then emit(@t0, slope2(@t0))
            end
            @context.close_path if close_on_line_end?(@point == 1)
            flip_line
          end

          # Adds a point, emitting the previous segment with monotone tangents.
          def point(x, y)
            x = x.to_f
            y = y.to_f
            return if x == @x1 && y == @y1 # ignore coincident points

            case @point
            when 0
              @point = 1
              line_truthy? ? @context.line_to(x, y) : @context.move_to(x, y)
              t1 = Float::NAN
            when 1
              @point = 2
              t1 = Float::NAN
            when 2
              @point = 3
              t1 = slope3(x, y)
              emit(slope2(t1), t1)
            else
              t1 = slope3(x, y)
              emit(@t0, t1)
            end

            @x0 = @x1
            @x1 = x
            @y0 = @y1
            @y1 = y
            @t0 = t1
          end

          private

          # The sign of a value as a float, negative or positive one.
          def sign(value)
            value.negative? ? -1.0 : 1.0
          end

          # Steffen (1990) monotone tangent slopes. The JS `(h0 || h1 < 0 &&
          # -0)` denominator trick yields signed zero when h0 is 0, so the
          # division produces the correctly signed infinity.
          def slope3(x2, y2)
            h0 = @x1 - @x0
            h1 = x2 - @x1
            d0 = if h0.zero?
                   h1.negative? ? -0.0 : 0.0
                 else
                   h0
                 end
            d1 = if h1.zero?
                   h0.negative? ? -0.0 : 0.0
                 else
                   h1
                 end
            s0 = (@y1 - @y0) / d0
            s1 = (y2 - @y1) / d1
            p = ((s0 * h1) + (s1 * h0)) / (h0 + h1)
            least = [s0.abs, s1.abs, 0.5 * p.abs]
            # JS Math.min is not a number once one of its arguments is, and
            # the tangent is then 0; Ruby's min refuses to compare one. No
            # other step here makes one: 0 times an infinity needs both
            # slopes infinite, which leaves p not a number.
            return 0.0 if least.any?(&:nan?)

            (sign(s0) + sign(s1)) * least.min
          end

          # The tangent at the current point from the previous tangent.
          def slope2(t)
            h = @x1 - @x0
            Geometry.js_truthy?(h) ? (((3 * (@y1 - @y0)) / h) - t) / 2 : t
          end

          # Hermite -> cubic Bezier (control points at thirds).
          def emit(t0, t1)
            dx = (@x1 - @x0) / 3
            @context.bezier_curve_to(@x0 + dx, @y0 + (dx * t0), @x1 - dx, @y1 - (dx * t1), @x1, @y1)
          end
        end
      end
    end
  end
end
