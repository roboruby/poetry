# frozen_string_literal: true

module Poetry
  module Motion
    module NumberTicker
      # A number that counts up to its value when it comes into view. The
      # server renders the final number, formatted, so the page is right
      # before any script runs; the count is decoration on top. Screen
      # readers get the final number once, never the count. When the value
      # changes on the page, by a Turbo morph or a script, the digits spring
      # from the number they show to the new one.
      #
      # @example
      #   <%= poetry_number_ticker(value: 12_480, format: { style: "currency", currency: "USD" }) %>
      class Component < Poetry::Core::Component
        include Poetry::Motion::Options

        AGENT_RULES = [
          "The value is the real number, rendered by the server; never put a placeholder there and let " \
          "the count fill it in.",
          "format: takes Intl.NumberFormat options (style, currency, minimumFractionDigits, ...); the " \
          "server formats the same number the browser counts to.",
          "A number that changes while the page is open: render it again with a Turbo morph (a refresh, or a " \
          "stream with method=\"morph\") and the digits spring to the new value. A stream that replaces the " \
          "element starts the count over from from:."
        ].freeze

        # The symbols the server writes for common currencies; any other code renders before the number.
        CURRENCY_UNITS = { "USD" => "$", "EUR" => "€", "GBP" => "£", "JPY" => "¥", "CAD" => "CA$",
                           "AUD" => "A$" }.freeze

        use_behavior :animate
        use_behavior :spring

        use_stimulus do
          on :root do
            controller :number_ticker do
              register
              value :value, from: :value_number
              value :from, from: :from_number
              value :locale, from: :locale_string, if: -> { locale.present? }
              value :format, from: :format_json, if: -> { number_format.present? }
              value :spring, from: :spring_value
              value :trigger
              value :delay, if: -> { delay.positive? }
              value :animate, false, unless: :animate
            end
          end
          on :reader do
            controller(:number_ticker) { target :reader }
          end
          on :display do
            controller(:number_ticker) { target :display }
          end
        end

        motion_options spring: :gentle, trigger: :in_view, delay: 0, triggers: %i[load in_view]
        option :value, :float, required: true, doc: "The final number."
        option :from, :float, default: 0, doc: "Where the count starts."
        option :format, ActiveModel::Type::Value.new,
               doc: "Intl.NumberFormat options, camelCase keys (style, currency, minimumFractionDigits, " \
                    "maximumFractionDigits, notation)."
        option :locale, :string, doc: "The locale the number is formatted for; the request's when blank."

        part "number-ticker", "The number; the count runs in the aria-hidden display"
        part "number-ticker-display", "The visible digits, counted up by the controller and restored to the " \
                                      "server's text when the count lands"

        # The format: option's value. The reader named after the option
        # is Rails' to ask (see below), so the component reads it here.
        #
        # @api private
        # @return [Hash, nil]
        def number_format = attribute("format")

        # Rails reads `format` off what it renders and takes the answer for
        # the format of the template. It asks whenever a render goes through
        # the renderer, as a render from a controller does, and the option's
        # Hash raised `Invalid formats` there. So the component answers Rails
        # itself and leaves it with its default. Defined without `def`, so
        # the reference keeps documenting `format` as the option it is.
        define_method(:format) { nil }

        def before_render
          ensure_motion_options!
        end

        def call
          tag.span(**root_attributes) do
            safe_join([tag.span(formatted, class: css(:reader), **stimulus_attributes_for(:reader)),
                       tag.span(formatted, "aria-hidden" => "true", "data-slot" => "number-ticker-display",
                                           class: css(:display), **stimulus_attributes_for(:display))])
          end
        end

        # The final number as the server shows it: Rails' number helpers
        # with the same precision, currency and percent the format names.
        #
        # @return [String]
        def formatted
          options = format_options
          precision = options["maximumFractionDigits"] || options["minimumFractionDigits"] ||
                      ((value.to_f % 1).zero? ? 0 : 2)
          number_options = { precision: precision, locale: locale.presence || I18n.locale }
          case options["style"]
          when "currency"
            code = options["currency"].to_s
            helpers.number_to_currency(value, **number_options, unit: CURRENCY_UNITS.fetch(code) { "#{code} " })
          when "percent" then helpers.number_to_percentage(value.to_f * 100, **number_options)
          else helpers.number_with_delimiter(helpers.number_with_precision(value, **number_options), **number_options)
          end
        end

        private

        def format_options = (number_format || {}).to_h.transform_keys(&:to_s)

        def value_number = value.to_f
        def from_number = from.to_f
        def locale_string = locale.to_s
        def format_json = format_options.to_json
      end
    end
  end
end
