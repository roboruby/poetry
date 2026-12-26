# frozen_string_literal: true

require_relative "dommy_helper"

module DommyTier
  # The REAL Date Picker markup driven by the REAL date-picker, popover and
  # calendar controllers: the keys that open the panel. Alt with ArrowDown
  # opens the calendar from the button that opens it, in both variants,
  # and nothing else pressed on that button does. A real key press with
  # the modifier held belongs to the browser pass.
  class DatePickerBehaviorTest < TestCase
    def render_picker(**)
      render_in_dommy(Poetry::Ui::DatePicker::Component.new(
                        name: "due_on", label: "Due date", value: "2026-06-12", month: "2026-06-01",
                        today: "2026-06-15", **
                      ))
    end

    # Presses a key on the button that opens the panel and says whether
    # the picker took it (prevented the browser's own handling).
    def press(harness, key, **modifiers)
      taken = harness.evaluate(<<~JS)
        !document.querySelector('[data-slot="popover-trigger"]').dispatchEvent(
          new KeyboardEvent("keydown", { key: #{key.to_json}, bubbles: true, cancelable: true,
                                         ...#{modifiers.to_json} })
        )
      JS
      harness.pump(rounds: 10)
      taken
    end

    def panel(harness)
      harness.evaluate(<<~JS)
        (() => {
          const trigger = document.querySelector('[data-slot="popover-trigger"]');
          const content = document.querySelector('[data-slot="popover-content"]');
          return [trigger.getAttribute("aria-expanded"), content.hasAttribute("data-open"), content.hidden];
        })()
      JS
    end

    def test_alt_with_arrow_down_opens_the_calendar_from_the_trigger
      harness = render_picker

      assert_no_js_errors harness
      assert_equal ["false", false, true], panel(harness), "server-rendered closed"
      assert press(harness, "ArrowDown", altKey: true), "the picker takes the key"

      assert_no_js_errors harness
      assert_equal ["true", true, false], panel(harness)
    end

    def test_a_bare_arrow_another_chord_and_alt_with_another_key_open_nothing
      harness = render_picker
      taken = [press(harness, "ArrowDown"), press(harness, "ArrowDown", ctrlKey: true),
               press(harness, "ArrowDown", metaKey: true), press(harness, "ArrowUp", altKey: true)]

      assert_no_js_errors harness
      assert_equal [false, false, false, false], taken, "each is left to the page"
      assert_equal ["false", false, true], panel(harness)
    end

    def test_the_typed_variants_calendar_button_opens_on_it_too
      harness = render_picker(variant: :input)

      assert_no_js_errors harness
      assert press(harness, "ArrowDown", altKey: true)

      assert_no_js_errors harness
      assert_equal ["true", true, false], panel(harness)
    end

    # A field's label names the trigger together with the date it shows.
    # A pick writes the new date into the element the trigger is named by,
    # so the name follows the pick, and its id stays.
    def test_a_named_triggers_date_follows_a_pick_and_its_ids_stay
      harness = render_picker(id: "due", labelled_by: "due-label")
      named = <<~JS
        (() => {
          const trigger = document.querySelector('[data-slot="popover-trigger"]');
          const ids = trigger.getAttribute("aria-labelledby").split(" ");
          return [ids, document.getElementById(ids[1]).textContent];
        })()
      JS

      assert_equal [%w[due-label due-value], "June 12, 2026"], harness.evaluate(named)

      harness.execute(<<~JS)
        document.querySelector('[data-slot="calendar-day"][data-date="2026-06-20"]')
          .dispatchEvent(new MouseEvent("click", { bubbles: true }));
      JS
      harness.pump(rounds: 10)

      assert_no_js_errors harness
      ids, shown = harness.evaluate(named)

      # This engine has no Intl, so the date is written in digits here.
      assert_equal %w[due-label due-value], ids
      assert_match(/\b20\b.*2026/, shown)
      refute_includes shown, "12"
    end
  end
end
