# frozen_string_literal: true

module Poetry
  module Ui
    module Calendar
      # The Calendar preview: a fixed month (deterministic screenshots) with
      # a selected day and today, and a range-bounded variant.
      class Preview < Poetry::Core::Preview::Base
        def default
          render_component(month: "2026-06-01", selected: "2026-06-12", today: "2026-06-15",
                           class: "rounded-md border")
        end

        def bounded
          render_component(month: "2026-06-01", today: "2026-06-15",
                           min: "2026-06-08", max: "2026-06-22", class: "rounded-md border")
        end

        def range
          render_component(mode: :range, month: "2026-06-01", today: "2026-06-15",
                           selected: Date.new(2026, 6, 9)..Date.new(2026, 6, 18),
                           class: "rounded-md border")
        end

        # caption_layout: :dropdown - the month/year NativeSelect pair;
        # min/max pin the year list (deterministic options).
        def dropdown_caption
          render_component(month: "2026-06-01", selected: "2026-06-12", today: "2026-06-15",
                           caption_layout: :dropdown, min: "2024-01-01", max: "2028-12-31",
                           class: "rounded-md border")
        end

        # week_numbers: the ISO week column (June 2026 = weeks 23-28).
        def week_numbers
          render_component(month: "2026-06-01", selected: "2026-06-12", today: "2026-06-15",
                           week_numbers: true, class: "rounded-md border")
        end

        # The look options together: June 2026 in the five weeks it needs
        # (fixed_weeks: false), one-letter weekdays (weekday_format:
        # :narrow), the neighbouring months' days disabled (outside_days:
        # :disabled) and the caption an h2 (heading_level:).
        def fitted_month
          render_component(month: "2026-06-01", selected: "2026-06-12", today: "2026-06-15",
                           fixed_weeks: false, weekday_format: :narrow, outside_days: :disabled,
                           heading_level: :h2, class: "rounded-md border")
        end

        # number_of_months: 2 - June and July 2026, each with its own caption
        # and grid, the previous arrow over June and the next over July. The
        # chosen June 30 is also the first day July's grid shows.
        def two_months
          render_component(number_of_months: 2, month: "2026-06-01", selected: "2026-06-30",
                           today: "2026-06-15", class: "rounded-md border")
        end

        # A range from one month into the next, and paged_navigation: the
        # arrows turn both months at once.
        def two_months_range
          render_component(mode: :range, number_of_months: 2, paged_navigation: true,
                           month: "2026-06-01", today: "2026-06-15",
                           selected: Date.new(2026, 6, 24)..Date.new(2026, 7, 8),
                           class: "rounded-md border")
        end

        # unavailable: - the weekends, one day (June 18) and a run of days
        # (June 23 to 25) cannot be picked: each is struck through, keeps
        # focus and refuses a pick. June 12 is chosen.
        def unavailable
          render_component(month: "2026-06-01", selected: "2026-06-12", today: "2026-06-15",
                           unavailable: [:saturday, :sunday, Date.new(2026, 6, 18),
                                         Date.new(2026, 6, 23)..Date.new(2026, 6, 25)],
                           class: "rounded-md border")
        end

        # contiguous: false - a range may run across unavailable days: June
        # 11 to 16 holds a weekend, whose two days keep the range's marks.
        def unavailable_range
          render_component(mode: :range, month: "2026-06-01", today: "2026-06-15",
                           unavailable: %i[saturday sunday], contiguous: false,
                           selected: Date.new(2026, 6, 11)..Date.new(2026, 6, 16),
                           class: "rounded-md border")
        end

        # name: makes the calendar a form participant - the hidden input
        # the controller keeps in sync submits the ISO date.
        def form_participant
          render_component(name: "event[on]", month: "2026-06-01", selected: "2026-06-12",
                           today: "2026-06-15", class: "rounded-md border")
        end

        # Range + name: submits <name>[start] / <name>[end] hidden inputs.
        def form_participant_range
          render_component(mode: :range, name: "stay", month: "2026-06-01", today: "2026-06-15",
                           range_start: "2026-06-08", range_end: "2026-06-12",
                           class: "rounded-md border")
        end
      end
    end
  end
end
