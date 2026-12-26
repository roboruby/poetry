# frozen_string_literal: true

require_relative "dommy_helper"

module DommyTier
  # End-to-end gesture machine: the REAL Drawer markup driven by the REAL
  # poetry--core--drawer controller. The defining moves: open rides the
  # starting-style two-frame trick, a drag writes the swipe CSS-var
  # contract onto the <dialog> (data-swiping + movement/progress), a short
  # release snaps back, a past-half release dismisses, and the trigger
  # wires the SUBCLASS controller (the lexical-CONTROLLER trap).
  class DrawerBehaviorTest < TestCase
    def render_drawer(**)
      render_in_dommy(Poetry::Ui::Drawer::Component.new(show_swipe_handle: true, **)) do |drawer|
        drawer.with_trigger { "Open drawer" }
        drawer.with_title { "Move goal" }
        drawer.with_footer do
          %(<button id="close" type="button" data-action="click->poetry--core--drawer#close">Close</button>).html_safe
        end
        %(<p id="line">drawer body</p>).html_safe
      end
    end

    def open_drawer(harness)
      harness.execute(<<~JS)
        document.querySelector("button").dispatchEvent(new MouseEvent("click", { bubbles: true }));
      JS
      harness.pump(rounds: 10)
    end

    def drag(harness, from_y:, to_y:, release: true)
      harness.execute(<<~JS)
        const dialog = document.querySelector("dialog");
        dialog.setPointerCapture ||= () => {};
        const handle = document.querySelector('[data-slot="drawer-swipe-handle"]');
        const fire = (type, target, y, time) => {
          const event = new MouseEvent(type, { bubbles: true, cancelable: true, clientY: y, button: 0 });
          Object.defineProperty(event, "pointerId", { value: 1 });
          Object.defineProperty(event, "pointerType", { value: "touch" });
          Object.defineProperty(event, "timeStamp", { value: time });
          target.dispatchEvent(event);
        };
        Object.defineProperty(dialog, "offsetHeight", { value: 400, configurable: true });
        fire("pointerdown", handle, #{from_y}, 0);
        fire("pointermove", dialog, #{(from_y + to_y) / 2}, 400);
        fire("pointermove", dialog, #{to_y}, 800);
        #{%(fire("pointerup", dialog, #{to_y}, 1200);) if release}
      JS
      harness.pump(rounds: 10)
    end

    # A press on `from` (a selector), then captured moves and an optional
    # release: each step is [y, time].
    def pull(harness, from:, moves:, release: nil)
      harness.execute(<<~JS)
        (() => {
          const dialog = document.querySelector("dialog");
          dialog.setPointerCapture ||= () => {};
          Object.defineProperty(dialog, "offsetHeight", { value: 400, configurable: true });
          const fire = (type, target, y, time) => {
            const event = new MouseEvent(type, { bubbles: true, cancelable: true, clientY: y, button: 0 });
            Object.defineProperty(event, "pointerId", { value: 1 });
            Object.defineProperty(event, "pointerType", { value: "touch" });
            Object.defineProperty(event, "timeStamp", { value: time });
            target.dispatchEvent(event);
          };
          const moves = #{moves.to_json};
          const release = #{release.to_json};
          fire("pointerdown", document.querySelector(#{from.to_json}), moves[0][0], moves[0][1]);
          for (const [y, time] of moves.slice(1)) fire("pointermove", dialog, y, time);
          if (release) fire("pointerup", dialog, release[0], release[1]);
        })();
      JS
      harness.pump(rounds: 15)
    end

    HANDLE = '[data-slot="drawer-swipe-handle"]'
    BODY_OVERFLOW = %(getComputedStyle(document.querySelector('[data-slot="drawer-body"]')).overflowY)
    PRESS_CLOSE = %(document.querySelector("#close").dispatchEvent(new MouseEvent("click", { bubbles: true }));)

    def dialog_state(harness)
      harness.evaluate(<<~JS)
        (() => {
          const dialog = document.querySelector("dialog");
          return [dialog.hasAttribute("open"), dialog.hasAttribute("data-open"),
                  dialog.hasAttribute("data-swiping"),
                  dialog.style.getPropertyValue("--drawer-swipe-movement-y"),
                  dialog.style.getPropertyValue("--drawer-swipe-progress")];
        })()
      JS
    end

    def test_the_trigger_opens_through_the_subclass_controller
      harness = render_drawer
      open_drawer(harness)

      assert_no_js_errors harness
      open, data_open, swiping, movement, progress = dialog_state(harness)

      assert open
      assert data_open
      assert_not swiping
      assert_empty movement.to_s, "no swipe vars before any gesture"
      assert_empty progress.to_s
    end

    # A browser works out a dialog's style as it shows it, so the starting
    # style has to be on the dialog by then: put on after, the drawer is
    # drawn at rest and never slides in. This tier draws nothing; it holds
    # the order, on the real markup. The slide is held by rake test:drawer.
    def test_the_dialog_wears_its_starting_style_when_it_is_shown_and_sheds_it_after
      harness = render_drawer
      harness.execute(<<~JS)
        window.__dialog = document.querySelector("dialog");
        const show = window.__dialog.showModal;
        window.__wornWhenShown = null;
        window.__dialog.showModal = function () {
          window.__wornWhenShown = this.hasAttribute("data-starting-style");
          return show.call(this);
        };
      JS
      open_drawer(harness)

      assert_no_js_errors harness
      assert harness.evaluate("window.__wornWhenShown === true"), "the starting style goes on before showModal()"
      assert harness.evaluate(%(window.__dialog.hasAttribute("open")))
      assert_not harness.evaluate(%(window.__dialog.hasAttribute("data-starting-style"))),
                 "it is off again once the first frames have passed"
    end

    # An outer sheet with snap points [0.5, 1], 400px tall here, so it rests
    # 200px down; inside it a plain bottom sheet, an edge panel and a sheet
    # with snap points of its own ([0.25, 1]: 300px down). Each is opened.
    def open_drawers_inside_a_snapped_sheet
      inner = { plain: {}, edge: { direction: :right }, snapped: { snap_points: [0.25, 1] } }.map do |name, options|
        render_inline(Poetry::Ui::Drawer::Component.new(id: "inner-#{name}", **options)) do |drawer|
          drawer.with_trigger { "Open #{name}" }
          drawer.with_title { "Inner #{name}" }
          "inner body"
        end.to_html
      end
      harness = render_in_dommy(Poetry::Ui::Drawer::Component.new(id: "outer", snap_points: [0.5, 1])) do |drawer|
        drawer.with_trigger { "Open sheet" }
        drawer.with_title { "Sheet" }
        inner.join.html_safe
      end
      %w[outer inner-plain inner-edge inner-snapped].each do |id|
        harness.execute(<<~JS)
          window[#{"__#{id}".to_json}] = document.querySelector("##{id} > dialog");
          Object.defineProperty(window[#{"__#{id}".to_json}], "offsetHeight", { value: 400, configurable: true });
          document.querySelector("##{id} > button").dispatchEvent(new MouseEvent("click", { bubbles: true }));
        JS
        harness.pump(rounds: 10)
      end
      harness
    end

    # What a drawer's dialog computes for one of its custom properties.
    def computed(harness, id, property)
      harness.evaluate(%(getComputedStyle(document.querySelector("##{id} > dialog")).getPropertyValue("#{property}")))
    end

    # A drawer opened from inside a sheet that rests at a snap point stood
    # that sheet's offset below its own place: its dialog is a descendant of
    # the sheet's, a custom property is inherited, and it read the sheet's
    # offset, or the sheet's whole downward move on the axis its own
    # direction left unset. This tier lays nothing out; it computes what
    # each dialog's move is made of. Where they stand is rake test:drawer's.
    def test_a_drawer_inside_a_snapped_sheet_moves_by_nothing_of_that_sheets
      harness = open_drawers_inside_a_snapped_sheet

      assert_no_js_errors harness
      assert_equal "200px", computed(harness, "outer", "--drawer-snap-point-offset"), "the outer sheet rests 200px down"
      assert_equal "calc(200px + 0px)", computed(harness, "outer", "--translate-y")

      assert_equal "0px", computed(harness, "inner-plain", "--drawer-snap-point-offset"),
                   "a plain bottom sheet has an offset of its own, and it is none"
      assert_equal "calc(0px + 0px)", computed(harness, "inner-plain", "--translate-y")
      assert_equal "0px", computed(harness, "inner-plain", "--translate-x")

      assert_equal "0px", computed(harness, "inner-edge", "--translate-y"),
                   "an edge panel does not move down with the sheet it is in"
      assert_equal "0px", computed(harness, "inner-edge", "--translate-x")
    end

    def test_a_sheet_with_snap_points_inside_another_rests_by_its_own
      harness = open_drawers_inside_a_snapped_sheet

      assert_equal "300px", computed(harness, "inner-snapped", "--drawer-snap-point-offset")
      assert_equal "calc(300px + 0px)", computed(harness, "inner-snapped", "--translate-y")
      assert_equal "200px", computed(harness, "outer", "--drawer-snap-point-offset"),
                   "and the outer sheet keeps the point it rested at"
      assert_equal %w[0 0], harness.evaluate(<<~JS), "each says the point it rests at"
        [window["__outer"], window["__inner-snapped"]].map((dialog) => dialog.getAttribute("data-snap-index"))
      JS
    end

    # What the dialog's transition lasts, as its style computes it now.
    def transition_duration(harness)
      harness.evaluate(%(getComputedStyle(document.querySelector("dialog")).transitionDuration))
    end

    # The preference set on the page, as the overscroll test sets it.
    def ask_for_reduced_motion(harness)
      harness.window.media_environment.prefers_reduced_motion = "reduce"
      harness.window.__internal_media_environment_changed__
    end

    # A person who asked for reduced motion: the drawer's transition lasts
    # no time, at rest and under the ending style, whose own duration would
    # otherwise win. So the close finds no exit to wait for, and the dialog
    # is closed in the same breath as the press. Nothing else in an app
    # switches the drawer's motion off: the preview layout's rule is the
    # test rig's. That the drawer then does not travel, and that with
    # motion it is held open through its exit, is rake test:drawer's: this
    # tier does not work out the ending style's own duration.
    def test_under_reduced_motion_the_drawer_has_no_transition_to_run_and_closes_at_once
      harness = render_drawer
      open_drawer(harness)

      assert_includes %w[0.45s 450ms], transition_duration(harness), "with motion, the duration it declares"

      ask_for_reduced_motion(harness)

      assert_includes %w[0s 0ms], transition_duration(harness)

      harness.execute(%(document.querySelector("dialog").setAttribute("data-ending-style", "");))

      assert_includes %w[0s 0ms], transition_duration(harness), "the ending style's duration does not win"

      harness.execute(%(document.querySelector("dialog").removeAttribute("data-ending-style"); #{PRESS_CLOSE}))

      assert_not harness.evaluate(%(document.querySelector("dialog").hasAttribute("open"))),
                 "closed by the press itself, with nothing to wait for"
      assert_no_js_errors harness
    end

    def test_a_drag_writes_the_swipe_contract_and_a_short_release_snaps_back
      harness = render_drawer
      open_drawer(harness)

      drag(harness, from_y: 100, to_y: 160, release: false)

      assert_no_js_errors harness
      open, _, swiping, movement, progress = dialog_state(harness)

      assert open
      assert swiping, "data-swiping rides the drag"
      assert_equal "60px", movement
      assert_equal "0.15", progress

      harness.execute(<<~JS)
        const dialog = document.querySelector("dialog");
        const event = new MouseEvent("pointerup", { bubbles: true, cancelable: true, clientY: 160 });
        Object.defineProperty(event, "pointerId", { value: 1 });
        Object.defineProperty(event, "timeStamp", { value: 5000 });
        dialog.dispatchEvent(event);
      JS
      harness.pump(rounds: 15)

      open, data_open, swiping, movement, = dialog_state(harness)

      assert open, "a short slow drag must not dismiss"
      assert data_open
      assert_not swiping
      assert_equal "0px", movement, "snapped home"
    end

    def test_a_past_half_release_dismisses_the_drawer
      harness = render_drawer
      open_drawer(harness)

      drag(harness, from_y: 100, to_y: 350)

      assert_no_js_errors harness
      open, data_open, = dialog_state(harness)

      assert_not open, "250px of 400 releases past the threshold - dismissed"
      assert_not data_open
    end

    # -- overscroll: the give past the open edge, on the real markup ------------------

    def test_a_drawer_without_overscroll_stays_put_against_its_open_edge
      harness = render_drawer
      open_drawer(harness)

      pull(harness, from: HANDLE, moves: [[300, 0], [250, 400], [200, 800]])

      assert_no_js_errors harness
      open, _, swiping, movement, progress = dialog_state(harness)

      assert open
      assert_not swiping
      assert_empty movement.to_s
      assert_empty progress.to_s
      assert_not_equal "visible", harness.evaluate(%(getComputedStyle(document.querySelector("dialog")).overflowY))
    end

    def test_overscroll_gives_by_the_square_root_and_a_release_springs_back
      harness = render_drawer(overscroll: true)
      open_drawer(harness)

      pull(harness, from: HANDLE, moves: [[300, 0], [250, 400], [200, 800]])

      assert_no_js_errors harness
      open, _, swiping, movement, progress = dialog_state(harness)

      assert open
      assert swiping, "past the slop, measured on the pointer's 100px"
      assert_equal "-10px", movement, "100px of pointer is 10px of drawer"
      assert_equal "0", progress, "the backdrop's fade does not start"

      pull(harness, from: HANDLE, moves: [[300, 2000], [200, 2400]], release: [200, 5000])

      open, data_open, swiping, movement, progress = dialog_state(harness)

      assert open
      assert data_open
      assert_not swiping
      assert_equal "0px", movement, "back at its edge"
      assert_equal "0", progress
    end

    def test_overscroll_shows_the_popups_overflow_so_the_surface_past_the_edge_is_drawn
      harness = render_drawer(overscroll: true)
      open_drawer(harness)

      assert_equal "visible", harness.evaluate(%(getComputedStyle(document.querySelector("dialog")).overflowY))
    end

    # 100px in 10ms is a flick that dismisses anywhere else. Released past
    # the edge it is not one, whichever way it went.
    def test_overscroll_never_dismisses_on_a_flick_released_past_the_edge
      harness = render_drawer(overscroll: true)
      open_drawer(harness)

      pull(harness, from: HANDLE, moves: [[300, 0], [290, 10], [200, 20]], release: [200, 20])

      assert dialog_state(harness).first, "a flick away from dismissal"

      pull(harness, from: HANDLE, moves: [[300, 1000], [100, 1100], [200, 1110]], release: [200, 1110])

      assert_no_js_errors harness
      open, data_open, swiping, movement, = dialog_state(harness)

      assert open, "a flick toward dismissal, released while the drawer is past its edge"
      assert data_open
      assert_not swiping
      assert_equal "0px", movement
    end

    def test_overscroll_still_dismisses_past_half_the_height
      harness = render_drawer(overscroll: true)
      open_drawer(harness)

      pull(harness, from: HANDLE, moves: [[100, 0], [60, 400], [350, 800]], release: [350, 1200])

      assert_no_js_errors harness
      assert_not dialog_state(harness).first
    end

    # The body is the dictionary's own scroller (overflow-y-auto, read here
    # from the compiled stylesheet): while it can still scroll down, a drag
    # up on it is its scroll and the drawer does not give; the handle gives.
    def test_overscroll_does_not_give_under_content_that_can_still_scroll_and_does_from_the_handle
      harness = render_drawer(overscroll: true)
      open_drawer(harness)
      # dommy has no layout, so the body is given its sizes; the page holds
      # the element, or the sizes go with it when it is collected.
      harness.execute(<<~JS)
        window.heldBody = document.querySelector('[data-slot="drawer-body"]');
        Object.defineProperty(window.heldBody, "scrollHeight", { value: 500, configurable: true });
        Object.defineProperty(window.heldBody, "clientHeight", { value: 200, configurable: true });
      JS

      assert_equal "auto", harness.evaluate(BODY_OVERFLOW)

      pull(harness, from: "#line", moves: [[300, 0], [250, 400], [200, 800]], release: [200, 1200])

      assert_no_js_errors harness
      _, _, swiping, movement, = dialog_state(harness)

      assert_not swiping
      assert_empty movement.to_s, "the drag up belongs to the content"

      pull(harness, from: HANDLE, moves: [[300, 2000], [250, 2400], [200, 2800]])

      assert_equal "-10px", dialog_state(harness)[3]
    end

    def test_overscroll_gives_under_content_with_nothing_left_to_scroll
      harness = render_drawer(overscroll: true)
      open_drawer(harness)

      pull(harness, from: "#line", moves: [[300, 0], [250, 400], [200, 800]])

      assert_no_js_errors harness
      assert_equal "-10px", dialog_state(harness)[3]
    end

    def test_overscroll_stays_put_for_a_person_who_asked_for_reduced_motion
      harness = render_drawer(overscroll: true)
      harness.window.media_environment.prefers_reduced_motion = "reduce"
      harness.window.__internal_media_environment_changed__
      open_drawer(harness)

      assert harness.evaluate(%(window.matchMedia("(prefers-reduced-motion: reduce)").matches))

      pull(harness, from: HANDLE, moves: [[300, 0], [250, 400], [200, 800]])

      assert_no_js_errors harness
      open, _, swiping, movement, = dialog_state(harness)

      assert open
      assert_not swiping
      assert_empty movement.to_s

      pull(harness, from: HANDLE, moves: [[100, 2000], [225, 2400], [350, 2800]], release: [350, 3200])

      assert_not dialog_state(harness).first, "the swipe to dismiss is theirs as before"
    end

    # The give does nothing, so it is never the only way to anything:
    # Escape (the platform's cancel event), the backdrop and a wired close
    # button close a drawer that gives, before a give and after one.
    def test_a_drawer_that_gives_keeps_its_other_ways_to_close
      harness = render_drawer(overscroll: true)
      reopen = lambda do
        open_drawer(harness)

        assert dialog_state(harness).first
      end
      ways = {
        "Escape" => %(document.querySelector("dialog").dispatchEvent(new Event("cancel", { cancelable: true }));),
        "the backdrop" => <<~JS,
          const dialog = document.querySelector("dialog");
          dialog.getBoundingClientRect = () => ({ top: 400, bottom: 800, left: 0, right: 1000, width: 1000, height: 400 });
          const press = (type) => {
            const event = new MouseEvent(type, { bubbles: true, cancelable: true, clientX: 500, clientY: 100, button: 0 });
            Object.defineProperty(event, "pointerId", { value: 1 });
            dialog.dispatchEvent(event);
          };
          dialog.setPointerCapture ||= () => {};
          press("pointerdown"); press("pointerup"); press("click");
        JS
        "a wired close button" => PRESS_CLOSE
      }

      ways.each do |name, script|
        reopen.call
        harness.execute(script)
        harness.pump(rounds: 15)

        assert_no_js_errors harness
        assert_not dialog_state(harness).first, name

        reopen.call
        pull(harness, from: HANDLE, moves: [[300, 0], [250, 400], [200, 800]], release: [200, 1200])

        assert dialog_state(harness).first, "a give closes nothing"

        harness.execute(script)
        harness.pump(rounds: 15)

        assert_not dialog_state(harness).first, "#{name}, after a give"
      end
    end
  end
end
