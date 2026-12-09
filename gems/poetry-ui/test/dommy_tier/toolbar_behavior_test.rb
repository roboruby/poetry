# frozen_string_literal: true

require_relative "dommy_helper"

module DommyTier
  # The REAL Toolbar markup with a toggle group in its strip, driven by the
  # REAL roving focus on the toolbar's root and the toggle group's value
  # machine on the group's: one Tab stop across every control, the arrows
  # walking into, through and out of the group along the toolbar's axis
  # without pressing, and a press that sets the value without making a
  # second stop.
  class ToolbarBehaviorTest < TestCase
    def render_toolbar(**)
      render_in_dommy(Poetry::Ui::Toolbar::Component.new(label: "Formatting", **)) do |bar|
        bar.with_button(id: "undo") { "Undo" }
        bar.with_separator
        bar.with_toggle_group(label: "Alignment", value: "center") do |group|
          group.with_item(value: "left") { "Left" }
          group.with_item(value: "center") { "Center" }
          group.with_item(value: "right", disabled: true) { "Right" }
        end
        bar.with_separator
        bar.with_button(id: "redo") { "Redo" }
      end
    end

    # [control, tabindex] for every control in the strip, in order.
    def stops(harness)
      harness.evaluate(<<~JS)
        (() => Array.from(document.querySelectorAll("[data-poetry-collection-item]"))
          .map((item) => [item.id || item.dataset.value, item.getAttribute("tabindex")]))()
      JS
    end

    def checked(harness)
      harness.evaluate(<<~JS)
        (() => Array.from(document.querySelectorAll('[data-slot="toggle-group-item"]'))
          .map((item) => item.getAttribute("aria-checked")))()
      JS
    end

    # Presses a key on the focused control; answers what has focus after.
    def press(harness, key)
      harness.execute(<<~JS)
        document.activeElement.dispatchEvent(new KeyboardEvent("keydown",
          { key: "#{key}", bubbles: true, cancelable: true }));
      JS
      harness.pump(rounds: 10)
      harness.evaluate("document.activeElement.id || document.activeElement.dataset.value")
    end

    def focus_undo(harness)
      harness.execute('document.getElementById("undo").focus();')
      harness.pump(rounds: 5)
    end

    def test_the_strip_and_its_toggle_group_are_one_tab_stop
      harness = render_toolbar

      assert_no_js_errors harness
      # The disabled item is no stop at all: roving leaves it unstamped.
      assert_equal [%w[undo 0], %w[left -1], %w[center -1], ["right", nil], %w[redo -1]], stops(harness)
    end

    def test_the_arrows_walk_into_through_and_out_of_the_group_without_pressing
      harness = render_toolbar
      focus_undo(harness)

      walked = Array.new(3) { press(harness, "ArrowRight") }

      assert_no_js_errors harness
      assert_equal %w[left center redo], walked
      assert_equal %w[false true false], checked(harness)
      assert_equal %w[undo left], [press(harness, "Home"), press(harness, "ArrowRight")]
    end

    def test_a_press_in_the_group_sets_its_value_and_keeps_the_one_stop
      harness = render_toolbar
      harness.execute(<<~JS)
        document.querySelector('[data-value="left"]').dispatchEvent(new MouseEvent("click", { bubbles: true }));
      JS
      harness.pump(rounds: 10)

      assert_no_js_errors harness
      assert_equal %w[true false false], checked(harness)
      assert_equal [%w[undo 0], %w[left -1], %w[center -1], ["right", nil], %w[redo -1]], stops(harness)
    end

    def test_a_vertical_strip_walks_its_group_with_the_vertical_arrows
      harness = render_toolbar(orientation: :vertical)
      focus_undo(harness)

      assert_equal "undo", press(harness, "ArrowRight"), "the cross-axis arrows fall through"
      assert_equal %w[left center], Array.new(2) { press(harness, "ArrowDown") }
      assert_equal "vertical",
                   harness.evaluate('document.querySelector("[data-slot=toggle-group]").dataset.orientation')
    end
  end
end
