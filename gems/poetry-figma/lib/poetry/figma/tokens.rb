# frozen_string_literal: true

module Poetry
  module Figma
    # Poetry's tokens as Figma variables.
    #
    # The names come from Poetry's token sheet (poetry-core's
    # tokens/tokens.css, generated from tokens.dtcg.json); the values come
    # from the page the compiler rendered, read through the browser, so
    # an app's own theme and overrides are what Figma receives. Each
    # variable carries its CSS name as Figma's WEB code syntax, which is
    # how Figma's own capture, Dev Mode and the Figma MCP find it again.
    #
    # Color tokens form one collection with a light and a dark mode. Sizes
    # (the radius, the spacing steps and radius steps the components use)
    # form a second, one-mode collection; their names are Tailwind's
    # (spacing/4 for calc(var(--spacing) * 4), radius-md for
    # calc(var(--radius) * 0.8)) so a value read back from Figma is a
    # class name away.
    #
    # @example
    #   names = Poetry::Figma::Tokens.color_names(File.read(tokens_css))
    module Tokens
      # The color collection's id and name.
      COLOR_COLLECTION = "poetry/color"
      # The size collection's id and name.
      SIZE_COLLECTION = "poetry/size"
      # One CSS pixel per rem unit times this.
      REM = 16.0

      module_function

      # The color token names in a token sheet, with whether each is
      # derived from another token (relative color syntax), in the order
      # the sheet lists them.
      #
      # @param css [String] the contents of tokens.css
      # @return [Array<Hash{Symbol => Object}>] {name:, derived:}
      def color_names(css)
        root = css[/:root\s*\{(.*?)\}/m, 1].to_s
        root.scan(/--([a-z0-9-]+):\s*([^;]+);/).filter_map do |name, value|
          next unless value.strip.start_with?("oklch(", "oklab(", "rgb", "#", "hsl")

          { name: name, derived: value.include?("from var(") }
        end
      end

      # The radius steps a Tailwind theme sheet defines, keyed by their
      # expression with the spaces taken out: "calc(var(--radius)*0.8)" =>
      # "radius-md".
      #
      # @param css [String] the contents of tailwind-theme.css
      # @return [Hash{String => String}]
      def radius_names(css)
        css.scan(/--(radius-[a-z0-9]+):\s*([^;]+);/).to_h { |name, value| [value.delete(" "), name] }
      end

      # The color collection for a plan.
      #
      # @param names [Array<Hash>] from {.color_names}
      # @param probed [Hash{String => Hash{String => String}}] name => {"light" => css, "dark" => css},
      #   the computed colors the browser resolved
      # @param first [String] the mode the file shows: first, so a plan allowing one mode keeps it
      # @return [Hash] the plan's collection
      def color_collection(names, probed, first: "light")
        variables = names.filter_map do |entry|
          values = probed[entry[:name]]
          next unless values

          light = Color.parse(values["light"])
          dark = Color.parse(values["dark"])
          next unless light && dark

          {
            "id" => "color/#{entry[:name]}",
            "name" => entry[:name],
            "type" => "COLOR",
            "values" => { "light" => light, "dark" => dark },
            "css" => { "light" => values["light"], "dark" => values["dark"] },
            "codeSyntax" => "var(--#{entry[:name]})",
            "scopes" => color_scopes(entry[:name]),
            "derived" => entry[:derived]
          }
        end
        modes = first == "dark" ? %w[dark light] : %w[light dark]
        { "id" => COLOR_COLLECTION, "name" => "Poetry color", "modes" => modes, "variables" => variables }
      end

      # The size collection for a plan, from the bindings the compiler
      # found while it read the components.
      #
      # @param sizes [Hash{String => Hash}] name => {"value" => Float, "codeSyntax" => String}
      # @return [Hash] the plan's collection
      def size_collection(sizes)
        variables = sizes.sort_by { |name, _| sort_key(name) }.map do |name, size|
          {
            "id" => "size/#{name}",
            "name" => name,
            "type" => "FLOAT",
            "values" => { "default" => size.fetch("value") },
            "codeSyntax" => size.fetch("codeSyntax"),
            "scopes" => size_scopes(name),
            "derived" => name != "radius"
          }
        end
        { "id" => SIZE_COLLECTION, "name" => "Poetry size", "modes" => %w[default], "variables" => variables }
      end

      # The text-on-surface pairs Poetry holds to WCAG AA in a mode (the
      # ledger its token import is gated on), for the plugin to check a
      # designer's color edits as they make them. A white foreground is the
      # literal "white"; a translucent surface names what it sits over.
      #
      # @param mode [String] light or dark
      # @return [Array<Hash>] {"fg", "bg", "bgAlpha", "bgOver"}
      def contrast_pairs(mode)
        require "poetry/core"
        Poetry::Core::Tokens::ContrastGate::LEDGER.fetch(mode).map do |pair|
          { "fg" => pair[:fg].to_s, "bg" => pair[:bg], "bgAlpha" => pair[:bg_alpha],
            "bgOver" => pair[:bg_over] }.compact
        end
      end

      # A CSS length in pixels: 0.625rem => 10.0, 16px => 16.0.
      #
      # @param css [String]
      # @return [Float, nil]
      def pixels(css)
        text = css.to_s.strip
        return text.to_f * REM if text.end_with?("rem")
        return text.to_f if text.end_with?("px") || text.match?(/\A-?[\d.]+\z/)

        nil
      end

      # Where Figma offers a color in its pickers. Scopes only filter the
      # pickers; a binding works whatever they say.
      def color_scopes(name)
        if name.end_with?("foreground")
          %w[TEXT_FILL SHAPE_FILL STROKE_COLOR]
        elsif %w[border input ring sidebar-border sidebar-ring].include?(name)
          %w[STROKE_COLOR FRAME_FILL SHAPE_FILL]
        else
          %w[ALL_FILLS STROKE_COLOR EFFECT_COLOR]
        end
      end

      def size_scopes(name)
        name.start_with?("radius") ? %w[CORNER_RADIUS] : %w[GAP WIDTH_HEIGHT]
      end

      # radius first, then the radius steps, then spacing by step.
      def sort_key(name)
        family, step = name.split("/", 2)
        [family == "radius" ? 0 : 1, family, step.to_f, name]
      end
    end
  end
end
