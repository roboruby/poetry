# frozen_string_literal: true

require "test_helper"

module Poetry
  module Charts
    # Fit mode's server side: the option, the first paint (the chart as it
    # draws without fit), the frame's floor and class, the payload the
    # browser lays the chart out from - the text a tick_formatter: wrote
    # and the horizontal category strip's knobs - the wiring, and the
    # features fit refuses at render. The layout itself is the renderer's,
    # proven byte-equal to this engine at the measured size by the fit
    # cases of test/javascript/live_renderer.test.js.
    class FitTest < ViewComponent::TestCase
      ROWS = [
        { month: "January", a: 186, b: 80, err: 10 },
        { month: "February", a: 305, b: 200, err: 10 },
        { month: "March", a: 237, b: 120, err: 10 }
      ].freeze
      CONFIG = { a: { label: "A", color: "var(--chart-1)" }, b: { label: "B", color: "var(--chart-2)" } }.freeze
      NAMES = [
        { name: "Collins, Norris and Nelson", a: 186 },
        { name: "Ortiz Group", a: 305 }
      ].freeze

      # -- the option and the first paint ---------------------------------------

      def test_fit_is_off_by_default_and_leaves_the_markup_alone
        html = line

        assert_nil svg(html)["data-fit"]
        assert_empty html.css('script[data-slot="chart-live-payload"]')
        refute_includes frame(html)["data-controller"].to_s.split, Fit::CONTROLLER
        refute_includes container(html)["class"].split, "min-h-[200px]"
      end

      def test_the_server_draws_a_fit_chart_exactly_as_one_without_fit
        drawn = ->(html) { svg(html).children.reject { |node| node.name == "script" }.map(&:to_html).join }

        assert_equal drawn.call(line), drawn.call(line(fit: true))
        assert_equal svg(line)["viewBox"], svg(line(fit: true))["viewBox"]
      end

      def test_a_fit_chart_is_pending_until_the_browser_lays_it_out
        html = line(fit: true)

        assert_equal "pending", svg(html)["data-fit"]
        assert_includes frame(html)["data-controller"].split, Fit::CONTROLLER
        script = html.css('script[data-slot="chart-live-payload"]').first

        assert_equal "payload", script["data-poetry--charts--fit-target"]
        assert_nil script["data-poetry--charts--live-target"]
        assert_equal 640, JSON.parse(script.text).dig("frame", "width")
      end

      # The floor stays inside the card: max-w-full keeps a 16:9 box from
      # carrying its minimum height into a minimum width wider than the card.
      def test_the_frame_keeps_its_ratio_over_a_200px_floor
        classes = container(line(fit: true))["class"].split

        assert_includes classes, "aspect-video"
        assert_includes classes, "min-h-[200px]"
        assert_includes classes, "max-w-full"
      end

      def test_a_fit_charts_class_lands_on_its_frame_and_wins_a_conflict
        classes = container(line(fit: true, class: "aspect-auto h-[250px] w-[343px]"))["class"].split

        assert_includes classes, "aspect-auto"
        assert_includes classes, "h-[250px]"
        assert_includes classes, "w-[343px]"
        assert_includes classes, "min-h-[200px]"
        refute_includes classes, "aspect-video"
      end

      def test_a_chart_without_fit_keeps_its_frame_as_it_was
        refute_includes container(line(class: "h-[250px]"))["class"].split, "h-[250px]"
      end

      # -- the payload ----------------------------------------------------------

      def test_the_text_a_tick_formatter_wrote_rides_the_payload
        html = line(fit: true) do |chart|
          chart.with_x_axis(data_key: :month, tick_formatter: ->(v) { v[0, 3] })
          chart.with_y_axis(tick_count: 3, tick_formatter: ->(v) { "$#{v.to_i}" })
        end
        labels = payload(html).dig("frame", "fit", "tickLabels")

        assert_equal %w[Jan Feb Mar], labels["category"]
        assert_equal(svg_texts(html, "chart-y-axis"), labels["value"])
        assert_equal(svg_texts(html, "chart-x-axis"), labels["category"])
      end

      def test_only_an_axis_with_a_formatter_sends_its_text
        html = line(fit: true) { |chart| chart.with_x_axis(data_key: :month, tick_formatter: ->(v) { v[0, 3] }) }

        assert_equal ["category"], payload(html).dig("frame", "fit", "tickLabels").keys
      end

      def test_a_chart_with_nothing_formatted_sends_no_fit_knobs
        assert_nil payload(line(fit: true) { |chart| chart.with_x_axis(data_key: :month) })["frame"]["fit"]
      end

      def test_sideways_bars_send_their_formatted_names_untrimmed_and_their_strip
        html = sideways(fit: true, width: 343)
        fit = payload(html).dig("frame", "fit")

        assert_equal(["COLLINS, NORRIS AND NELSON", "ORTIZ GROUP"], fit.dig("tickLabels", "category"))
        assert_equal({ "chars" => 26, "tickMargin" => 8 }, fit["categoryStrip"])
        # The server trims the long name to the strip it drew; the browser
        # trims it again to the strip at the width it measures.
        assert_match(/\ACOLLINS, .*…\z/, svg_texts(html, "chart-y-axis").first)
      end

      def test_upright_bars_send_their_categories_from_the_x_axis
        html = upright(fit: true) { |chart| chart.with_x_axis(data_key: :month, tick_formatter: ->(v) { v[0, 3] }) }

        assert_equal({ "category" => %w[Jan Feb Mar] }, payload(html).dig("frame", "fit", "tickLabels"))
      end

      def test_upright_bars_send_their_value_ticks_from_the_y_axis
        html = upright(fit: true) do |chart|
          chart.with_x_axis(data_key: :month)
          chart.with_y_axis(tick_count: 3, tick_formatter: ->(v) { "#{v.to_i}k" })
        end
        labels = payload(html).dig("frame", "fit", "tickLabels")

        assert_equal ["value"], labels.keys
        assert_equal(svg_texts(html, "chart-y-axis"), labels["value"])
      end

      def test_a_live_chart_without_fit_sends_no_fit_knobs
        html = render_inline(BarChart::Component.new(data: NAMES, config: CONFIG, id: "live-bh", live: true,
                                                     orientation: :horizontal)) do |chart|
          chart.with_y_axis(data_key: :name)
          chart.with_bar(data_key: :a)
        end

        assert_nil payload(html)["frame"]["fit"]
      end

      def test_a_left_margin_given_turns_the_strip_off
        assert_nil payload(sideways(fit: true, margin: { left: 80 })).dig("frame", "fit", "categoryStrip")
      end

      # -- what fit allows and what it refuses ----------------------------------

      def test_value_labels_and_formatters_are_fit_s_alone
        html = line(fit: true) do |chart|
          chart.with_x_axis(data_key: :month, tick_formatter: ->(v) { v[0, 3] })
          chart.with_line(data_key: :b, labels: true)
        end

        assert_equal 3, html.css('[data-slot="chart-labels"] text').size
      end

      def test_a_chart_both_live_and_fit_still_refuses_a_formatter
        error = assert_raises(ArgumentError) do
          line(fit: true, live: true) { |chart| chart.with_x_axis(data_key: :month, tick_formatter: lambda(&:to_s)) }
        end

        assert_match(/live: charts cannot serialize tick_formatter/, error.message)
      end

      def test_live_and_fit_together_wire_one_payload_to_both
        html = line(fit: true, live: true)
        script = html.css('script[data-slot="chart-live-payload"]')

        assert_equal 1, script.size
        assert_equal "payload", script.first["data-poetry--charts--fit-target"]
        assert_equal "payload", script.first["data-poetry--charts--live-target"]
        assert_includes frame(html)["data-controller"].split, "poetry--charts--live"
      end

      def test_error_bars_are_refused
        error = assert_raises(ArgumentError) do
          line(fit: true) do |chart|
            chart.with_line(data_key: :b, error_key: :err)
          end
        end

        assert_equal "fit: charts do not lay out error bars - drop error_key: or render without fit:", error.message
      end

      def test_reference_marks_are_refused
        error = assert_raises(ArgumentError) { line(fit: true) { |chart| chart.with_reference_line(y: 200) } }

        assert_equal "fit: charts do not lay out reference marks - drop them or render without fit:", error.message
      end

      def test_the_zoom_is_refused
        error = assert_raises(ArgumentError) { line(fit: true, live: true, zoom: true) }

        assert_match(/\Afit: charts do not lay out the brush or zoom/, error.message)
      end

      def test_the_brush_is_refused
        error = assert_raises(ArgumentError) { line(fit: true, live: true, &:with_brush) }

        assert_match(/\Afit: charts do not lay out the brush or zoom/, error.message)
      end

      def test_every_live_family_takes_fit
        [AreaChart::Component, LineChart::Component, BarChart::Component].each do |klass|
          assert_includes klass.ancestors, Fit, "#{klass} includes Fit"
          assert klass.has_option_attribute?(:fit), "#{klass} declares fit:"
        end
      end

      # -- the wiring -----------------------------------------------------------

      def test_each_layout_tells_the_tooltip_and_the_entrance
        actions = frame(line(fit: true, &:with_tooltip))["data-action"].split

        assert_includes actions, "poetry--charts--fit:fitted->poetry--charts--tooltip#refresh"
        assert_includes actions, "poetry--charts--fit:fitted->poetry--charts--motion#fitted"
      end

      def test_a_chart_with_no_tooltip_has_no_tooltip_to_tell
        actions = frame(line(fit: true))["data-action"].to_s.split

        refute(actions.any? { |action| action.include?("poetry--charts--tooltip#refresh") })
        refute_includes frame(line(fit: true))["data-controller"].split, "poetry--charts--tooltip"
      end

      def test_a_chart_that_does_not_animate_has_no_entrance_to_hold
        actions = frame(line(fit: true, animate: false, &:with_tooltip))["data-action"].split

        refute(actions.any? { |action| action.include?("poetry--charts--motion#fitted") })
      end

      private

      def line(**, &block)
        chart = LineChart::Component.new(data: ROWS, config: CONFIG, id: "fit", **)
        render_inline(chart) do |c|
          c.with_line(data_key: :a)
          block ? yield(c) : c.with_x_axis(data_key: :month)
        end
      end

      def sideways(**)
        chart = BarChart::Component.new(data: NAMES, config: CONFIG, id: "fit-bh", orientation: :horizontal, **)
        render_inline(chart) do |c|
          c.with_y_axis(data_key: :name, tick_formatter: lambda(&:upcase))
          c.with_bar(data_key: :a)
        end
      end

      def upright(**)
        render_inline(BarChart::Component.new(data: ROWS, config: CONFIG, id: "fit-b", **)) do |c|
          yield c
          c.with_bar(data_key: :a)
        end
      end

      def svg(html) = html.css('[data-slot="chart-svg"]').first

      def frame(html) = svg(html).parent

      def container(html) = html.css('[data-slot="chart"]').first

      def payload(html)
        JSON.parse(html.css('script[data-slot="chart-live-payload"]').first.text)
      end

      def svg_texts(html, slot)
        html.css(%([data-slot="#{slot}"] text)).map(&:text)
      end
    end
  end
end
