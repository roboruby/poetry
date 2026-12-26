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

        # -- keys ---------------------------------------------------------------------------

        # The button that opens the panel hears the keys too, beside the
        # press the Popover gave it: Alt with ArrowDown opens the calendar
        # from it. Under variant: :input that is the calendar button, and
        # the typed field keeps its own keydown.
        def test_the_button_that_opens_the_panel_hears_its_keys_in_both_variants
          actions = lambda do |part, **given|
            render_inline(Component.new(name: "d", **given)).at_css(part)["data-action"].split
          end
          press = "click->poetry--core--popover#toggle"
          keys = "keydown->poetry--core--date-picker#triggerKeydown"
          typed = %w[input->poetry--core--date-picker#inputChanged keydown->poetry--core--date-picker#inputKeydown]

          assert_equal [press, keys], actions.call('[data-slot="popover-trigger"]')
          assert_equal [press, keys], actions.call('[data-slot="popover-trigger"]', mode: :range)
          assert_equal [press, keys], actions.call('[data-slot="popover-trigger"]', variant: :input)
          assert_equal typed, actions.call('input[type="text"]', variant: :input)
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

        # The button that opens the panel is the Popover's own trigger and
        # wears its slot, in both variants and both modes: the Popover's
        # controller finds its trigger by that slot and the themes style it
        # by it, so the picker gives it no slot of its own.
        def test_the_button_that_opens_the_panel_wears_the_popovers_slot_and_no_other
          [{}, { mode: :range }, { variant: :input }, { label: "Due date" }].each do |given|
            html = render_inline(Component.new(name: "d", **given))

            assert_equal(%w[popover-trigger],
                         html.css('button[aria-haspopup="dialog"]').map { |opener| opener["data-slot"] }, given.inspect)
            assert_empty html.css('[data-slot^="date-picker-"]'), given.inspect
          end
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

        # A range picker's calendar describes the chosen range in an element
        # with an id. The picker's identity reaches the calendar as it
        # reaches the popover, so that id is the same on every render of a
        # keyed picker and of one with an id, and a morph or a cached page
        # keeps the grid's description pointing at it.
        def test_a_range_pickers_description_keeps_one_id_on_every_render_of_a_keyed_picker
          ids = lambda do |**given|
            html = render_inline(Component.new(name: "stay", mode: :range, value: %w[2026-06-09 2026-06-18], **given))

            every = html.css("[id]").map { |part| part["id"] }

            assert_equal every.uniq, every, "no two elements share an id"
            [html.at_css('[data-slot="calendar-selection"]')["id"], html.at_css('[role="grid"]')["aria-describedby"]]
          end

          assert_equal [%w[poetry-calendar-stay-selection poetry-calendar-stay-selection]] * 2,
                       Array.new(2) { ids.call(key: "stay") }
          assert_equal [%w[poetry-calendar-trip-selection poetry-calendar-trip-selection]] * 2,
                       Array.new(2) { ids.call(id: "trip") }
          assert_equal %w[poetry-calendar-stay-selection poetry-calendar-stay-selection],
                       ids.call(key: "stay", id: "trip"), "a key leads an id, as for the popover"
          unkeyed = Array.new(2) { ids.call }

          refute_equal unkeyed[0], unkeyed[1], "two pickers with no key never share one"
          assert_equal([1, 1], unkeyed.map { |pair| pair.uniq.size })
        end

        # A single picker's calendar holds nothing with an id, keyed or not.
        def test_a_single_pickers_calendar_holds_no_id
          [{ key: "due" }, { id: "due" }, {}].each do |given|
            calendar = render_inline(Component.new(name: "due_on", value: "2026-06-12", **given))
                       .at_css('[data-slot="calendar"]')

            assert_empty calendar.css("[id]"), given.inspect
            assert_nil calendar["id"], given.inspect
            assert_nil calendar["key"], "key: is no HTML attribute"
          end
        end

        # -- several months --------------------------------------------------------------------

        SCROLLS = %w[max-h-(--available-height) overflow-y-auto].freeze

        # The months, how the arrows turn them, and what the panel wears: a
        # panel of several months scrolls when the window is short, and a
        # panel of one month is the panel it always was.
        def test_the_number_of_months_and_paged_navigation_reach_the_calendar_and_only_a_panel_of_several_scrolls
          picker = lambda do |**given|
            html = render_inline(Component.new(name: "stay", month: "2026-06-01", today: "2026-06-15", **given))
            panel = html.at_css('[data-slot="popover-content"]')["class"].split

            assert_empty %w[w-auto p-0] - panel
            [html.css('[role="grid"]').map { |grid| grid["aria-label"] },
             html.at_css('[data-slot="calendar"]')["data-poetry--core--calendar-paged-navigation-value"],
             panel & SCROLLS]
          end

          assert_equal [["June 2026"], nil, []], picker.call
          assert_equal [["June 2026"], nil, []], picker.call(number_of_months: 1)
          assert_equal [["June 2026"], nil, []], picker.call(number_of_months: nil), "no number is the calendar's one"
          assert_equal [["June 2026"], "true", []], picker.call(paged_navigation: true)
          assert_equal [["June 2026", "July 2026"], nil, SCROLLS], picker.call(number_of_months: 2)
          assert_equal [["June 2026", "July 2026", "August 2026"], "true", SCROLLS],
                       picker.call(mode: :range, number_of_months: 3, paged_navigation: true)
          assert_equal Style.css(:panel_several_months).split, SCROLLS
        end

        def test_a_picker_given_one_month_is_the_picker_given_neither_option
          given = { name: "due_on", key: "due", month: "2026-06-01", today: "2026-06-15", value: "2026-06-12" }

          assert_equal render_inline(Component.new(**given)).to_html,
                       render_inline(Component.new(**given, number_of_months: 1, paged_navigation: false)).to_html
        end

        # The calendar's own refusals reach the caller in its words.
        def test_a_number_of_months_the_calendar_refuses_is_refused_in_its_words
          none = assert_raises(ArgumentError) { render_inline(Component.new(name: "d", number_of_months: 0)) }
          both = assert_raises(ArgumentError) do
            render_inline(Component.new(name: "d", number_of_months: 2, caption_layout: :dropdown))
          end

          assert_equal "number_of_months: is a whole number of months, 1 or more (given 0)", none.message
          assert_match(/caption_layout: :dropdown .* number_of_months: 2/, both.message)
        end

        # The preview of several months: a range picker over June and July
        # 2026 whose arrows turn both, June 24 to July 8 chosen.
        def test_the_two_months_preview_is_a_range_picker_over_june_and_july
          html = render_preview(:two_months, from: Preview)
          calendar = html.at_css('[data-slot="calendar"]')
          value = ->(name) { calendar["data-poetry--core--calendar-#{name}-value"] }

          assert_equal ["Stay dates", "Jun 24, 2026 – Jul 8, 2026"],
                       [html.at_css('[data-slot="popover-trigger"]')["aria-label"],
                        html.at_css('[data-slot="popover-trigger"]').text.strip]
          assert_equal ["June 2026", "July 2026"], html.css('[data-slot="calendar-caption"]').map(&:text)
          assert_equal(%w[range true 2026-06-24 2026-07-08 2026-06-15],
                       %w[mode paged-navigation range-start range-end today].map { |name| value.call(name) })
          assert_equal(%w[stay[start] stay[end]], html.css('input[type="hidden"]').map { |input| input["name"] })
          assert_equal "Pick a date range",
                       html.at_css('[data-slot="date-picker"]')["data-poetry--core--date-picker-placeholder-value"]
          assert_empty SCROLLS - html.at_css('[data-slot="popover-content"]')["class"].split
        end

        # -- unavailable days --------------------------------------------------------------------

        def test_the_unavailable_days_and_contiguous_reach_the_calendar_each_alone
          calendar = lambda do |**given|
            render_inline(Component.new(name: "stay", month: "2026-06-01", today: "2026-06-15", **given))
              .at_css('[data-slot="calendar"]')
          end
          marked = ->(root) { root.css("[data-unavailable]").map { |day| day["data-date"][5..] } }
          contiguous = "data-poetry--core--calendar-contiguous-value"

          assert_empty marked.call(calendar.call)
          assert_nil calendar.call["data-poetry--core--calendar-unavailable-value"]
          assert_nil calendar.call[contiguous]
          assert_equal %w[06-18 06-23 06-24],
                       marked.call(calendar.call(unavailable: ["2026-06-18",
                                                               Date.new(2026, 6, 23)..Date.new(2026, 6, 24)]))
          assert_equal 12, marked.call(calendar.call(mode: :range, unavailable: %i[saturday sunday])).size
          assert_nil calendar.call(mode: :range, unavailable: %i[sunday])[contiguous]
          assert_equal "false", calendar.call(mode: :range, unavailable: %i[sunday], contiguous: false)[contiguous]
          assert_equal "false", calendar.call(mode: :range, contiguous: false)[contiguous]
          assert_raises(ArgumentError) { calendar.call(unavailable: [:someday]) }
        end

        def test_a_picker_given_no_unavailable_days_is_the_picker_it_always_was
          given = { name: "due_on", key: "due", month: "2026-06-01", today: "2026-06-15", value: "2026-06-12" }

          assert_equal render_inline(Component.new(**given)).to_html,
                       render_inline(Component.new(**given, unavailable: [], contiguous: true)).to_html
        end

        # -- what names it, in a field ----------------------------------------------------------------

        # A picker given no label's id, nil or a blank is the picker it
        # always was, in both variants: nothing is labelled by an id and the
        # date the trigger shows has none.
        def test_a_picker_given_nothing_to_be_named_by_is_the_picker_it_always_was
          given = { name: "due_on", key: "due", month: "2026-06-01", today: "2026-06-15", value: "2026-06-12" }
          typed = { **given, variant: :input }
          plain = render_inline(Component.new(**given))

          assert_equal plain.to_html, render_inline(Component.new(**given, labelled_by: nil)).to_html
          assert_equal plain.to_html, render_inline(Component.new(**given, labelled_by: " ")).to_html
          assert_equal render_inline(Component.new(**typed)).to_html,
                       render_inline(Component.new(**typed, labelled_by: "")).to_html
          assert_empty plain.css("[aria-labelledby]")
          assert_nil plain.at_css('[data-poetry--core--date-picker-target="label"]')["id"]
          assert_empty render_inline(Component.new(**typed)).css("[aria-labelledby]")
        end

        # The trigger is named by the label and then by the date it shows,
        # which gets an id for it: read together, "Due on June 12, 2026".
        # The panel's grid and the root are left as they were.
        def test_the_ids_given_name_the_trigger_together_with_the_date_it_shows
          html = render_inline(Component.new(name: "due_on", id: "due", value: "2026-06-12", labelled_by: "due-label"))
          shown = html.at_css('[data-poetry--core--date-picker-target="label"]')

          assert_equal(%w[popover-trigger], html.css("[aria-labelledby]").map { |part| part["data-slot"] })
          assert_equal "due-label due-value", html.at_css('[data-slot="popover-trigger"]')["aria-labelledby"]
          assert_equal ["due-value", "June 12, 2026"], [shown["id"], shown.text]
          assert_nil html.at_css('[data-slot="date-picker"]')["labelled_by"], "labelled_by: is no HTML attribute"
          range = render_inline(Component.new(name: "stay", id: "stay", mode: :range, labelled_by: "a b",
                                              value: %w[2026-06-09 2026-06-18]))

          assert_equal "a b stay-value", range.at_css('[data-slot="popover-trigger"]')["aria-labelledby"]
          assert_equal "Jun 9, 2026 – Jun 18, 2026", range.at_css("#stay-value").text
        end

        # In the typed variant the label names the field a person types in,
        # which has its value to say; the calendar button keeps its own name.
        def test_the_typed_variants_ids_name_the_typed_field_and_not_the_calendar_button
          html = render_inline(Component.new(name: "due_on", id: "due", variant: :input, value: "2026-06-12",
                                             labelled_by: "due-label"))

          assert_equal(%w[input-group-control], html.css("[aria-labelledby]").map { |part| part["data-slot"] })
          assert_equal "due-label", html.at_css('input[type="text"]')["aria-labelledby"]
          assert_equal ["Choose date", nil],
                       html.at_css('[data-slot="popover-trigger"]').to_h.values_at("aria-label", "aria-labelledby")
          assert_empty html.css("#due-value")
        end

        # The id of the date shown comes from the picker's own: the same on
        # every render of a keyed picker, and the one the trigger names
        # itself by when the picker has no key.
        def test_the_date_showns_id_is_stable_with_a_key_and_the_triggers_own_without_one
          keyed = Array.new(2) { trigger(name: "d", key: "due", labelled_by: "l") }
          unkeyed = render_inline(Component.new(name: "d", labelled_by: "l"))
          shown = unkeyed.at_css('[data-poetry--core--date-picker-target="label"]')["id"]

          assert_equal keyed[0]["aria-labelledby"], keyed[1]["aria-labelledby"]
          assert_match(/\Al poetry-date-picker-.+-value\z/, keyed[0]["aria-labelledby"])
          assert_equal "l #{shown}", unkeyed.at_css('[data-slot="popover-trigger"]')["aria-labelledby"]
          assert_match(/\Apoetry-date-picker-.+-value\z/, shown)
        end

        # -- what describes it ---------------------------------------------------------------------

        # A picker given no ids, nil or a blank is the picker it always was,
        # in both variants, with no description anywhere.
        def test_a_picker_given_nothing_to_be_described_by_is_the_picker_it_always_was
          given = { name: "due_on", key: "due", month: "2026-06-01", today: "2026-06-15", value: "2026-06-12" }
          typed = { **given, variant: :input }
          plain = render_inline(Component.new(**given))

          assert_equal plain.to_html, render_inline(Component.new(**given, described_by: nil)).to_html
          assert_equal plain.to_html, render_inline(Component.new(**given, described_by: "")).to_html
          assert_equal render_inline(Component.new(**typed)).to_html,
                       render_inline(Component.new(**typed, described_by: " ")).to_html
          assert_empty plain.css("[aria-describedby]")
          assert_empty render_inline(Component.new(**typed)).css("[aria-describedby]")
        end

        # The trigger is what a screen reader lands on, and the grid once
        # the panel is open: the ids describe both, and never the root,
        # which has no role.
        def test_the_ids_given_describe_the_trigger_and_the_calendars_grid_and_never_the_root
          html = render_inline(Component.new(name: "due_on", described_by: "due-error due-hint"))

          assert_equal(%w[popover-trigger calendar-grid],
                       html.css('[aria-describedby="due-error due-hint"]').map { |part| part["data-slot"] })
          assert_equal 2, html.css("[aria-describedby]").size
          assert_nil html.at_css('[data-slot="date-picker"]')["described_by"], "described_by: is no HTML attribute"
        end

        # In the typed variant the field a person types in is described, and
        # the calendar button beside it keeps its name alone.
        def test_the_typed_variants_ids_describe_the_typed_field_and_the_grid_and_not_the_calendar_button
          html = render_inline(Component.new(name: "due_on", variant: :input, described_by: "due-error"))

          assert_equal(%w[input-group-control calendar-grid],
                       html.css('[aria-describedby="due-error"]').map { |part| part["data-slot"] })
          assert_equal 2, html.css("[aria-describedby]").size
          assert_nil html.at_css('[data-slot="popover-trigger"]')["aria-describedby"]
        end

        # A range picker over two months: each grid keeps the range's own
        # description first, and the trigger is described by the ids alone.
        def test_a_range_pickers_grids_keep_the_ranges_description_before_the_ids_given
          html = render_inline(Component.new(name: "stay", mode: :range, number_of_months: 2, month: "2026-06-01",
                                             value: %w[2026-06-24 2026-07-08], described_by: "stay-error"))
          selection = html.at_css('[data-slot="calendar-selection"]')["id"]

          assert_equal(["stay-error", "#{selection} stay-error", "#{selection} stay-error"],
                       html.css("[aria-describedby]").map { |part| part["aria-describedby"] })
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
