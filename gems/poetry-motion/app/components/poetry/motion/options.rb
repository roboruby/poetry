# frozen_string_literal: true

module Poetry
  module Motion
    # The motion options an effect declares, each validated against the
    # motion tokens: an effect calls `motion_options` with the options it
    # takes and their defaults, and every effect also gets `animate:` to
    # turn its motion off, unless it says it has none to turn off. A spring
    # an effect can do without defaults to nil.
    #
    #   motion_options spring: :gentle, trigger: :in_view, delay: 0
    #   motion_options spring: nil, animate: false
    #
    # The values reach the effect's controller as Stimulus values, and the
    # motion policy reads the tokens they name. A spring also takes its own
    # numbers, `spring: { stiffness: 100, damping: 60 }`, which reach the
    # controller in the token's shape, "100 60 1".
    module Options
      extend ActiveSupport::Concern

      # The spring: option's type. A token name becomes a Symbol, as a
      # :symbol option makes it; a Hash of numbers keeps its keys as
      # Symbols; anything else stays as given for the check to name.
      class SpringType < ActiveModel::Type::Value
        private

        # The token as a Symbol, or the numbers' Hash with Symbol keys.
        def cast_value(value)
          case value
          when String then value.to_sym
          when Hash then value.to_h { |key, number| [key.to_sym, number] }
          else value
          end
        end
      end

      # The spring's vocabulary for the runtime values check: the tokens,
      # and any Hash, whose numbers {#spring_value} checks. An unknown token
      # is still reported at construction, as any off-list value is.
      class SpringVocabulary < Array
        # Whether the value is a token or a spring's numbers.
        #
        # @param value [Object]
        # @return [Boolean]
        def include?(value)
          value.is_a?(Hash) || super
        end
      end

      included do
        # The motion options this effect declared.
        class_attribute :motion_option_names, instance_accessor: false, default: [].freeze
      end

      # The duration tokens (--motion-duration-*); duration: also takes milliseconds.
      DURATIONS = %i[fast normal slow].freeze
      # The easing tokens (--motion-ease-*).
      EASINGS = %i[standard emphasized exit].freeze
      # The spring tokens (--motion-spring-*).
      SPRINGS = %i[gentle snappy bouncy].freeze
      # The keys a spring given as numbers takes; mass may be left out.
      SPRING_KEYS = %i[stiffness damping mass].freeze
      # The mass of a spring given as numbers without one, as in every token.
      SPRING_MASS = 1
      # What the runtime values check lets through for spring:.
      SPRING_VOCABULARY = SpringVocabulary.new(SPRINGS).freeze
      # When an effect starts: on connect, when it scrolls into view, or on hover.
      TRIGGERS = %i[load in_view hover].freeze

      # What each option means, for the registry and the docs.
      DOCS = {
        duration: "How long the motion runs: a duration token (#{DURATIONS.join(", ")}) or milliseconds.",
        easing: "The easing token: #{EASINGS.join(", ")}.",
        spring: "The spring: a token (#{SPRINGS.join(", ")}), or its own numbers as " \
                "{ stiffness:, damping:, mass: } (stiffness and mass above 0, damping 0 or more, " \
                "mass #{SPRING_MASS} when left out).",
        trigger: "When the motion starts: #{TRIGGERS.join(", ")}.",
        delay: "Milliseconds to wait before the motion starts.",
        once: "Plays the motion the first time only, when the trigger can fire again."
      }.freeze

      class_methods do
        # Declares `animate:` and the motion options given, with their
        # defaults.
        #
        # @param triggers [Array<Symbol>, nil] the triggers this effect supports, when not all of {TRIGGERS}
        # @param animate [Boolean] false leaves `animate:` out, for an effect that answers the reader's own
        #   movement and so keeps going under reduced motion
        # @param defaults [Hash{Symbol => Object}] option name => default
        # @return [void]
        # @raise [ArgumentError] for an option poetry-motion does not define
        def motion_options(triggers: TRIGGERS, animate: true, **defaults)
          unknown = defaults.keys - DOCS.keys
          raise ArgumentError, "#{self}: unknown motion option(s) #{unknown.join(", ")}" if unknown.any?

          if animate
            option :animate, :boolean, default: true,
                                       doc: "Turns the motion off; the effect renders its finished state either way."
          end
          defaults.each { |name, default| motion_option(name, default, triggers) }
          self.motion_option_names = defaults.keys.freeze
        end
      end

      # The declarations behind motion_options.
      class_methods do
        private

        # One motion option with its type and validation.
        # @api private
        def motion_option(name, default, triggers)
          case name
          when :duration
            option :duration, ActiveModel::Type::Value.new, default: default, doc: DOCS[:duration]
          when :easing
            option :easing, :symbol, default: default, doc: DOCS[:easing]
            validates :easing, inclusion: { in: EASINGS }
          when :spring
            spring_option(default)
          when :trigger
            option :trigger, :symbol, default: default, doc: "When the motion starts: #{triggers.join(", ")}."
            validates :trigger, inclusion: { in: triggers }
          when :delay
            option :delay, :integer, default: default, doc: DOCS[:delay]
          when :once
            option :once, :boolean, default: default, doc: DOCS[:once]
          end
        end

        # The spring option: a token or a Hash of numbers. The tokens stay
        # its enum, which the registry and `poetry check` read from the
        # inclusion validator. The runtime values check reports an unknown
        # token at construction and lets a Hash through, and
        # {#spring_value} checks the numbers where the controller's value
        # is written.
        # @api private
        def spring_option(default)
          option :spring, SpringType.new, default: default, doc: DOCS[:spring]
          validates :spring, inclusion: { in: SPRINGS }, unless: -> { spring.nil? || spring.is_a?(Hash) }
          record_declared_value(:spring, variants: SPRING_VOCABULARY, required: false)
        end
      end

      # Raises for a motion option out of range: a duration that is neither a
      # token nor milliseconds, a negative delay, or a spring given as
      # numbers a spring cannot take. Effects call it from before_render.
      #
      # @return [void]
      # @raise [ArgumentError]
      def ensure_motion_options!
        names = self.class.motion_option_names
        if names.include?(:duration) &&
           !(DURATIONS.include?(duration.to_s.to_sym) || duration.to_s.match?(/\A[1-9]\d*\z/))
          raise ArgumentError, "#{self.class.component_title} duration: #{duration.inspect} is not " \
                               "#{DURATIONS.join(", ")} or milliseconds"
        end
        spring_value if names.include?(:spring)
        return unless names.include?(:delay) && delay.to_i.negative?

        raise ArgumentError, "#{self.class.component_title} delay: must be zero or more milliseconds"
      end

      # The spring: option as the controller's spring value: a token's name,
      # or the numbers in the token's own shape, "stiffness damping mass"
      # ("100 60 1"), which the motion policy reads the same way. A value
      # that is no token was reported at construction and goes through as
      # it always did. No spring (spring: nil) writes none, and the
      # controller keeps its own default.
      #
      # @return [String, nil]
      # @raise [ArgumentError] for numbers that are not stiffness above 0,
      #   damping 0 or more and mass above 0
      def spring_value
        given = spring
        return given&.to_s unless given.is_a?(Hash)

        spring_numbers(given).map { |number| spring_number_text(number) }.join(" ")
      end

      # Raises unless the numeric option is within the range.
      #
      # @param name [Symbol] the option
      # @param range [Range] the values it may take
      # @return [void]
      # @raise [ArgumentError]
      def ensure_within!(name, range)
        value = public_send(name)
        return if range.cover?(value)

        raise ArgumentError, "#{self.class.component_title} #{name}: #{value.inspect} is outside #{range}"
      end

      # A spring's stiffness, damping and mass from its Hash, mass 1 when
      # left out, each checked against what a spring can take.
      def spring_numbers(given)
        unknown = given.keys - SPRING_KEYS
        missing = %i[stiffness damping] - given.keys
        if unknown.any? || missing.any?
          raise ArgumentError, "#{self.class.component_title} spring: takes stiffness:, damping: and mass:, " \
                               "got #{given.inspect}"
        end

        numbers = { mass: SPRING_MASS }.merge(given)
        SPRING_KEYS.map { |key| spring_number(key, numbers[key]) }
      end

      # One of a spring's numbers, when it is one the spring can take:
      # damping may be 0, stiffness and mass may not.
      def spring_number(key, number)
        real = number.is_a?(Numeric) && number.real? && number.finite?
        return number if real && (key == :damping ? number >= 0 : number.positive?)

        bound = key == :damping ? "0 or more" : "above 0"
        raise ArgumentError, "#{self.class.component_title} spring: #{key}: #{number.inspect} is not a number #{bound}"
      end

      # A spring number as the policy reads it: whole numbers bare.
      def spring_number_text(number)
        float = number.to_f
        float == float.round ? float.round.to_s : float.to_s
      end
    end
  end
end
