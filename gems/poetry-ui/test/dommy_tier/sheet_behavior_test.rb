# frozen_string_literal: true

require_relative "dommy_helper"

module DommyTier
  # The Sheet rides poetry--core--sheet (the dialog machinery + the
  # presence-hold close) - this proves the
  # inherited machinery drives the re-skinned markup end to end: the UA
  # keeps the closed <dialog> display:none, the real trigger Button opens
  # it through the controller, and the built-in close button closes it.
  class SheetBehaviorTest < TestCase
    def test_open_and_close_run_through_the_real_dialog_controller
      component = Poetry::Ui::Sheet::Component.new(side: :right)
      component.with_trigger { "Filter results" }
      component.with_title { "Filters" }

      harness = render_in_dommy(component, css: false)

      assert_no_js_errors harness
      assert_equal "none",
                   harness.evaluate(%(getComputedStyle(document.querySelector("dialog")).display)),
                   "closed sheet <dialog> must compute display:none (UA stylesheet)"

      harness.execute(<<~JS)
        document.querySelector('[data-action*="#open"]')
          .dispatchEvent(new MouseEvent("click", { bubbles: true }));
      JS
      harness.pump

      assert_no_js_errors harness
      assert harness.evaluate(%(document.querySelector("dialog").hasAttribute("data-open"))),
             "the shared controller should stamp data-open"
      refute_equal "none",
                   harness.evaluate(%(getComputedStyle(document.querySelector("dialog")).display)),
                   "after open() the sheet must no longer compute display:none"

      harness.execute(<<~JS)
        document.querySelector('[data-slot="sheet-close"]')
          .dispatchEvent(new MouseEvent("click", { bubbles: true }));
      JS
      harness.pump

      assert_no_js_errors harness
      assert harness.evaluate(%(document.querySelector("dialog").hasAttribute("data-closed"))),
             "closing must flip the pair back to data-closed"
      assert_equal "none",
                   harness.evaluate(%(getComputedStyle(document.querySelector("dialog")).display)),
                   "the built-in close button must close through the shared controller"
    end

    # A browser works out a dialog's style as it shows it, so the starting
    # style has to be on the dialog by then: put on after, a sheet styled
    # through that hook is drawn at rest and only dips toward it. This tier
    # draws nothing; it holds the order, on the real markup. The entry
    # itself is held in a browser by the sheets' proof (rake test:testers).
    def test_the_dialog_wears_its_starting_style_when_it_is_shown_and_sheds_it_after
      component = Poetry::Ui::Sheet::Component.new(side: :right)
      component.with_trigger { "Filter results" }
      component.with_title { "Filters" }
      harness = render_in_dommy(component, css: false)
      harness.execute(<<~JS)
        window.__dialog = document.querySelector("dialog");
        const show = window.__dialog.showModal;
        window.__wornWhenShown = null;
        window.__dialog.showModal = function () {
          window.__wornWhenShown = this.hasAttribute("data-starting-style");
          return show.call(this);
        };
        document.querySelector('[data-action*="#open"]')
          .dispatchEvent(new MouseEvent("click", { bubbles: true }));
      JS
      harness.pump

      assert_no_js_errors harness
      assert harness.evaluate("window.__wornWhenShown === true"), "the starting style goes on before showModal()"
      assert harness.evaluate(%(window.__dialog.hasAttribute("open")))
      assert_not harness.evaluate(%(window.__dialog.hasAttribute("data-starting-style"))),
                 "it is off again once the first frames have passed"
    end
  end
end
