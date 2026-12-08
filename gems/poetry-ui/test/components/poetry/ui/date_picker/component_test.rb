# frozen_string_literal: true

require "test_helper"

module Poetry
  module Ui
    module DatePicker
      # The trigger says what is chosen, the calendar behind it opens where
      # the choice is, and every part of the picker carries its name.
      # TemporalTest holds the picker's wiring; this file holds its choices.
      class ComponentTest < ViewComponent::TestCase
        MUTED = "text-muted-foreground"

        def test_a_picker_needs_a_name_that_is_not_blank_and_one_of_two_variants
          blank = assert_raises(ArgumentError) { render_inline(Component.new(name: " ")) }
          unknown = assert_raises(ArgumentError) { render_inline(Component.new(name: "due_on", variant: :wizard)) }

          assert_equal "DatePicker requires name: (the form field)", blank.message
          assert_equal "DatePicker variant: must be :button or :input", unknown.message
        end

        # -- what the trigger says ---------------------------------------------------

        def test_the_trigger_reads_as_a_placeholder_only_while_nothing_is_chosen
          muted = [{}, { value: "2026-06-12" }, { mode: :range }, { mode: :range, value: %w[2026-06-09 2026-06-18] },
                   { mode: :range, value: ["2026-06-09"] }].map do |given|
            trigger(name: "d", **given)["class"].split.include?(MUTED)
          end

          assert_equal [true, false, true, false, false], muted
        end

        def test_a_range_shows_both_ends_one_end_or_the_placeholder
          shown = [%w[2026-06-09 2026-06-18], ["2026-06-09"], nil].map do |value|
            trigger(name: "stay", mode: :range, value: value, placeholder: "Any dates").text.strip
          end

          assert_equal ["Jun 9, 2026 – Jun 18, 2026", "Jun 9, 2026", "Any dates"], shown
        end

        def test_a_single_date_takes_the_narrow_trigger_and_a_range_the_wide_one
          widths = [{}, { mode: :range }].map do |given|
            classes = trigger(name: "d", **given)["class"].split
            [classes.include?("w-56"), classes.include?("w-72")]
          end

          assert_equal [[true, false], [false, true]], widths
        end

        # -- names --------------------------------------------------------------------------

        def test_the_label_names_the_trigger_and_the_panel_and_the_panel_has_a_name_without_one
          named = render_inline(Component.new(name: "d", label: "Due date"))
          bare = render_inline(Component.new(name: "d", label: " "))
          names = lambda do |html|
            [html.at_css('[data-slot="popover-trigger"]')["aria-label"],
             html.at_css('[data-slot="popover-content"]')["aria-label"]]
          end

          assert_equal ["Due date", "Due date"], names.call(named)
          assert_equal [nil, "Choose date"], names.call(bare)
        end

        def test_the_typed_variant_names_its_input_and_its_button_with_the_label_or_with_words_of_its_own
          names = lambda do |**given|
            html = render_inline(Component.new(name: "d", variant: :input, **given))
            ['input[type="text"]', '[data-slot="popover-trigger"]', '[data-slot="popover-content"]'].map do |part|
              html.at_css(part)["aria-label"]
            end
          end

          assert_equal ["Date", "Choose date", "Choose date"], names.call
          assert_equal %w[Start Start Start], names.call(label: "Start")
        end

        def test_the_typed_variant_shows_the_date_as_its_value_and_the_placeholder_only_as_a_placeholder
          empty = render_inline(Component.new(name: "d", variant: :input,
                                              placeholder: "Any day")).at_css('input[type="text"]')
          filled = render_inline(Component.new(name: "d", variant: :input,
                                               value: "2026-06-01")).at_css('input[type="text"]')
          button = render_inline(Component.new(name: "d", variant: :input)).at_css('[data-slot="popover-trigger"]')

          assert_equal [nil, "Any day"], empty.to_h.values_at("value", "placeholder")
          assert_equal "June 1, 2026", filled["value"]
          assert_equal %w[ghost icon-xs], button.to_h.values_at("data-variant", "data-size")
          assert_empty InputGroup::Style.css(:button_icon_xs).split - button["class"].split
        end

        # -- the calendar behind it ----------------------------------------------------------

        def test_the_calendar_opens_on_the_month_given_then_on_the_value_then_on_the_start_of_the_range
          first_day = lambda do |**given|
            render_inline(Component.new(name: "d",
                                        **given)).at_css('[data-slot="calendar-day"]:not([data-outside])')["data-date"]
          end

          assert_equal "2026-03-01", first_day.call(month: "2026-03-15", value: "2026-06-12")
          assert_equal "2026-06-01", first_day.call(value: "2026-06-12")
          assert_equal "2026-09-01", first_day.call(mode: :range, value: %w[2026-09-09 2026-10-02])
          assert_equal "2026-03-01", first_day.call(mode: :range, month: "2026-03-01", value: %w[2026-09-09 2026-10-02])
        end

        def test_the_bounds_reach_the_calendar_each_alone
          disabled = lambda do |**given|
            html = render_inline(Component.new(name: "d", month: "2026-03-01", **given))
            html.css('[data-slot="calendar-day"]:not([data-outside])').select { |day| day.key?("disabled") }
                .map { |day| day["data-date"][-2..] }
          end

          assert_equal %w[01 02], disabled.call(min: "2026-03-03")
          assert_equal %w[30 31], disabled.call(max: Date.new(2026, 3, 29))
          assert_empty disabled.call
        end

        def test_the_calendars_heading_weeks_weekdays_outside_days_and_today_reach_it_each_alone
          calendar = lambda do |**given|
            render_inline(Component.new(name: "d", month: "2026-02-01", **given)).at_css('[data-slot="calendar"]')
          end
          plain = calendar.call

          assert_equal "div", plain.at_css('[data-slot="calendar-caption"]').name, "the calendar's own defaults"
          assert_empty plain.css('[data-slot="calendar-week"][hidden]')
          assert_equal "Su", plain.at_css('[data-slot="calendar-weekday"]').text.strip
          assert_empty plain.css('[data-slot="calendar-day"][data-outside][disabled]')
          assert_nil plain["data-poetry--core--calendar-today-value"]

          assert_equal "h3", calendar.call(heading_level: :h3).at_css('[data-slot="calendar-caption"]').name
          assert_equal 2, calendar.call(fixed_weeks: false).css('[data-slot="calendar-week"][hidden]').size,
                       "February 2026 needs four weeks"
          assert_equal "S", calendar.call(weekday_format: :narrow).at_css('[data-slot="calendar-weekday"]').text.strip
          outside = calendar.call(outside_days: :disabled).css('[data-slot="calendar-day"][data-outside]')

          assert(outside.any? && outside.all? { |day| day.key?("disabled") })
          pinned = calendar.call(mode: :range, today: Date.new(2026, 2, 10))

          assert_equal "2026-02-10", pinned["data-poetry--core--calendar-today-value"]
          assert_equal(%w[2026-02-10], pinned.css("[data-today]").map { |day| day["data-date"] })
          assert_raises(ArgumentError) { calendar.call(weekday_format: :long) }
          assert_raises(ArgumentError) { calendar.call(heading_level: :h1) }
        end

        def test_a_range_with_one_end_selects_that_day_and_posts_it_as_the_start
          html = render_inline(Component.new(name: "stay", mode: :range, value: ["2026-06-09"]))

          assert_equal(%w[2026-06-09], html.css("[data-selected]").map { |day| day["data-date"] })
          assert_equal(["2026-06-09", ""], %w[start end].map do |edge|
            html.at_css(%(input[name="stay[#{edge}]"]))["value"]
          end)
        end

        # The picker reads a Range as the calendar does: three dots leave the
        # end out, so the span ends the day before.
        def test_a_range_that_leaves_its_end_out_ends_the_day_before
          html = render_inline(Component.new(name: "stay", mode: :range,
                                             value: Date.new(2026, 6, 9)...Date.new(2026, 6, 12)))

          assert_equal(%w[2026-06-09 2026-06-11], %w[start end].map do |edge|
            html.at_css(%(input[name="stay[#{edge}]"]))["value"]
          end)
        end

        # A blank string is no date, as nil is: what an empty date field sends
        # back when its form renders again.
        def test_a_blank_value_is_no_date
          single = render_inline(Component.new(name: "due_on", value: ""))
          range = render_inline(Component.new(name: "stay", mode: :range, value: ["2026-06-09", ""]))

          assert_includes single.at_css('[data-slot="popover-trigger"]')["class"].split, MUTED
          assert_empty single.css("[data-selected]")
          assert_equal(%w[2026-06-09], range.css("[data-selected]").map { |day| day["data-date"] })
        end

        private

        # The button that opens a picker.
        def trigger(**)
          render_inline(Component.new(**)).at_css('[data-slot="popover-trigger"]')
        end
      end
    end
  end
end
