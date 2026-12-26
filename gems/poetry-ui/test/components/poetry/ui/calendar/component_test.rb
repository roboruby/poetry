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
        # as written, as the controller leaves it. The locale files load on
        # the first read and would load over a translation stored before
        # it, so the test reads once first: it holds whichever test runs first.
        def test_a_day_label_reads_each_directive_it_names_and_leaves_the_rest
          I18n.t("poetry.calendar.day_label")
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

        # -- several months --------------------------------------------------------------------------

        # The single calendar is what it always was: asking for one month, or
        # for neither option, adds no wrapper, no class and no attribute.
        def test_one_month_renders_what_a_calendar_with_neither_option_renders
          given = { **JUNE, selected: "2026-06-12", name: "due_on", min: "2026-06-03" }
          plain = render_inline(Component.new(**given)).to_html
          asked = render_inline(Component.new(**given, number_of_months: 1, paged_navigation: false)).to_html
          root = calendar(**given)

          assert_equal plain, asked
          assert_empty root.css('[data-slot="calendar-months"], [data-slot="calendar-month"]')
          assert_equal(%w[calendar-nav calendar-grid], root.element_children.first(2).map { |part| part["data-slot"] })
          assert_equal Style.css(:nav), root.at_css('[data-slot="calendar-nav"]')["class"]
          assert_nil root["data-poetry--core--calendar-paged-navigation-value"]
        end

        def test_several_months_are_the_month_given_and_the_ones_after_it_each_with_its_own_grid
          root = calendar(today: "2026-06-15", month: "2026-11-15", number_of_months: 3)
          months = sections(root)

          assert_equal "2026-11", root["data-poetry--core--calendar-month-value"], "the first month shown"
          assert_equal(["November 2026", "December 2026", "January 2027"],
                       months.map { |month| month.at_css('[data-slot="calendar-caption"]').text })
          assert_equal(["November 2026", "December 2026", "January 2027"],
                       months.map { |month| month.at_css('[role="grid"]')["aria-label"] })
          assert_equal([42, 42, 42], months.map { |month| month.css('[data-slot="calendar-day"]').size })
          assert_equal(%w[2026-11-01 2026-11-29 2026-12-27],
                       months.map { |month| month.at_css('[data-slot="calendar-day"]')["data-date"] })
          assert_equal([30, 31, 31], months.map do |month|
            month.css('[data-slot="calendar-day"]:not([data-outside])').size
          end)
        end

        def test_one_day_in_the_whole_calendar_takes_tab_in_its_own_month
          stop = lambda do |**given|
            root = calendar(month: "2026-06-01", number_of_months: 2, **given)
            sections(root).each_with_index.flat_map do |month, index|
              month.css('[data-slot="calendar-day"][tabindex="0"]').map do |day|
                [day["data-date"], index, day.key?("data-outside")]
              end
            end
          end

          assert_equal [["2026-07-01", 1, false]], stop.call(today: "2026-06-15", selected: "2026-07-01"),
                       "July 1 also fills June's last week: the stop is July's own button"
          assert_equal [["2026-06-30", 0, false]], stop.call(today: "2026-06-15", selected: "2026-06-30")
          assert_equal [["2026-07-08", 1, false]],
                       stop.call(today: "2026-06-15", mode: :range, selected: %w[2026-07-08 2026-07-10])
          assert_equal [["2026-06-15", 0, false]], stop.call(today: "2026-06-15", selected: "2026-09-01"),
                       "a chosen day no month shows gives way to today"
          assert_equal [["2026-07-10", 1, false]], stop.call(today: "2026-07-10"), "today in the second month"
          assert_equal [["2026-06-01", 0, false]], stop.call(today: "2026-01-01"), "else the first day shown"
          assert_equal [["2026-06-01", 0, false]], stop.call(today: "2026-08-01"),
                       "August 1 fills July's last week and is no month's own"
          assert_equal [["2026-07-05", 1, false]], stop.call(today: "2026-01-01", min: "2026-07-05"),
                       "the first day in reach may be in a later month"
          assert_equal [["2026-07-31", 1, false]], stop.call(today: "2026-01-01", min: "2026-07-31"),
                       "the last day shown is still a day to land on"
          assert_equal [["2026-06-15", 0, false]],
                       stop.call(today: "2026-06-15", selected: "2026-07-20", max: "2026-07-10"),
                       "a chosen day out of reach gives way to today"
        end

        # A day at the seam is a button in each month that shows it: the day
        # itself in its own month, the fill of a week in its neighbour.
        def test_a_day_two_months_show_is_chosen_and_is_today_in_both
          root = calendar(month: "2026-06-01", number_of_months: 2, today: "2026-06-29", selected: "2026-06-30")
          copies = ->(iso) { root.css(%([data-slot="calendar-day"][data-date="#{iso}"])) }

          assert_equal([false, true], copies.call("2026-06-30").map { |day| day.key?("data-outside") })
          assert_equal([true, true], copies.call("2026-06-30").map { |day| day.key?("data-selected") })
          assert_equal(%w[true true], copies.call("2026-06-30").map { |day| day.parent["aria-selected"] })
          assert_equal(%w[-1 -1], copies.call("2026-06-29").map { |day| day["tabindex"] })
          assert_equal([true, true], copies.call("2026-06-29").map { |day| day.key?("data-today") })
          assert_equal(%w[date date], copies.call("2026-06-29").map { |day| day["aria-current"] })
          assert_equal 1, copies.call("2026-06-27").size, "a day only June shows"
        end

        def test_a_range_runs_from_one_month_shown_into_the_next
          root = calendar(**JUNE, number_of_months: 2, mode: :range, name: "stay",
                                  selected: Date.new(2026, 6, 24)..Date.new(2026, 7, 8))
          marked = ->(mark) { root.css("[#{mark}]").map { |day| day["data-date"] } }

          assert_equal %w[2026-06-24], marked.call("data-range-start")
          assert_equal %w[2026-07-08 2026-07-08], marked.call("data-range-end"), "July 8 fills June's last week too"
          assert_equal 23, marked.call("data-range-middle").size, "June 25 to 27 once, June 28 to July 7 twice"
          assert_equal 26, root.css('[aria-selected="true"]').size
          assert_equal(%w[2026-06-24 2026-07-08], %w[start end].map do |edge|
            root.at_css(%(input[name="stay[#{edge}]"]))["value"]
          end)
          assert_equal 1, root.css('[data-slot="calendar-selection"]').size, "one description for every grid"
          assert_equal([root.at_css('[data-slot="calendar-selection"]')["id"]] * 2,
                       root.css('[role="grid"]').map { |grid| grid["aria-describedby"] })
        end

        def test_with_several_months_the_previous_arrow_reads_the_first_month_and_the_next_the_last
          state = lambda do |**given|
            calendar(**JUNE, number_of_months: 2, **given).css('[data-slot="calendar-nav"] button').map do |arrow|
              arrow["aria-disabled"]
            end
          end

          assert_equal [nil, nil], state.call
          assert_equal [nil, "true"], state.call(max: "2026-07-20"), "max falls in the last month shown"
          assert_equal [nil, "true"], state.call(max: "2026-07-31")
          assert_equal [nil, nil], state.call(max: "2026-08-01"), "a day of August is in reach"
          assert_equal [nil, "true"], state.call(max: "2026-06-20"), "nothing past the last month either"
          assert_equal ["true", nil], state.call(min: "2026-06-10"), "min falls in the first month shown"
          assert_equal ["true", nil], state.call(min: "2026-06-01")
          assert_equal [nil, nil], state.call(min: "2026-05-31"), "a day of May is in reach"
          assert_equal ["true", nil], state.call(min: "2026-07-10")
          assert_equal [nil, "true"], state.call(month: "2026-12-01", max: "2027-01-20"),
                       "December and January: the last month shown is in the next year"
          assert_equal [nil, nil], state.call(month: "2026-12-01", max: "2027-02-01")
        end

        def test_each_of_several_months_has_its_own_rows_week_numbers_and_disabled_neighbours
          root = calendar(today: "2026-06-15", month: "2026-02-01", number_of_months: 2, fixed_weeks: false,
                          week_numbers: true, outside_days: :disabled)
          months = sections(root)

          assert_equal [4, 5], months.map { |month| month.css('[data-slot="calendar-week"]:not([hidden])').size },
                       "February 2026 needs four weeks, March five"
          assert_equal([%w[6 7 8 9 10 11], %w[10 11 12 13 14 15]],
                       months.map { |month| month.css('[role="rowheader"]').map { |week| week.text.strip } })
          assert_equal [14, 11], months.map { |month| month.css('[data-slot="calendar-day"][disabled]').size },
                       "each month's fill, and no day of its own"
          assert_equal [[false, false], [true, true]],
                       root.css('[data-date="2026-03-01"]').map { |day|
                         [day.key?("data-outside"), day.key?("disabled")]
                       }.reverse,
                       "March 1 is live in March and disabled as February's fill"
        end

        def test_paged_navigation_reaches_the_controller_only_when_asked_for
          value = "data-poetry--core--calendar-paged-navigation-value"

          assert_equal "true", calendar(**JUNE, number_of_months: 2, paged_navigation: true)[value]
          assert_nil calendar(**JUNE, number_of_months: 2)[value]
          assert_nil calendar(**JUNE, number_of_months: 2, paged_navigation: false)[value]
        end

        def test_a_number_of_months_below_one_and_a_dropdown_caption_over_several_are_refused
          { 0 => "0", -1 => "-1", nil => "nil", "none" => "0" }.each do |count, read|
            error = assert_raises(ArgumentError) { calendar(**JUNE, number_of_months: count) }

            assert_equal "number_of_months: is a whole number of months, 1 or more (given #{read})", error.message
          end
          both = assert_raises(ArgumentError) { calendar(**JUNE, number_of_months: 2, caption_layout: :dropdown) }

          assert_equal "caption_layout: :dropdown steers one month and cannot be combined with number_of_months: 2; " \
                       "use caption_layout: :label, or show one month", both.message
          assert_equal 1, calendar(**JUNE, number_of_months: 1, caption_layout: :dropdown).css('[role="grid"]').size
          assert_equal 2, calendar(**JUNE, number_of_months: "2").css('[role="grid"]').size, "a number in a string"
        end

        # -- the previews of several months ---------------------------------------------------------

        # June and July 2026 side by side, June 30 chosen (so it shows in
        # both), today the 15th, in the bordered box of the other previews.
        def test_the_two_months_preview_shows_june_and_july_with_june_30_chosen
          root = render_preview(:two_months, from: Preview).at_css('[data-slot="calendar"]')

          assert_equal ["June 2026", "July 2026"], root.css('[data-slot="calendar-caption"]').map(&:text)
          assert_equal(%w[2026-06-30 2026-06-30], root.css("[data-selected]").map { |day| day["data-date"] })
          assert_equal(%w[2026-06-15], root.css("[data-today]").map { |day| day["data-date"] })
          assert_equal "2026-06-15", root["data-poetry--core--calendar-today-value"]
          assert_empty %w[rounded-md border] - root["class"].split
          assert_nil root["data-poetry--core--calendar-paged-navigation-value"]
        end

        # The same two months with a range from June 24 to July 8, and the
        # arrows turning both months at once.
        def test_the_two_months_range_preview_runs_a_range_across_both_and_pages_by_two
          root = render_preview(:two_months_range, from: Preview).at_css('[data-slot="calendar"]')
          value = ->(name) { root["data-poetry--core--calendar-#{name}-value"] }

          assert_equal ["June 2026", "July 2026"], root.css('[data-slot="calendar-caption"]').map(&:text)
          assert_equal(%w[range true 2026-06-24 2026-07-08 2026-06-15],
                       %w[mode paged-navigation range-start range-end today].map { |name| value.call(name) })
          assert_equal(%w[2026-06-24], root.css("[data-range-start]").map { |day| day["data-date"] })
          assert_equal(%w[2026-06-15], root.css("[data-today]").map { |day| day["data-date"] })
          assert_empty %w[rounded-md border] - root["class"].split
        end

        # -- unavailable days ------------------------------------------------------------------------

        # A calendar given no list, an empty one or nil is the calendar it
        # always was: no value on the root, no mark and no aria-disabled on a day.
        def test_a_calendar_with_no_unavailable_days_renders_what_it_always_did
          given = { **JUNE, selected: "2026-06-12", name: "due_on" }
          plain = render_inline(Component.new(**given)).to_html

          assert_equal plain, render_inline(Component.new(**given, unavailable: [])).to_html
          assert_equal plain, render_inline(Component.new(**given, unavailable: nil, contiguous: true)).to_html
          root = calendar(**given)

          assert_nil root["data-poetry--core--calendar-unavailable-value"]
          assert_nil root["data-poetry--core--calendar-contiguous-value"]
          assert_empty root.css("[data-unavailable], [aria-disabled]")
        end

        # Unavailable is a second state beside disabled: the day says so to a
        # stylesheet and to assistive technology and stays a live button.
        def test_an_unavailable_day_is_marked_and_announced_and_is_not_disabled
          root = calendar(**JUNE, unavailable: [Date.new(2026, 6, 18)])
          day = root.at_css('[data-date="2026-06-18"]')

          assert_equal(%w[2026-06-18], unavailable_days(root))
          assert_equal ["", "true", false, "button"],
                       [day["data-unavailable"], day["aria-disabled"], day.key?("disabled"), day["type"]]
          assert_equal "click->poetry--core--calendar#select", day["data-action"]
          assert_equal(%w[2026-06-18], root.css("[aria-disabled]").map { |marked| marked["data-date"] })
          assert_equal "false", day.parent["aria-selected"]
        end

        def test_the_list_takes_days_in_every_form_a_date_is_given
          days = lambda do |*list|
            unavailable_days(calendar(**JUNE, unavailable: list)).map { |iso| iso[-2..] }
          end

          assert_equal %w[09], days.call(Date.new(2026, 6, 9))
          assert_equal %w[09], days.call("2026-06-09")
          assert_equal %w[09], days.call(Time.utc(2026, 6, 9, 23, 30)), "a Time counts as its day"
          assert_equal %w[09], days.call(DateTime.new(2026, 6, 9, 10))
          assert_equal %w[09 16 17], days.call("2026-06-16", Date.new(2026, 6, 9), Time.utc(2026, 6, 17))
          assert_equal %w[09], days.call(Date.new(2026, 6, 9), "2026-06-09"), "a day listed twice is one day"
        end

        def test_the_list_takes_weekday_names_as_symbols_or_text
          days = ->(*list) { unavailable_days(calendar(**JUNE, unavailable: list)) }

          assert_equal %w[2026-05-31 2026-06-07 2026-06-14 2026-06-21 2026-06-28 2026-07-05], days.call(:sunday)
          assert_equal %w[2026-06-06 2026-06-13 2026-06-20 2026-06-27 2026-07-04 2026-07-11], days.call("saturday")
          assert_equal %w[2026-06-03 2026-06-10 2026-06-17 2026-06-24 2026-07-01 2026-07-08], days.call(:wednesday)
          each = Component::WEEKDAYS.map { |name| days.call(name).map { |iso| Date.iso8601(iso).wday }.uniq }

          assert_equal [[0], [1], [2], [3], [4], [5], [6]], each, "every name is its own weekday, Sunday first"
          assert_equal 12, days.call(:saturday, :sunday).size
          assert_equal %w[2026-06-01 2026-06-08], days.call(:monday).first(2),
                       "the weekday is the date's, whichever column starts the week"
          assert_equal %w[2026-06-01 2026-06-08],
                       unavailable_days(calendar(**JUNE, week_start: 1, unavailable: [:monday])).first(2)
        end

        # A Range is read as selected: reads one: three dots end the day
        # before, and a side left open has no bound.
        def test_the_list_takes_ranges_of_days_read_as_a_selected_range_is
          days = lambda do |range|
            unavailable_days(calendar(**JUNE, unavailable: [range])).map { |iso| iso[5..] }
          end
          ninth = Date.new(2026, 6, 9)

          assert_equal %w[06-09 06-10 06-11], days.call(ninth..(ninth + 2))
          assert_equal %w[06-09 06-10], days.call(ninth...(ninth + 2))
          assert_equal %w[06-09 06-10 06-11], days.call("2026-06-09".."2026-06-11")
          assert_equal %w[06-09 06-10], days.call(Time.utc(2026, 6, 9)...Time.utc(2026, 6, 11))
          assert_equal %w[07-10 07-11], days.call(Date.new(2026, 7, 10)..)
          assert_equal %w[05-31 06-01], days.call(..Date.new(2026, 6, 1))
          assert_equal %w[06-09], days.call(ninth..ninth)
          assert_empty days.call((ninth + 1)..ninth), "a Range that ends before it starts holds no day"
        end

        # A Range, a day or a weekday name given alone is a list of one.
        def test_one_entry_given_alone_is_a_list_of_one
          days = ->(given) { unavailable_days(calendar(**JUNE, unavailable: given)).map { |iso| iso[5..] } }

          assert_equal %w[06-09 06-10 06-11], days.call(Date.new(2026, 6, 9)..Date.new(2026, 6, 11))
          assert_equal %w[06-09], days.call(Date.new(2026, 6, 9))
          assert_equal %w[06-09], days.call("2026-06-09")
          assert_equal 6, days.call(:friday).size
          assert_equal %w[07-10 07-11], days.call(Date.new(2026, 7, 10)..), "a Range with no end is still one entry"
          alone = calendar(**JUNE, unavailable: Date.new(2026, 6, 9)..Date.new(2026, 6, 11))

          assert_equal ["2026-06-09/2026-06-11"], JSON.parse(alone["data-poetry--core--calendar-unavailable-value"]),
                       "the Range reaches the controller as a Range, not as each of its days"
        end

        def test_an_entry_that_is_no_day_no_range_of_days_and_no_weekday_is_refused
          [5, :someday, :Saturday, nil, "", [Date.new(2026, 6, 9)], 1..5, (1..), 2.5].each do |entry|
            error = assert_raises(ArgumentError, entry.inspect) { calendar(**JUNE, unavailable: [entry, :sunday]) }

            assert_equal "unavailable: takes days (a Date, a Time or date text), Ranges of days and weekday names " \
                         "(:sunday to :saturday); #{entry.inspect} is none of them", error.message
          end
          pair = assert_raises(ArgumentError) { calendar(**JUNE, unavailable: [{ start: "2026-06-09" }]) }

          assert_match(/2026-06-09.* is none of them\z/, pair.message, "a start and end pair is selected:'s, not a day")
          assert_raises(ArgumentError) { calendar(**JUNE, unavailable: ["not a date"]) }
        end

        # What the controller is given to stamp the days of a month it turns
        # to: a number for a weekday, ISO text for a day, from/to for a Range.
        def test_the_list_reaches_the_controller_as_weekday_numbers_days_and_spans
          wire = lambda do |*list|
            JSON.parse(calendar(**JUNE, unavailable: list)["data-poetry--core--calendar-unavailable-value"])
          end
          ninth = Date.new(2026, 6, 9)

          assert_equal [6, 0, "2026-06-18", "2026-06-23/2026-06-25"],
                       wire.call(:saturday, :sunday, Date.new(2026, 6, 18),
                                 Date.new(2026, 6, 23)..Date.new(2026, 6, 25))
          assert_equal ["2026-06-09/2026-06-10", "2026-06-09/", "/2026-06-09", "2026-06-09"],
                       wire.call(ninth...(ninth + 2), ninth.., ..ninth, Time.utc(2026, 6, 9, 12))
          assert_equal [1, 3], wire.call("monday", :wednesday)
        end

        def test_an_unavailable_day_out_of_reach_is_disabled_as_well_and_keeps_its_mark
          root = calendar(**JUNE, min: "2026-06-10", outside_days: :disabled, unavailable: %i[saturday])
          said = lambda do |iso|
            day = root.at_css(%([data-date="#{iso}"]))
            [day.key?("data-unavailable"), day["aria-disabled"], day.key?("disabled")]
          end

          assert_equal [true, "true", true], said.call("2026-06-06"), "before min: and a Saturday"
          assert_equal [true, "true", false], said.call("2026-06-13"), "a Saturday in reach"
          assert_equal [false, "true", true], said.call("2026-06-05"), "before min: only"
          assert_equal [true, "true", true], said.call("2026-07-04"), "a neighbouring month's Saturday"
          assert_equal [false, nil, false], said.call("2026-06-15")
        end

        # Focus goes where the arrow keys go, so the one day that takes Tab
        # may be an unavailable one; only a disabled day never is.
        def test_an_unavailable_day_can_be_the_day_that_takes_tab
          stop = lambda do |**given|
            calendar(**JUNE, **given).css('[data-slot="calendar-day"][tabindex="0"]').map { |day| day["data-date"] }
          end

          assert_equal %w[2026-06-18], stop.call(selected: "2026-06-18", unavailable: ["2026-06-18"])
          assert_equal %w[2026-06-15], stop.call(unavailable: ["2026-06-15"]), "today, though unavailable"
          assert_equal %w[2026-03-01], stop.call(month: "2026-03-01", unavailable: [:sunday]),
                       "the first day shown, a Sunday"
        end

        # The server draws what it is given: a chosen day that is unavailable
        # is drawn chosen and unavailable. Whether that is an error is the model's to say.
        def test_a_chosen_day_that_is_unavailable_is_drawn_chosen_and_unavailable
          day = calendar(**JUNE, selected: "2026-06-18", name: "on",
                                 unavailable: ["2026-06-18"]).at_css("[data-selected]")

          assert_equal ["2026-06-18", true, "true", "true"],
                       [day["data-date"], day.key?("data-unavailable"), day["aria-disabled"],
                        day.parent["aria-selected"]]
          assert_equal "2026-06-18", day.ancestors('[data-slot="calendar"]').first.at_css('input[name="on"]')["value"]
        end

        def test_unavailable_days_inside_a_range_keep_the_ranges_marks
          root = calendar(**JUNE, mode: :range, unavailable: %i[saturday sunday], contiguous: false,
                                  selected: Date.new(2026, 6, 11)..Date.new(2026, 6, 16))
          inside = root.css("[data-range-middle]").map do |day|
            [day["data-date"][-2..], day.key?("data-unavailable"), day.parent["aria-selected"]]
          end

          assert_equal [["12", false, "true"], ["13", true, "true"], ["14", true, "true"], ["15", false, "true"]],
                       inside
          assert_equal %w[2026-06-11 2026-06-16],
                       [root.at_css("[data-range-start]")["data-date"], root.at_css("[data-range-end]")["data-date"]]
        end

        def test_contiguous_reaches_the_controller_only_when_a_range_may_run_across
          value = "data-poetry--core--calendar-contiguous-value"
          range = { **JUNE, mode: :range, unavailable: %i[sunday] }

          assert_equal "false", calendar(**range, contiguous: false)[value]
          assert_nil calendar(**range)[value]
          assert_nil calendar(**range, contiguous: true)[value]
        end

        def test_a_day_two_months_show_is_unavailable_in_both
          root = calendar(**JUNE, number_of_months: 2, unavailable: ["2026-07-01", :sunday])
          copies = lambda do |iso|
            root.css(%([data-date="#{iso}"])).map do |day|
              [day.key?("data-outside"), day.key?("data-unavailable"), day["aria-disabled"]]
            end
          end

          assert_equal [[true, true, "true"], [false, true, "true"]], copies.call("2026-07-01"),
                       "July 1 as the fill of June's last week, then as July's own"
          assert_equal [[false, true, "true"], [true, true, "true"]], copies.call("2026-06-28"), "a Sunday at the seam"
          assert_equal [[true, false, nil], [false, false, nil]], copies.call("2026-07-02")
        end

        # -- what describes the grid ------------------------------------------------------------------

        # A calendar given no ids, nil or a blank is the calendar it always
        # was: a single one's grid has no description and a range's has its own.
        def test_a_calendar_given_nothing_to_be_described_by_renders_what_it_always_did
          single = { **JUNE, selected: "2026-06-12", name: "due_on" }
          range = { **JUNE, mode: :range, selected: %w[2026-06-09 2026-06-12], name: "stay", key: "stay" }
          plain = render_inline(Component.new(**single)).to_html

          assert_equal plain, render_inline(Component.new(**single, described_by: nil)).to_html
          assert_equal plain, render_inline(Component.new(**single, described_by: " ")).to_html
          assert_equal render_inline(Component.new(**range)).to_html,
                       render_inline(Component.new(**range, described_by: "")).to_html
          assert_empty calendar(**single).css("[aria-describedby]")
          assert_equal([calendar(**range).at_css('[data-slot="calendar-selection"]')["id"]],
                       calendar(**range).css("[aria-describedby]").map { |part| part["aria-describedby"] })
        end

        # The ids describe the grid, which has a role and is what a screen
        # reader lands on, and nothing else: not the root, which has none.
        def test_the_ids_given_describe_the_grid_and_never_the_root
          root = calendar(**JUNE, selected: "2026-06-12", described_by: "visit-error visit-hint")

          assert_equal([%w[grid calendar-grid]],
                       root.css('[aria-describedby="visit-error visit-hint"]').map do |part|
                         part.to_h.values_at("role", "data-slot")
                       end)
          assert_equal 1, root.css("[aria-describedby]").size
          assert_nil root["aria-describedby"]
          assert_nil root["described_by"], "described_by: is no HTML attribute"
        end

        # A range's own description stays, first, and the ids follow it.
        def test_a_range_keeps_its_own_description_before_the_ids_given
          root = calendar(**JUNE, mode: :range, selected: %w[2026-06-09 2026-06-12], id: "stay",
                                  described_by: "stay-error stay-hint")
          grid = root.at_css('[role="grid"]')

          assert_equal "stay-selection stay-error stay-hint", grid["aria-describedby"]
          assert_equal "Selected range: Tuesday, June 9, 2026 to Friday, June 12, 2026",
                       root.at_css("#stay-selection").text
          assert_equal "stay-selection stay-error", calendar(**JUNE, mode: :range, id: "stay",
                                                                     described_by: "stay-error")
            .at_css('[role="grid"]')["aria-describedby"], "with no range chosen yet too"
        end

        # With several months each month's grid is described, since a reader
        # can land in any of them, a range's description first in each.
        def test_each_of_several_months_grids_is_described_by_the_ids_given
          described = lambda do |**given|
            root = calendar(**JUNE, number_of_months: 3, described_by: "trip-error", **given)

            [root["aria-describedby"], *root.css('[role="grid"]').map { |grid| grid["aria-describedby"] }]
          end

          assert_equal [nil, "trip-error", "trip-error", "trip-error"], described.call(selected: "2026-06-30")
          assert_equal [nil] + (["trip-selection trip-error"] * 3),
                       described.call(mode: :range, id: "trip", selected: %w[2026-06-24 2026-07-08])
        end

        # -- what names the grid ----------------------------------------------------------------------

        # A calendar given no label's id, nil or a blank is the calendar it
        # always was: a grid named by its month alone, with no id.
        def test_a_calendar_given_nothing_to_be_named_by_renders_what_it_always_did
          single = { **JUNE, selected: "2026-06-12", name: "due_on", id: "due" }
          range = { **JUNE, mode: :range, selected: %w[2026-06-09 2026-06-12], name: "stay", key: "stay" }
          plain = render_inline(Component.new(**single)).to_html

          assert_equal plain, render_inline(Component.new(**single, labelled_by: nil)).to_html
          assert_equal plain, render_inline(Component.new(**single, labelled_by: " ")).to_html
          assert_equal render_inline(Component.new(**range)).to_html,
                       render_inline(Component.new(**range, labelled_by: "")).to_html
          assert_empty calendar(**single).css('[aria-labelledby], [role="grid"][id]')
          assert_empty calendar(**range).css('[aria-labelledby], [role="grid"][id]')
        end

        # The grid is named by the label and then by itself, and it keeps
        # its month in aria-label: read together, "Visit June 2026". The
        # root, which has no role, is named by nothing.
        def test_the_ids_given_name_the_grid_together_with_its_own_month
          root = calendar(**JUNE, selected: "2026-06-12", id: "visit", labelled_by: "visit-label")
          grid = root.at_css('[role="grid"]')

          assert_equal ["visit-grid-1", "visit-label visit-grid-1", "June 2026"],
                       grid.to_h.values_at("id", "aria-labelledby", "aria-label")
          assert_equal(%w[calendar-grid], root.css("[aria-labelledby]").map { |part| part["data-slot"] })
          assert_nil root["aria-labelledby"]
          assert_nil root["labelled_by"], "labelled_by: is no HTML attribute"
          assert_equal "a b visit-grid-1", calendar(**JUNE, id: "visit", labelled_by: "a b")
            .at_css('[role="grid"]')["aria-labelledby"], "several ids, then the grid's own"
        end

        # With several months each grid has an id of its own, counted from
        # one, and is named by the label and its own month. What describes
        # a grid is left as it was.
        def test_each_of_several_months_grids_is_named_by_the_label_and_its_own_month
          root = calendar(**JUNE, mode: :range, number_of_months: 3, id: "trip", selected: %w[2026-06-24 2026-07-08],
                                  labelled_by: "trip-label", described_by: "trip-error")
          grids = root.css('[role="grid"]')

          assert_equal(%w[trip-grid-1 trip-grid-2 trip-grid-3], grids.map { |grid| grid["id"] })
          assert_equal(["trip-label trip-grid-1", "trip-label trip-grid-2", "trip-label trip-grid-3"],
                       grids.map { |grid| grid["aria-labelledby"] })
          assert_equal(["June 2026", "July 2026", "August 2026"], grids.map { |grid| grid["aria-label"] })
          assert_equal(["trip-selection trip-error"] * 3, grids.map { |grid| grid["aria-describedby"] })
        end

        # The grid's id comes from the calendar's own: the same on every
        # render of a keyed calendar, and never shared by two with no key.
        def test_a_named_grids_id_is_stable_with_a_key_and_its_own_without_one
          keyed = Array.new(2) do
            calendar(**JUNE, key: "visit", labelled_by: "visit-label").at_css('[role="grid"]')
          end
          unkeyed = Array.new(2) { calendar(**JUNE, labelled_by: "visit-label").at_css('[role="grid"]') }

          assert_equal keyed[0]["id"], keyed[1]["id"]
          assert_match(/\Apoetry-calendar-.+-grid-1\z/, keyed[0]["id"])
          refute_equal unkeyed[0]["id"], unkeyed[1]["id"]
          assert_equal(Array.new(2) { |index| "visit-label #{unkeyed[index]["id"]}" },
                       unkeyed.map { |grid| grid["aria-labelledby"] })
        end

        # -- the previews of unavailable days ---------------------------------------------------------

        # June 2026 with its weekends, the 18th and the 23rd to the 25th
        # unavailable, the 12th chosen and the 15th today.
        def test_the_unavailable_preview_strikes_the_weekends_one_day_and_a_run_of_days
          root = render_preview(:unavailable, from: Preview).at_css('[data-slot="calendar"]')

          assert_equal "June 2026", root.at_css('[data-slot="calendar-caption"]').text
          assert_equal(%w[05-31 06-06 06-07 06-13 06-14 06-18 06-20 06-21 06-23 06-24 06-25 06-27 06-28 07-04 07-05
                          07-11], unavailable_days(root).map { |iso| iso[5..] })
          assert_equal [6, 0, "2026-06-18", "2026-06-23/2026-06-25"],
                       JSON.parse(root["data-poetry--core--calendar-unavailable-value"])
          assert_equal(%w[2026-06-12], root.css("[data-selected]").map { |day| day["data-date"] })
          assert_equal(%w[2026-06-15], root.css("[data-today]").map { |day| day["data-date"] })
          assert_equal "2026-06-15", root["data-poetry--core--calendar-today-value"]
          assert_empty %w[rounded-md border] - root["class"].split
          assert_nil root["data-poetry--core--calendar-contiguous-value"]
        end

        # A range from Thursday June 11 to Tuesday June 16 across a weekend
        # that is unavailable, which contiguous: false allows.
        def test_the_unavailable_range_preview_runs_a_range_across_a_weekend
          root = render_preview(:unavailable_range, from: Preview).at_css('[data-slot="calendar"]')
          value = ->(name) { root["data-poetry--core--calendar-#{name}-value"] }

          assert_equal "June 2026", root.at_css('[data-slot="calendar-caption"]').text
          assert_equal(%w[range false 2026-06-11 2026-06-16 2026-06-15 [6,0]],
                       %w[mode contiguous range-start range-end today unavailable].map { |name| value.call(name) })
          assert_equal(%w[13 14], root.css("[data-range-middle][data-unavailable]").map do |day|
            day["data-date"][-2..]
          end)
          assert_equal 12, unavailable_days(root).size
          assert_equal(%w[2026-06-15], root.css("[data-today]").map { |day| day["data-date"] })
          assert_empty %w[rounded-md border] - root["class"].split
        end

        private

        # The root of a rendered calendar.
        def calendar(**)
          render_inline(Component.new(**)).at_css('[data-slot="calendar"]')
        end

        # The days a calendar marks unavailable, in the order it shows them.
        def unavailable_days(root)
          root.css('[data-slot="calendar-day"][data-unavailable]').map { |day| day["data-date"] }
        end

        # The months of a calendar that shows several, in order.
        def sections(root)
          root.css('[data-slot="calendar-months"] > [data-slot="calendar-month"]')
        end

        # The names in the header row.
        def weekdays(grid)
          grid.css('[data-slot="calendar-weekday"]').map { |name| name.text.strip }
        end
      end
    end
  end
end
