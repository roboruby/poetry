# frozen_string_literal: true

module Poetry
  module Figma
    # Reading CSS declarations as written, so a value can be traced back to
    # the Poetry token it came from. Chrome's DevTools protocol hands over
    # each matched rule's declarations in cascade order; this module picks
    # the one that wins for a longhand property (expanding the shorthands
    # Tailwind writes, such as padding-inline) and reads the token out of
    # its text: var(--primary), color-mix(in oklab, var(--primary) 90%,
    # transparent), calc(var(--spacing) * 4).
    #
    # @example
    #   Poetry::Figma::Css.reference("calc(var(--spacing) * 2.5)") # => {kind: :spacing, step: 2.5}
    module Css
      # The shorthands that can set each longhand the compiler reads, and
      # which of a shorthand's values lands on it (see {.pick}).
      SOURCES = {
        "padding-top" => [%w[padding top], %w[padding-block start], %w[padding-block-start one], %w[padding-top one]],
        "padding-bottom" => [%w[padding bottom], %w[padding-block end], %w[padding-block-end one],
                             %w[padding-bottom one]],
        "padding-left" => [%w[padding left], %w[padding-inline start], %w[padding-inline-start one],
                           %w[padding-left one]],
        "padding-right" => [%w[padding right], %w[padding-inline end], %w[padding-inline-end one],
                            %w[padding-right one]],
        "row-gap" => [%w[gap start], %w[row-gap one]],
        "column-gap" => [%w[gap end], %w[column-gap one]],
        "border-top-left-radius" => [%w[border-radius one], %w[border-top-left-radius one]],
        "border-top-right-radius" => [%w[border-radius one], %w[border-top-right-radius one]],
        "border-bottom-right-radius" => [%w[border-radius one], %w[border-bottom-right-radius one]],
        "border-bottom-left-radius" => [%w[border-radius one], %w[border-bottom-left-radius one]],
        "width" => [%w[width one], %w[inline-size one]],
        "height" => [%w[height one], %w[block-size one]],
        "min-width" => [%w[min-width one]],
        "max-width" => [%w[max-width one], %w[max-inline-size one]],
        "min-height" => [%w[min-height one]],
        "background-color" => [%w[background color], %w[background-color one]],
        "color" => [%w[color one]],
        "border-top-color" => [%w[border color], %w[border-color top], %w[border-block-color start],
                               %w[border-top-color one]],
        "border-right-color" => [%w[border color], %w[border-color right], %w[border-inline-color end],
                                 %w[border-right-color one]],
        "border-bottom-color" => [%w[border color], %w[border-color bottom], %w[border-block-color end],
                                  %w[border-bottom-color one]],
        "border-left-color" => [%w[border color], %w[border-color left], %w[border-inline-color start],
                                %w[border-left-color one]],
        "font-size" => [%w[font-size one]],
        "font-weight" => [%w[font-weight one]],
        "line-height" => [%w[line-height one]],
        "border-top-width" => [%w[border-width top], %w[border-block-width start], %w[border-top-width one]],
        "border-right-width" => [%w[border-width right], %w[border-inline-width end], %w[border-right-width one]],
        "border-bottom-width" => [%w[border-width bottom], %w[border-block-width end], %w[border-bottom-width one]],
        "border-left-width" => [%w[border-width left], %w[border-inline-width start], %w[border-left-width one]],
        "opacity" => [%w[opacity one]],
        "grid-template-columns" => [%w[grid-template-columns one]],
        "grid-template-rows" => [%w[grid-template-rows one]]
      }.freeze

      # The longhands whose value an element inherits from its parent when
      # it declares none.
      INHERITED = %w[color font-size font-weight line-height].freeze

      module_function

      # The declared value that wins for +longhand+ on an element.
      #
      # @param declarations [Array<Array(String, String, Boolean, String)>] name, value, important and,
      #   optionally, the selector of the rule declaring it - in cascade order, lowest priority first (the
      #   order Chrome's CSS.getMatchedStylesForNode returns matched rules)
      # @param longhand [String] one of {SOURCES}' keys
      # @param source [Boolean] return [value, selector] instead of the value
      # @return [String, Array(String, String), nil] the winning value text
      def winning(declarations, longhand, source: false)
        sources = SOURCES.fetch(longhand)
        normal = nil
        important = nil
        declarations.each do |name, value, flagged, selector|
          next if value.to_s.strip.empty?

          found = sources.find { |prop, _| prop == name }
          next unless found

          picked = pick(value, found.last, name)
          next unless picked

          flagged ? important = [picked, selector] : normal = [picked, selector]
        end
        best = important || normal
        source ? best : best&.first
      end

      # One longhand's value out of a shorthand's value list.
      #
      # @param value [String] the shorthand's value
      # @param position [String] "one", "start"/"end" (two-value logical shorthands and gap),
      #   "top"/"right"/"bottom"/"left" (four-value box shorthands), or "color" (border/background)
      # @param name [String] the shorthand's property name
      # @return [String, nil]
      def pick(value, position, name)
        parts = split(value)
        case position
        when "one" then value.strip
        when "start" then parts[0]
        when "end" then parts[1] || parts[0]
        when "color" then parts.find { |part| color_like?(part) } || (name == "background" ? nil : parts.last)
        else box(parts, position)
        end
      end

      # A four-value box shorthand's side.
      def box(parts, side)
        top, right, bottom, left = case parts.length
                                   when 1 then [parts[0]] * 4
                                   when 2 then [parts[0], parts[1], parts[0], parts[1]]
                                   when 3 then [parts[0], parts[1], parts[2], parts[1]]
                                   else parts.first(4)
                                   end
        { "top" => top, "right" => right, "bottom" => bottom, "left" => left }.fetch(side)
      end

      # Splits a value on whitespace outside parentheses.
      #
      # @param value [String]
      # @return [Array<String>]
      def split(value)
        parts = []
        depth = 0
        current = +""
        value.to_s.each_char do |ch|
          depth += 1 if ch == "("
          depth -= 1 if ch == ")"
          if ch.match?(/\s/) && depth.zero?
            parts << current unless current.empty?
            current = +""
          else
            current << ch
          end
        end
        parts << current unless current.empty?
        parts
      end

      def color_like?(part)
        part.start_with?("var(", "color-mix(", "oklch(", "oklab(", "rgb", "#", "hsl", "color(") ||
          %w[transparent currentcolor currentColor].include?(part)
      end

      # The token a declared value refers to, or nil for a raw value.
      #
      # @param value [String]
      # @return [Hash, nil] {kind: :token, name:, opacity:}, {kind: :spacing, step:},
      #   {kind: :radius, expression:}, or {kind: :current}
      def reference(value)
        text = value.to_s.strip
        return { kind: :current } if text.casecmp?("currentcolor")

        if (mix = text.match(/\Acolor-mix\(in [a-z]+,\s*var\(--([a-z0-9-]+)\)\s+([\d.]+)%,\s*transparent\)\z/))
          return { kind: :token, name: token_name(mix[1]), opacity: (mix[2].to_f / 100).round(4) }
        end
        if (step = text.match(/\Acalc\(var\(--spacing\)\s*\*\s*(-?[\d.]+)\)\z/))
          return { kind: :spacing, step: step[1].to_f }
        end
        return { kind: :spacing, step: 1.0 } if text == "var(--spacing)"
        return { kind: :radius, expression: text.delete(" ") } if text.include?("var(--radius")
        if (plain = text.match(/\Avar\(--([a-z0-9-]+)\)\z/))
          return { kind: :token, name: token_name(plain[1]), opacity: 1.0 }
        end

        nil
      end

      # Tailwind's theme layer names a color --color-<token>; the token is
      # the same name without it.
      def token_name(name)
        name.delete_prefix("color-")
      end
    end
  end
end
