# frozen_string_literal: true

module Poetry
  module Motion
    module Confetti
      # A burst of confetti over the page: from a click on the control it
      # wraps (trigger: :click), or once when it renders (trigger: :load, for
      # a success message a Turbo Stream delivers). The full-viewport canvas
      # is server-rendered, aria-hidden and never takes a pointer; the
      # canvas-confetti kernel loads on the first burst. Reduced motion
      # bursts nothing.
      #
      # colors:, shapes:, scalar: and angle: change the pieces and their
      # path. A click bursts from the pointer and a load from just below the
      # middle of the page; origin: starts every burst somewhere else.
      #
      # @example
      #   <%= poetry_confetti do %>
      #     <%= poetry_button { "Ship it" } %>
      #   <% end %>
      # @example Brand-colored stars from the middle of the button
      #   <%= poetry_confetti(colors: %w[#f97316 #facc15], shapes: :star, origin: :center) do %>
      #     <%= poetry_button { "Ship it" } %>
      #   <% end %>
      class Component < Poetry::Core::Component
        include Poetry::Motion::Options

        # The shapes a piece can have.
        SHAPES = %w[square circle star].freeze
        # A color the kernel can read: hex, three digits or six.
        HEX = /\A#?(?:\h{3}|\h{6})\z/

        AGENT_RULES = [
          "Confetti celebrates a moment the user caused - a finished task, a purchase. It never carries " \
          "the message: say what happened in text, and let the confetti decorate it.",
          "colors: takes hex only, not a theme token or a CSS color name: the canvas cannot read them."
        ].freeze

        use_behavior :canvas

        use_stimulus do
          on :root do
            controller :confetti, if: :animate do
              register
              value :trigger
              value :count
              value :spread
              value :angle
              value :scalar
              value :colors, from: :colors_json, if: -> { colors.any? }
              value :shapes, from: :shapes_json, if: -> { shapes.any? }
              value :origin, from: :origin_value, if: -> { origin.present? }
              value :z_index, if: -> { z_index.present? }
            end
          end
          on :canvas do
            controller(:confetti, if: :animate) { target :canvas }
          end
        end

        motion_options trigger: :click, triggers: %i[click load]
        option :count, :integer, default: 120, doc: "How many pieces per burst."
        option :spread, :integer, default: 70, doc: "The burst's spread, in degrees."
        option :angle, :integer, default: 90, doc: "The direction it bursts in, in degrees: 90 is up, 0 is right."
        option :scalar, :float, default: 1.0, doc: "How large the pieces are, 1 their usual size."
        option :colors, :list, default: [], doc: "The pieces' colors, as hex; a bright mix when left out."
        option :shapes, :list, default: [],
                               doc: "The pieces' shapes: #{SHAPES.join(", ")}; squares and circles when left out."
        option :origin, ActiveModel::Type::Value.new,
               doc: "Where every burst starts: :center for the middle of what it wraps, or { x:, y: } as " \
                    "fractions of the page from its top left. Left out, a click bursts from the pointer."
        option :z_index, :integer, doc: "The canvas's z-index, when the page has something above 50 to burst over."

        part "confetti", "The control the burst comes from, or the moment it marks"
        part "confetti-canvas", "The full-viewport, aria-hidden canvas the pieces fly on"

        def before_render
          ensure_within!(:count, 1..500)
          ensure_within!(:spread, 1..360)
          ensure_within!(:angle, 0..360)
          ensure_within!(:scalar, 0.1..10.0)
          ensure_every!(:colors, "hex colors") { |color| color.match?(HEX) }
          ensure_every!(:shapes, SHAPES.join(", ")) { |shape| SHAPES.include?(shape) }
          origin_value
        end

        def call
          tag.span(**root_attributes) do
            canvas = tag.canvas("aria-hidden" => "true", "data-slot" => "confetti-canvas", class: css(:canvas),
                                **stimulus_attributes_for(:canvas))
            safe_join([content, canvas].compact)
          end
        end

        private

        def colors_json = colors.to_json
        def shapes_json = shapes.to_json

        # The origin as the controller reads it: "center", or "x y".
        def origin_value
          return if origin.blank?
          return "center" if origin.to_s == "center"

          point = origin.to_h.symbolize_keys if origin.respond_to?(:to_h)
          numbers = point&.values_at(:x, :y)
          return numbers.join(" ") if point&.size == 2 && numbers.all?(Numeric)

          raise ArgumentError, "confetti origin: takes :center or { x:, y: } (got #{origin.inspect})"
        end

        # Raises naming the first of a list option's values the block refuses.
        def ensure_every!(name, allowed, &)
          bad = public_send(name).reject(&)
          return if bad.empty?

          raise ArgumentError, "confetti #{name}: takes #{allowed} (got #{bad.first.inspect})"
        end
      end
    end
  end
end
