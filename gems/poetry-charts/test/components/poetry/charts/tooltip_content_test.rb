# frozen_string_literal: true

require "test_helper"

module Poetry
  module Charts
    # The tooltip's box: where its label stands, the shape of each row's
    # swatch, and how a row is keyed, named, colored and valued.
    class TooltipContentTest < ViewComponent::TestCase
      CONFIG = { a: { label: "Alpha", color: "var(--chart-1)" }, b: { label: "Beta" } }.freeze
      ONE = [{ key: :a, value: 1 }].freeze
      TWO = [{ key: :a, value: 1 }, { key: :b, value: 2 }].freeze

      # The label stands above the rows, except in a single row with a line
      # or dashes, where it is nested beside the swatch and the value sits
      # at the bottom to read with it.
      def test_the_label_is_nested_only_in_a_single_row_with_a_line_or_dashes
        { [ONE, :dot] => false, [ONE, :line] => true, [ONE, :dashed] => true, [TWO, :dashed] => false,
          [TWO, :line] => false }.each do |(items, indicator), nested|
          html = tip(items, label: "a", indicator:)
          where = "#{items.length} row(s), #{indicator}"

          assert_equal 1, html.css('[data-slot="chart-tooltip-label"]').length, where
          nested_label = html.css('[data-slot="chart-tooltip-item"] [data-slot="chart-tooltip-label"]')

          assert_equal nested, nested_label.any?, where
          assert_includes classes(html.css('[data-slot="chart-tooltip-name"]').first.parent.parent),
                          nested ? "items-end" : "items-center", where
        end
      end

      # The label is named through the config.
      def test_the_label_is_named_through_the_config_unless_hidden_or_absent
        assert_equal "Alpha", tip(ONE, label: "a").css('[data-slot="chart-tooltip-label"]').text
        assert_empty tip(ONE, label: "a", hide_label: true).css('[data-slot="chart-tooltip-label"]')
        assert_empty tip(ONE).css('[data-slot="chart-tooltip-label"]')
      end

      # A dot's row centers it; a line or dashes stretch beside the row.
      def test_a_row_centers_its_swatch_only_for_a_dot
        assert_includes classes(row(tip(TWO))), "items-center"
        assert_includes classes(row(tip(TWO))), "cn-chart-tooltip-row"
        refute_includes classes(row(tip(TWO, indicator: :line))), "items-center"
        assert_includes classes(row(tip(TWO, indicator: :line))), "cn-chart-tooltip-row"
        refute_includes classes(row(tip(TWO, indicator: :dashed))), "items-center"
      end

      # A dot is a square, a line a thin bar, dashes a dashed border; the
      # dashes nested beside a label gain a margin to line up with it.
      def test_each_swatch_has_its_shape
        assert_includes classes(swatch(tip(TWO))), "h-2.5"
        assert_includes classes(swatch(tip(TWO, indicator: :line))), "w-1"
        assert_includes classes(swatch(tip(TWO, indicator: :dashed))), "border-dashed"
        assert_includes classes(swatch(tip(ONE, label: "a", indicator: :dashed))), "my-0.5"
        refute_includes classes(swatch(tip(TWO, indicator: :dashed))), "my-0.5"
        refute_includes classes(swatch(tip(ONE, label: "a", indicator: :line))), "my-0.5"
        assert_includes classes(swatch(tip(TWO))), "shrink-0"
      end

      def test_hidden_swatches_are_not_drawn
        assert_empty tip(TWO, hide_indicator: true).css('[data-slot="chart-tooltip-indicator"]')
      end

      # A row is keyed by its key, else its name, else "value", and named
      # through the config, else by its name, else by its key.
      def test_a_row_is_keyed_and_named
        html = tip([{ key: :a, value: 1 }, { name: "Named", value: 2 }, { value: 3 }])

        assert_equal %w[a Named value], html.css('[data-slot="chart-tooltip-item"]').pluck("data-key")
        assert_equal %w[Alpha Named value], html.css('[data-slot="chart-tooltip-name"]').map(&:text)
      end

      # The row's own color, else its series' color in the config; a series
      # the config gives no color, or does not name, has no swatch color.
      def test_a_swatch_takes_the_rows_color_then_the_configs
        html = tip([{ key: :c, color: "#123456", value: 1 }, { key: :a, value: 2 }, { key: :b, value: 3 },
                    { key: :d, value: 4 }])

        assert_equal ["--color-bg: #123456; --color-border: #123456;",
                      "--color-bg: var(--chart-1); --color-border: var(--chart-1);", nil, nil],
                     html.css('[data-slot="chart-tooltip-indicator"]').pluck("style")
      end

      def test_a_row_color_that_could_break_out_of_its_style_is_refused
        error = assert_raises(ArgumentError) { tip([{ key: :a, color: "red;}x{", value: 1 }]) }

        assert_equal 'tooltip item color "red;}x{" is not CSS-safe', error.message
      end

      # Numbers are written with thousands separators; text as it is given
      # (a year stays a year); a row with no value writes none.
      def test_a_value_is_written_as_a_number_or_as_given
        html = tip([{ key: :a, value: 1234 }, { key: :b, value: 1234.5 }, { key: :c, value: "2024" }, { key: :d }])

        assert_equal %w[1,234 1,234.5 2024], html.css('[data-slot="chart-tooltip-value"]').map(&:text)
        assert_equal 4, html.css('[data-slot="chart-tooltip-item"]').length
      end

      private

      def tip(items, **)
        render_inline(TooltipContent::Component.new(config: CONFIG, items:, **))
      end

      def row(html)
        html.css('[data-slot="chart-tooltip-item"]').first
      end

      def swatch(html)
        html.css('[data-slot="chart-tooltip-indicator"]').first
      end

      def classes(node)
        node["class"].split
      end
    end
  end
end
