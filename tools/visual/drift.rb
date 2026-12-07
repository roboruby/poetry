# frozen_string_literal: true

module Visual
  # Whether a picture that differs from its baseline shows a change, or
  # only text drawn a fraction of a pixel apart. A browser update moves
  # text that way in hundreds of pictures at once (Chrome 158 did, in
  # December 2026), and a reviewer needs to see at a glance which of the
  # failing pictures changed.
  #
  # Both pictures are turned grey and blurred, a Gaussian of SIGMA
  # pixels: a glyph moved by less than a pixel blurs to the same shape,
  # while a changed word, color or position does not. The pixels that
  # still differ by more than FUZZ after the blur are counted; none means
  # drift. The blur is linear, so blurring the two pictures and
  # subtracting is blurring their difference, which is zero wherever no
  # pixel changed: only the changed pixels are spread over their
  # neighbours, along each row and then each column.
  #
  # Calibrated on poetry-ui's pictures recorded again in December 2026
  # (e830c3ec and d0f2839c): the 670 that only drifted all blur away, the
  # largest blurred difference among them 0.093; the 17 deliberate changes
  # (a date range drawn in the text color, a drawer's new hint) all stay,
  # the smallest 0.165 with 137 pixels left. A blur of 1.2 pixels was
  # tried first and held drift and change only 1.18 times apart (0.178
  # and 0.210); at 2 pixels they are 1.78 times apart. It takes 0.1 to 0.4
  # seconds a picture, after the walk's own decoding.
  #
  # Its limit: a change with as little ink as a moved glyph blurs away
  # too, a light one-pixel border added or removed among them. The label
  # says where to look first; it does not excuse a look.
  module Drift
    # The blur's spread, in pixels.
    SIGMA = 2.0
    # How far apart two blurred grey values may be, from 0 to 1.
    FUZZ = 0.12
    # The blur's weights along one axis, as [offset, weight].
    LINE = begin
      radius = (SIGMA * 3).ceil
      weights = (-radius..radius).map { |offset| Math.exp(-(offset**2) / (2 * (SIGMA**2))) }
      sum = weights.sum
      (-radius..radius).zip(weights.map { |weight| weight / sum }).freeze
    end
    # What the blur found: the pixels still differing, and the largest blurred difference.
    Result = Struct.new(:remaining, :peak) do
      # @return [Boolean] whether the difference blurs away
      def drift? = remaining.zero?

      # @return [String] a label for a walk's report
      def label = drift? ? "text drift (blurs away)" : "changed (#{remaining} pixels after a blur)"
    end

    module_function

    # Compares two pictures of the same size, after the blur.
    #
    # @param width [Integer] both pictures' width in pixels
    # @param height [Integer] both pictures' height in pixels
    # @param before [Array<Integer>] the baseline's pixels row by row, as
    #   RGBA integers (what ChunkyPNG::Image#pixels gives)
    # @param after [Array<Integer>] the candidate's pixels, the same way
    # @return [Result]
    def measure(width, height, before, after)
      check_sizes(width, height, before, after)
      values = blur(width, height, differences(before, after)).values.map(&:abs)
      Result.new(values.count { |value| value > FUZZ }, values.max || 0.0)
    end

    # Refuses two pictures of different sizes, or a size that is not theirs.
    def check_sizes(width, height, before, after)
      raise ArgumentError, "the pictures are #{before.size} and #{after.size} pixels" unless before.size == after.size
      raise ArgumentError, "#{width}x#{height} is not #{before.size} pixels" unless width * height == before.size
    end

    # The grey difference at each pixel that changed, by index.
    def differences(before, after)
      before.each_index.with_object({}) do |index, changed|
        next if before[index] == after[index]

        difference = grey(before[index]) - grey(after[index])
        changed[index] = difference unless difference.zero?
      end
    end

    # The differences spread along each row, then along each column.
    def blur(width, height, values)
      across = spread(values) { |index, offset| index + offset if ((index % width) + offset).between?(0, width - 1) }
      spread(across) { |index, offset| index + (offset * width) if ((index / width) + offset).between?(0, height - 1) }
    end

    # Adds each value, weighted, to its neighbours along one axis; the
    # block gives a neighbour's index, or nil past the picture's edge.
    def spread(values)
      values.each_with_object(Hash.new(0.0)) do |(index, value), spread|
        LINE.each do |offset, weight|
          neighbour = yield(index, offset)
          spread[neighbour] += value * weight if neighbour
        end
      end
    end

    # An RGBA integer's brightness, from 0 to 1.
    def grey(pixel)
      ((((pixel >> 24) & 0xff) * 0.299) + (((pixel >> 16) & 0xff) * 0.587) + (((pixel >> 8) & 0xff) * 0.114)) / 255.0
    end
  end
end
