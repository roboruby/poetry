# frozen_string_literal: true

require "date"

module Poetry
  module Ui
    # DatePicker family: a field-shaped trigger opening a calendar popover.
    module DatePicker
      # A date picker: a field-shaped trigger that opens a Calendar in a
      # Popover. Composition, not a new primitive: the Popover owns the
      # overlay, the Calendar owns selection and the form value (name:
      # posts the chosen date as ISO through its hidden input), and a
      # thin glue layer formats the trigger label and closes on pick. A
      # preselected value: renders the formatted label and the chosen day
      # with no JS.
      #
      # @example
      #   render Poetry::Ui::DatePicker::Component.new(
      #     name: "due_on", label: "Due date", value: Date.new(2026, 6, 5)
      #   )
      class Component < Poetry::Core::Component
        include DateParsing

        # Composition: every DatePicker renders a Popover, whose minted
        # trigger/content ids ride this DOM - a cached or looped
        # DatePicker without identity freezes them, so the stable-identity
        # warning is the point. Forces the registry identity fact past
        # the source derivation (no funnel call in this family itself);
        # popover_options forwards key:/id: to that Popover, so the
        # warning's remedy works through the composition.
        IDENTITY = true

        # Projected into the registry, llms.txt, and the agent surface.
        AGENT_RULES = [
          "name: is REQUIRED - the chosen date posts as an ISO string (the Calendar's hidden input).",
          "value: preselects a date (a Date, Time, DateTime or ISO string; in range mode a Range, a pair " \
          "or {start:, end:}, as Calendar's selected: takes) - the trigger shows it formatted, no JS needed.",
          "min:/max: bound the selectable range; the label + placeholder are the trigger's text.",
          "today:, heading_level:, fixed_weeks:, weekday_format: and outside_days: forward to the Calendar as " \
          "they are (today: pins the marked day; without it the browser's local date is marked).",
          "number_of_months: 2 shows several months in the panel and paged_navigation: true turns them " \
          "together, as on Calendar; the panel then scrolls when the window is too short for it.",
          "unavailable: (days, Ranges of days, weekday names) and contiguous: forward to the Calendar: a pick " \
          "on an unavailable day is refused and the panel stays open. A typed date is not checked against " \
          "the list (nor against min:/max:), so validate the date in the model.",
          "labelled_by: takes the id of a field's label: it names the trigger together with the date the " \
          "trigger shows (\"Due on June 12, 2026\"), or the typed field under variant: :input. " \
          "form.date_picker passes it; by hand, labelled_by: field.control_attributes[\"aria-labelledby\"] " \
          "in a poetry_field(group: true).",
          "described_by: takes the ids of a field's error and hint: they describe the trigger (the typed " \
          "field under variant: :input) and each month's grid of the calendar, the elements a screen reader " \
          "lands on. form.date_picker passes them; never write aria-describedby on the picker itself, whose " \
          "root has no role.",
          "key:/id: forwards to the composed Popover and Calendar - a keyed DatePicker renders the same ids " \
          "on every render: the popover's, and in mode: :range the id of the calendar's description of the range.",
          "variant: :input renders a text field with a calendar button - typed parseable dates " \
          "re-select the calendar; single mode only.",
          "Alt with ArrowDown opens the calendar from the trigger (the calendar button too under variant: " \
          ":input, whose typed field opens on ArrowDown alone); Enter and Space open it as on any button.",
          "For an always-visible grid use Calendar directly - DatePicker is the field+popover form."
        ].freeze

        use_stimulus do
          on :root do
            controller :date_picker do
              register
              value :placeholder
              value :mode, "range", if: :range?
              action :picked, on: event(:calendar, :change)
            end
          end
          on :label do
            controller(:date_picker) { target :label }
          end
          # The input variant's text field: the picker's input target plus
          # the typed-date sync and ArrowDown-opens actions.
          on :input do
            controller :date_picker do
              target :input
              action :input_changed, on: :input
              action :input_keydown, on: :keydown
            end
          end
          # The button that opens the panel, in both variants: Alt with
          # ArrowDown opens the calendar from it.
          on :trigger do
            controller(:date_picker) { action :trigger_keydown, on: :keydown }
          end
        end

        option :name, :string, required: true, doc: "The form field name - required; the chosen date posts as ISO."
        option :mode, :symbol, default: :single,
                               doc: ":single or :range (two-date selection; the trigger shows the joined pair)."
        option :placeholder, :string, default: "Pick a date", doc: "Trigger text while nothing is chosen."
        option :label, :string,
               doc: "The trigger's accessible name (aria-label)."
        option :variant, :symbol, default: :button,
                                  doc: ":button (the default trigger) or :input - a text field that accepts a typed " \
                                       "date (parseable text re-selects the calendar) with a calendar icon-button " \
                                       "opening the popover. Single mode only."
        option :caption_layout, :symbol, default: :label,
                                         doc: "Forwarded to the wrapped Calendar: :dropdown swaps the caption for " \
                                              "month + year selects (the date-of-birth recipe - min:/max: bound the " \
                                              "year list)."
        option :heading_level, :symbol,
               doc: "Forwarded to the wrapped Calendar: renders its month caption as this heading element " \
                    "(:h2 to :h6); unset, the caption is a plain div."
        option :fixed_weeks, :boolean, default: true,
                                       doc: "Forwarded to the wrapped Calendar: six weeks in every month, or " \
                                            "false for only the weeks the month needs (four to six)."
        option :weekday_format, :symbol, default: :short,
                                         doc: "Forwarded to the wrapped Calendar: :short (two-letter weekday " \
                                              "labels) or :narrow (one letter); the headers keep the full day " \
                                              "name for assistive technology either way."
        option :outside_days, :symbol, default: :selectable,
                                       doc: "Forwarded to the wrapped Calendar: :selectable keeps the " \
                                            "neighbouring months' days live, :disabled draws them disabled."
        option :number_of_months, :integer, default: 1,
                                            doc: "Forwarded to the wrapped Calendar: how many months the panel " \
                                                 "shows, month: the first of them. With several, the panel " \
                                                 "scrolls when the window is too short for it."
        option :paged_navigation, :boolean, default: false,
                                            doc: "Forwarded to the wrapped Calendar: with several months, an " \
                                                 "arrow turns by the months shown rather than by one."
        option :unavailable, ActiveModel::Type::Value.new,
               doc: "Forwarded to the wrapped Calendar: the days that cannot be picked, as a list of days, " \
                    "Ranges of days and weekday names (:sunday to :saturday). A pick on one is refused and " \
                    "the panel stays open; a typed date is not checked, so validate it in the model."
        option :contiguous, :boolean, default: true,
                                      doc: "Forwarded to the wrapped Calendar: in mode: :range, false lets a " \
                                           "range run across unavailable days."
        option :described_by, :string,
               doc: "Ids for aria-describedby (hint or error text). They describe the trigger, or the typed " \
                    "field under variant: :input, and each month's grid of the wrapped Calendar."
        option :labelled_by, :string,
               doc: "Ids for aria-labelledby (a field's label). They name the trigger together with the " \
                    "date it shows, the label first, or the typed field under variant: :input."

        validates :heading_level, inclusion: { in: Poetry::Ui::Calendar::Component::HEADINGS }, allow_nil: true
        validates :weekday_format, inclusion: { in: Poetry::Ui::Calendar::Component::WEEKDAY_FORMATS }
        validates :outside_days, inclusion: { in: Poetry::Ui::Calendar::Component::OUTSIDE_DAYS }

        # ONE owned part: DatePicker is composition - the Popover owns the
        # overlay, the Calendar owns the grid + the form value, and the
        # trigger is the Popover's own Button, which wears
        # data-slot=popover-trigger: the Popover's controller finds its
        # trigger by that slot and the themes style it by it, so the picker
        # gives it no slot of its own (each under its own data-component
        # root, so each declares its own contract).
        part "date-picker", "Root wrapper - the glue controller (formats the trigger label, " \
                            "closes on pick) around the composed Popover + Calendar"

        # The parsed date collaborators for the template.
        # @api private
        attr_reader :value, :min, :max, :month, :today, :range_start, :range_end

        # Parses the date collaborators (value/min/max/month/today) up front.
        # today: is forwarded only when given, so an unpinned picker's
        # calendar marks the browser's local date.
        # @api private
        def initialize(value: nil, min: nil, max: nil, month: nil, today: nil, **)
          super(**)
          if range?
            @range_start, @range_end = parse_range(value)
          else
            @value = to_date(value)
          end
          @min = to_date(min)
          @max = to_date(max)
          @month = to_date(month)
          @today = to_date(today)
        end

        # Enforces the name/variant/mode contracts.
        # @api private
        def before_render
          raise ArgumentError, "DatePicker requires name: (the form field)" if name.blank?
          raise ArgumentError, "DatePicker variant: must be :button or :input" unless %i[button input].include?(variant)
          raise ArgumentError, "DatePicker variant: :input is single-mode only" if input_variant? && range?
        end

        # Whether mode: is :range.
        # @api private
        def range? = mode == :range

        # Whether variant: is :input.
        # @api private
        def input_variant? = variant == :input

        # Range mode joins the pair with SHORT month names ("Jun 5, 2026 -
        # Jun 12, 2026" - two long-month dates outgrow any reasonable
        # trigger); a start-only value shows one date.
        # @api private
        def formatted
          if range?
            return placeholder unless @range_start

            [@range_start, @range_end].compact.map { |date| date.strftime("%b %-d, %Y") }.join(" – ")
          else
            @value ? @value.strftime("%B %-d, %Y") : placeholder
          end
        end

        # Options forwarded to the wrapped Calendar. Identity forwards with
        # them, as to the Popover: a range's calendar describes the chosen
        # range in an element with an id, and that id is the same on every
        # render of a keyed (or explicitly-id'd) picker.
        # @api private
        def calendar_options
          selected = range? ? [@range_start, @range_end] : @value
          { name: name, mode: (:range if range?), selected: selected, key: popover_key,
            caption_layout: caption_layout, heading_level: heading_level, fixed_weeks: fixed_weeks,
            weekday_format: weekday_format, outside_days: outside_days,
            number_of_months: number_of_months, paged_navigation: paged_navigation,
            unavailable: unavailable, contiguous: contiguous, described_by: described_by,
            min: @min, max: @max, month: @month, today: @today }.compact
        end

        # Attributes for the root wrapper.
        def root_attributes
          super({ "class" => css })
        end

        # Button options for the field-shaped trigger. It is the control a
        # screen reader lands on, so the ids described_by: gives describe it.
        # @api private
        def trigger_options
          {
            variant: :outline,
            "aria-labelledby": trigger_name,
            label: label.presence,
            class: css(range? ? :trigger_range : :trigger_single,
                       class: [css(:trigger_chrome), (css(:trigger_placeholder) unless value || range_start)]),
            "aria-describedby": described_by.presence
          }.compact
        end

        # Wiring for the trigger-label span the controller rewrites, and its
        # id when a field's label names the trigger together with it.
        # @api private
        def label_target_attributes
          stimulus_attributes_for(:label).merge("id" => (value_id if labelled_by.present?))
        end

        # The input variant's text field: the picker's input target plus the
        # typed-date sync and ArrowDown-opens actions. It carries NO name -
        # the calendar's hidden ISO input stays THE form value. It is the
        # field a person types in, so the ids described_by: gives describe
        # it, and the calendar button beside it is left with its name alone.
        # @api private
        def input_attributes
          stimulus_attributes_for(:input).merge(
            "value" => (formatted if value), "placeholder" => placeholder,
            "aria-label" => label.presence || "Date",
            "aria-describedby" => described_by.presence,
            "aria-labelledby" => labelled_by.presence
          ).compact
        end

        # The addon's icon button IS the popover trigger - InputGroup's own
        # icon-xs chrome on Popover's wired Button.
        # @api private
        def input_trigger_options
          style = Poetry::Ui::InputGroup::Style
          {
            variant: :ghost, label: label.presence || "Choose date",
            class: [style.css(:button), style.css(:button_icon_xs)].join(" "),
            "data-size": "icon-xs"
          }
        end

        # Options for the composed Popover. Identity forwards: a keyed
        # (or explicitly-id'd) DatePicker keys the Popover too, so its
        # minted trigger/content ids are render-stable - the
        # stable-identity warning's remedy works through the composition.
        # A panel of several months is as tall as the window lets it be
        # and scrolls: stacked, on a phone, the months outgrow it.
        # @api private
        def popover_options
          panel = "w-auto p-0"
          panel = "#{panel} #{css(:panel_several_months)}" if number_of_months.to_i > 1
          { label: label.presence || "Choose date", content_class: panel, key: popover_key }.compact
        end

        # The forwarded identity: the caller's key:, or the explicit root
        # id (render-stable already; the Popover and the Calendar each
        # namespace their own ids from it, so no duplicate).
        # @api private
        def popover_key
          stable_key || html_attributes["id"].presence
        end

        # The picker's own wiring for the button that opens the panel, given
        # to the Popover's trigger beside that trigger's options: the
        # keydown that opens the calendar on Alt with ArrowDown.
        # @api private
        def trigger_keys
          stimulus_attributes_for(:trigger)
        end

        private

        # What names the trigger when a field's label does: the ids
        # labelled_by: gives, then the id of the date the trigger shows, so
        # a reader hears the label and the chosen date. Nil for no label.
        def trigger_name
          "#{labelled_by} #{value_id}" if labelled_by.present?
        end

        # The id of the span that holds the date the trigger shows.
        def value_id = "#{instance_id}-value"

        # The server-stable id the picker's own ids derive from (an explicit
        # id: or key: wins, as everywhere).
        def instance_id = @instance_id ||= poetry_instance_id("poetry-date-picker")

        private :range?, :input_variant?, :formatted, :calendar_options, :trigger_options
        private :label_target_attributes, :input_attributes, :input_trigger_options
        private :popover_options, :popover_key
        private :trigger_keys
      end
    end
  end
end
