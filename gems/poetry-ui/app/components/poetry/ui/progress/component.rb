# frozen_string_literal: true

module Poetry
  module Ui
    # A determinate progress bar.
    module Progress
      # A determinate task's completion, server-rendered: a
      # role=progressbar root carrying the value in aria, with a filled
      # track sized to the percentage. label: is the accessible name and
      # renders as the visible caption beside a percent readout; beside
      # text that already names the thing, show_label: false keeps the
      # name and leaves the caption out. variant: colors the bar by
      # state, in Badge's status words. For an unknown duration use
      # Spinner - this bar has no indeterminate state.
      #
      # @example
      #   render Poetry::Ui::Progress::Component.new(value: 60, label: "Uploading")
      # @example A row whose title already names it, behind schedule
      #   render Poetry::Ui::Progress::Component.new(value: 48, label: "Customer Portal progress",
      #                                              show_label: false, variant: :warning)
      class Component < Poetry::Core::Component
        # The closed vocabulary for the bar's color.
        VARIANTS = %i[default success warning info destructive].freeze

        # Projected into the registry, llms.txt, and the agent surface.
        AGENT_RULES = [
          "label: is REQUIRED - it is the progressbar's accessible name and, by default, the visible caption.",
          "value: is the current progress (0..max:, default max 100); the component computes the width.",
          "For an UNKNOWN duration use Spinner, not Progress - this bar is determinate.",
          "Beside text that already names the thing (a row's title, a card's title), pass show_label: false - " \
          "the name stays for assistive technology and is not printed a second time.",
          "variant: colors the bar by state (success / warning / info / destructive), Badge's status words: " \
          "a bar beside a status badge takes that badge's variant, so a row reads as one state."
        ].freeze

        option :value, :integer, required: true, doc: "The current progress, clamped into 0..max:."
        option :max, :integer, default: 100, doc: "The completion value."
        option :label, :string, required: true, doc: "The progressbar's accessible name and visible caption."
        option :show_value, :boolean, default: true, doc: "Set false to hide the percent readout."
        option :show_label, :boolean, default: true,
                                      doc: "Set false to keep label: as the accessible name only, with no visible " \
                                           "caption - for a bar beside text that already names it."
        option :variant, :symbol, default: :default,
                                  doc: "The bar's color by state; default is the theme's primary."

        validates :variant, inclusion: { in: VARIANTS }

        part "progress", "Root (role=progressbar, aria-value* and the accessible name) - " \
                         "label, value readout, and track stack here",
             states: {
               "data-variant" => { condition: "always - the resolved variant", values: VARIANTS.map(&:to_s) }
             }
        part "progress-label", "The visible caption span (label:) - renders unless show_label: false"
        part "progress-value", "The tabular percent readout - renders unless show_value: false"
        part "progress-track", "The full-width rail the indicator fills"
        part "progress-indicator", "The filled bar - sized by an inline width percentage " \
                                   "computed from value:/max:"

        # Enforces the required label and a positive max.
        # @api private
        def before_render
          raise ArgumentError, "Progress requires label: (the progressbar's accessible name)" if label.blank?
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

        # The percentage as text.
        # @api private
        def percent_text
          "#{percent.round}%"
        end

        # The root's attributes: this component's markup over the core default.
        def root_attributes
          super(
            {
              "role" => "progressbar",
              "aria-valuemin" => 0, "aria-valuemax" => max, "aria-valuenow" => value.clamp(0, max),
              "aria-label" => label,
              "data-variant" => variant
            }
          )
        end

        private

        # The label span, or nil when hidden.
        def label_part
          return unless show_label

          content_tag(:span, label, "data-slot" => "progress-label", class: css(:label))
        end

        # The value span, or nil when hidden.
        def value_part
          return unless show_value

          content_tag(:span, percent_text, "data-slot" => "progress-value", class: css(:value))
        end

        # The track with its indicator sized to the percentage.
        def track
          content_tag(:div, "data-slot" => "progress-track", class: css(:track)) do
            content_tag(:div, nil, "data-slot" => "progress-indicator", class: css(:indicator),
                                   style: "width: #{percent.round(4)}%")
          end
        end

        private :percent, :percent_text
      end
    end
  end
end
