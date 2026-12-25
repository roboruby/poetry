# frozen_string_literal: true

require_relative "dommy_helper"

module DommyTier
  # The REAL Select markup driven by the REAL poetry--core--select
  # controller: a trigger click must unhide the listbox, flip
  # aria-expanded + the data-open/data-closed pair, token-activate the
  # layer stack, and land
  # real focus on the SELECTED option (every open reason - the Radix
  # parity delta vs the menu family); committing an option must run the
  # native-first sync pipeline (native <select> value + real bubbling
  # change + aria-selected/data-selected twins + the value display) and
  # close with focus returned to the trigger; typeahead on the CLOSED
  # trigger must commit without opening (native <select> parity).
  # Geometry (popper placement, scroll-button extremes) stays with the
  # browser pass - dommy has no layout engine.
  class SelectBehaviorTest < TestCase
    def render_select(value: "banana")
      render_in_dommy(Poetry::Ui::Select::Component.new(
                        name: "cart[fruit]", value: value, placeholder: "Select a fruit",
                        "aria-label": "Fruit"
                      )) do |select|
        select.with_item(value: "apple") { "Apple" }
        select.with_item(value: "banana") { "Banana" }
        select.with_item(value: "cherry") { "Cherry" }
      end
    end

    def select_state(harness)
      harness.evaluate(<<~JS)
        (() => {
          const trigger = document.querySelector('[data-slot="select-trigger"]');
          const content = document.querySelector('[data-slot="select-content"]');
          const native = document.querySelector('[data-slot="select-native"]');
          const value = document.querySelector('[data-slot="select-value"]');
          const state = content.hasAttribute("data-open") ? "open"
            : content.hasAttribute("data-closed") ? "closed" : "none";
          return [trigger.getAttribute("aria-expanded"), state, content.hidden,
                  native.value, value.textContent.trim()];
        })()
      JS
    end

    def open_via_click(harness)
      harness.execute(<<~JS)
        document.querySelector('[data-slot="select-trigger"]')
          .dispatchEvent(new MouseEvent("click", { bubbles: true }));
      JS
      harness.pump(rounds: 10)
    end

    def test_click_open_activates_the_layers_and_focuses_the_selected_option
      harness = render_select

      assert_no_js_errors harness
      assert_equal ["false", "closed", true, "banana", "Banana"], select_state(harness),
                   "server-rendered closed, the native select already holds the value"

      open_via_click(harness)

      assert_no_js_errors harness
      assert_equal ["true", "open", false, "banana", "Banana"], select_state(harness)

      controllers, reason, seed = harness.evaluate(<<~JS)
        (() => {
          const content = document.querySelector('[data-slot="select-content"]');
          return [content.getAttribute("data-controller"), content.getAttribute("data-open-reason"),
                  content.getAttribute("data-open-seed")];
        })()
      JS

      # The layer stack is token-ACTIVATED on open, never server-rendered.
      %w[poetry--core--focus-scope poetry--core--dismissable poetry--core--roving-focus].each do |identifier|
        assert_includes controllers, identifier
      end
      assert_equal "trigger-press", reason
      assert_nil seed

      focused = harness.evaluate(<<~JS)
        (() => {
          const active = document.activeElement;
          return [active.getAttribute("role"), active.getAttribute("aria-selected"),
                  active.textContent.trim()];
        })()
      JS

      assert_equal %w[option true Banana], focused,
                   "pointer open focuses the SELECTED option (the Radix delta vs the menu family)"
    end

    def test_arrow_plus_enter_commits_through_the_native_first_pipeline
      harness = render_select

      harness.execute(<<~JS)
        window.__events = [];
        document.addEventListener("change", (event) => {
          window.__events.push(["native-change", event.target.value]);
        });
        document.addEventListener("poetry:select:change", (event) => {
          window.__events.push(["poetry-change", event.detail.value, event.detail.previous]);
        });
      JS

      # ArrowDown on the closed trigger opens and focuses the selected option.
      harness.execute(<<~JS)
        const trigger = document.querySelector('[data-slot="select-trigger"]');
        trigger.focus();
        trigger.dispatchEvent(new KeyboardEvent("keydown", { key: "ArrowDown", bubbles: true, cancelable: true }));
      JS
      harness.pump(rounds: 10)

      assert_no_js_errors harness
      assert_equal "list-navigation",
                   harness.evaluate(%(document.querySelector('[data-slot="select-content"]')
                     .getAttribute("data-open-reason")))
      assert_equal "selected",
                   harness.evaluate(%(document.querySelector('[data-slot="select-content"]')
                     .getAttribute("data-open-seed")))

      # Arrow to Cherry (roving focus), then Enter commits it.
      %w[ArrowDown Enter].each do |key|
        harness.execute(<<~JS)
          document.activeElement.dispatchEvent(
            new KeyboardEvent("keydown", { key: "#{key}", bubbles: true, cancelable: true })
          );
        JS
        harness.pump(rounds: 10)
      end
      # The close rides presence's animationend/timeout fallback.
      harness.pump(rounds: 80)

      assert_no_js_errors harness
      assert_equal ["false", "closed", true, "cherry", "Cherry"], select_state(harness),
                   "commit writes the native select AND the display, then closes"
      assert_equal [%w[native-change cherry], %w[poetry-change cherry banana]],
                   harness.evaluate("window.__events"),
                   "a REAL bubbling change fires on the native select (Turbo listeners work unmodified)"

      twins = harness.evaluate(<<~JS)
        Array.from(document.querySelectorAll('[data-slot="select-item"]'))
          .map((item) => [item.dataset.value, item.getAttribute("aria-selected"),
                          item.hasAttribute("data-selected")])
      JS

      assert_equal [["apple", "false", false], ["banana", "false", false], ["cherry", "true", true]], twins,
                   "aria-selected and data-selected flip TOGETHER on every option " \
                   "(unselected = attribute absence)"
      assert_equal "select-trigger",
                   harness.evaluate("document.activeElement.getAttribute('data-slot')"),
                   "focus returns to the trigger after commit"
    end

    def test_typeahead_on_the_closed_trigger_commits_without_opening
      harness = render_select(value: "")

      harness.execute(<<~JS)
        window.__nativeChanges = [];
        document.addEventListener("change", (event) => window.__nativeChanges.push(event.target.value));
        const trigger = document.querySelector('[data-slot="select-trigger"]');
        trigger.focus();
        trigger.dispatchEvent(new KeyboardEvent("keydown", { key: "c", bubbles: true, cancelable: true }));
      JS
      harness.pump(rounds: 10)

      assert_no_js_errors harness
      assert_equal ["false", "closed", true, "cherry", "Cherry"], select_state(harness),
                   "the match commits through the full pipeline WITHOUT opening (native <select> parity)"
      assert_equal ["cherry"], harness.evaluate("window.__nativeChanges")
      refute harness.evaluate(<<~JS), "the placeholder dimming clears once a value lands"
        document.querySelector('[data-slot="select-trigger"]').hasAttribute("data-placeholder")
      JS
    end

    def test_escape_closes_without_committing
      harness = render_select

      open_via_click(harness)
      harness.execute(<<~JS)
        document.activeElement.dispatchEvent(
          new KeyboardEvent("keydown", { key: "Escape", bubbles: true, cancelable: true })
        );
      JS
      harness.pump(rounds: 80)

      assert_no_js_errors harness
      assert_equal ["false", "closed", true, "banana", "Banana"], select_state(harness),
                   "Esc never commits - the value is untouched"
    end

    # -- several values (multiple: true) ------------------------------------

    def render_animals(value: %w[dog])
      render_in_dommy(Poetry::Ui::Select::Component.new(
                        name: "pets", multiple: true, value: value, placeholder: "Select animals",
                        "aria-label": "Animals"
                      )) do |select|
        select.with_item(value: "cat") { "Cat" }
        select.with_item(value: "dog") { "Dog" }
        select.with_item(value: "kangaroo") { "Kangaroo" }
      end
    end

    # The list as the page holds it: open or closed, what the native
    # select would post, the options marked chosen, the trigger's text and
    # whether it is dimmed as a placeholder. The open list has moved to the
    # body, so it is found through the trigger's aria-controls.
    def animals_state(harness)
      harness.evaluate(<<~JS)
        (() => {
          const trigger = document.querySelector('[data-slot="select-trigger"]');
          const content = document.getElementById(trigger.getAttribute("aria-controls"));
          const native = document.querySelector('[data-slot="select-native"]');
          return [content.hasAttribute("data-open") ? "open" : "closed",
                  Array.from(native.options).filter((option) => option.selected).map((option) => option.value),
                  Array.from(content.querySelectorAll('[data-slot="select-item"][aria-selected="true"][data-selected]'))
                    .map((item) => item.dataset.value),
                  document.querySelector('[data-slot="select-value"]').textContent.trim(),
                  trigger.hasAttribute("data-placeholder")];
        })()
      JS
    end

    def press_item(harness, value)
      harness.execute(<<~JS)
        document.querySelector('[data-slot="select-item"][data-value="#{value}"]')
          .dispatchEvent(new MouseEvent("click", { bubbles: true, cancelable: true }));
      JS
      harness.pump(rounds: 10)
    end

    def key(harness, key, on: "document.activeElement")
      harness.execute(<<~JS)
        #{on}.dispatchEvent(new KeyboardEvent("keydown", { key: "#{key}", bubbles: true, cancelable: true }));
      JS
      harness.pump(rounds: 10)
    end

    def test_a_press_adds_an_option_to_the_list_or_takes_it_out_and_the_list_stays_open
      harness = render_animals

      assert_no_js_errors harness
      assert_equal ["closed", %w[dog], %w[dog], "Dog", false], animals_state(harness),
                   "the server's list stands once the controller has connected"

      harness.execute(<<~JS)
        window.__events = [];
        document.addEventListener("change", (event) => {
          if (event.target.matches('[data-slot="select-native"]')) window.__events.push("native-change");
        });
        document.addEventListener("poetry:select:change", (event) => {
          window.__events.push([event.detail.value, event.detail.label, event.detail.previous]);
        });
      JS
      open_via_click(harness)
      press_item(harness, "cat")

      assert_no_js_errors harness
      assert_equal ["open", %w[cat dog], %w[cat dog], "Dog, Cat", false], animals_state(harness),
                   "the native select holds both, and the trigger shows them in the order chosen"
      assert_equal ["native-change", [%w[dog cat], %w[Dog Cat], %w[dog]]], harness.evaluate("window.__events"),
                   "a real change on the native select first, then the select's own with the lists"

      press_item(harness, "dog")
      press_item(harness, "cat")
      harness.pump(rounds: 80)

      assert_no_js_errors harness
      assert_equal ["open", [], [], "Select animals", true], animals_state(harness),
                   "the last one out brings the placeholder back, and the list is still open"
      assert_equal "[]", harness.evaluate(<<~JS)
        document.querySelector('[data-slot="select"]').getAttribute("data-poetry--core--select-value-value")
      JS
    end

    def test_enter_and_space_toggle_the_option_under_focus_and_escape_closes_onto_the_trigger
      harness = render_animals(value: %w[kangaroo dog])

      harness.execute(%(document.querySelector('[data-slot="select-trigger"]').focus()))
      key(harness, "ArrowDown", on: %(document.querySelector('[data-slot="select-trigger"]')))

      assert_no_js_errors harness
      assert_equal %w[dog true], harness.evaluate(<<~JS), "open, on the first chosen option in the options' order"
        [document.activeElement.dataset.value, document.activeElement.getAttribute("aria-selected")]
      JS

      key(harness, "ArrowUp")
      key(harness, "Enter")

      assert_no_js_errors harness
      assert_equal ["open", %w[cat dog kangaroo], %w[cat dog kangaroo], "Kangaroo, Dog, Cat", false],
                   animals_state(harness)
      assert_equal "cat", harness.evaluate("document.activeElement.dataset.value"), "focus stays on the option"

      key(harness, " ")

      assert_equal ["open", %w[dog kangaroo], %w[dog kangaroo], "Kangaroo, Dog", false], animals_state(harness)

      key(harness, "Escape")
      harness.pump(rounds: 80)

      assert_no_js_errors harness
      assert_equal ["closed", %w[dog kangaroo], %w[dog kangaroo], "Kangaroo, Dog", false], animals_state(harness)
      assert_equal "select-trigger", harness.evaluate("document.activeElement.getAttribute('data-slot')")
    end

    # A select of one value commits the option a typed letter finds. One
    # that takes several has no one value to replace, and stays as it is.
    def test_a_letter_typed_on_the_closed_trigger_of_a_select_of_several_changes_nothing
      harness = render_animals

      harness.execute(%(document.querySelector('[data-slot="select-trigger"]').focus()))
      key(harness, "c", on: %(document.querySelector('[data-slot="select-trigger"]')))

      assert_no_js_errors harness
      assert_equal ["closed", %w[dog], %w[dog], "Dog", false], animals_state(harness)
    end

    def test_a_value_no_option_carries_leaves_the_list_when_the_controller_connects
      harness = render_animals(value: %w[emu kangaroo])

      assert_no_js_errors harness
      assert_equal ["closed", %w[kangaroo], %w[kangaroo], "Kangaroo", false], animals_state(harness)
      assert_equal '["kangaroo"]', harness.evaluate(<<~JS)
        document.querySelector('[data-slot="select"]').getAttribute("data-poetry--core--select-value-value")
      JS
    end

    # A select named by a label[for] (the form builder's and Field's
    # shape): the listbox takes the label's words, never the trigger's
    # text, which is the placeholder or the value.
    def test_a_label_for_the_trigger_names_the_listbox
      html = render_inline(Poetry::Ui::Select::Component.new(
                             id: "animal", name: "animal", placeholder: "Select an animal"
                           )) do |select|
        select.with_item(value: "koala") { "Koala" }
        select.with_item(value: "kangaroo") { "Kangaroo" }
      end.to_html
      harness = render_in_dommy(%(<label for="animal">Favorite animal</label>#{html}))
      listbox_name = <<~JS
        (() => {
          const viewport = document.querySelector('[data-slot="select-viewport"]');
          return viewport.getAttribute("aria-labelledby").split(" ")
            .map((id) => document.getElementById(id).textContent.trim()).join(" ");
        })()
      JS

      assert_no_js_errors harness
      assert_equal "Favorite animal", harness.evaluate(listbox_name)

      open_via_click(harness)

      assert_no_js_errors harness
      assert_equal "Favorite animal", harness.evaluate(listbox_name)
    end
  end
end
