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
  end
end
