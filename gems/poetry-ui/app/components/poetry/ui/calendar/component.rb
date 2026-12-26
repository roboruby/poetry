# frozen_string_literal: true

require "date"

module Poetry
  module Ui
    # Server-rendered month-grid date pickers.
    module Calendar
      # A month grid for picking a date, computed server-side with Ruby
      # date math: the initial month renders correctly with no JS, and
      # the controller adds navigation and selection on top. Selection is
      # a real form value - name: posts the chosen date as an ISO string
      # in a hidden input (range mode posts name[start] and name[end]).
      # A bare Calendar is the always-visible grid; DatePicker wraps it
      # in a popover behind a text field.
      #
      # @example A form-posting date pick
      #   render Poetry::Ui::Calendar::Component.new(name: "event[date]", selected: "2026-07-04")
      class Component < Poetry::Core::Component
        include DateParsing

        # The date-valued keywords, parsed to Date (or nil) for the template.
        # @api private
        attr_reader :selected, :today, :min, :max, :range_start, :range_end

        # The closed vocabulary for the mode axis.
        MODES = %i[single range].freeze
        # The closed vocabulary for the caption_layout axis.
        CAPTION_LAYOUTS = %i[label dropdown].freeze
        # The closed vocabulary for the heading_level axis (the accordion's).
        HEADINGS = %i[h2 h3 h4 h5 h6].freeze
        # The closed vocabulary for the weekday_format axis: two letters of
        # each abbreviated day name (:short) or one (:narrow).
        WEEKDAY_FORMATS = %i[short narrow].freeze
        # The closed vocabulary for the outside_days axis.
        OUTSIDE_DAYS = %i[selectable disabled].freeze
        # The weekday names an unavailable: entry may be, Sunday first, as
        # Date#wday counts them.
        WEEKDAYS = %i[sunday monday tuesday wednesday thursday friday saturday].freeze

        # Projected into the registry, llms.txt, and the agent surface.
        AGENT_RULES = [
          "name: makes it a form control (the chosen date posts as an ISO string in a hidden input; " \
          "range mode posts name[start] + name[end]).",
          "month:/selected:/min:/max:/today: accept a Date, Time, DateTime or ISO string (nil or blank is " \
          "no date); min:/max: bound the selectable range.",
          "mode: :range selects a span - selected: takes a Range (an exclusive Date...Date ends the day " \
          "before), [start, end], or {start:, end:}; the second click completes, click-before-start " \
          "swaps, re-click clears.",
          "The grid is server-rendered - it shows a valid month with no JS; the controller adds " \
          "navigation + selection.",
          "For a text-field + popover, use DatePicker (it composes this) - a bare Calendar is the " \
          "always-visible grid.",
          "caption_layout: :dropdown swaps the month label for month + year selects (jump " \
          "navigation); the year list derives from min:/max: when both are set, else ten years " \
          "around the initial month.",
          "week_numbers: true adds the ISO week column (each row's Thursday decides the number).",
          "fixed_weeks: false draws only the weeks the month needs (six, the default, keeps one height); " \
          "weekday_format: :narrow draws one-letter weekday headers; outside_days: :disabled makes the " \
          "neighbouring months' days unselectable; heading_level: renders the month caption as a heading.",
          "Each day is named with its weekday (poetry.calendar.day_label, a strftime format) and the grid by " \
          "the month shown; the arrows turn aria-disabled when min:/max: leaves nothing to reach that way.",
          "Range mode describes the chosen range to assistive technology (poetry.calendar.selected_range, on " \
          "the grid's aria-describedby); give a calendar in a loop a key: so its description's id stays stable.",
          "labelled_by: takes the id of a field's label and names each month's grid by it, together with the " \
          "month the grid shows (\"Starts on June 2026\"): the grid gets an id of its own and is labelled by the " \
          "label, then by itself. form.calendar passes it; by hand, labelled_by: " \
          "field.control_attributes[\"aria-labelledby\"] in a poetry_field(group: true).",
          "described_by: takes the ids of a field's error and hint and describes each month's grid by them, " \
          "after the range's own description: the grid is what a screen reader lands on. form.calendar passes " \
          "them; by hand, described_by: field.control_attributes[\"aria-describedby\"]. Never write " \
          "aria-describedby on the calendar itself: its root has no role, so nothing reads a description there.",
          "number_of_months: 2 shows several months, month: the first of them: each has its own caption and " \
          "its own grid, stacked on a narrow screen and in a row from the md breakpoint, with the previous " \
          "arrow in the first month's header and the next arrow in the last one's. A day both months show is " \
          "drawn in both, one day in the whole calendar takes Tab, and the arrow keys cross from month to " \
          "month. paged_navigation: true turns the arrows by the months shown, not by one. Not with " \
          "caption_layout: :dropdown.",
          "unavailable: lists the days that cannot be picked - a day, a Range of days or a weekday name " \
          "(:sunday to :saturday) - as a second state beside disabled: the day keeps focus and the arrow " \
          "keys, says aria-disabled, wears data-unavailable, is drawn struck through and refuses a pick. " \
          "The list is rendered into the page, so a rule it cannot say is Ruby over the days in reach " \
          "(unavailable: days.reject { |day| open_on?(day) }); the calendar stops a pick, never a request, " \
          "so validate the date in the model too.",
          "contiguous: (default true) keeps a range free of unavailable days: a pick that would run across " \
          "one starts a new range at the picked day. contiguous: false lets a range run across, and the " \
          "unavailable days inside keep the range's marks."
        ].freeze

        use_stimulus do
          on :root do
            controller :calendar do
              register
              value :month, from: :month_key
              value :selected, from: :selected_iso
              value :mode, "range", if: :range?
              value :range_start, from: :range_start_iso, if: :range?
              value :range_end, from: :range_end_iso, if: :range?
              value :week_start
              value :min, from: :min_iso
              value :max, from: :max_iso
              # Only a today: the caller gave; without one the controller
              # reads the browser's local date.
              value :today, from: :today_iso, if: :today_given?
              value :fixed_weeks, false, unless: :fixed_weeks
              value :outside_days, "disabled", if: :outside_days_disabled?
              value :paged_navigation, true, if: :paged_navigation
              # The unavailable days as the controller reads them, and
              # contiguous only when a range may run across them.
              value :unavailable, from: :unavailable_list, if: :unavailable_given?
              value :contiguous, false, unless: :contiguous
              # Localized month and day names and the day-name format (I18n)
              # so JS month navigation needs no locale API of its own -
              # app-locale correct everywhere.
              value :month_names, from: :month_names_list
              value :day_names, from: :day_names_list
              value :day_label_format
              # The range description with {start} and {end} for the
              # controller to fill as the range changes.
              value :range_description, from: :range_description_template, if: :range?
            end
          end
          on :day do
            controller :calendar do
              target :day
              action :select, on: :click
            end
          end
          on :nav_previous do
            controller :calendar do
              target :previous_button
              action :previousMonth, on: :click
            end
          end
          on :nav_next do
            controller :calendar do
              target :next_button
              action :nextMonth, on: :click
            end
          end
          # Elements consumed by the template:
          on :dropdown do
            controller(:calendar) { action :jump, on: :change }
          end
          on :grid do
            controller :calendar do
              target :grid
              action :keydown, on: :keydown
            end
          end
          on :caption do
            controller(:calendar) { target :caption }
          end
          on :start_input do
            controller(:calendar) { target :startInput }
          end
          on :end_input do
            controller(:calendar) { target :endInput }
          end
          on :hidden_input do
            controller(:calendar) { target :input }
          end
          on :selection do
            controller(:calendar) { target :selection }
          end
        end

        option :name, :string,
               doc: "Makes the calendar a form control: the pick posts as an ISO string in a hidden input; range " \
                    "mode posts name[start] + name[end]."
        option :mode, :symbol, default: :single,
                               doc: "Picks one date (:single) or a span (:range). Range selection completes on the " \
                                    "second click; a click before the start swaps, a re-click clears."
        option :week_start, :integer, default: 0,
                                      doc: "The first weekday column (0 = Sunday .. 6 = Saturday)."
        option :caption_layout, :symbol, default: :label,
                                         doc: ":label shows the month text; :dropdown swaps it for month + year " \
                                              "selects (jump navigation)."
        option :week_numbers, :boolean, default: false,
                                        doc: "Adds the ISO week-number column (each row's Thursday decides the number)."
        option :fixed_weeks, :boolean, default: true,
                                       doc: "Draws six weeks in every month, so the grid keeps one height; false " \
                                            "draws only the weeks the month needs (four to six)."
        option :weekday_format, :symbol, default: :short,
                                         doc: "The weekday column labels: :short is two letters of the locale's " \
                                              "abbreviated name (Su, Mo), :narrow one (S, M). Either way each " \
                                              "header is named by the full day name for assistive technology."
        option :outside_days, :symbol, default: :selectable,
                                       doc: "The neighbouring months' days that fill the first and last weeks: " \
                                            ":selectable keeps them live buttons, :disabled draws them disabled " \
                                            "(out of the tab order, not selectable, announced unavailable)."
        option :heading_level, :symbol,
               doc: "Renders the month caption as this heading element (:h2 to :h6) so it joins the page's " \
                    "outline; unset, the caption is a plain div. Under caption_layout: :dropdown the caption " \
                    "holds the selects and stays a div."
        option :number_of_months, :integer, default: 1,
                                            doc: "How many months show, month: the first of them and the " \
                                                 "following ones after it: stacked on a narrow screen, in a row " \
                                                 "from the md breakpoint. The previous arrow sits in the first " \
                                                 "month's header and the next arrow in the last one's. Not with " \
                                                 "caption_layout: :dropdown."
        option :paged_navigation, :boolean, default: false,
                                            doc: "With several months, an arrow turns by the months shown (two at " \
                                                 "a time under number_of_months: 2); false turns one month."
        option :unavailable, ActiveModel::Type::Value.new,
               doc: "The days that cannot be picked, as a list: a day (a Date, Time, DateTime or date text), a " \
                    "Range of days, or a weekday name (:sunday to :saturday). Such a day is not disabled: it " \
                    "keeps focus and the arrow keys, is announced unavailable (aria-disabled) and drawn struck " \
                    "through, and a pick on it is refused. The calendar stops the pick, never a request, so " \
                    "validate the date in the model too."
        option :contiguous, :boolean, default: true,
                                      doc: "In mode: :range, whether a range must be free of unavailable days: " \
                                           "true starts a new range at a pick that would run across one, false " \
                                           "lets a range run across them."
        option :described_by, :string,
               doc: "Ids for aria-describedby (hint or error text). They describe each month's grid, the " \
                    "element a screen reader lands on, after the grid's own description of the chosen range " \
                    "in mode: :range."
        option :labelled_by, :string,
               doc: "Ids for aria-labelledby (a field's label). They name each month's grid together with " \
                    "the month it shows: the label first, then the month."

        validates :weekday_format, inclusion: { in: WEEKDAY_FORMATS }
        validates :outside_days, inclusion: { in: OUTSIDE_DAYS }
        validates :heading_level, inclusion: { in: HEADINGS }, allow_nil: true

        part "calendar", "Root wrapper - the calendar controller (navigation, selection, roving " \
                         "arrow keys) rides here"
        part "calendar-months", "Several months only (number_of_months: above 1): the wrapper that lays the " \
                                "months out, stacked below the md breakpoint and in a row from it"
        part "calendar-month", "Several months only: one month, its own calendar-nav over its own calendar-grid"
        part "calendar-nav", "The header row - previous/next month Buttons around the caption; with several " \
                             "months each month has one, the previous Button in the first only and the next " \
                             "Button in the last only"
        part "calendar-caption", "The month label ('July 2026'), a div or the heading heading_level: " \
                                 "names - the controller rewrites it on navigation from the " \
                                 "localized month names; under caption_layout: :dropdown it holds " \
                                 "the month/year NativeSelect pair instead (the controller reflects " \
                                 "navigation into them)"
        part "calendar-week-number", "The ISO week column (week_numbers:) - a columnheader stub " \
                                     "plus one muted rowheader number per week; non-interactive"
        part "calendar-dropdown", "One caption dropdown unit (caption_layout: :dropdown) - the " \
                                  "visible label with the real <select> stretched invisibly over " \
                                  "it (the invisible-overlay pattern)",
             states: {
               "data-calendar-unit" => { condition: "always - which unit this select drives",
                                         values: %w[month year] }
             }
        part "calendar-caption-label", "The visible text + chevron of a caption dropdown " \
                                       "(aria-hidden - the overlaid select carries the value)"
        part "calendar-dropdown-value", "The label's text span - the controller rewrites it on " \
                                        "navigation (month name or year)"
        part "calendar-grid", "The role=grid, named by the month shown (each month's own, with several), after " \
                              "the ids labelled_by: gives, and described by the ids described_by: gives - " \
                              "the weekday header row plus six week rows (42 cells, always full weeks); " \
                              "with fixed_weeks: false the rows the month does not need are hidden"
        part "calendar-weekdays", "The role=row of weekday column headers"
        part "calendar-weekday", "One role=columnheader day label, two letters or one " \
                                 "(weekday_format:), named by the full day name"
        part "calendar-week", "One role=row of seven day cells (hidden when fixed_weeks: false " \
                              "and the month does not reach it)"
        part "calendar-day-cell", "The role=gridcell wrapper - aria-selected lives HERE (the " \
                                  "ARIA grid contract; it is not valid on the button)"
        part "calendar-day", "One day <button>, named by its full date with the weekday - the " \
                             "selection vocabulary and the roving tab stop ride here",
             states: {
               "data-date" => "always - the day's ISO date (the controller's selection key)",
               "data-selected" => "the day is the single-mode pick, or a start-only range pick " \
                                  "(bare; a complete range wears the range-* trio instead)",
               "data-range-start" => "the day starts a COMPLETE range",
               "data-range-end" => "the day ends a COMPLETE range",
               "data-range-middle" => "the day sits strictly inside a complete range",
               "data-today" => "the day is today (aria-current=date rides along)",
               "data-outside" => "the day belongs to a neighbouring month (leading/trailing fill); " \
                                 "disabled as well under outside_days: :disabled",
               "data-unavailable" => "the day is in unavailable: (aria-disabled=true rides along; the button " \
                                     "is not disabled, so it takes focus and refuses a pick)"
             }
        part "calendar-day-label", "The day-number span inside the button"
        part "calendar-selection", "Range mode only: the visually hidden description of the chosen " \
                                   "range ('Selected range: Friday, June 5, 2026 to Thursday, June 18, " \
                                   "2026', empty until the range completes) the grid names with " \
                                   "aria-describedby; the controller rewrites it as the range changes"

        # Parses the date-valued keywords (month:, selected:, min:, max:, today:) -
        # each accepts a Date, a Time, a DateTime or an ISO string (a Time counts as
        # its day; nil or a blank string is no date); selected: in range mode also
        # takes a Range (three dots end the day before, unless the end falls inside
        # its day), an [start, end] pair, or a {start:, end:} hash.
        # @api private
        def initialize(month: nil, selected: nil, min: nil, max: nil, today: nil, **)
          super(**)
          raise ArgumentError, "unknown mode #{mode.inspect} (one of #{MODES.join(", ")})" unless MODES.include?(mode)
          unless CAPTION_LAYOUTS.include?(caption_layout)
            raise ArgumentError, "unknown caption_layout #{caption_layout.inspect} " \
                                 "(one of #{CAPTION_LAYOUTS.join(", ")})"
          end
          check_number_of_months!

          if range?
            @range_start, @range_end = parse_range(selected)
          else
            @selected = to_date(selected)
          end
          # Without a today: the server marks the app's date (Date.current, in
          # Time.zone) and the controller moves the mark to the browser's local
          # date when the two differ; a given today: holds on both sides.
          @today = to_date(today)
          @today_given = !@today.nil?
          @today ||= Date.current
          @min = to_date(min)
          @max = to_date(max)
          @unavailable_entries = unavailable_entries
          @month = to_date(month) || @selected || @range_start || @today
          first = Date.new(@month.year, @month.month, 1)
          @months = Array.new(number_of_months) { |following| first >> following }
        end

        # Whether the calendar selects a range.
        # @api private
        def range? = mode == :range
        # Whether both ends of the range are chosen. An end with no start is
        # no range yet, as the controller reads it.
        # @api private
        def range_complete? = !@range_start.nil? && !@range_end.nil?

        # Whether the date falls inside the current range selection.
        # @api private
        def in_span?(date)
          return date == @range_start unless range_complete?

          date.between?(@range_start, @range_end)
        end

        # Whether more than one month shows.
        # @api private
        def several_months? = number_of_months > 1

        # The template's block once for each month shown, handed the month's
        # first day. One month is the block's markup as it stands; several are
        # each a calendar-month part, together in the calendar-months part.
        # @api private
        def each_month(&)
          sections = @months.map { |month| capture(month, &) }
          return safe_join(sections) unless several_months?

          sections = sections.map { |section| element_tag(:div, section, month_attributes) }
          element_tag(:div, safe_join(sections), months_attributes)
        end

        # Whether the month's header holds the previous arrow: the first month's does.
        # @api private
        def previous_arrow?(month) = month == @months.first
        # Whether the month's header holds the next arrow: the last month's does.
        # @api private
        def next_arrow?(month) = month == @months.last

        # The 42 cells (6 weeks) of a month, leading/trailing days from the
        # neighbours so every week is full.
        # @api private
        def cells(month)
          lead = (month.wday - week_start) % 7
          start = month - lead
          (0...42).map { |offset| start + offset }
        end

        # How many of the six rows a month shows: all six under
        # fixed_weeks:, else the weeks its days reach (four to six).
        # @api private
        def week_count(month)
          return 6 if fixed_weeks

          lead = (month.wday - week_start) % 7
          (lead + Date.new(month.year, month.month, -1).day + 6) / 7
        end

        # @api private
        # The column headers rotated to week_start, each a pair of the
        # visible label (two letters of the locale's abbreviated day name,
        # or one under weekday_format: :narrow) and the full day name that
        # names it for assistive technology.
        def weekday_headers
          letters = weekday_format == :narrow ? 1 : 2
          labels = I18n.t("date.abbr_day_names").rotate(week_start).map { |name| name[0, letters] }
          labels.zip(day_names_list.rotate(week_start))
        end

        # Whether the date falls in the month.
        # @api private
        def in_month?(date, month) = date.month == month.month && date.year == month.year
        # Whether the date falls in one of the months shown.
        # @api private
        def shown?(date) = @months.any? { |month| in_month?(date, month) }
        # Whether the date is the selected one.
        # @api private
        def selected?(date) = date == @selected
        # Whether the date is today.
        # @api private
        def today?(date) = date == @today
        # Whether the date falls outside the min and max bounds.
        # @api private
        def disabled?(date) = (@min && date < @min) || (@max && date > @max)

        # Whether the date is one of the unavailable: days: its weekday is
        # listed, or the day itself, or a Range that holds it.
        # @api private
        def unavailable?(date)
          @unavailable_entries.any? do |entry|
            case entry
            when Integer then entry == date.wday
            when Range then entry.cover?(date)
            else entry == date
            end
          end
        end

        # Whether the day button is disabled in a month's grid: out of bounds, or
        # a neighbouring month's day under outside_days: :disabled.
        # @api private
        def day_disabled?(date, month) = disabled?(date) || (outside_days_disabled? && !in_month?(date, month))
        # Whether nothing before the first month shown can be picked (min: falls
        # in it or after it), so the previous arrow has nowhere to go.
        # @api private
        def previous_disabled? = !@min.nil? && @months.first <= @min
        # Whether nothing after the last month shown can be picked.
        # @api private
        def next_disabled? = !@max.nil? && last_shown_day >= @max

        # A day's accessible name: its full date with the weekday, in the
        # locale's poetry.calendar.day_label format ("Friday, June 12, 2026").
        # Reads %A, %B, %d, %-d, %e, %m, %-m, %Y and %% and leaves any other
        # directive as written - the controller's #dayLabel reads the same
        # ones, so the names it writes after a month change read the same.
        # @api private
        def day_label(date)
          values = {
            "%A" => day_names_list[date.wday], "%B" => month_names_list[date.month - 1],
            "%d" => date.day.to_s.rjust(2, "0"), "%-d" => date.day.to_s, "%e" => date.day.to_s.rjust(2),
            "%m" => date.month.to_s.rjust(2, "0"), "%-m" => date.month.to_s, "%Y" => date.year.to_s, "%%" => "%"
          }
          day_label_format.gsub(/%-?[A-Za-z%]/) { |directive| values.fetch(directive, directive) }
        end

        # @api private
        # Mirrors the controller's #captionText exactly (localized month
        # name + year), so server render and client navigation agree in
        # every locale.
        def caption(month)
          "#{month_names_list[month.month - 1]} #{month.year}"
        end

        # Whether the caption renders as month and year dropdowns.
        # @api private
        def dropdown_caption? = caption_layout == :dropdown

        # The month names with their numbers, for the caption dropdown.
        # @api private
        def month_options
          month_names_list.each_with_index.map { |label, index| [label, index + 1] }
        end

        # min:/max: pin the year list when both are given; otherwise ten
        # years either side of the initial month (the demo-friendly default;
        # bound it deliberately via min:/max: in real pickers).
        # @api private
        def year_options
          years = @min && @max ? (@min.year..@max.year) : ((@month.year - 10)..(@month.year + 10))
          years.map { |year| [year.to_s, year] }
        end

        # The ISO week of a displayed row: its Thursday decides (ISO 8601),
        # which stays correct under any week_start.
        # @api private
        def iso_week(week)
          week.find { |date| date.cwday == 4 }.cweek
        end

        # Exactly one day is the tab stop: the selection (the range start
        # in range mode), else today, else the first enabled day - each in
        # a month shown and enabled, so Tab always has a day to land on.
        # @api private
        def tab_stop
          anchor = range? ? @range_start : @selected
          @tab_stop ||= [anchor, @today].find { |date| date && shown?(date) && !disabled?(date) } ||
                        (@months.first..last_shown_day).find { |date| !disabled?(date) }
        end

        # The root's attributes: this component's markup over the core default.
        def root_attributes
          super({ "class" => css })
        end

        # aria-selected lives on the role=gridcell (the ARIA grid contract -
        # it is not a valid attribute on a plain button). Range mode marks
        # the whole span.
        # @api private
        def cell_attributes(date)
          selected = range? ? in_span?(date) : selected?(date)
          {
            "role" => "gridcell", "data-slot" => "calendar-day-cell",
            "class" => css(:day_cell), "aria-selected" => selected.to_s
          }
        end

        # One day button's attributes in a month's grid: its date, label, tab
        # stop, states and wiring. A day two months show is a button in each,
        # and the tab stop is the one in the day's own month.
        # @api private
        def day_attributes(date, month)
          iso = date.iso8601
          own = in_month?(date, month)
          attrs = {
            "type" => "button", "data-slot" => "calendar-day",
            "data-date" => iso, "class" => css(:day),
            "aria-label" => day_label(date),
            "tabindex" => own && date == tab_stop ? "0" : "-1"
          }.merge(stimulus_attributes_for(:day))
          merge_selection_attributes(attrs, date)
          attrs["data-today"] = "" if today?(date)
          attrs["data-outside"] = "" unless own
          attrs["aria-current"] = "date" if today?(date)
          if day_disabled?(date, month)
            attrs["disabled"] = true
            attrs["aria-disabled"] = "true"
          end
          merge_unavailable_attributes(attrs, date)
          attrs
        end

        # One week row's attributes: hidden when fixed_weeks: false and its
        # month does not reach it (the controller shows and hides the rows
        # as the month changes, so all six are always rendered).
        # @api private
        def week_attributes(index, month)
          attrs = { "role" => "row", "data-slot" => "calendar-week", "class" => css(:week) }
          attrs["hidden"] = true if index >= week_count(month)
          attrs
        end

        # The classes of a month's header row. A header without an arrow keeps
        # that arrow's room, so the caption stays centred over its grid.
        # @api private
        def nav_class(month)
          room = []
          room << css(:nav_without_previous) unless previous_arrow?(month)
          room << css(:nav_without_next) unless next_arrow?(month)
          css(:nav, class: room)
        end

        # The caption's element: the heading heading_level: names, else a div.
        # @api private
        def caption_tag = heading_level || :div

        # The text caption's attributes: its slot, classes and target.
        # @api private
        def caption_attributes
          { "data-slot" => "calendar-caption", "class" => css(:caption) }.merge(stimulus_attributes_for(:caption))
        end

        # A month's grid: its role, its name (the month), what describes it
        # (no attribute is written for nil), and its wiring.
        # @api private
        def grid_attributes(month)
          attrs = { "role" => "grid", "data-slot" => "calendar-grid", "class" => css(:grid),
                    "aria-label" => caption(month) }
          attrs["aria-describedby"] = grid_description
          attrs.merge(grid_naming(month), stimulus_attributes_for(:grid))
        end

        # The range description element's id.
        # @api private
        def selection_id = "#{instance_id}-selection"

        # What the range description says: the two ends by their full names
        # once the range is complete, nothing before (the start alone is the
        # selected day).
        # @api private
        def range_description
          return "" unless range_complete?

          t("poetry.calendar.selected_range", start: day_label(@range_start), end: day_label(@range_end))
        end

        # The previous-month button's options.
        # @api private
        def previous_options
          nav_options("Previous month", :nav_previous, previous_disabled?)
        end

        # The next-month button's options.
        # @api private
        def next_options
          nav_options("Next month", :nav_next, next_disabled?)
        end

        private

        # Raises unless number_of_months: is a whole number of months, one or
        # more, and the caption can be drawn for that many: the dropdown caption
        # steers one month.
        def check_number_of_months!
          unless number_of_months.to_i >= 1
            raise ArgumentError, "number_of_months: is a whole number of months, 1 or more " \
                                 "(given #{number_of_months.inspect})"
          end
          return unless several_months? && dropdown_caption?

          raise ArgumentError, "caption_layout: :dropdown steers one month and cannot be combined with " \
                               "number_of_months: #{number_of_months}; use caption_layout: :label, or show one month"
        end

        # What names a grid beside its own month, or nothing: an id of its
        # own, and the ids labelled_by: gives (a field's label) followed by
        # that id, so the grid is read as the label and then the month it
        # shows. The month stays in aria-label, which the controller writes
        # again on every turn, so the name follows the month with it.
        def grid_naming(month)
          return {} if labelled_by.blank?

          id = "#{instance_id}-grid-#{@months.index(month) + 1}"
          { "id" => id, "aria-labelledby" => "#{labelled_by} #{id}" }
        end

        # The ids a grid is described by, or nil for none: in range mode the
        # calendar's own description of the chosen range, then the ids
        # described_by: gives (a field's error and hint). They are joined
        # here by hand, so that neither replaces the other.
        def grid_description
          given = described_by.presence
          return given unless range?

          given ? "#{selection_id} #{given}" : selection_id
        end

        # An unavailable day says so twice: data-unavailable for a stylesheet
        # and aria-disabled for assistive technology. It is not disabled for
        # it, so it keeps focus, the arrow keys and its place as the tab stop.
        def merge_unavailable_attributes(attrs, date)
          return unless unavailable?(date)

          attrs["data-unavailable"] = ""
          attrs["aria-disabled"] = "true"
        end

        # The unavailable: list as what a day is tested against: a weekday's
        # number, a Date, or a Range of Dates. A Range given alone is a list
        # of one, as a day or a weekday name alone is.
        def unavailable_entries
          list = unavailable.is_a?(Range) ? [unavailable] : Array(unavailable)
          list.map { |entry| unavailable_entry(entry) }
        end

        # One entry of unavailable: read. A weekday name first, since date
        # text is parsed leniently and would read "saturday" as a date.
        def unavailable_entry(entry)
          weekday = WEEKDAYS.index(entry.to_sym) if entry.is_a?(Symbol) || entry.is_a?(String)
          return weekday if weekday
          return to_date(entry) if day_given?(entry)
          return Range.new(*parse_range(entry)) if entry.is_a?(Range) && range_of_days?(entry)

          raise ArgumentError, "unavailable: takes days (a Date, a Time or date text), Ranges of days and " \
                               "weekday names (:sunday to :saturday); #{entry.inspect} is none of them"
        end

        # Whether a value can be read as a day: a Date (a DateTime is one), a
        # Time, or date text that is not blank.
        def day_given?(value) = value.is_a?(Date) || value.is_a?(Time) || (value.is_a?(String) && value.present?)

        # Whether each end of a Range is a day, or left open.
        def range_of_days?(range) = [range.begin, range.end].all? { |edge| edge.nil? || day_given?(edge) }

        # The unavailable days as the controller reads them: a number is a
        # weekday, ISO text a day, and "from/to" a Range (a side left open is empty).
        def unavailable_list
          @unavailable_entries.map do |entry|
            case entry
            when Integer then entry
            when Date then entry.iso8601
            else "#{entry.begin&.iso8601}/#{entry.end&.iso8601}"
            end
          end
        end

        # Whether any day is unavailable.
        def unavailable_given? = @unavailable_entries.any?

        # The last day of the last month shown.
        def last_shown_day = Date.new(@months.last.year, @months.last.month, -1)

        # The wrapper of several months: its slot and classes.
        def months_attributes = { "data-slot" => "calendar-months", "class" => css(:months) }
        # One of several months: its slot and classes.
        def month_attributes = { "data-slot" => "calendar-month", "class" => css(:month) }

        # A navigation button's options with its label and wiring. A turn
        # that can reach no day stays focusable and says so with
        # aria-disabled (the controller refuses it and keeps the state as
        # the month changes), so focus never drops off a button the last
        # turn just disabled.
        def nav_options(label, element, disabled)
          options = { variant: :ghost, size: :icon, label: label, class: css(:nav_button) }
          options["aria-disabled"] = "true" if disabled
          options.merge(stimulus_attributes_for(element))
        end

        # The selection vocabulary per day: a COMPLETE range wears
        # range-start/middle/end; a start-only pick is a plain selected
        # single day; single mode keeps data-selected.
        def merge_selection_attributes(attrs, date)
          if range?
            if range_complete?
              attrs["data-range-start"] = "" if date == @range_start
              attrs["data-range-end"] = "" if date == @range_end
              attrs["data-range-middle"] = "" if date > @range_start && date < @range_end
            elsif date == @range_start
              attrs["data-selected"] = ""
            end
          elsif selected?(date)
            attrs["data-selected"] = ""
          end
        end

        # The displayed month as a year-month key.
        def month_key = @month.strftime("%Y-%m")
        # The selected date as ISO text, or empty.
        def selected_iso = @selected&.iso8601 || ""
        # The range start as ISO text, or empty.
        def range_start_iso = @range_start&.iso8601 || ""
        # The range end as ISO text, or empty.
        def range_end_iso = @range_end&.iso8601 || ""
        # The minimum date as ISO text, or empty.
        def min_iso = @min&.iso8601 || ""
        # The maximum date as ISO text, or empty.
        def max_iso = @max&.iso8601 || ""
        # The given today as ISO text (only rendered when today: was given).
        def today_iso = @today.iso8601
        # Whether the caller gave today:.
        def today_given? = @today_given
        # Whether outside_days: is :disabled.
        def outside_days_disabled? = outside_days == :disabled
        # The localized month names, January first.
        def month_names_list = @month_names_list ||= I18n.t("date.month_names").drop(1)
        # The localized day names, Sunday first.
        def day_names_list = @day_names_list ||= I18n.t("date.day_names")
        # The strftime format of a day's accessible name, from the locale.
        def day_label_format = @day_label_format ||= t("poetry.calendar.day_label")
        # The range description with the controller's {start} and {end} tokens.
        def range_description_template = t("poetry.calendar.selected_range", start: "{start}", end: "{end}")
        # The server-stable id the range description's id derives from (an
        # explicit id: or key: wins, as everywhere).
        def instance_id = @instance_id ||= poetry_instance_id("poetry-calendar")

        private :range?, :range_complete?, :in_span?, :cells, :week_count, :weekday_headers, :in_month?, :shown?
        private :several_months?, :each_month, :previous_arrow?, :next_arrow?, :nav_class
        private :selected?, :today?, :disabled?, :unavailable?, :day_disabled?, :previous_disabled?, :next_disabled?
        private :day_label, :caption, :dropdown_caption?, :month_options, :year_options, :iso_week, :tab_stop
        private :cell_attributes, :day_attributes, :week_attributes, :caption_tag, :caption_attributes
        private :grid_attributes, :selection_id, :range_description
        private :previous_options, :next_options
      end
    end
  end
end
