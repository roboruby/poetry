# frozen_string_literal: true

require_relative "dommy_helper"

module DommyTier
  # End-to-end month grid: the REAL Calendar markup driven by the REAL
  # poetry--core--calendar controller. The defining moves: a day click
  # selects it (hidden input + the vocabulary), and month nav regenerates
  # the 42 cells in place (labels + caption) - the own-the-engine grid,
  # exercised on the real DOM.
  class CalendarBehaviorTest < TestCase
    def render_calendar
      render_in_dommy(Poetry::Ui::Calendar::Component.new(
                        month: "2026-06-01", selected: "2026-06-12", today: "2026-06-15", name: "due_on"
                      ))
    end

    def day(harness, iso)
      harness.evaluate(<<~JS)
        (() => {
          const btn = document.querySelector('[data-slot="calendar-day"][data-date="#{iso}"]');
          if (!btn) return null;
          // aria-selected rides the role=gridcell parent (the ARIA grid contract).
          return [btn.hasAttribute("data-selected"), btn.closest('[role="gridcell"]').getAttribute("aria-selected")];
        })()
      JS
    end

    def test_clicking_a_day_selects_it_and_writes_the_form_value
      harness = render_calendar

      assert_no_js_errors harness
      assert_equal [true, "true"], day(harness, "2026-06-12"), "server-rendered selection"

      harness.execute(<<~JS)
        document.querySelector('[data-slot="calendar-day"][data-date="2026-06-20"]')
          .dispatchEvent(new MouseEvent("click", { bubbles: true }));
      JS
      harness.pump(rounds: 5)

      assert_equal [true, "true"], day(harness, "2026-06-20")
      assert_equal [false, "false"], day(harness, "2026-06-12"), "one selection at a time"
      input = harness.evaluate('document.querySelector(\'input[name="due_on"]\').value')

      assert_equal "2026-06-20", input, "the hidden form value updates"
    end

    def test_range_mode_completes_a_span_across_two_clicks
      harness = render_in_dommy(Poetry::Ui::Calendar::Component.new(
                                  month: "2026-06-01", today: "2026-06-15", name: "stay", mode: :range
                                ))

      %w[2026-06-09 2026-06-13].each do |iso|
        harness.execute(<<~JS)
          document.querySelector('[data-slot="calendar-day"][data-date="#{iso}"]')
            .dispatchEvent(new MouseEvent("click", { bubbles: true }));
        JS
        harness.pump(rounds: 3)
      end

      assert_no_js_errors harness
      vocabulary = harness.evaluate(<<~JS)
        (() => {
          const attr = (iso, name) => document
            .querySelector('[data-slot="calendar-day"][data-date="' + iso + '"]').hasAttribute(name);
          return [attr("2026-06-09", "data-range-start"), attr("2026-06-11", "data-range-middle"),
                  attr("2026-06-13", "data-range-end")];
        })()
      JS

      assert_equal [true, true, true], vocabulary
      inputs = harness.evaluate(
        '[document.querySelector(\'input[name="stay[start]"]\').value, ' \
        'document.querySelector(\'input[name="stay[end]"]\').value]'
      )

      assert_equal %w[2026-06-09 2026-06-13], inputs, "the two nested form values"
      described = harness.evaluate(<<~JS)
        (() => {
          const id = document.querySelector('[role="grid"]').getAttribute("aria-describedby");
          return document.getElementById(id).textContent;
        })()
      JS

      assert_equal "Selected range: Tuesday, June 9, 2026 to Saturday, June 13, 2026", described,
                   "the grid's description follows the range"
    end

    def test_next_month_regenerates_the_grid_in_place
      harness = render_calendar

      harness.execute(<<~JS)
        document.querySelector('[data-slot="calendar-nav"] button:last-of-type')
          .dispatchEvent(new MouseEvent("click", { bubbles: true }));
      JS
      harness.pump(rounds: 5)

      assert_no_js_errors harness
      caption = harness.evaluate('document.querySelector(\'[data-slot="calendar-caption"]\').textContent')

      assert_equal "July 2026", caption
      # July 4 2026 is now an in-month day.
      july = harness.evaluate(<<~JS)
        (() => {
          const btn = document.querySelector('[data-slot="calendar-day"][data-date="2026-07-04"]');
          return btn ? btn.hasAttribute("data-outside") : "missing";
        })()
      JS

      refute july, "July 4 is in-month after navigating forward"
    end

    # What assistive technology reads after a month change, on the real
    # markup and in an engine with no Intl: the days a turn re-dates are
    # renamed with their weekday, the grid takes the new month's name, the
    # arrow that can reach nothing more turns aria-disabled, and the fitted
    # grid shows only the weeks the month needs with its neighbours disabled.
    def test_a_month_change_renames_the_days_and_the_grid_and_keeps_the_arrows_honest
      harness = render_in_dommy(Poetry::Ui::Calendar::Component.new(
                                  month: "2026-06-01", today: "2026-06-15", max: "2026-07-20",
                                  fixed_weeks: false, outside_days: :disabled
                                ))

      harness.execute(<<~JS)
        document.querySelector('[data-slot="calendar-nav"] button:last-of-type')
          .dispatchEvent(new MouseEvent("click", { bubbles: true }));
      JS
      harness.pump(rounds: 5)

      assert_no_js_errors harness
      read = harness.evaluate(<<~JS)
        (() => {
          const day = (iso) => document.querySelector('[data-slot="calendar-day"][data-date="' + iso + '"]');
          const arrows = document.querySelectorAll('[data-slot="calendar-nav"] button');
          const rows = [...document.querySelectorAll('[data-slot="calendar-week"]')];
          return [
            day("2026-07-16").getAttribute("aria-label"),
            document.querySelector('[role="grid"]').getAttribute("aria-label"),
            arrows[0].getAttribute("aria-disabled"), arrows[1].getAttribute("aria-disabled"),
            rows.filter((row) => !row.hidden).length,
            day("2026-06-30").disabled, day("2026-08-01").getAttribute("aria-disabled"), day("2026-07-25").disabled
          ];
        })()
      JS

      assert_equal ["Thursday, July 16, 2026", "July 2026", nil, "true", 5, true, "true", true], read
    end
  end
end
