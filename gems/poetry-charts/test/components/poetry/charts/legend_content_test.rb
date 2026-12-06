# frozen_string_literal: true

require "test_helper"

module Poetry
  module Charts
    # The legend's entries: from the config's colored series, or from the
    # items given, each with its name and its swatch.
    class LegendContentTest < ViewComponent::TestCase
      CONFIG = {
        a: { label: "A", color: "#f00" },
        b: { color: "#0f0" },
        c: { label: "C", theme: { light: "#00f", dark: "#009" } },
        d: { label: "D", theme: { dark: "#999" } },
        e: { label: "E" }
      }.freeze

      # By default every colored series, in config order: a flat color
      # inline, a themed one through the variable the chart writes for both
      # themes, a series without a label by its key, and no swatch for a
      # theme with no light color. A series without a color is left out.
      def test_the_config_gives_the_colored_series
        assert_equal [["A", "background-color: #f00;"], ["b", "background-color: #0f0;"],
                      ["C", "background-color: var(--color-c);"], ["D", nil]],
                     entries(render_legend)
      end

      # Items given: the config's label and color for a key it knows (its
      # label before the item's name, as the legend it ports shows), the
      # name as the key for an item with no key, and the item's own color
      # first.
      def test_the_items_given_are_filled_from_the_config
        items = [{ key: "a" }, { name: "Solo" }, { key: "x", name: "X", color: "#123456" }, { key: "c", name: "Other" },
                 { key: :e }]

        assert_equal [["A", "background-color: #f00;"], ["Solo", nil], ["X", "background-color: #123456;"],
                      ["C", "background-color: var(--color-c);"], ["E", nil]],
                     entries(render_legend(items: items))
      end

      # An item with only a name is keyed by it: a name the config knows
      # takes its label and color, and a toggle button carries the name as
      # the series it toggles.
      def test_an_item_with_only_a_name_is_keyed_by_it
        assert_equal [["A", "background-color: #f00;"]], entries(render_legend(items: [{ name: "a" }]))
        assert_equal ["Solo"], render_legend(items: [{ name: "Solo" }], toggle: true)
          .css('[data-slot="chart-legend-item"]').pluck("data-key")
      end

      def test_a_color_that_is_not_css_safe_is_refused
        error = assert_raises(ArgumentError) { render_legend(items: [{ key: "x", color: "red;}x{" }]) }

        assert_equal 'legend color "red;}x{" is not CSS-safe', error.message
      end

      private

      def render_legend(**)
        render_inline(LegendContent::Component.new(config: CONFIG, **))
      end

      def entries(html)
        html.css('[data-slot="chart-legend-item"]').map do |item|
          [item.text.strip, item.at_css('[data-slot="chart-legend-swatch"]')&.[]("style")]
        end
      end
    end
  end
end
