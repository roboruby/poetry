# frozen_string_literal: true

module Poetry
  module Figma
    # Colors between Poetry's OKLCH and Figma's sRGB. Figma stores a color
    # as four floats in sRGB (0 to 1); Poetry writes its tokens in OKLCH,
    # and Chrome reports computed colors in whatever space they were
    # written in (oklch, oklab, rgb, color(srgb ...)). This module parses
    # the forms Chrome reports and converts them to the one Figma takes.
    #
    # A color outside sRGB is brought inside by lowering its chroma at the
    # same lightness and hue until it fits, the way a browser maps an
    # out-of-gamut color for display.
    #
    # @example
    #   Poetry::Figma::Color.parse("oklch(0.205 0 0)") # => {"r"=>0.090..., "g"=>..., "b"=>..., "a"=>1.0}
    module Color
      # Digits kept on each channel, so the same color always serializes
      # the same way and a plan's hash does not move.
      PRECISION = 6

      module_function

      # Parses a CSS color as Chrome serializes it and returns it in sRGB.
      #
      # @param css [String] e.g. "oklch(0.205 0 0)", "rgba(0, 0, 0, 0.05)", "oklab(0.5 0.1 -0.1 / 0.2)"
      # @return [Hash{String => Float}, nil] r, g, b, a in 0..1, or nil for a form it does not read
      def parse(css)
        text = css.to_s.strip.downcase
        return { "r" => 0.0, "g" => 0.0, "b" => 0.0, "a" => 0.0 } if text == "transparent"
        return hex(text) if text.start_with?("#")

        match = text.match(/\A(rgba?|oklch|oklab|color)\((.*)\)\z/)
        return nil unless match

        args, alpha = channels(match[2])
        case match[1]
        when "rgb", "rgba" then rgb_args(args, alpha)
        when "oklch" then from_oklch(number(args[0], 1.0), number(args[1], 0.4), number(args[2], 1.0), alpha)
        when "oklab" then from_oklab(number(args[0], 1.0), number(args[1], 0.4), number(args[2], 0.4), alpha)
        when "color" then srgb_function(args, alpha)
        end
      end

      # OKLCH to sRGB, gamut-mapped.
      #
      # @param l [Float] lightness, 0..1
      # @param c [Float] chroma
      # @param h [Float] hue in degrees
      # @param alpha [Float]
      # @return [Hash{String => Float}]
      def from_oklch(l, c, h, alpha = 1.0)
        rgb = linear_to_srgb(oklab_to_linear(*polar(l, c, h)))
        unless in_gamut?(rgb)
          low = 0.0
          high = c
          18.times do
            mid = (low + high) / 2
            in_gamut?(linear_to_srgb(oklab_to_linear(*polar(l, mid, h)))) ? low = mid : high = mid
          end
          rgb = linear_to_srgb(oklab_to_linear(*polar(l, low, h)))
        end
        pack(rgb, alpha)
      end

      # OKLab to sRGB, gamut-mapped through its OKLCH form.
      #
      # @return [Hash{String => Float}]
      def from_oklab(l, a, b, alpha = 1.0)
        c = Math.sqrt((a * a) + (b * b))
        h = (Math.atan2(b, a) * 180 / Math::PI) % 360
        from_oklch(l, c, h, alpha)
      end

      # sRGB to OKLCH, for reading a Figma color back into Poetry's space.
      #
      # @param color [Hash{String => Float}] r, g, b in 0..1
      # @return [Array<Float>] l, c, h (h is 0 for a neutral)
      def to_oklch(color)
        r, g, b = %w[r g b].map { |key| srgb_to_linear(color.fetch(key)) }
        l = cbrt((0.4122214708 * r) + (0.5363325363 * g) + (0.0514459929 * b))
        m = cbrt((0.2119034982 * r) + (0.6806995451 * g) + (0.1073969566 * b))
        s = cbrt((0.0883024619 * r) + (0.2817188376 * g) + (0.6299787005 * b))
        lightness = (0.2104542553 * l) + (0.7936177850 * m) - (0.0040720468 * s)
        a = (1.9779984951 * l) - (2.4285922050 * m) + (0.4505937099 * s)
        bb = (0.0259040371 * l) + (0.7827717662 * m) - (0.8086757660 * s)
        chroma = Math.sqrt((a * a) + (bb * bb))
        hue = chroma < 1e-4 ? 0.0 : (Math.atan2(bb, a) * 180 / Math::PI) % 360
        [lightness.round(4), chroma.round(4), hue.round(3)]
      end

      # Whether two sRGB colors look the same to within +tolerance+ on every
      # channel and on alpha.
      #
      # @return [Boolean]
      def close?(left, right, tolerance: 2.0 / 255)
        return false unless left && right

        %w[r g b a].all? { |key| (left.fetch(key) - right.fetch(key)).abs <= tolerance }
      end

      # The color with its alpha multiplied by +opacity+.
      #
      # @return [Hash{String => Float}]
      def with_opacity(color, opacity)
        color.merge("a" => (color.fetch("a") * opacity).round(PRECISION))
      end

      # --- the conversions ------------------------------------------------

      def polar(l, c, h)
        radians = h * Math::PI / 180
        [l, c * Math.cos(radians), c * Math.sin(radians)]
      end

      def oklab_to_linear(l, a, b)
        l_ = l + (0.3963377774 * a) + (0.2158037573 * b)
        m_ = l - (0.1055613458 * a) - (0.0638541728 * b)
        s_ = l - (0.0894841775 * a) - (1.2914855480 * b)
        l3 = l_**3
        m3 = m_**3
        s3 = s_**3
        [(4.0767416621 * l3) - (3.3077115913 * m3) + (0.2309699292 * s3),
         (-1.2684380046 * l3) + (2.6097574011 * m3) - (0.3413193965 * s3),
         (-0.0041960863 * l3) - (0.7034186147 * m3) + (1.7076147010 * s3)]
      end

      def linear_to_srgb(channels)
        channels.map do |x|
          if x.abs <= 0.0031308
            12.92 * x
          else
            (x.negative? ? -1 : 1) * ((1.055 * (x.abs**(1 / 2.4))) - 0.055)
          end
        end
      end

      def srgb_to_linear(x)
        x <= 0.04045 ? x / 12.92 : ((x + 0.055) / 1.055)**2.4
      end

      def in_gamut?(rgb)
        rgb.all? { |x| x.between?(-0.0005, 1.0005) }
      end

      def pack(rgb, alpha)
        r, g, b = rgb.map { |x| x.clamp(0.0, 1.0).round(PRECISION) }
        { "r" => r, "g" => g, "b" => b, "a" => alpha.to_f.clamp(0.0, 1.0).round(PRECISION) }
      end

      def cbrt(x)
        x.negative? ? -((-x)**(1.0 / 3)) : x**(1.0 / 3)
      end

      # --- the parsing ----------------------------------------------------

      # Splits "a b c / d" or "a, b, c, d" into the channel strings and alpha.
      def channels(body)
        main, slash = body.split("/", 2)
        parts = main.tr(",", " ").split
        alpha = slash ? number(slash.strip, 1.0) : 1.0
        alpha = number(parts.pop, 1.0) if !slash && parts.length == 4
        [parts, alpha]
      end

      # A channel as a number; a percentage is read against +percent_of+.
      def number(text, percent_of)
        return 0.0 if text.nil? || text == "none"

        text.end_with?("%") ? text.to_f / 100 * percent_of : text.to_f
      end

      def rgb_args(args, alpha)
        rgb = args.first(3).map { |part| part.end_with?("%") ? part.to_f / 100 : part.to_f / 255 }
        pack(rgb, alpha)
      end

      def srgb_function(args, alpha)
        return nil unless args.first == "srgb"

        pack(args[1, 3].map { |part| number(part, 1.0) }, alpha)
      end

      def hex(text)
        digits = text.delete_prefix("#")
        digits = digits.chars.map { |ch| ch * 2 }.join if [3, 4].include?(digits.length)
        return nil unless [6, 8].include?(digits.length)

        values = digits.scan(/../).map { |pair| pair.to_i(16) / 255.0 }
        pack(values.first(3), values[3] || 1.0)
      end
    end
  end
end
