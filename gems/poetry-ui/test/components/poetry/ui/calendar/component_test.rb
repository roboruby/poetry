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

        def test_a_range_with_one_end_selects_that_day_alone
          grid = calendar(**JUNE, mode: :range, selected: ["2026-06-09"])

          assert_equal(%w[2026-06-09], grid.css("[data-selected]").map { |day| day["data-date"] })
          assert_equal(%w[2026-06-09],
                       grid.css('[aria-selected="true"] [data-slot="calendar-day"]').map { |day| day["data-date"] })
          assert_empty grid.css("[data-range-start], [data-range-end], [data-range-middle]")
          assert_empty calendar(**JUNE, mode: :range).css("[data-selected], [aria-selected='true']")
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
