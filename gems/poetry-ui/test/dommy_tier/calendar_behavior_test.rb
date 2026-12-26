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

    # Several months on the real markup. A day both months show is a button
    # in each, so every read here says which one it means: the day in its
    # own month (not data-outside), and which month's grid holds a button.
    SEVERAL_MONTHS_READERS = <<~JS
      const grids = () => [...document.querySelectorAll('[role="grid"]')];
      const own = (iso) => document.querySelector('[data-slot="calendar-day"][data-date="' + iso + '"]:not([data-outside])');
      const copies = (iso) => [...document.querySelectorAll('[data-slot="calendar-day"][data-date="' + iso + '"]')];
      const monthOf = (button) => grids().indexOf(button.closest('[role="grid"]'));
      const stops = () => [...document.querySelectorAll('[data-slot="calendar-day"][tabindex="0"]')]
        .map((day) => [day.dataset.date, monthOf(day), day.hasAttribute("data-outside")]);
      const captions = () => [...document.querySelectorAll('[data-slot="calendar-caption"]')].map((caption) => caption.textContent);
    JS

    def render_two_months(**)
      render_in_dommy(Poetry::Ui::Calendar::Component.new(
                        month: "2026-06-01", today: "2026-06-15", number_of_months: 2, **
                      ))
    end

    def test_two_months_take_a_pick_in_the_second_and_mark_the_day_wherever_it_shows
      harness = render_two_months(name: "due_on")

      harness.execute(<<~JS)
        #{SEVERAL_MONTHS_READERS}
        own("2026-07-01").dispatchEvent(new MouseEvent("click", { bubbles: true }));
      JS
      harness.pump(rounds: 5)

      assert_no_js_errors harness
      read = harness.evaluate(<<~JS)
        (() => {
          #{SEVERAL_MONTHS_READERS}
          return [
            document.querySelector('input[name="due_on"]').value,
            copies("2026-07-01").map((day) => [monthOf(day), day.hasAttribute("data-selected"),
                                               day.closest('[role="gridcell"]').getAttribute("aria-selected")]),
            document.querySelectorAll("[data-selected]").length,
            stops()
          ];
        })()
      JS

      assert_equal ["2026-07-01", [[0, true, "true"], [1, true, "true"]], 2, [["2026-07-01", 1, false]]], read
    end

    def test_an_arrow_key_crosses_from_one_month_to_the_next_with_no_turn
      harness = render_two_months

      harness.execute(<<~JS)
        #{SEVERAL_MONTHS_READERS}
        own("2026-06-30").focus();
        document.activeElement.dispatchEvent(new KeyboardEvent("keydown", { key: "ArrowRight", bubbles: true, cancelable: true }));
      JS
      harness.pump(rounds: 5)

      assert_no_js_errors harness
      across = harness.evaluate(<<~JS)
        (() => {
          #{SEVERAL_MONTHS_READERS}
          const day = document.activeElement;
          return [day.dataset.date, monthOf(day), day.hasAttribute("data-outside"), stops(), captions()];
        })()
      JS

      assert_equal ["2026-07-01", 1, false, [["2026-07-01", 1, false]], ["June 2026", "July 2026"]], across,
                   "July 1 also fills June's last week: focus and the tab stop go to July's own button"

      harness.execute(<<~JS)
        #{SEVERAL_MONTHS_READERS}
        own("2026-07-31").focus();
        document.activeElement.dispatchEvent(new KeyboardEvent("keydown", { key: "ArrowRight", bubbles: true, cancelable: true }));
      JS
      harness.pump(rounds: 5)

      assert_no_js_errors harness
      past = harness.evaluate(<<~JS)
        (() => {
          #{SEVERAL_MONTHS_READERS}
          const day = document.activeElement;
          return [day.dataset.date, monthOf(day), captions(), grids().map((grid) => grid.getAttribute("aria-label"))];
        })()
      JS

      assert_equal ["2026-08-01", 1, ["July 2026", "August 2026"], ["July 2026", "August 2026"]], past,
                   "a key past the last month turns one month, and the new month arrives last"
    end

    def test_the_arrows_turn_two_months_by_one_or_by_both_and_stop_at_the_last_months_edge
      harness = render_two_months(max: "2026-08-10")
      paged = render_two_months(paged_navigation: true, max: "2026-09-10")
      turn = lambda do |page|
        page.execute(<<~JS)
          document.querySelector('[data-slot="calendar-nav"] button[aria-label="Next month"]')
            .dispatchEvent(new MouseEvent("click", { bubbles: true }));
        JS
        page.pump(rounds: 5)
        page.evaluate(<<~JS)
          (() => {
            #{SEVERAL_MONTHS_READERS}
            const arrows = [...document.querySelectorAll('[data-slot="calendar-nav"] button')];
            return [captions(), arrows.map((arrow) => arrow.getAttribute("aria-disabled")),
                    grids().map((grid) => grid.querySelector('[data-slot="calendar-day"]').dataset.date)];
          })()
        JS
      end

      assert_equal [["July 2026", "August 2026"], [nil, "true"], %w[2026-06-28 2026-07-26]], turn.call(harness)
      assert_equal [["July 2026", "August 2026"], [nil, "true"], %w[2026-06-28 2026-07-26]], turn.call(harness),
                   "max falls in August, the last month shown: the turn is refused"
      assert_equal [["August 2026", "September 2026"], [nil, "true"], %w[2026-07-26 2026-08-30]], turn.call(paged)
      assert_no_js_errors harness
      assert_no_js_errors paged
    end

    # Unavailable days on the real markup: the weekends, one day and a run
    # of days, as the server stamps them and as the controller keeps them.
    UNAVAILABLE = [:saturday, :sunday, Date.new(2026, 6, 18), Date.new(2026, 6, 23)..Date.new(2026, 6, 25)].freeze

    UNAVAILABLE_READERS = <<~JS
      const day = (iso) => document.querySelector('[data-slot="calendar-day"][data-date="' + iso + '"]');
      const said = (iso) => [day(iso).hasAttribute("data-unavailable"), day(iso).getAttribute("aria-disabled"), day(iso).disabled];
      const marked = () => [...document.querySelectorAll('[data-slot="calendar-day"][data-unavailable]')].map((d) => d.dataset.date);
      const click = (iso) => day(iso).dispatchEvent(new MouseEvent("click", { bubbles: true }));
      const key = (name) => document.activeElement
        .dispatchEvent(new KeyboardEvent("keydown", { key: name, bubbles: true, cancelable: true }));
    JS

    def render_unavailable(**)
      render_in_dommy(Poetry::Ui::Calendar::Component.new(
                        month: "2026-06-01", today: "2026-06-15", unavailable: UNAVAILABLE, **
                      ))
    end

    def test_a_pick_on_an_unavailable_day_is_refused_and_the_keys_still_land_on_it
      harness = render_unavailable(selected: "2026-06-17", name: "due_on")

      harness.execute(<<~JS)
        #{UNAVAILABLE_READERS}
        window.calendarChanges = [];
        document.querySelector('[data-slot="calendar"]')
          .addEventListener("poetry:calendar:change", (event) => window.calendarChanges.push(event.detail.value));
        click("2026-06-18"); click("2026-06-20"); click("2026-06-24");
        day("2026-06-17").focus();
        key("ArrowRight");
      JS
      harness.pump(rounds: 5)

      assert_no_js_errors harness
      refused = harness.evaluate(<<~JS)
        (() => {
          #{UNAVAILABLE_READERS}
          return [document.querySelector('input[name="due_on"]').value, window.calendarChanges,
                  document.activeElement.dataset.date, said("2026-06-18"), day("2026-06-18").getAttribute("tabindex"),
                  [...document.querySelectorAll("[data-selected]")].map((d) => d.dataset.date)];
        })()
      JS

      assert_equal ["2026-06-17", [], "2026-06-18", [true, "true", false], "0", ["2026-06-17"]], refused

      harness.execute("#{UNAVAILABLE_READERS} click('2026-06-19');")
      harness.pump(rounds: 5)

      assert_equal ["2026-06-19", ["2026-06-19"]],
                   harness.evaluate('[document.querySelector(\'input[name="due_on"]\').value, window.calendarChanges]'),
                   "the day beside it takes the pick"
    end

    def test_a_month_turn_stamps_the_new_months_unavailable_days
      harness = render_unavailable

      before = harness.evaluate("(() => { #{UNAVAILABLE_READERS} return marked().length; })()")
      harness.execute(<<~JS)
        document.querySelector('[data-slot="calendar-nav"] button[aria-label="Next month"]')
          .dispatchEvent(new MouseEvent("click", { bubbles: true }));
      JS
      harness.pump(rounds: 5)

      assert_no_js_errors harness
      july = harness.evaluate(<<~JS)
        (() => {
          #{UNAVAILABLE_READERS}
          return [marked(), said("2026-07-04"), said("2026-07-06"),
                  document.querySelectorAll('[data-slot="calendar-day"][aria-disabled]').length,
                  document.querySelectorAll('[data-slot="calendar-day"]:disabled').length];
        })()
      JS

      assert_equal 16, before, "June as the server stamped it"
      assert_equal [%w[2026-06-28 2026-07-04 2026-07-05 2026-07-11 2026-07-12 2026-07-18 2026-07-19 2026-07-25
                       2026-07-26 2026-08-01 2026-08-02 2026-08-08],
                    [true, "true", false], [false, nil, false], 12, 0], july
    end

    def test_a_range_restarts_at_a_pick_across_an_unavailable_day_unless_it_may_run_across
      picks = lambda do |harness, *days|
        days.each do |iso|
          harness.execute("#{UNAVAILABLE_READERS} click(#{iso.to_json});")
          harness.pump(rounds: 3)
        end
        harness.evaluate(<<~JS)
          (() => {
            #{UNAVAILABLE_READERS}
            const marks = ["2026-06-13", "2026-06-14"].map((iso) =>
              [day(iso).hasAttribute("data-range-middle"), day(iso).hasAttribute("data-unavailable"),
               day(iso).closest('[role="gridcell"]').getAttribute("aria-selected")]);
            return [document.querySelector('input[name="stay[start]"]').value,
                    document.querySelector('input[name="stay[end]"]').value, marks];
          })()
        JS
      end
      contiguous = render_unavailable(mode: :range, name: "stay")
      across = render_unavailable(mode: :range, name: "stay", contiguous: false)

      assert_equal ["2026-06-15", "", [[false, true, "false"], [false, true, "false"]]],
                   picks.call(contiguous, "2026-06-12", "2026-06-15"),
                   "Friday then Monday: the weekend lies between, so Monday starts a new range"
      assert_equal ["2026-06-15", "2026-06-17", [[false, true, "false"], [false, true, "false"]]],
                   picks.call(contiguous, "2026-06-17")
      assert_equal ["2026-06-12", "2026-06-15", [[true, true, "true"], [true, true, "true"]]],
                   picks.call(across, "2026-06-12", "2026-06-15"),
                   "contiguous: false lets the range run across, and the weekend keeps the range's marks"
      assert_no_js_errors contiguous
      assert_no_js_errors across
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

    # A field's error and hint describe each month's grid, after the
    # range's own description. The controller renames a grid on every turn
    # and rewrites the range's words on every pick: both leave the ids alone.
    def test_a_grid_keeps_the_ids_that_describe_it_through_a_turn_and_a_pick
      harness = render_in_dommy(Poetry::Ui::Calendar::Component.new(
                                  month: "2026-06-01", today: "2026-06-15", mode: :range, number_of_months: 2,
                                  id: "stay", described_by: "stay-error stay-hint"
                                ))
      described = <<~JS
        [...document.querySelectorAll('[role="grid"]')].map((grid) => [
          grid.getAttribute("aria-label"), grid.getAttribute("aria-describedby")
        ])
      JS
      ids = "stay-selection stay-error stay-hint"

      assert_equal [["June 2026", ids], ["July 2026", ids]], harness.evaluate(described)

      harness.execute(<<~JS)
        document.querySelector('[aria-label="Next month"]').dispatchEvent(new MouseEvent("click", { bubbles: true }));
      JS
      harness.pump(rounds: 5)
      %w[2026-07-07 2026-07-10].each do |iso|
        harness.execute(<<~JS)
          document.querySelector('[data-slot="calendar-day"][data-date="#{iso}"]:not([data-outside])')
            .dispatchEvent(new MouseEvent("click", { bubbles: true }));
        JS
        harness.pump(rounds: 3)
      end

      assert_no_js_errors harness
      assert_equal [["July 2026", ids], ["August 2026", ids]], harness.evaluate(described)
      assert_equal "Selected range: Tuesday, July 7, 2026 to Friday, July 10, 2026",
                   harness.evaluate('document.getElementById("stay-selection").textContent')
    end

    # A field's label names each month's grid together with the month the
    # grid shows: the grid is labelled by the label and by itself, and its
    # month is its aria-label. A turn writes the new month there, so the
    # name follows it, and leaves the ids alone.
    def test_a_named_grids_month_follows_a_turn_and_its_ids_stay
      harness = render_in_dommy(Poetry::Ui::Calendar::Component.new(
                                  month: "2026-06-01", today: "2026-06-15", number_of_months: 2,
                                  id: "stay", labelled_by: "stay-label"
                                ))
      named = <<~JS
        [...document.querySelectorAll('[role="grid"]')].map((grid) => [
          grid.id, grid.getAttribute("aria-labelledby"), grid.getAttribute("aria-label")
        ])
      JS

      assert_equal [["stay-grid-1", "stay-label stay-grid-1", "June 2026"],
                    ["stay-grid-2", "stay-label stay-grid-2", "July 2026"]], harness.evaluate(named)

      harness.execute(<<~JS)
        document.querySelector('[aria-label="Next month"]').dispatchEvent(new MouseEvent("click", { bubbles: true }));
      JS
      harness.pump(rounds: 5)

      assert_no_js_errors harness
      assert_equal [["stay-grid-1", "stay-label stay-grid-1", "July 2026"],
                    ["stay-grid-2", "stay-label stay-grid-2", "August 2026"]], harness.evaluate(named)
    end
  end
end
