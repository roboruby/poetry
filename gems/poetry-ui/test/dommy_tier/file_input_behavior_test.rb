# frozen_string_literal: true

require_relative "dommy_helper"

module DommyTier
  # The real FileInput dropzone markup under the real poetry--core--file-drop
  # and poetry--core--file-input controllers: a drop runs the component's
  # own limits, and what becomes of a refused file follows rejections:. By
  # default it is a line in the alert list that names it, and gone. With
  # :chips it stays in the list as a chip in the error state, with the
  # locale's reason under its name and one line counting them, until its
  # own Remove takes it away; it is never in the native input; and a
  # removed file gives its place to the one that waited for the count.
  class FileInputBehaviorTest < TestCase
    # A dropzone on the page and a record of what the host hears. The
    # engine's DataTransfer holds no items and its input's file list is
    # not a script's to write, so the page is given no DataTransfer and a
    # list that can be written: the intake then writes the list itself, as
    # it does in a browser without a DataTransfer to construct.
    def render_zone(**)
      html = render_inline(Poetry::Ui::FileInput::Component.new(variant: :dropzone, name: "photos[]", multiple: true,
                                                                **)).to_html
      harness = render_in_dommy(%(<form id="form">#{html}</form>))
      harness.execute(<<~JS)
        (() => {
          const input = document.querySelector('[data-slot="file-input-control"]');
          Object.defineProperty(input, "files", { writable: true, configurable: true, value: [] });
          globalThis.DataTransfer = undefined;
          window.__heard = [];
          document.addEventListener("poetry:file-input:change", (event) =>
            window.__heard.push([event.detail.names, event.detail.rejected === undefined ? null : event.detail.rejected]));
        })()
      JS
      harness
    end

    # Drops files on the zone, each given as name, size in bytes and type.
    def drop(harness, *files)
      harness.execute(<<~JS)
        (() => {
          const files = #{files.to_json}.map(([name, size, type]) =>
            new File(["x".repeat(size)], name, { type, lastModified: 0 }));
          const event = new Event("drop", { bubbles: true, cancelable: true });
          event.dataTransfer = { files, types: ["Files"], items: files.map((file) => ({ kind: "file", type: file.type })) };
          document.querySelector('[data-slot="file-input"]').dispatchEvent(event);
        })()
      JS
      harness.pump(rounds: 10)
    end

    # Presses the Remove of the chip titled with the file's name.
    def remove(harness, name)
      harness.execute(<<~JS)
        (() => {
          const chip = Array.from(document.querySelectorAll('[data-slot="file-input-items"] [data-slot="attachment"]'))
            .find((listed) => listed.querySelector('[data-slot="attachment-title"]').textContent === #{name.to_json});
          chip.querySelector('[data-upload-action="remove"]')
            .dispatchEvent(new MouseEvent("click", { bubbles: true, cancelable: true }));
        })()
      JS
      harness.pump(rounds: 10)
    end

    # Each chip as a person meets it: the file's name, the chip's state,
    # whether it is marked refused, and the words under the name.
    def chips(harness)
      harness.evaluate(<<~JS)
        (() => Array.from(document.querySelectorAll('[data-slot="file-input-items"] [data-slot="attachment"]')).map((chip) =>
          [chip.querySelector('[data-slot="attachment-title"]').textContent, chip.getAttribute("data-upload-state"),
           chip.hasAttribute("data-rejected"), chip.querySelector('[data-slot="attachment-description"]').textContent]))()
      JS
    end

    # The zone around the chips: the names the native input holds, whether
    # the root is marked, the alert list's lines and whether it and the
    # clear button are hidden.
    def zone(harness)
      harness.evaluate(<<~JS)
        (() => {
          const root = document.querySelector('[data-slot="file-input"]');
          const errors = root.querySelector('[data-slot="file-input-errors"]');
          return {
            held: Array.from(root.querySelector('[data-slot="file-input-control"]').files).map((file) => file.name),
            rejected: root.hasAttribute("data-rejected"),
            lines: Array.from(errors.querySelectorAll('[data-slot="file-input-error"]')).map((line) => line.textContent),
            errors_hidden: errors.hidden,
            clear_hidden: root.querySelector('[data-slot="file-input-clear"]').hidden
          };
        })()
      JS
    end

    def heard(harness) = harness.evaluate("window.__heard")

    # What each child of the alert list is to a screen reader: its tag and its role.
    def line_roles(harness)
      harness.evaluate(<<~JS)
        Array.from(document.querySelector('[data-slot="file-input-errors"]').children).map((line) =>
          [line.tagName.toLowerCase(), line.getAttribute("role")])
      JS
    end

    def test_by_default_a_refused_file_is_a_line_that_names_it_and_is_gone
      harness = render_zone(accept: "image/*", max_size: 1024)

      assert_no_js_errors harness
      drop(harness, ["a.png", 10, "image/png"], ["notes.txt", 10, "text/plain"], ["big.png", 4096, "image/png"])

      assert_equal [["a.png", "done", false, "10 B"]], chips(harness)
      assert_equal({ "held" => ["a.png"], "rejected" => false,
                     "lines" => ["notes.txt is not an accepted file type", "big.png is larger than 1.0 KB"],
                     "errors_hidden" => false, "clear_hidden" => false }, zone(harness))
      # The list is an alert, which is no list: a line is no list item.
      assert_equal [%w[li presentation], %w[li presentation]], line_roles(harness)
      assert_equal [[["a.png"], nil]], heard(harness)
      assert_no_js_errors harness
    end

    # The line counts the zone's limit as a person would say it: one file,
    # two files.
    def test_a_file_past_the_limit_is_told_one_file_or_several
      one = render_zone(max_files: 1)
      drop(one, ["1.png", 10, "image/png"], ["2.png", 10, "image/png"])

      assert_equal ["2.png was not added: at most 1 file"], zone(one)["lines"]

      two = render_zone(max_files: 2)
      drop(two, ["1.png", 10, "image/png"], ["2.png", 10, "image/png"], ["3.png", 10, "image/png"])

      assert_equal ["3.png was not added: at most 2 files"], zone(two)["lines"]
      assert_no_js_errors two
    end

    def test_with_chips_a_refused_file_stays_listed_with_its_reason_until_its_own_remove
      harness = render_zone(accept: "image/*", max_size: 1024, rejections: :chips)

      assert_no_js_errors harness
      drop(harness, ["notes.txt", 10, "text/plain"], ["a.png", 10, "image/png"], ["big.png", 4096, "image/png"])

      assert_equal [["a.png", "done", false, "10 B"],
                    ["notes.txt", "error", true, "Not an accepted file type"],
                    ["big.png", "error", true, "Larger than 1.0 KB"]], chips(harness)
      assert_equal({ "held" => ["a.png"], "rejected" => true, "lines" => ["2 files were not added"],
                     "errors_hidden" => false, "clear_hidden" => false }, zone(harness))

      remove(harness, "notes.txt")

      assert_equal [["a.png", "done", false, "10 B"], ["big.png", "error", true, "Larger than 1.0 KB"]],
                   chips(harness)
      assert_equal({ "held" => ["a.png"], "rejected" => true, "lines" => ["1 file was not added"],
                     "errors_hidden" => false, "clear_hidden" => false }, zone(harness))

      remove(harness, "big.png")

      assert_equal [["a.png", "done", false, "10 B"]], chips(harness)
      assert_equal({ "held" => ["a.png"], "rejected" => false, "lines" => [], "errors_hidden" => true,
                     "clear_hidden" => false }, zone(harness))
      assert_equal [[["a.png"], %w[notes.txt big.png]], [["a.png"], ["big.png"]], [["a.png"], []]], heard(harness)
      assert_no_js_errors harness
    end

    def test_with_chips_a_removed_file_gives_its_place_to_the_one_that_waited_for_the_count
      harness = render_zone(max_files: 2, rejections: :chips)

      drop(harness, ["1.png", 10, "image/png"], ["2.png", 10, "image/png"], ["3.png", 10, "image/png"])

      assert_equal [["1.png", "done", false, "10 B"], ["2.png", "done", false, "10 B"],
                    ["3.png", "error", true, "Not added: at most 2 files"]], chips(harness)
      assert_equal %w[1.png 2.png], zone(harness)["held"]

      remove(harness, "1.png")

      assert_equal [["2.png", "done", false, "10 B"], ["3.png", "done", false, "10 B"]], chips(harness)
      assert_equal({ "held" => %w[2.png 3.png], "rejected" => false, "lines" => [], "errors_hidden" => true,
                     "clear_hidden" => false }, zone(harness))
      assert_equal [[%w[1.png 2.png], ["3.png"]], [["2.png"], ["3.png"]], [%w[2.png 3.png], []]], heard(harness)
      assert_no_js_errors harness
    end

    def test_with_chips_clear_empties_the_refused_files_with_the_selection
      harness = render_zone(max_files: 1, rejections: :chips)
      drop(harness, ["1.png", 10, "image/png"], ["2.png", 10, "image/png"])

      assert_equal [["1.png", "done", false, "10 B"], ["2.png", "error", true, "Not added: at most 1 file"]],
                   chips(harness)

      harness.execute(<<~JS)
        (() => {
          document.querySelector('[data-slot="file-input-control"]').files = [];
          document.querySelector('[data-slot="file-input-clear"]')
            .dispatchEvent(new MouseEvent("click", { bubbles: true, cancelable: true }));
        })()
      JS
      harness.pump(rounds: 10)

      assert_empty chips(harness)
      assert_equal({ "held" => [], "rejected" => false, "lines" => [], "errors_hidden" => true,
                     "clear_hidden" => true }, zone(harness))
      assert_no_js_errors harness
    end

    # Clear selection is hidden with the selection it clears. Enter or
    # Space on it is a click that counts no press: focus goes to the native
    # input, the control that adds files. A pointer's click counts one and
    # hands focus nowhere (this engine leaves it on the hidden button,
    # where a browser drops it to the page). The engine's click carries no
    # count of presses, so each click here is given the count a browser
    # gives it.
    def test_clear_pressed_from_the_keyboard_hands_focus_to_the_native_input
      [[0, "file-input-control"], [1, "file-input-clear"]].each do |detail, focused|
        harness = render_zone
        drop(harness, ["1.png", 10, "image/png"], ["2.png", 10, "image/png"])
        harness.execute(<<~JS)
          (() => {
            const clear = document.querySelector('[data-slot="file-input-clear"]');
            clear.focus();
            document.querySelector('[data-slot="file-input-control"]').files = [];
            const click = new MouseEvent("click", { bubbles: true, cancelable: true });
            Object.defineProperty(click, "detail", { value: #{detail} });
            clear.dispatchEvent(click);
          })()
        JS
        harness.pump(rounds: 10)

        assert_empty chips(harness)
        assert zone(harness)["clear_hidden"]
        assert_equal focused, harness.evaluate("document.activeElement.getAttribute('data-slot')"),
                     "after a click that counts #{detail} press on Clear selection"
        assert_no_js_errors harness
      end
    end
  end
end
