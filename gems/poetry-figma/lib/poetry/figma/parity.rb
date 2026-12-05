# frozen_string_literal: true

require "digest"
require "json"
require "zlib"

module Poetry
  module Figma
    # How closely Figma's export of each built variant matches Chrome's
    # render of the same component. Both pictures are flattened onto white
    # (Figma exports a transparent background, Chrome draws the page's),
    # then compared pixel by pixel: the share of pixels that differ by more
    # than {THRESHOLD} on any channel, and the mean difference.
    #
    # The sizes are the structural check. A variant whose Figma picture is a
    # different size from Chrome's laid out differently, whatever the
    # pixels say; text antialiasing differs between the two renderers, so
    # some pixel difference at glyph edges is expected and is measured
    # against the ceiling the spike calibrates.
    #
    # @example
    #   Poetry::Figma::Parity.new("tmp/chrome", "tmp/figma").report
    class Parity
      # A pixel differs when any channel moves more than this (0..255).
      THRESHOLD = 32

      # One decoded PNG: width, height and RGBA bytes, row by row.
      Image = Struct.new(:width, :height, :pixels)

      # @param chrome [String] the directory of Chrome's renders
      # @param figma [String] the directory of Figma's exports, the same file names
      # @param background [Array<Integer>] the page color both pictures are flattened onto
      def initialize(chrome, figma, background: [255, 255, 255])
        @background = background
        @chrome = chrome
        @figma = figma
      end

      # One row per picture the two directories share. With a cache (the
      # rows of an earlier report, by name, each with its two pictures'
      # digests), a picture pair that has not changed takes its row from
      # it instead of being compared again; the cache is updated in place.
      # Decoding is the slow part, and a round usually changes few pictures.
      #
      # @param cache [Hash, nil]
      # @return [Array<Hash>] name, sizes, differing share and mean difference
      def report(cache: nil)
        Dir.children(@chrome).select { |name| name.end_with?(".png") }.sort.filter_map do |name|
          other = File.join(@figma, name)
          next unless File.exist?(other)

          chrome = File.binread(File.join(@chrome, name))
          figma = File.binread(other)
          digests = [Digest::SHA256.hexdigest(chrome), Digest::SHA256.hexdigest(figma)]
          kept = cache&.dig(name)
          next kept["row"] if kept && kept["digests"] == digests && kept["background"] == @background

          row = compare(name, self.class.decode(chrome), self.class.decode(figma))
          cache[name] = { "digests" => digests, "background" => @background, "row" => row } if cache
          row
        end
      end

      # Decodes an 8-bit, non-interlaced PNG (gray, gray with alpha, RGB or RGBA).
      #
      # @param bytes [String]
      # @return [Image]
      def self.decode(bytes)
        raise ArgumentError, "not a PNG" unless bytes.byteslice(0, 8) == "\x89PNG\r\n\x1A\n".b

        offset = 8
        data = +""
        header = nil
        while offset < bytes.bytesize
          length = bytes.byteslice(offset, 4).unpack1("N")
          type = bytes.byteslice(offset + 4, 4)
          chunk = bytes.byteslice(offset + 8, length)
          header = chunk.unpack("NNCCCCC") if type == "IHDR"
          data << chunk if type == "IDAT"
          offset += 12 + length
        end
        width, height, depth, color, _, _, interlace = header
        raise ArgumentError, "only 8-bit non-interlaced PNGs are read" unless depth == 8 && interlace.zero?

        channels = { 0 => 1, 2 => 3, 4 => 2, 6 => 4 }.fetch(color) { raise ArgumentError, "color type #{color}" }
        Image.new(width, height, rgba(unfilter(Zlib::Inflate.inflate(data), width, height, channels), channels))
      end

      # Reverses the five PNG row filters.
      def self.unfilter(raw, width, height, channels)
        stride = width * channels
        out = Array.new(height * stride, 0)
        previous = Array.new(stride, 0)
        height.times do |row|
          base = row * (stride + 1)
          filter = raw.getbyte(base)
          line = Array.new(stride)
          stride.times do |i|
            x = raw.getbyte(base + 1 + i)
            a = i >= channels ? line[i - channels] : 0
            b = previous[i]
            c = i >= channels ? previous[i - channels] : 0
            line[i] = (x + case filter
                           when 1 then a
                           when 2 then b
                           when 3 then (a + b) / 2
                           when 4 then paeth(a, b, c)
                           else 0
                           end) & 0xFF
          end
          out[row * stride, stride] = line
          previous = line
        end
        out
      end

      def self.paeth(a, b, c)
        p = a + b - c
        pa = (p - a).abs
        pb = (p - b).abs
        pc = (p - c).abs
        return a if pa <= pb && pa <= pc

        pb <= pc ? b : c
      end

      # Every pixel as four bytes, whatever the source carried.
      def self.rgba(values, channels)
        return values if channels == 4

        values.each_slice(channels).flat_map do |px|
          case channels
          when 1 then [px[0], px[0], px[0], 255]
          when 2 then [px[0], px[0], px[0], px[1]]
          else [px[0], px[1], px[2], 255]
          end
        end
      end

      private

      def compare(name, chrome, figma)
        width = [chrome.width, figma.width].min
        height = [chrome.height, figma.height].min
        differing = 0
        total = 0
        height.times do |y|
          width.times do |x|
            left = over(chrome, x, y)
            right = over(figma, x, y)
            delta = left.zip(right).map { |l, r| (l - r).abs }
            differing += 1 if delta.max > THRESHOLD
            total += delta.sum / 3.0
          end
        end
        count = [width * height, 1].max
        { "name" => name, "chrome" => [chrome.width, chrome.height], "figma" => [figma.width, figma.height],
          "same_size" => (chrome.width - figma.width).abs <= 2 && (chrome.height - figma.height).abs <= 2,
          "differing" => (differing.to_f / count).round(4), "mean" => (total / count).round(2) }
      end

      # A pixel composited over the page's background, as three channels.
      def over(image, x, y)
        index = ((y * image.width) + x) * 4
        r, g, b, a = image.pixels[index, 4]
        alpha = a / 255.0
        [r, g, b].zip(@background).map { |channel, page| ((channel * alpha) + (page * (1 - alpha))).round }
      end
    end
  end
end
