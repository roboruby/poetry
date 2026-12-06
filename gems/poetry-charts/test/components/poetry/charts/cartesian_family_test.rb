# frozen_string_literal: true

require "test_helper"

module Poetry
  module Charts
    # The slots the cartesian families share, by what they draw: the grid's
    # rules and the two axes' ticks. Worked out by hand on a box of 610 by
    # 300 with an x axis, where the plot runs from 5 to 605 and from 5 to
    # 265, the three categories stand at 5, 305 and 605, and the five ticks
    # of a domain of 0 to 400 lie at 265, 200, 135, 70 and 5. Both sides
    # are set to the default 5, so the room the end labels get when a side
    # is left out does not move the plot.
    class CartesianFamilyTest < ViewComponent::TestCase
      ROWS = [{ month: "Jan", a: 100 }, { month: "Feb", a: 400 }, { month: "Mar", a: 200 }].freeze
      CONFIG = { a: { label: "A", color: "var(--chart-1)" } }.freeze

      def test_a_grid_rules_the_plot_at_each_tick_and_no_category
        grid = chart(&:with_grid).css('[data-slot="chart-grid"]').first

        assert_equal "true", grid["aria-hidden"]
        assert_equal [%w[5 605 265 265], %w[5 605 200 200], %w[5 605 135 135], %w[5 605 70 70], %w[5 605 5 5]],
                     rules(grid)
      end

      def test_a_grid_asked_for_its_columns_alone_rules_each_category
        grid = chart { |line| line.with_grid(vertical: true, horizontal: false) }.css('[data-slot="chart-grid"]').first

        assert_equal [%w[5 5 5 265], %w[305 305 5 265], %w[605 605 5 265]], rules(grid)
      end

      def test_a_chart_with_no_grid_draws_none
        assert_empty chart.css('[data-slot="chart-grid"]')
      end

      def test_the_category_axis_names_each_category_as_it_is_or_as_formatted
        short = chart { |line| line.with_x_axis(data_key: :month, tick_formatter: ->(month) { month[0] }) }

        assert_equal %w[Jan Feb Mar], ticks(chart, "chart-x-axis")
        assert_equal %w[J F M], ticks(short, "chart-x-axis")
      end

      # The value axis asks for three ticks unless told otherwise, and the
      # plot gives up 60 on the left for them.
      def test_the_value_axis_shows_three_ticks_unless_asked_for_more
        three = chart(&:with_y_axis)
        five = chart { |line| line.with_y_axis(tick_count: 5, tick_formatter: ->(value) { "$#{value.to_i}" }) }

        assert_equal %w[0 200 400], ticks(three, "chart-y-axis")
        assert_equal %w[$0 $100 $200 $300 $400], ticks(five, "chart-y-axis")
        assert_empty chart.css('[data-slot="chart-y-axis"]')
      end

      private

      def chart(&block)
        render_inline(LineChart::Component.new(data: ROWS, config: CONFIG, id: "family", width: 610,
                                               height: 300, margin: { left: 5, right: 5 })) do |line|
          line.with_x_axis(data_key: :month)
          block&.call(line)
          line.with_line(data_key: :a)
        end
      end

      def rules(grid)
        grid.css("line").map { |line| [line["x1"], line["x2"], line["y1"], line["y2"]] }
      end

      def ticks(html, slot)
        html.css(%([data-slot="#{slot}"] text)).map { |text| text.text.strip }
      end
    end
  end
end
