# frozen_string_literal: true

require "test_helper"

module Poetry
  module Ui
    module Calendar
      # What the grid says about each day: whether it is chosen, in reach,
      # today, in the month, and which one day takes the Tab key.
      # TemporalTest holds the calendar's anatomy; this file holds its dates.
      class ComponentTest < ViewComponent::TestCase
        JUNE = { today: "2026-06-15", month: "2026-06-01" }.freeze

        # -- which month, and how it is laid out -----------------------------------

        def test_the_grid_opens_on_the_month_given_then_on_what_is_chosen_then_on_today
          first = lambda do |**given|
            calendar(today: "2026-12-03", **given).at_css('[data-slot="calendar-day"]:not([data-outside])')["data-date"]
          end

          assert_equal "2026-03-01", first.call(month: "2026-03-15", selected: "2026-06-12")
          assert_equal "2026-06-01", first.call(selected: "2026-06-12")
          assert_equal "2026-09-01", first.call(mode: :range, selected: %w[2026-09-09 2026-10-02])
          assert_equal "2026-12-01", first.call
        end

        def test_a_week_starts_on_the_day_asked_for
          sunday = calendar(**JUNE)
          monday = calendar(**JUNE, week_start: 1)
          first_and_names = lambda { |grid|
            [grid.at_css('[data-slot="calendar-day"]')["data-date"], weekdays(grid).first(2)]
          }

          assert_equal ["2026-05-31", %w[Su Mo]], first_and_names.call(sunday)
          assert_equal ["2026-06-01", %w[Mo Tu]], first_and_names.call(monday)
          assert_equal 42, monday.css('[data-slot="calendar-day"]').size
        end

        def test_the_year_list_is_the_span_of_the_bounds_or_ten_years_either_side_of_the_month
          years = lambda do |**given|
            options = calendar(**JUNE, caption_layout: :dropdown, **given).css('select[aria-label="Year"] option')
            [options.first["value"], options.last["value"]]
          end

          assert_equal %w[2016 2036], years.call
          assert_equal %w[2016 2036], years.call(min: "2020-01-01")
          assert_equal %w[2016 2036], years.call(max: "2030-01-01")
          assert_equal %w[2020 2030], years.call(min: "2020-01-01", max: "2030-12-31")
        end

        def test_the_two_arrows_are_named_ghost_buttons_that_turn_the_month
          buttons = calendar(**JUNE).css('[data-slot="calendar-nav"] button')

          assert_equal(["Previous month", "Next month"], buttons.map { |button| button["aria-label"] })
          assert_equal([%w[ghost icon], %w[ghost icon]], buttons.map do |button|
            button.to_h.values_at("data-variant", "data-size")
          end)
          assert_equal(%w[previousMonth nextMonth], buttons.map { |button| button["data-action"][/#(\w+)\z/, 1] })
          assert_empty(buttons.reject { |button| (Style.css(:nav_button).split - button["class"].split).empty? })
        end

        # -- what a day says ---------------------------------------------------------

        def test_every_cell_says_whether_it_is_selected_in_one_of_two_words
          none = calendar(**JUNE)
          one = calendar(**JUNE, selected: "2026-06-12")

          assert_equal(%w[false], none.css('[data-slot="calendar-day-cell"]').map { |cell| cell["aria-selected"] }.uniq)
          assert_equal(%w[2026-06-12], one.css('[aria-selected="true"] [data-slot="calendar-day"]').map do |day|
            day["data-date"]
          end)
          assert_equal(%w[2026-06-12], one.css("[data-selected]").map { |day| day["data-date"] })
          assert_equal 41, one.css('[data-slot="calendar-day-cell"][aria-selected="false"]').size
        end

        def test_a_day_is_in_reach_from_the_first_allowed_day_to_the_last_both_included
          grid = calendar(**JUNE, min: "2026-06-03", max: Date.new(2026, 6, 28))
          out_of_reach = grid.css('[data-slot="calendar-day"]:not([data-outside])').select do |day|
            day.key?("disabled")
          end

          assert_equal(%w[2026-06-01 2026-06-02 2026-06-29 2026-06-30], out_of_reach.map { |day| day["data-date"] })
          assert_equal(%w[true], out_of_reach.map { |day| day["aria-disabled"] }.uniq)
          assert_empty calendar(**JUNE).css("button[disabled], button[aria-disabled]")
        end

        def test_only_today_is_the_current_date_and_only_days_of_other_months_are_outside
          grid = calendar(**JUNE)

          assert_equal(%w[2026-06-15], grid.css("[data-today]").map { |day| day["data-date"] })
          assert_equal(%w[2026-06-15], grid.css('[aria-current="date"]').map { |day| day["data-date"] })
          assert_equal(%w[2026-05-31 2026-07-01],
                       grid.css("[data-outside]").map { |day| day["data-date"] }.then { |days| [days.first, days[1]] })
          assert_equal 30, grid.css('[data-slot="calendar-day"]:not([data-outside])').size
        end

        # -- the one day that takes Tab ---------------------------------------------------

        def test_the_tab_stop_is_the_chosen_day_then_today_then_the_first_day_in_reach
          stop = lambda do |**given|
            calendar(**given).css('[data-slot="calendar-day"][tabindex="0"]').map { |day| day["data-date"] }
          end

          assert_equal %w[2026-06-12], stop.call(**JUNE, selected: "2026-06-12")
          assert_equal %w[2026-06-09], stop.call(**JUNE, mode: :range, selected: %w[2026-06-09 2026-06-18])
          assert_equal %w[2026-06-15], stop.call(**JUNE, selected: "2026-03-01")
          assert_equal %w[2026-06-15], stop.call(**JUNE)
          assert_equal %w[2026-03-01], stop.call(today: "2026-06-15", month: "2026-03-01")
          assert_equal %w[2026-03-04], stop.call(today: "2026-06-15", month: "2026-03-01", min: "2026-03-04")
          assert_equal %w[2026-04-01], stop.call(today: "2026-06-15", month: "2026-04-01"),
                       "not a day of March before it"
        end

        # -- a range ------------------------------------------------------------------------------

        def test_a_range_marks_its_two_ends_and_the_days_strictly_between_them
          grid = calendar(**JUNE, mode: :range, selected: %w[2026-06-09 2026-06-12])
          marked = lambda do |mark|
            grid.css("[#{mark}]").map { |day| day["data-date"][-2..] }
          end

          marks = %w[data-range-start data-range-end data-range-middle data-selected]

          assert_equal([%w[09], %w[12], %w[10 11], []], marks.map { |mark| marked.call(mark) })
          assert_equal(%w[09 10 11 12],
                       grid.css('[aria-selected="true"] [data-slot="calendar-day"]').map do |day|
                         day["data-date"][-2..]
                       end)
        end

        def test_a_range_is_described_to_assistive_technology_once_it_is_complete
          described = lambda do |**given|
            grid = calendar(**JUNE, mode: :range, **given)
            description = grid.at_css('[data-slot="calendar-selection"]')

            assert_equal description["id"], grid.at_css('[role="grid"]')["aria-describedby"]
            assert_includes description["class"].split, "sr-only"
            description.text
          end

          assert_equal "Selected range: Tuesday, June 9, 2026 to Friday, June 12, 2026",
                       described.call(selected: %w[2026-06-09 2026-06-12])
          assert_equal "", described.call(selected: ["2026-06-09"]), "a start alone is the selected day"
          assert_equal "", described.call
          keyed = calendar(**JUNE, mode: :range, key: "stay")

          assert_equal "Selected range: {start} to {end}", keyed["data-poetry--core--calendar-range-description-value"]
          assert_equal "selection",
                       keyed.at_css('[data-slot="calendar-selection"]')["data-poetry--core--calendar-target"]
          assert_equal calendar(**JUNE, mode: :range, key: "stay").at_css('[data-slot="calendar-selection"]')["id"],
                       keyed.at_css('[data-slot="calendar-selection"]')["id"], "keyed, the id is render-stable"
          assert_equal "trip-selection",
                       calendar(**JUNE, mode: :range, id: "trip").at_css('[data-slot="calendar-selection"]')["id"],
                       "an id given names the description after it"
          unkeyed = Array.new(2) { calendar(**JUNE, mode: :range).at_css('[data-slot="calendar-selection"]')["id"] }

          refute_equal(*unkeyed, "two calendars with no key never share one")
          single = calendar(**JUNE)

          assert_empty single.css('[data-slot="calendar-selection"]')
          assert_nil single.at_css('[role="grid"]')["aria-describedby"]
          assert_nil single["data-poetry--core--calendar-range-description-value"]
        end

        def test_a_range_with_one_end_selects_that_day_alone
          grid = calendar(**JUNE, mode: :range, selected: ["2026-06-09"])

          assert_equal(%w[2026-06-09], grid.css("[data-selected]").map { |day| day["data-date"] })
          assert_equal(%w[2026-06-09],
                       grid.css('[aria-selected="true"] [data-slot="calendar-day"]').map { |day| day["data-date"] })
          assert_empty grid.css("[data-range-start], [data-range-end], [data-range-middle]")
          assert_empty calendar(**JUNE, mode: :range).css("[data-selected], [aria-selected='true']")
        end

        # A single value given for a range starts it.
        def test_a_single_value_starts_a_range
          grid = calendar(**JUNE, mode: :range, selected: Date.new(2026, 6, 9))

          assert_equal(%w[2026-06-09], grid.css("[data-selected]").map { |day| day["data-date"] })
          assert_empty grid.css("[data-range-start], [data-range-end], [data-range-middle]")
        end

        # A Range is read by its begin and end. Three dots leave the end out,
        # so the span ends the day before, unless the end falls inside its
        # day; a range with no end starts the span, as a single date does.
        def test_a_range_ends_where_ruby_says_it_does
          day = Date.new(2026, 6, 9)
          ranges = [day..(day + 3), day...(day + 3), Time.utc(2026, 6, 9)...Time.utc(2026, 6, 12),
                    Time.utc(2026, 6, 9)...Time.utc(2026, 6, 12, 12), (day..), (day...)]
          ends = ranges.map do |selected|
            grid = calendar(**JUNE, mode: :range, selected: selected)
            [grid.at_css("[data-range-start], [data-selected]")["data-date"],
             grid.at_css("[data-range-end]")&.[]("data-date")]
          end

          assert_equal([%w[2026-06-09 2026-06-12], %w[2026-06-09 2026-06-11], %w[2026-06-09 2026-06-11],
                        %w[2026-06-09 2026-06-12], ["2026-06-09", nil], ["2026-06-09", nil]], ends)
        end

        # A DateTime counts as its day, as a Time does: chosen, and as a bound.
        def test_a_date_time_counts_as_its_day
          moment = DateTime.new(2026, 6, 12, 10)
          grid = calendar(**JUNE, selected: moment, min: moment)

          assert_equal(%w[2026-06-12], grid.css("[data-selected]").map { |day| day["data-date"] })
          refute grid.at_css('[data-slot="calendar-day"][data-date="2026-06-12"]').key?("disabled"),
                 "the first day in reach"
        end

        # An end given with no start is no range yet, as the controller reads
        # it: no day is chosen and nothing is described.
        def test_a_range_with_an_end_and_no_start_chooses_nothing
          [[nil, "2026-06-12"], { end: "2026-06-12" }].each do |selected|
            grid = calendar(**JUNE, mode: :range, selected: selected)

            assert_empty grid.css("[data-selected], [data-range-start], [data-range-end], [data-range-middle]")
            assert_empty grid.css('[aria-selected="true"]')
            assert_equal "", grid.at_css('[data-slot="calendar-selection"]').text
            assert_equal(%w[2026-06-15], grid.css('[tabindex="0"]').map { |day| day["data-date"] })
          end
        end

        # -- what assistive technology is told ------------------------------------------------------------

        def test_the_grid_is_named_by_the_month_shown_whatever_the_caption_layout
          assert_equal "June 2026", calendar(**JUNE).at_css('[role="grid"]')["aria-label"]
          assert_equal "June 2026", calendar(**JUNE, caption_layout: :dropdown).at_css('[role="grid"]')["aria-label"]
          assert_equal "grid", calendar(**JUNE).at_css('[role="grid"]')["data-poetry--core--calendar-target"],
                       "the controller renames it as the month changes"
        end

        def test_each_day_is_named_by_its_full_date_with_the_weekday
          grid = calendar(**JUNE, selected: "2026-06-12")
          name = ->(iso) { grid.at_css(%([data-date="#{iso}"]))["aria-label"] }

          assert_equal "Friday, June 12, 2026", name.call("2026-06-12")
          assert_equal "Sunday, May 31, 2026", name.call("2026-05-31")
          assert_equal "Saturday, July 11, 2026", name.call("2026-07-11")
          assert_equal "%A, %B %-d, %Y", grid["data-poetry--core--calendar-day-label-format-value"]
          assert_equal Date::DAYNAMES, JSON.parse(grid["data-poetry--core--calendar-day-names-value"])
        end

        # A locale's day_label may write the day and the month with or without
        # their leading zero; a directive the calendar does not read is left
        # as written, as the controller leaves it.
        def test_a_day_label_reads_each_directive_it_names_and_leaves_the_rest
          I18n.backend.store_translations(:en, poetry: { calendar: { day_label: "%A %B|%d|%-d|%e|%m|%-m|%Y|%%|%H" } })

          assert_equal "Friday June|05|5| 5|06|6|2026|%|%H",
                       calendar(**JUNE).at_css('[data-date="2026-06-05"]')["aria-label"]
        ensure
          I18n.reload!
        end

        def test_a_weekday_header_is_named_by_the_full_day_name_from_the_first_column
          sunday = calendar(**JUNE).css('[data-slot="calendar-weekday"]')
          monday = calendar(**JUNE, week_start: 1).css('[data-slot="calendar-weekday"]')

          assert_equal(Date::DAYNAMES, sunday.map { |header| header["aria-label"] })
          assert_equal(Date::DAYNAMES.rotate(1), monday.map { |header| header["aria-label"] })
          assert_equal %w[Mo Tu], monday.first(2).map(&:text)
        end

        def test_an_arrow_turns_aria_disabled_when_no_day_in_reach_lies_that_way
          state = lambda do |**given|
            calendar(**JUNE, **given).css('[data-slot="calendar-nav"] button').map { |arrow| arrow["aria-disabled"] }
          end

          assert_equal [nil, nil], state.call
          assert_equal %w[true true], state.call(min: "2026-06-08", max: "2026-06-22")
          assert_equal ["true", nil], state.call(min: "2026-06-01"), "nothing before June 1 is in reach"
          assert_equal [nil, nil], state.call(min: "2026-05-31", max: "2026-07-01")
          assert_equal [nil, "true"], state.call(max: "2026-06-30")
          assert_equal ["true", nil], state.call(month: "2026-03-01", min: "2026-06-08"),
                       "a month shown before min: still turns towards it"
          buttons = calendar(**JUNE, min: "2026-06-08").css('[data-slot="calendar-nav"] button')

          assert_equal(%w[previousButton nextButton],
                       buttons.map { |arrow| arrow["data-poetry--core--calendar-target"] })
          assert_empty buttons.select { |arrow| arrow.key?("disabled") }, "they keep focus: aria-disabled only"
        end

        def test_today_is_the_app_date_unless_given_and_only_a_given_today_reaches_the_controller
          value = "data-poetry--core--calendar-today-value"
          marked = %w[Pacific/Pago_Pago Pacific/Kiritimati].map do |zone|
            Time.use_zone(zone) do
              grid = calendar

              assert_nil grid[value], "the browser's local date decides when no today: was given"
              [grid.at_css("[data-today]")["data-date"], Date.current.iso8601]
            end
          end

          marked.each { |(shown, current)| assert_equal current, shown }
          refute_equal marked.first, marked.last, "25 hours apart, the two zones never share a date"
          assert_equal "2026-06-15", calendar(**JUNE)[value]
        end

        # -- the options that change the look -------------------------------------------------------------

        def test_the_caption_is_a_heading_of_the_level_asked_for_or_a_div
          heading = calendar(**JUNE, heading_level: :h2).at_css('[data-slot="calendar-caption"]')
          plain = calendar(**JUNE).at_css('[data-slot="calendar-caption"]')
          dropdown = calendar(**JUNE, heading_level: :h2, caption_layout: :dropdown)

          assert_equal ["h2", "June 2026"], [heading.name, heading.text]
          assert_equal "div", plain.name
          assert_equal plain.to_h.except("class"), heading.to_h.except("class")
          assert_equal plain["class"], heading["class"]
          assert_equal "div", dropdown.at_css('[data-slot="calendar-caption"]').name
          assert_empty dropdown.css("h2"), "a caption of selects stays a div"
          assert_raises(ArgumentError) { calendar(**JUNE, heading_level: :h1) }
        end

        def test_fixed_weeks_false_shows_only_the_weeks_the_month_needs
          shown = lambda do |**given|
            grid = calendar(today: "2026-06-15", **given)
            rows = grid.css('[data-slot="calendar-week"]')

            [rows.size, rows.count { |row| !row.key?("hidden") }]
          end

          assert_equal [6, 6], shown.call(month: "2026-02-01"), "six by default"
          assert_equal [6, 4], shown.call(month: "2026-02-01", fixed_weeks: false), "Sunday the 1st, 28 days"
          assert_equal [6, 5], shown.call(month: "2026-02-01", fixed_weeks: false, week_start: 1)
          assert_equal [6, 5], shown.call(month: "2026-06-01", fixed_weeks: false)
          assert_equal [6, 6], shown.call(month: "2026-08-01", fixed_weeks: false), "Saturday the 1st, 31 days"
          assert_equal [6, 6], shown.call(month: "2026-08-01", fixed_weeks: false, week_start: 1),
                       "the Saturday is the sixth column when the week starts on Monday"
          fitted = calendar(**JUNE, fixed_weeks: false)
          hidden = fitted.css('[data-slot="calendar-week"][hidden] [data-slot="calendar-day"]')

          assert_equal(%w[true], hidden.map { |day| day.key?("data-outside").to_s }.uniq, "only next month's days")
          assert_equal "false", calendar(**JUNE, fixed_weeks: false)["data-poetry--core--calendar-fixed-weeks-value"]
          assert_nil calendar(**JUNE)["data-poetry--core--calendar-fixed-weeks-value"]
        end

        def test_weekday_format_narrow_draws_one_letter_and_keeps_the_full_names
          narrow = calendar(**JUNE, weekday_format: :narrow).css('[data-slot="calendar-weekday"]')

          assert_equal %w[S M T W T F S], narrow.map(&:text)
          assert_equal(Date::DAYNAMES, narrow.map { |header| header["aria-label"] })
          assert_equal %w[Su Mo Tu We Th Fr Sa], weekdays(calendar(**JUNE, weekday_format: :short))
          assert_raises(ArgumentError) { calendar(**JUNE, weekday_format: :long) }
        end

        def test_outside_days_disabled_takes_the_neighbouring_months_days_out_of_reach
          grid = calendar(**JUNE, outside_days: :disabled, selected: "2026-07-02")
          outside = grid.css('[data-slot="calendar-day"][data-outside]')
          inside = grid.css('[data-slot="calendar-day"]:not([data-outside])')

          assert_equal(%w[true], outside.map { |day| day["aria-disabled"] }.uniq)
          assert_equal(%w[disabled], outside.map { |day| day["disabled"] }.uniq)
          assert_empty(inside.select { |day| day.key?("disabled") })
          assert_equal(%w[2026-06-15], grid.css('[tabindex="0"]').map { |day| day["data-date"] })
          assert_equal "disabled", grid["data-poetry--core--calendar-outside-days-value"]
          assert_empty calendar(**JUNE).css("[data-outside][disabled]"), "selectable by default"
          assert_nil calendar(**JUNE)["data-poetry--core--calendar-outside-days-value"]
          assert_raises(ArgumentError) { calendar(**JUNE, outside_days: :hidden) }
        end

        def test_the_tab_stop_is_never_a_disabled_day_or_a_day_of_the_same_month_in_another_year
          stop = lambda do |**given|
            calendar(**given).css('[data-slot="calendar-day"][tabindex="0"]').map { |day| day["data-date"] }
          end

          assert_equal %w[2026-06-08],
                       stop.call(month: "2026-06-01", today: "2026-06-03", selected: "2026-06-05", min: "2026-06-08")
          assert_equal %w[2026-06-15], stop.call(**JUNE, selected: "2025-06-12")
          assert_equal %w[2026-06-01], stop.call(month: "2026-06-01", today: "2025-06-15")
        end

        # -- what a form and the controller are given --------------------------------------------------

        def test_the_chosen_dates_and_the_bounds_are_written_as_iso_dates_or_left_empty
          value = "data-poetry--core--calendar-"
          single = calendar(**JUNE, name: "due_on", selected: "2026-06-12", min: "2026-06-03", max: "2026-06-28")
          range = calendar(**JUNE, name: "stay", mode: :range, selected: %w[2026-06-09 2026-06-12])
          empty = calendar(**JUNE, name: "due_on")

          assert_equal %w[2026-06-12 2026-06-03 2026-06-28 2026-06-12],
                       [*single.to_h.values_at("#{value}selected-value", "#{value}min-value", "#{value}max-value"),
                        single.at_css('input[name="due_on"]')["value"]]
          assert_equal(%w[2026-06-09 2026-06-12],
                       %w[start end].map { |edge| range.at_css(%(input[name="stay[#{edge}]"]))["value"] })
          assert_equal ["", "", "", ""],
                       [*empty.to_h.values_at("#{value}selected-value", "#{value}min-value", "#{value}max-value"),
                        empty.at_css('input[name="due_on"]')["value"]]
          ends = ["#{value}range-start-value", "#{value}range-end-value"]
          open = calendar(**JUNE, name: "stay", mode: :range)

          assert_equal(["", ""], open.css('input[type="hidden"]').map { |input| input["value"] })
          assert_equal [%w[2026-06-09 2026-06-12], ["", ""]], [range.to_h.values_at(*ends), open.to_h.values_at(*ends)]
        end

        private

        # The root of a rendered calendar.
        def calendar(**)
          render_inline(Component.new(**)).at_css('[data-slot="calendar"]')
        end

        # The names in the header row.
        def weekdays(grid)
          grid.css('[data-slot="calendar-weekday"]').map { |name| name.text.strip }
        end
      end
    end
  end
end
