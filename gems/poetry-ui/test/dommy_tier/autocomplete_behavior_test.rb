# frozen_string_literal: true

require_relative "dommy_helper"

module DommyTier
  # The REAL Autocomplete markup driven by the REAL poetry--core--autocomplete
  # controller: an input named by a label[for] (the form builder's and
  # Field's shape) gives its listbox the label's words, on connect and
  # again when the popup opens.
  class AutocompleteBehaviorTest < TestCase
    def test_a_label_for_the_input_names_the_listbox
      html = render_inline(Poetry::Ui::Autocomplete::Component.new(id: "city", name: "city")) do |auto|
        auto.with_item(label: "Lisbon")
        auto.with_item(label: "Porto")
      end.to_html
      harness = render_in_dommy(%(<label for="city">Home city</label>#{html}))

      assert_no_js_errors harness
      assert_equal ["Home city", false], listbox_name(harness)

      harness.execute(<<~JS)
        const input = document.getElementById("city");
        input.focus();
        input.dispatchEvent(new Event("focus"));
      JS
      harness.pump(rounds: 10)

      assert_no_js_errors harness
      assert_equal "true", harness.evaluate(%(document.getElementById("city").getAttribute("aria-expanded")))
      assert_equal ["Home city", false], listbox_name(harness)
    end

    def test_a_label_given_names_the_listbox_from_the_server
      harness = render_in_dommy(Poetry::Ui::Autocomplete::Component.new(name: "city", label: "Home city")) do |auto|
        auto.with_item(label: "Lisbon")
      end

      assert_no_js_errors harness
      assert_equal ["", true], listbox_name(harness)
      list_label = %(document.querySelector('[data-slot="autocomplete-list"]').getAttribute("aria-label"))

      assert_equal "Home city", harness.evaluate(list_label)
    end

    private

    def listbox_name(harness)
      harness.evaluate(<<~JS)
        (() => {
          const list = document.querySelector('[data-slot="autocomplete-list"]');
          const ids = (list.getAttribute("aria-labelledby") || "").split(" ").filter(Boolean);
          return [ids.map((id) => document.getElementById(id).textContent.trim()).join(" "),
                  list.hasAttribute("aria-label")];
        })()
      JS
    end
  end
end
