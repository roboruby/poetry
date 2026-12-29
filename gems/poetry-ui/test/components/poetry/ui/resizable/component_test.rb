# frozen_string_literal: true

require "test_helper"

module Poetry
  module Ui
    module Resizable
      # The group's render contract at its edges; the splitter's moves are
      # proven in a browser and in poetry-core's own tests.
      class ComponentTest < ViewComponent::TestCase
        def render_group(component = Component.new, &block)
          block ||= lambda { |group|
            group.with_panel(default_size: 25, min_size: 15, max_size: 40, classes: "bg-muted") { "sidebar" }
            group.with_panel { "content" }
          }
          render_inline(component, &block)
        end

        def test_a_panel_says_its_bounds_and_wears_its_classes_only_when_given_them
          component = Component.new
          sidebar, content = render_group(component).css('[data-slot="resizable-panel"]')

          assert_equal ["15", "40", "#{component.css(:panel)} bg-muted", "flex: 25 1 0px"],
                       sidebar.to_h.values_at("data-min-size", "data-max-size", "class", "style")
          assert_empty(%w[data-min-size data-max-size] & content.keys)
          assert_equal [component.css(:panel), "flex: 75.0 1 0px"], content.to_h.values_at("class", "style")
        end

        def test_a_handle_reports_the_panel_before_it_within_that_panels_bounds
          html = render_group do |group|
            group.with_panel(default_size: 25, min_size: 15, max_size: 40) { "sidebar" }
            group.with_panel(default_size: 33) { "content" }
            group.with_panel(default_size: 42) { "inspector" }
          end
          first, second = html.css('[data-slot="resizable-handle"]')
          panels = html.css('[data-slot="resizable-panel"]').map { |panel| panel["id"] }

          assert_equal ["25", "15", "40", panels[0]],
                       first.to_h.values_at("aria-valuenow", "aria-valuemin", "aria-valuemax", "aria-controls")
          assert_equal ["33", "10", "90", panels[1]],
                       second.to_h.values_at("aria-valuenow", "aria-valuemin", "aria-valuemax", "aria-controls")
        end

        def test_a_handle_says_the_share_its_panel_is_drawn_at
          said = lambda do |*sizes|
            html = render_group { |group| sizes.each { |size| group.with_panel(default_size: size) { "panel" } } }
            html.css('[data-slot="resizable-handle"]').map { |handle| handle["aria-valuenow"] }
          end

          assert_equal ["25"], said.call(25, nil)
          assert_equal %w[50 25], said.call(50, nil, nil)
          assert_equal ["67"], said.call(100, nil), "with nothing left, an even share beside them"
          assert_equal ["50"], said.call(100, 100)
          assert_equal %w[17 33], said.call(10, 20, 30)
          assert_equal %w[33 33], said.call(nil, nil, nil)
          assert_equal ["40"], said.call(40, 60)
          assert_equal ["0"], said.call(0, 0)
          assert_equal ["49"], said.call(49.46875, 50.40625), "percentages a hair off 100 are said as they are"
          assert_equal ["50"], said.call(49.4, 50), "and no more than a hair"
        end

        def test_panels_with_no_size_share_what_the_others_leave
          drawn = lambda do |*sizes|
            html = render_group { |group| sizes.each { |size| group.with_panel(default_size: size) { "panel" } } }
            html.css('[data-slot="resizable-panel"]').map { |panel| panel["style"][/flex: (\S+)/, 1].to_f }
          end

          assert_equal [25, 75], drawn.call(25, nil)
          assert_equal [35, 30, 35], drawn.call(nil, 30, nil)
          assert_equal [33.33, 33.33, 33.33], drawn.call(nil, nil, nil)
          assert_equal [99.5, 0.5], drawn.call(99.5, nil)
          assert_equal [60, 40, 33.33], drawn.call(60, 40, nil), "an even share where nothing is left"
          assert_equal [150, 50], drawn.call(150, nil)
        end

        def test_a_handle_crosses_the_groups_axis_and_shows_its_grip_when_asked
          side_by_side = render_group.at_css('[data-slot="resizable-handle"]')
          stacked = render_group(Component.new(direction: :vertical, grip: true))

          assert_equal "vertical", side_by_side["aria-orientation"]
          assert_empty side_by_side.element_children
          assert_equal "horizontal", stacked.at_css('[data-slot="resizable-handle"]')["aria-orientation"]
          assert_equal 1, stacked.at_css('[data-slot="resizable-handle"]').element_children.size
          assert_equal "vertical", stacked.at_css('[data-slot="resizable-panel-group"]')["data-orientation"]
        end

        def test_every_panels_id_hangs_from_one_made_for_the_group
          ids = render_group.css('[data-slot="resizable-panel"]').map { |panel| panel["id"] }

          assert_match(/\Apoetry-resizable-\h+-panel-0\z/, ids.first)
          assert_equal ids.first.sub(/0\z/, "1"), ids.last
        end

        def test_a_group_takes_two_panels_or_more_each_with_content
          message = "Resizable requires at least two with_panel declarations"

          assert_equal message, assert_raises(ArgumentError) { render_inline(Component.new) }.message
          assert_equal(message, assert_raises(ArgumentError) do
            render_inline(Component.new) { |group| group.with_panel { "only" } }
          end.message)
          assert_match(/requires a content block/, assert_raises(ArgumentError) do
            render_inline(Component.new, &:with_panel)
          end.message)
        end

        def test_an_unknown_direction_is_refused
          assert_raises(ArgumentError) { render_group(Component.new(direction: :diagonal)) }
        end
      end
    end
  end
end
