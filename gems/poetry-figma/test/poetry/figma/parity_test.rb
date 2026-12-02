# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "zlib"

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
end
