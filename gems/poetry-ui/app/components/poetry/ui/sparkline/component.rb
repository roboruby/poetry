# frozen_string_literal: true

module Poetry
  module Ui
    # A trend at a glance: a small line through a series of numbers.
    module Sparkline
      # A series of numbers drawn as one small line, server-rendered as
      # inline SVG with no script: the shape of a trend beside the number
      # it belongs to (a Stat's media slot, a table cell). The line scales
      # to the series' own lowest and highest value and stretches to the
      # width it is given; height comes from a class. variant: colors it
      # by state, in Badge's status words. With label: it is an image
      # with that name; without one it is decorative, for a trend the
      # text beside it already states. A chart with axes, a legend or a
      # tooltip is poetry-charts' to draw.
      #
      # @example Under a Stat's value
      #   render Poetry::Ui::Sparkline::Component.new(values: [12, 14, 13, 18, 21],
      #                                               label: "Velocity over five sprints")
      # @example Falling where falling is good
      #   render Poetry::Ui::Sparkline::Component.new(values: [10, 9, 9, 7], variant: :success, area: true)
      class Component < Poetry::Core::Component
        # The closed vocabulary for the line's color.
        VARIANTS = %i[default success warning info destructive].freeze
        # The drawing's own coordinate space; the element is sized by classes.
        WIDTH = 100
        # The drawing's height in that space.
        HEIGHT = 32
        # The room kept around the line so its stroke is never clipped.
        INSET = 2

        # Projected into the registry, llms.txt, and the agent surface.
        AGENT_RULES = [
          "values: is the series, oldest first: two or more numbers. The line scales to the series' own " \
          "range, so it shows shape, never magnitude - the number itself belongs beside it (a Stat's value).",
          "The home for one is a Stat's media slot: stat.with_media { poetry_sparkline(values: ...) }, or a " \
          "table cell beside the figure it explains.",
          "label: names it for assistive technology (\"Velocity over five sprints\"). Leave it out only " \
          "where the text beside it already says how the number moved - then it is decorative.",
          "variant: colors the line by state (success / warning / info / destructive), Badge's status " \
          "words: color follows what the movement means, not its direction - a falling error rate is success.",
          "A Sparkline has no axes, legend or tooltip. A chart that needs them is poetry-charts'."
        ].freeze

        option :values, :list, required: true, doc: "The series, oldest first: two or more numbers."
        option :label, :string,
               doc: "The accessible name. Without one the line is decorative (aria-hidden)."
        option :variant, :symbol, default: :default,
                                  doc: "The line's color by state; default is the theme's primary."
        option :area, :boolean, default: false, doc: "Set true to tint the area under the line."

        validates :variant, inclusion: { in: VARIANTS }

        part "sparkline", "Root svg (role=img with the accessible name, or aria-hidden without label:) - " \
                          "the area and the line are drawn inside it",
             states: {
               "data-variant" => { condition: "always - the resolved variant", values: VARIANTS.map(&:to_s) }
             }
        part "sparkline-area", "The tinted shape under the line - renders with area: true"
        part "sparkline-line", "The line through the series"

        # Enforces a series of at least two numbers.
        # @api private
        def before_render
          return if series.size >= 2

          raise ArgumentError, "Sparkline requires values: of two or more numbers (the series, oldest first)"
        end

        # Renders the drawing: the area when asked for, then the line.
        # @api private
        def call
          content_tag(:svg, root_attributes) { safe_join([area_part, line_part].compact) }
        end

        # The root's attributes: this component's markup over the core default.
        def root_attributes
          named = label.present?
          super(
            {
              "viewBox" => "0 0 #{WIDTH} #{HEIGHT}", "preserveAspectRatio" => "none", "fill" => "none",
              "focusable" => "false", "data-variant" => variant,
              "role" => ("img" if named), "aria-label" => (label if named), "aria-hidden" => ("true" unless named)
            }.compact
          )
        end

        private

        # The values as numbers; anything that is not one is an argument error.
        def series
          @series ||= Array(values).map { |value| Float(value) }
        rescue ArgumentError, TypeError
          raise ArgumentError, "Sparkline values: must all be numbers, got #{values.inspect}"
        end

        # Each value's place in the drawing, oldest at the left; a series
        # that never moves is a level line at mid height.
        def points
          low, high = series.minmax
          span = high - low
          step = (WIDTH - (INSET * 2)).to_f / (series.size - 1)
          series.each_with_index.map do |value, index|
            lift = span.zero? ? 0.5 : (value - low) / span
            [(INSET + (index * step)).round(2), (HEIGHT - INSET - (lift * (HEIGHT - (INSET * 2)))).round(2)]
          end
        end

        # The points as an SVG points list.
        def path(list) = list.map { |x, y| "#{x},#{y}" }.join(" ")

        # The line: a constant stroke however far the drawing is stretched.
        def line_part
          tag.polyline("points" => path(points), "data-slot" => "sparkline-line", "class" => css(:line),
                       "stroke" => "currentColor", "stroke-width" => "1.5", "stroke-linecap" => "round",
                       "stroke-linejoin" => "round", "vector-effect" => "non-scaling-stroke")
        end

        # The area under the line, down to the drawing's floor, or nil.
        def area_part
          return unless area

          floor = [[points.last.first, HEIGHT], [points.first.first, HEIGHT]]
          tag.polygon("points" => path(points + floor), "data-slot" => "sparkline-area", "class" => css(:area),
                      "fill" => "currentColor", "fill-opacity" => "0.12", "stroke" => "none")
        end
      end
    end
  end
end
