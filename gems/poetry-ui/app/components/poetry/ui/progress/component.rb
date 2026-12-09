# frozen_string_literal: true

module Poetry
  module Ui
    # A progress bar: a known amount, or an unknown one.
    module Progress
      # A task's completion, server-rendered: a role=progressbar root
      # carrying the value in aria, with a filled track sized to the
      # percentage. label: is the accessible name and renders as the
      # visible caption beside a percent readout; beside text that
      # already names the thing, show_label: false keeps the name and
      # leaves the caption out. value_text: words the readout and the
      # bar's aria-valuetext ("3 of 8 files") in place of the percent.
      # variant: colors the bar by state, in Badge's status words. When
      # the amount is not known, indeterminate: true draws a segment
      # sliding along the track and leaves aria-valuenow out.
      #
      # @example
      #   render Poetry::Ui::Progress::Component.new(value: 60, label: "Uploading")
      # @example A row whose title already names it, behind schedule
      #   render Poetry::Ui::Progress::Component.new(value: 48, label: "Customer Portal progress",
      #                                              show_label: false, variant: :warning)
      # @example An amount not known yet
      #   render Poetry::Ui::Progress::Component.new(indeterminate: true, label: "Connecting")
      class Component < Poetry::Core::Component
        # The closed vocabulary for the bar's color.
        VARIANTS = %i[default success warning info destructive].freeze

        # Projected into the registry, llms.txt, and the agent surface.
        AGENT_RULES = [
          "label: is REQUIRED - it is the progressbar's accessible name and, by default, the visible caption.",
          "value: is the current progress (0..max:, default max 100); the component computes the width.",
          "When the amount is NOT known yet, pass indeterminate: true instead of a made-up value: - the bar " \
          "slides and aria-valuenow is left out. A small wait inside a button or a row is still a Spinner.",
          "value_text: words the readout and aria-valuetext (\"3 of 8 files\", \"1.2 MB of 4 MB\") - give it " \
          "whenever the percent alone says less than the numbers do.",
          "Beside text that already names the thing (a row's title, a card's title), pass show_label: false - " \
          "the name stays for assistive technology and is not printed a second time.",
          "variant: colors the bar by state (success / warning / info / destructive), Badge's status words: " \
          "a bar beside a status badge takes that badge's variant, so a row reads as one state."
        ].freeze

        # A bar needs its amount, or to say it has none.
        REQUIRES_ANY = [
          { hint: "the bar's amount, or indeterminate: true when it is not known",
            options: %w[value indeterminate] }
        ].freeze

        option :value, :integer,
               doc: "The current progress, clamped into 0..max:. Required unless indeterminate: true, which " \
                    "ignores it."
        option :max, :integer, default: 100, doc: "The completion value."
        option :label, :string, required: true, doc: "The progressbar's accessible name and visible caption."
        option :indeterminate, :boolean, default: false,
                                         doc: "Set true when the amount is not known: a segment slides along the " \
                                              "track (it pulses in place under reduced motion), aria-valuenow is " \
                                              "left out and the percent readout with it."
        option :value_text, :string,
               doc: "The readout's words in place of the percent (\"3 of 8 files\"), verbatim; also the bar's " \
                    "aria-valuetext. Shown on an indeterminate bar too, which otherwise has no readout."
        option :show_value, :boolean, default: true, doc: "Set false to hide the readout."
        option :show_label, :boolean, default: true,
                                      doc: "Set false to keep label: as the accessible name only, with no visible " \
                                           "caption - for a bar beside text that already names it."
        option :variant, :symbol, default: :default,
                                  doc: "The bar's color by state; default is the theme's primary."

        validates :variant, inclusion: { in: VARIANTS }

        part "progress", "Root (role=progressbar, aria-value* and the accessible name) - " \
                         "label, value readout, and track stack here",
             states: {
               "data-variant" => { condition: "always - the resolved variant", values: VARIANTS.map(&:to_s) },
               "data-indeterminate" => "indeterminate: true - the amount is not known (no aria-valuenow)"
             }
        part "progress-label", "The visible caption span (label:) - renders unless show_label: false"
        part "progress-value", "The tabular readout - value_text: verbatim, else the percent; renders unless " \
                               "show_value: false, and on an indeterminate bar only with value_text:"
        part "progress-track", "The full-width rail the indicator fills"
        part "progress-indicator", "The filled bar - sized by an inline width percentage " \
                                   "computed from value:/max:; indeterminate, a 40% segment sliding " \
                                   "along the track"

        # Enforces the required label, an amount or the indeterminate
        # state, and a positive max.
        # @api private
        def before_render
          raise ArgumentError, "Progress requires label: (the progressbar's accessible name)" if label.blank?
          if value.nil? && !indeterminate
            raise ArgumentError, "Progress requires value: (or indeterminate: true when the amount is not known)"
          end
          raise ArgumentError, "Progress max: must be positive" unless max.positive?
        end

        # Renders the progress bar: its label, value and track.
        # @api private
        def call
          content_tag(:div, root_attributes) do
            safe_join([label_part, value_part, track].compact)
          end
        end

        # The value as a percentage of the maximum, clamped.
        # @api private
        def percent
          (value.to_f / max * 100).clamp(0, 100)
        end

        # The readout's words: value_text:, else the percent; nil for an
        # indeterminate bar without value_text:.
        # @api private
        def readout
          return value_text if value_text.present?

          "#{percent.round}%" unless indeterminate
        end

        # The root's attributes: this component's markup over the core
        # default. An indeterminate bar has no aria-valuenow.
        def root_attributes
          attributes = { "role" => "progressbar", "aria-valuemin" => 0, "aria-valuemax" => max }
          attributes["aria-valuenow"] = value.clamp(0, max) unless indeterminate
          attributes["aria-valuetext"] = value_text if value_text.present?
          attributes["aria-label"] = label
          attributes["data-variant"] = variant
          attributes["data-indeterminate"] = "" if indeterminate
          super(attributes)
        end

        private

        # The label span, or nil when hidden.
        def label_part
          return unless show_label

          content_tag(:span, label, "data-slot" => "progress-label", class: css(:label))
        end

        # The value span, or nil when hidden or when there is nothing to read.
        def value_part
          text = readout
          return unless show_value && text

          content_tag(:span, text, "data-slot" => "progress-value", class: css(:value))
        end

        # The track with its indicator: sized to the percentage, or the
        # sliding segment of an indeterminate bar.
        def track
          content_tag(:div, "data-slot" => "progress-track", class: css(:track)) do
            if indeterminate
              content_tag(:div, nil, "data-slot" => "progress-indicator",
                                     class: css(:indicator, class: css(:indicator_indeterminate)))
            else
              content_tag(:div, nil, "data-slot" => "progress-indicator", class: css(:indicator),
                                     style: "width: #{percent.round(4)}%")
            end
          end
        end

        private :percent, :readout
      end
    end
  end
end
