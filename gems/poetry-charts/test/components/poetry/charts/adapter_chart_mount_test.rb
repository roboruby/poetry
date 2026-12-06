# frozen_string_literal: true

require "test_helper"

module Poetry
  module Charts
    # The adapter chart's mount: its scope, its accessible name and the
    # axes its spec carries.
    class AdapterChartMountTest < ViewComponent::TestCase
      ROWS = [{ month: "Jan", a: 100 }, { month: "Feb", a: 400 }].freeze

      # The scope comes from the id, else from the chart's key: (stable
      # across renders), else it is made for the render.
      def test_the_scope_comes_from_the_id_or_the_key_or_is_made_for_the_render
        assert_equal "chart-ad", scope(render_adapter(id: "ad"))
        assert_equal "chart-visits", scope(render_adapter(key: "visits"))
        assert_match(/\Achart-\h+\z/, scope(render_adapter))
      end

      def test_the_mount_is_named_by_the_label_or_by_its_type_and_engine
        assert_equal "Visits", mount(render_adapter(label: "Visits"))["aria-label"]
        assert_equal "Line chart (chartjs)", mount(render_adapter)["aria-label"]
      end

      def test_the_spec_carries_the_axes_given_or_none
        given = spec(render_adapter(axes: { x: { data_key: :month } }))

        assert_equal({ "x" => { "dataKey" => "month" } }, given["axes"])
        assert_empty(spec(render_adapter)["axes"])
      end

      private

      def render_adapter(**)
        render_inline(AdapterChart::Component.new(type: :line, engine: "chartjs", data: ROWS, config: { a: {} },
                                                  series: [{ data_key: :a }], **))
      end

      def scope(html)
        html.at_css('[data-slot="chart"]')["data-chart"]
      end

      def mount(html)
        html.at_css('[data-slot="chart-adapter-mount"]')
      end

      def spec(html)
        JSON.parse(html.at_css('script[data-slot="chart-spec"]').text)
      end
    end
  end
end
