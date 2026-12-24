# frozen_string_literal: true

require_relative "dommy_helper"

module DommyTier
  # The real TagGroup markup under the real poetry--core--tag-group
  # controller, with roving focus on the same grid: a click, Space and
  # Enter select a tag; the row's data-selected, its aria-selected and its
  # checkbox move together; :single holds one tag and a second press
  # clears it; :multiple toggles each tag alone; a disabled tag and a link
  # tag stay as rendered; and the form around the group hears one change
  # a gesture. The selected look is read from the compiled stylesheet.
  class TagGroupBehaviorTest < TestCase
    def render_group(**)
      html = render_inline(Poetry::Ui::TagGroup::Component.new(label: "Status", id: "status", **)) do |group|
        group.with_tag(value: "open", label: "Open", removable: false)
        group.with_tag(value: "mine", label: "Mine")
        group.with_tag(value: "locked", label: "Locked", removable: false, disabled: true)
        group.with_tag(value: "docs", label: "Docs", href: "#docs")
      end.to_html
      harness = render_in_dommy(%(<form id="form">#{html}</form>))
      harness.execute(<<~JS)
        window.__heard = [];
        document.addEventListener("poetry:tag-group:selection-change", (event) =>
          window.__heard.push([event.detail.values, event.detail.selected, event.detail.deselected]));
        document.getElementById("form").addEventListener("change", (event) =>
          window.__heard.push(["change", event.target.value]));
        document.getElementById("form").addEventListener("click", (event) => {
          if (event.target.closest("a")) event.preventDefault();
        });
      JS
      harness
    end

    # Each tag: its value, whether it wears data-selected, its
    # aria-selected, and its checkbox's checked (nil with no checkbox).
    def tags_state(harness)
      harness.evaluate(<<~JS)
        (() => Array.from(document.querySelectorAll('[data-slot="tag-group-tag"]')).map((row) => {
          const box = row.querySelector('[data-slot="tag-group-selection-input"]');
          return [row.dataset.value, row.hasAttribute("data-selected"), row.getAttribute("aria-selected"),
                  box ? box.checked : null];
        }))()
      JS
    end

    def heard(harness) = harness.evaluate("window.__heard")

    def click_tag(harness, value)
      harness.execute(<<~JS)
        document.querySelector('[data-slot="tag-group-tag"][data-value="#{value}"]')
          .dispatchEvent(new MouseEvent("click", { bubbles: true, cancelable: true }));
      JS
      harness.pump(rounds: 10)
    end

    def press(harness, value, key)
      harness.execute(<<~JS)
        (() => {
          const row = document.querySelector('[data-slot="tag-group-tag"][data-value="#{value}"]');
          row.focus();
          row.dispatchEvent(new KeyboardEvent("keydown", { key: #{key.to_json}, bubbles: true, cancelable: true }));
        })()
      JS
      harness.pump(rounds: 10)
    end

    def test_single_mode_holds_one_tag_and_a_second_press_clears_it
      harness = render_group(selection_mode: :single, selected: "open", selection_name: "status")

      assert_no_js_errors harness
      assert_equal [["open", true, "true", true], ["mine", false, "false", false],
                    ["locked", false, "false", false], ["docs", false, nil, nil]], tags_state(harness)

      click_tag(harness, "mine")

      assert_no_js_errors harness
      assert_equal [["open", false, "false", false], ["mine", true, "true", true],
                    ["locked", false, "false", false], ["docs", false, nil, nil]], tags_state(harness)

      press(harness, "mine", " ")

      assert_equal([false, false, false, false], tags_state(harness).map { |tag| tag[1] })
      # One change from the pressed tag's checkbox, then the event: all
      # selected values, then what the gesture added and dropped.
      assert_equal [%w[change mine], [%w[mine], %w[mine], %w[open]],
                    %w[change mine], [[], [], %w[mine]]], heard(harness)
    end

    def test_multiple_mode_toggles_each_tag_alone_by_click_space_and_enter
      harness = render_group(selection_mode: :multiple, selected: %w[open locked], selection_name: "status")

      assert_no_js_errors harness
      assert_equal "true",
                   harness.evaluate(%(document.querySelector('[role="grid"]').getAttribute("aria-multiselectable")))
      assert_equal [["open", true, "true", true], ["mine", false, "false", false],
                    ["locked", true, "true", true], ["docs", false, nil, nil]], tags_state(harness)

      click_tag(harness, "mine")
      press(harness, "open", "Enter")
      press(harness, "open", " ")

      assert_no_js_errors harness
      assert_equal [["open", true, "true", true], ["mine", true, "true", true],
                    ["locked", true, "true", true], ["docs", false, nil, nil]], tags_state(harness)
      assert_equal [%w[change mine], [%w[open mine locked], %w[mine], []],
                    %w[change open], [%w[mine locked], [], %w[open]],
                    %w[change open], [%w[open mine locked], %w[open], []]], heard(harness)
    end

    def test_a_disabled_tag_and_a_link_tag_answer_no_press_and_arrows_select_nothing
      harness = render_group(selection_mode: :multiple, selected: %w[locked], selection_name: "status")
      before = tags_state(harness)

      click_tag(harness, "locked")
      press(harness, "locked", " ")
      click_tag(harness, "docs")
      press(harness, "docs", " ")
      press(harness, "open", "ArrowRight")

      assert_no_js_errors harness
      assert_equal before, tags_state(harness)
      assert_empty heard(harness)
      assert_equal "mine", harness.evaluate("document.activeElement && document.activeElement.dataset.value"),
                   "the arrow moved focus (roving) and selected nothing"
      # A disabled tag's checkbox is disabled: it shows selected and posts nothing.
      assert_equal [true, true], harness.evaluate(<<~JS)
        (() => {
          const box = document.querySelector('[data-value="locked"] [data-slot="tag-group-selection-input"]');
          return [box.checked, box.disabled];
        })()
      JS
    end

    def test_a_group_that_selects_none_answers_no_click_and_no_key
      harness = render_group

      click_tag(harness, "open")
      press(harness, "open", " ")
      press(harness, "open", "Enter")

      assert_no_js_errors harness
      assert_equal [["open", false, nil, nil], ["mine", false, nil, nil],
                    ["locked", false, nil, nil], ["docs", false, nil, nil]], tags_state(harness)
      assert_empty heard(harness)
    end

    # The compiled stylesheet carries the selectable look: a selected tag
    # takes the primary token's face, an unselected one keeps the tag's.
    def test_a_selected_tag_wears_the_primary_face_from_the_compiled_build
      harness = render_group(selection_mode: :single, selected: "open")
      faces = lambda do
        harness.evaluate(<<~JS)
          (() => ["open", "mine"].map((value) =>
            getComputedStyle(document.querySelector(`[data-value="${value}"]`)).backgroundColor))()
        JS
      end
      selected, plain = faces.call

      assert_equal "oklch(20.5% 0 0)", selected, "a selected tag's background must be the --primary token"
      refute_equal selected, plain

      click_tag(harness, "mine")

      assert_equal [plain, selected], faces.call
    end
  end
end
