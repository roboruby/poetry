# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "zlib"

# Parity: Figma's exports against Chrome's renders, each PNG decoded (every row filter, every 8-bit color
# type) and flattened onto the page color, then compared pixel by pixel where the two overlap.
class ParityTest < Minitest::Test
  # A width x height RGBA PNG of one color, written with a Sub filter on
  # every row so the decoder's filters are exercised.
  def png(width, height, rgba)
    rows = Array.new(height) do
      first = rgba.pack("C4")
      rest = ([0, 0, 0, 0] * (width - 1)).pack("C*")
      "\x01".b + first + rest
    end
    chunk = ->(type, data) { [data.bytesize].pack("N") + type + data + [Zlib.crc32(type + data)].pack("N") }
    "\x89PNG\r\n\x1A\n".b + chunk.call("IHDR", [width, height, 8, 6, 0, 0, 0].pack("NNCCCCC")) +
      chunk.call("IDAT", Zlib::Deflate.deflate(rows.join)) + chunk.call("IEND", "")
  end

  def test_decodes_filtered_rows
    image = Poetry::Figma::Parity.decode(png(3, 2, [10, 20, 30, 255]))

    assert_equal [3, 2], [image.width, image.height]
    assert_equal [10, 20, 30, 255] * 6, image.pixels
  end

  def test_identical_pictures_do_not_differ_and_a_size_change_is_reported
    Dir.mktmpdir do |dir|
      %w[chrome figma].each { |side| Dir.mkdir(File.join(dir, side)) }
      File.binwrite(File.join(dir, "chrome", "a.png"), png(4, 4, [0, 0, 0, 255]))
      File.binwrite(File.join(dir, "figma", "a.png"), png(4, 4, [0, 0, 0, 255]))
      File.binwrite(File.join(dir, "chrome", "b.png"), png(4, 4, [0, 0, 0, 255]))
      File.binwrite(File.join(dir, "figma", "b.png"), png(9, 4, [255, 255, 255, 255]))
      a, b = Poetry::Figma::Parity.new(File.join(dir, "chrome"), File.join(dir, "figma")).report

      assert_equal [true, 0.0], a.values_at("same_size", "differing")
      assert_equal [false, 1.0], b.values_at("same_size", "differing")
    end
  end

  def test_an_unchanged_pair_keeps_its_cached_row_and_a_changed_one_is_compared_again
    Dir.mktmpdir do |dir|
      %w[chrome figma].each { |side| Dir.mkdir(File.join(dir, side)) }
      File.binwrite(File.join(dir, "chrome", "a.png"), png(4, 4, [0, 0, 0, 255]))
      File.binwrite(File.join(dir, "figma", "a.png"), png(4, 4, [0, 0, 0, 255]))
      parity = Poetry::Figma::Parity.new(File.join(dir, "chrome"), File.join(dir, "figma"))
      cache = {}
      parity.report(cache: cache)
      cache["a.png"]["row"] = cache["a.png"]["row"].merge("differing" => 0.5)

      assert_in_delta 0.5, parity.report(cache: cache).first["differing"]

      File.binwrite(File.join(dir, "figma", "a.png"), png(4, 4, [255, 255, 255, 255]))

      assert_in_delta 1.0, parity.report(cache: cache).first["differing"]
      assert_in_delta 1.0, cache["a.png"]["row"]["differing"]
    end
  end

  # --- decoding -------------------------------------------------------------------------------

  CHANNELS = { 0 => 1, 2 => 3, 4 => 2, 6 => 4 }.freeze

  # An 8-bit PNG of +rows+ (each a flat list of channel bytes), each row written with the filter +filters+
  # gives it in turn (0 none, 1 sub, 2 up, 3 average, 4 Paeth), as an encoder would.
  def encode(width, rows, color: 6, filters: [0], depth: 8, interlace: 0)
    channels = CHANNELS.fetch(color)
    previous = Array.new(width * channels, 0)
    data = rows.each_with_index.map do |row, index|
      filter = filters[index % filters.size]
      filtered = row.each_with_index.map do |x, i|
        a = i >= channels ? row[i - channels] : 0
        c = i >= channels ? previous[i - channels] : 0
        (x - predict(filter, a, previous[i], c)) & 0xFF
      end
      previous = row
      [filter, *filtered].pack("C*")
    end
    chunk = ->(type, bytes) { [bytes.bytesize].pack("N") + type + bytes + [Zlib.crc32(type + bytes)].pack("N") }
    "\x89PNG\r\n\x1A\n".b + chunk.call("IHDR", [width, rows.size, depth, color, 0, 0, interlace].pack("NNCCCCC")) +
      chunk.call("IDAT", Zlib::Deflate.deflate(data.join)) + chunk.call("IEND", "")
  end

  def predict(filter, left, above, corner)
    case filter
    when 1 then left
    when 2 then above
    when 3 then (left + above) / 2
    when 4 then paeth(left, above, corner)
    else 0
    end
  end

  # The Paeth predictor as the PNG specification writes it.
  def paeth(left, above, corner)
    estimate = left + above - corner
    to_left, to_above, to_corner = [left, above, corner].map { |value| (estimate - value).abs }
    if to_left <= to_above && to_left <= to_corner then left
    elsif to_above <= to_corner then above
    else corner
    end
  end

  # Rows of channel bytes: most from a few values, so the predictors meet ties, some from the whole range.
  def noise(width, height, channels, seed)
    random = Random.new(seed)
    Array.new(height) do
      Array.new(width * channels) do
        random.rand(4).zero? ? random.rand(256) : [0, 1, 2, 3, 128, 255].sample(random: random)
      end
    end
  end

  def test_decodes_rows_written_with_every_filter
    rows = noise(9, 10, 4, 1)
    (0..4).each do |filter|
      image = Poetry::Figma::Parity.decode(encode(9, rows, filters: [filter]))

      assert_equal [9, 10, rows.flatten], [image.width, image.height, image.pixels], "filter #{filter}"
    end
    mixed = Poetry::Figma::Parity.decode(encode(9, rows, filters: [4, 3, 2, 1, 0]))

    assert_equal rows.flatten, mixed.pixels
  end

  def test_decodes_gray_gray_with_alpha_and_rgb_as_rgba
    {
      0 => ->(px) { [px[0], px[0], px[0], 255] },
      4 => ->(px) { [px[0], px[0], px[0], px[1]] },
      2 => ->(px) { [px[0], px[1], px[2], 255] }
    }.each do |color, widen|
      rows = noise(5, 4, CHANNELS.fetch(color), color)
      image = Poetry::Figma::Parity.decode(encode(5, rows, color: color, filters: [4, 1]))

      assert_equal rows.flatten.each_slice(CHANNELS.fetch(color)).flat_map(&widen), image.pixels, "color #{color}"
    end
  end

  def test_refuses_what_is_not_an_8_bit_non_interlaced_png
    rows = [[0, 0, 0, 255]]

    assert_equal "not a PNG",
                 assert_raises(ArgumentError) { Poetry::Figma::Parity.decode("GIF89a\x00\x00".b) }.message
    [{ interlace: 1 }, { depth: 16 }, { depth: 16, interlace: 1 }].each do |header|
      error = assert_raises(ArgumentError) { Poetry::Figma::Parity.decode(encode(1, rows, **header)) }

      assert_equal "only 8-bit non-interlaced PNGs are read", error.message
    end
  end

  # --- comparing --------------------------------------------------------------------------------

  def compare(chrome, figma, background: [255, 255, 255])
    Dir.mktmpdir do |dir|
      %w[chrome figma].each { |side| Dir.mkdir(File.join(dir, side)) }
      File.binwrite(File.join(dir, "chrome", "a.png"), chrome)
      File.binwrite(File.join(dir, "figma", "a.png"), figma)
      Poetry::Figma::Parity.new(File.join(dir, "chrome"), File.join(dir, "figma"), background: background)
                           .report.first.except("name")
    end
  end

  def solid(width, height, rgba) = encode(width, Array.new(height) { rgba * width })

  def test_a_pixel_differs_when_one_channel_moves_more_than_the_threshold
    grey = [100, 100, 100, 255]

    assert_equal [0.0, 0.0], compare(solid(2, 2, grey), solid(2, 2, grey)).values_at("differing", "mean")
    assert_equal [0.0, 32.0],
                 compare(solid(2, 2, grey), solid(2, 2, [132, 132, 132, 255])).values_at("differing", "mean")
    assert_equal [1.0, 11.0],
                 compare(solid(2, 2, grey), solid(2, 2, [133, 100, 100, 255])).values_at("differing", "mean")
  end

  def test_pictures_are_compared_where_they_overlap_pixel_by_pixel
    white = [255, 255, 255, 255]
    # A 3 x 2 picture whose second pixel alone is black, against a white 2 x 3 one: of the 2 x 2 they share, one
    # pixel differs.
    marked = encode(3, [white + [0, 0, 0, 255] + white, white * 3])

    assert_equal({ "chrome" => [3, 2], "figma" => [2, 3], "same_size" => true, "differing" => 0.25, "mean" => 63.75 },
                 compare(marked, solid(2, 3, white)))
  end

  def test_two_pictures_are_the_same_size_within_two_pixels_each_way
    black = [0, 0, 0, 255]

    assert(compare(solid(4, 4, black), solid(6, 6, black))["same_size"])
    refute(compare(solid(4, 4, black), solid(4, 7, black))["same_size"])
    refute(compare(solid(4, 4, black), solid(7, 4, black))["same_size"])
  end

  def test_a_translucent_pixel_is_flattened_onto_the_page_color
    tinted = solid(1, 1, [200, 100, 50, 128])
    # 200 x 128/255 + 255 x 127/255 = 227, 100 -> 177, 50 -> 152 against white: a mean of (28 + 78 + 103) / 3.
    assert_equal [1.0, 69.67], compare(tinted, solid(1, 1, [255, 255, 255, 255])).values_at("differing", "mean")
    assert_equal [0.0, 0.0], compare(solid(1, 1, [9, 9, 9, 0]), solid(1, 1, [0, 0, 0, 255]), background: [0, 0, 0])
      .values_at("differing", "mean")
  end

  def test_only_pictures_both_sides_have_are_compared
    Dir.mktmpdir do |dir|
      %w[chrome figma].each { |side| Dir.mkdir(File.join(dir, side)) }
      File.binwrite(File.join(dir, "chrome", "a.png"), solid(1, 1, [0, 0, 0, 255]))
      File.binwrite(File.join(dir, "figma", "a.png"), solid(1, 1, [0, 0, 0, 255]))
      File.binwrite(File.join(dir, "chrome", "only-chrome.png"), solid(1, 1, [0, 0, 0, 255]))
      File.write(File.join(dir, "chrome", "notes.txt"), "not a picture")
      File.write(File.join(dir, "figma", "notes.txt"), "not a picture")

      assert_equal(["a.png"], Poetry::Figma::Parity.new(File.join(dir, "chrome"), File.join(dir, "figma"))
                                                   .report.map { it["name"] })
    end
  end

  def test_a_cached_row_is_kept_only_for_the_same_page_color
    Dir.mktmpdir do |dir|
      %w[chrome figma].each { |side| Dir.mkdir(File.join(dir, side)) }
      File.binwrite(File.join(dir, "chrome", "a.png"), solid(2, 2, [0, 0, 0, 0]))
      File.binwrite(File.join(dir, "figma", "a.png"), solid(2, 2, [255, 255, 255, 255]))
      cache = {}
      on = ->(page) { Poetry::Figma::Parity.new(File.join(dir, "chrome"), File.join(dir, "figma"), background: page) }

      assert_in_delta 0.0, on.call([255, 255, 255]).report(cache: cache).first["differing"]
      assert_in_delta 1.0, on.call([0, 0, 0]).report(cache: cache).first["differing"]
    end
  end
end
