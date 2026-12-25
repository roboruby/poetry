# frozen_string_literal: true

require_relative "dommy_helper"

module DommyTier
  # The real Data Table markup under its real controllers. Rows that open:
  # a press on a parent's chevron shows the rows under it and a second
  # press hides them, however deep; the chevron says open or closed, is
  # renamed, and its glyph turns; the row is marked and the host is told
  # which rows are open. With a selection beside it, a Shift range passes
  # over the rows a closed parent hides. A table given no children: wires
  # none of it. The hidden rows and the turned glyph are read from the
  # compiled stylesheet. Columns a person sizes: the handles' wiring on
  # the real markup, held through the keys that need no measurement.
  class DataTableBehaviorTest < TestCase
    Entry = Struct.new(:name, :children, keyword_init: true)

    def entry(name, children = [])
      Entry.new(name: name, children: children)
    end

    # Docs holds Plans (which holds Q1) and Budget; Photos holds Harbour;
    # Readme stands alone. Docs and Plans render open.
    def files
      [
        entry("Docs", [entry("Plans", [entry("Q1")]), entry("Budget")]),
        entry("Photos", [entry("Harbour")]),
        entry("Readme")
      ]
    end

    def render_files(open: %w[Docs Plans], **)
      state = Poetry::Ui::DataTable::State.from_params({}, sortable: [])
      component = Poetry::Ui::DataTable::Component.new(
        rows: files, state: state, path: ->(params) { "?#{params.to_query}" }, id: "files", caption: "Files",
        children: lambda(&:children), expanded: ->(row) { open.include?(row.name) }, **
      )
      html = render_inline(component) { |table| table.with_column("Name", &:name) }.to_html
      harness = render_in_dommy(%(<form id="form">#{html}</form>))
      harness.execute(<<~JS)
        window.__heard = [];
        document.addEventListener("poetry:data-table:toggle", (event) =>
          window.__heard.push([event.target.id, event.detail.value, event.detail.expanded, event.detail.values]));
      JS
      harness.pump(rounds: 10)
      harness
    end

    # The names of the rows that show, top to bottom, by the display the
    # stylesheet computes for each.
    def showing(harness)
      harness.evaluate(<<~JS)
        (() => Array.from(document.querySelectorAll("tbody tr"))
          .filter((row) => getComputedStyle(row).display !== "none")
          .map((row) => row.querySelector('[data-slot="data-table-tree-label"]').textContent))()
      JS
    end

    # What a parent says of itself: its chevron's state and name, and the
    # row's mark.
    def says(harness, row)
      harness.evaluate(<<~JS)
        (() => {
          const toggle = document.getElementById("files-row-#{row}-toggle");
          return [toggle.getAttribute("aria-expanded"), toggle.getAttribute("aria-label"),
                  document.getElementById("files-row-#{row}").hasAttribute("data-expanded")];
        })()
      JS
    end

    def press_chevron(harness, row)
      harness.execute(<<~JS)
        document.getElementById("files-row-#{row}-toggle")
          .dispatchEvent(new MouseEvent("click", { bubbles: true, cancelable: true }));
      JS
      harness.pump(rounds: 10)
    end

    # One press on a row's box, as a person makes it: the pointerdown the
    # selection reads Shift from, then the click the box toggles on.
    def press_box(harness, row, shift: false)
      harness.execute(<<~JS)
        (() => {
          const box = document.querySelector('#files-row-#{row} [data-slot="data-table-select-row"]');
          box.dispatchEvent(new MouseEvent("pointerdown", { bubbles: true, shiftKey: #{shift} }));
          box.dispatchEvent(new MouseEvent("click", { bubbles: true, cancelable: true, shiftKey: #{shift} }));
        })()
      JS
      harness.pump(rounds: 10)
    end

    def posted(harness)
      harness.evaluate(<<~JS)
        Array.from(document.querySelectorAll('tbody input[data-slot="checkbox-input"]'))
          .filter((input) => input.checked).map((input) => input.value)
      JS
    end

    def heard(harness) = harness.evaluate("window.__heard")

    def test_the_table_arrives_as_the_server_rendered_it_with_the_rows_under_a_closed_parent_not_displayed
      harness = render_files

      assert_no_js_errors harness
      assert_equal %w[Docs Plans Q1 Budget Photos Readme], showing(harness)
      assert_equal ["true", "Collapse", true], says(harness, "1")
      assert_equal ["false", "Expand", false], says(harness, "2")
      assert_empty heard(harness)
    end

    def test_a_press_closes_an_open_parent_and_hides_every_row_under_it_and_a_second_press_brings_them_back
      harness = render_files

      press_chevron(harness, "1")

      assert_no_js_errors harness
      assert_equal %w[Docs Photos Readme], showing(harness)
      assert_equal ["false", "Expand", false], says(harness, "1")
      assert_equal ["true", "Collapse", true], says(harness, "1-1"), "the folder inside keeps its own state"

      press_chevron(harness, "1")

      assert_no_js_errors harness
      assert_equal %w[Docs Plans Q1 Budget Photos Readme], showing(harness)
      assert_equal ["true", "Collapse", true], says(harness, "1")
      assert_equal [["files-row-1", "1", false, %w[1-1]], ["files-row-1", "1", true, %w[1 1-1]]], heard(harness)
    end

    def test_a_parent_opened_again_keeps_its_closed_child_closed
      harness = render_files

      press_chevron(harness, "1-1")
      press_chevron(harness, "1")
      press_chevron(harness, "1")
      press_chevron(harness, "2")

      assert_no_js_errors harness
      assert_equal %w[Docs Plans Budget Photos Harbour Readme], showing(harness)
      assert_equal ["false", "Expand", false], says(harness, "1-1")
      assert_equal ["files-row-2", "2", true, %w[1 2]], heard(harness).last
    end

    def test_the_chevrons_glyph_turns_while_its_row_is_open
      harness = render_files
      turn = lambda do
        harness.evaluate(<<~JS)
          (() => {
            const glyph = getComputedStyle(document.querySelector("#files-row-2-toggle svg"));
            return glyph.rotate || glyph.transform;
          })()
        JS
      end
      closed = turn.call

      press_chevron(harness, "2")

      refute_equal closed, turn.call, "the open chevron's glyph carries a turn the closed one does not"
      assert_match(/90deg/, turn.call)
    end

    def test_a_shift_range_passes_over_the_rows_a_closed_parent_hides
      harness = render_files(selectable: lambda(&:name), selection_name: "file_ids")
      # With selectable: a row is told apart by the id it gives.
      press_chevron(harness, "docs")

      assert_equal %w[Docs Photos Readme], showing(harness)

      press_box(harness, "docs")
      press_box(harness, "readme", shift: true)

      assert_no_js_errors harness
      assert_equal %w[Docs Photos Readme], posted(harness), "the four hidden rows between them were passed over"

      press_chevron(harness, "docs")
      press_box(harness, "docs")
      press_box(harness, "docs")
      press_box(harness, "budget", shift: true)

      assert_no_js_errors harness
      assert_equal %w[Docs Plans Q1 Budget Photos Readme], posted(harness), "open, the same rows are part of a range"
    end

    def test_a_table_given_no_children_runs_no_tree_controller
      state = Poetry::Ui::DataTable::State.from_params({}, sortable: [])
      component = Poetry::Ui::DataTable::Component.new(rows: files, state: state, path: ->(_params) { "?" },
                                                       id: "plain", caption: "Files")
      harness = render_in_dommy(render_inline(component) { |table| table.with_column("Name", &:name) }.to_html)
      harness.pump(rounds: 10)

      assert_no_js_errors harness
      assert_equal [3, 0, false], harness.evaluate(<<~JS)
        (() => {
          const root = document.getElementById("plain");
          return [root.querySelectorAll("tbody tr").length, root.querySelectorAll("[data-level]").length,
                  (root.getAttribute("data-controller") || "").includes("table-tree")];
        })()
      JS
    end

    # -- columns a person sizes ---------------------------------------------------------
    #
    # The behaviour tier lays nothing out: every column measures nothing
    # wide. What it can hold is the wiring on the real markup, and it holds
    # it through the keys that do not depend on a measurement: Home and End
    # take a column to its bounds, the handle says so, the host is told by
    # the column's name, and a press marks the handle held. The widths
    # themselves are proven in Chrome.

    def render_sized
      state = Poetry::Ui::DataTable::State.from_params({}, sortable: [])
      component = Poetry::Ui::DataTable::Component.new(
        rows: files, state: state, path: ->(_params) { "?" }, id: "sized", caption: "Files", resizable: true
      )
      html = render_inline(component) do |table|
        table.with_column("Name", key: :name, min_size: 120, max_size: 300, &:name)
        table.with_column("Kind") { "File" }
      end.to_html
      harness = render_in_dommy(html)
      harness.execute(<<~JS)
        if (!Element.prototype.setPointerCapture) Element.prototype.setPointerCapture = function () {};
        window.__heard = [];
        document.addEventListener("poetry:table:resize", (event) =>
          window.__heard.push([event.target.tagName, event.detail.column, event.detail.width, event.detail.widths]));
      JS
      harness.pump(rounds: 10)
      harness
    end

    # The first column's written width, the table's layout, and what the
    # first handle says of its column.
    def sized(harness)
      harness.evaluate(<<~JS)
        (() => {
          const table = document.querySelector("#sized table");
          const handle = table.querySelector('[data-slot="table-resizer"]');
          return [table.querySelector("thead th").style.width, table.style.tableLayout,
                  handle.getAttribute("aria-valuenow"), handle.getAttribute("aria-valuetext")];
        })()
      JS
    end

    def press_handle_key(harness, index, key)
      harness.execute(<<~JS)
        document.querySelectorAll('#sized [data-slot="table-resizer"]')[#{index}]
          .dispatchEvent(new KeyboardEvent("keydown", { key: #{key.to_json}, bubbles: true, cancelable: true }));
      JS
      harness.pump(rounds: 10)
    end

    def test_a_sized_table_writes_nothing_until_a_handle_is_used
      harness = render_sized

      assert_no_js_errors harness
      assert_equal ["", "", "0", "0 pixels"], sized(harness)
      assert_empty heard(harness)
    end

    def test_home_and_end_on_a_handle_take_its_column_to_the_bounds_it_names_and_the_host_is_told
      harness = render_sized

      press_handle_key(harness, 0, "Home")

      assert_no_js_errors harness
      assert_equal ["120px", "fixed", "120", "120 pixels"], sized(harness)

      press_handle_key(harness, 0, "End")

      assert_no_js_errors harness
      assert_equal ["300px", "fixed", "300", "300 pixels"], sized(harness)
      assert_equal [["TH", "name", 120, { "name" => 120, "Kind" => 0 }],
                    ["TH", "name", 300, { "name" => 300, "Kind" => 0 }]], heard(harness)
    end

    def test_a_press_on_a_handle_marks_it_held_until_the_pointer_is_let_go
      harness = render_sized
      held = lambda do
        harness.evaluate(%(document.querySelector('#sized [data-slot="table-resizer"]').hasAttribute("data-resizing")))
      end
      pointer = lambda do |type|
        harness.execute(<<~JS)
          (() => {
            const event = new MouseEvent(#{type.to_json}, { bubbles: true, cancelable: true, clientX: 10, button: 0 });
            Object.defineProperty(event, "pointerId", { value: 1 });
            Object.defineProperty(event, "pointerType", { value: "touch" });
            document.querySelector('#sized [data-slot="table-resizer"]').dispatchEvent(event);
          })()
        JS
        harness.pump(rounds: 10)
      end

      pointer.call("pointerdown")

      assert_no_js_errors harness
      assert held.call

      pointer.call("pointerup")

      refute held.call
    end
  end
end
