# frozen_string_literal: true

require "test_helper"
require_relative "../tools/visual/drift"

# How a picture walk tells text drawn a fraction of a pixel apart from a
# change, on pictures drawn here: dark strokes on white, placed at any
# fraction of a pixel and shaded by how much of each pixel they cover.
class VisualDriftTest < Minitest::Test
  Drift = Visual::Drift
  WIDTH = 80
  HEIGHT = 24

  def test_the_same_picture_is_drift_with_nothing_left
    words = picture(strokes(10, 40))
    result = Drift.measure(WIDTH, HEIGHT, words, words)

    assert_equal [0, 0.0], [result.remaining, result.peak]
    assert_predicate result, :drift?
  end

  # What a browser update does to text: every glyph a fraction of a
  # pixel to one side.
  def test_text_moved_by_a_fraction_of_a_pixel_blurs_away
    [0.2, 0.4, 0.6].each do |shift|
      result = measure(picture(strokes(10, 40)), picture(strokes(10 + shift, 40 + shift)))

      assert_predicate result, :drift?, "moved by #{shift}: #{result.remaining} left, peak #{result.peak}"
      assert_equal "text drift (blurs away)", result.label
    end
  end

  # The date picker's range, drawn in the text color where it was grey.
  def test_text_drawn_darker_is_a_change
    result = measure(picture(strokes(10, 40), ink: 0.45), picture(strokes(10, 40), ink: 0.9))

    refute_predicate result, :drift?
    assert_match(/\Achanged \(\d+ pixels after a blur\)\z/, result.label)
  end

  def test_a_word_moved_by_a_few_pixels_is_a_change
    refute_predicate measure(picture(strokes(10, 40)), picture(strokes(14, 44))), :drift?
  end

  def test_a_word_replaced_by_a_longer_one_is_a_change
    refute_predicate measure(picture(strokes(10, 30)), picture(strokes(10, 60))), :drift?
  end

  # The blur's limit, written down: a change too faint and too thin to
  # survive it reads as drift, so a walk's report asks for a look anyway.
  def test_a_faint_hairline_removed_blurs_away_too
    hairline = picture([[0, WIDTH, 0.1]], rows: 12..12)

    assert_predicate measure(hairline, picture([])), :drift?
  end

  def test_pictures_of_different_sizes_are_refused
    error = assert_raises(ArgumentError) { Drift.measure(WIDTH, HEIGHT, picture([]), picture([]).first(10)) }

    assert_includes error.message, "1920 and 10 pixels"
  end

  def test_a_size_that_does_not_match_the_pixels_is_refused
    assert_raises(ArgumentError) { Drift.measure(WIDTH + 1, HEIGHT, picture([]), picture([])) }
  end

  private

  def measure(before, after) = Drift.measure(WIDTH, HEIGHT, before, after)

  # A word's strokes from one place to another: 1.5 pixels wide, every 3.
  def strokes(from, to, ink: 0.9)
    (from...to).step(3).map { |left| [left, left + 1.5, ink] }
  end

  # White, with each stroke [left, right, ink] shading the pixels it
  # covers in the given rows, as RGBA integers row by row.
  def picture(marks, rows: 6..17, ink: nil)
    Array.new(WIDTH * HEIGHT) do |index|
      row, column = index.divmod(WIDTH)
      dark = rows.cover?(row) ? darkness(marks, column, ink) : 0.0
      rgba((255 * (1 - [dark, 1.0].min)).round)
    end
  end

  def darkness(marks, column, ink) = marks.sum { |left, right, depth| coverage(column, left, right) * (ink || depth) }

  def coverage(column, left, right) = [[column + 1, right].min - [column, left].max, 0].max

  def rgba(grey) = (grey << 24) | (grey << 16) | (grey << 8) | 0xff
end
