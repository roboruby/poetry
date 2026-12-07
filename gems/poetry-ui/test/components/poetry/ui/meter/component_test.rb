# frozen_string_literal: true

require "test_helper"

module Poetry
  module Ui
    module Meter
      class ComponentTest < ViewComponent::TestCase
        def render_meter(**)
          render_inline(Component.new(label: "Storage used", **))
          Nokogiri::HTML5.fragment(rendered_content).at_css('[data-slot="meter"]')
        end

        def aria(meter)
          meter.to_h.slice("role", "aria-valuemin", "aria-valuemax", "aria-valuenow", "aria-label")
        end

        # A range that does not start at zero: the readout and the bar are
        # the share of the range, never the raw value.
        def test_the_readout_and_the_bar_are_the_share_of_the_range
          meter = render_meter(value: 30, min: 20, max: 60)

          assert_equal({ "role" => "meter", "aria-valuemin" => "20", "aria-valuemax" => "60",
                         "aria-valuenow" => "30", "aria-label" => "Storage used" }, aria(meter))
          assert_equal "Storage used", meter.at_css('[data-slot="meter-label"]').text
          assert_equal "25%", meter.at_css('[data-slot="meter-value"]').text
          assert_equal "width: 25.0%", meter.at_css('[data-slot="meter-indicator"]')["style"]
        end

        def test_the_bar_is_an_empty_element_inside_the_track
          indicator = render_meter(value: 30).at_css('[data-slot="meter-track"] > [data-slot="meter-indicator"]')

          assert indicator
          assert_empty indicator.children
        end

        def test_a_value_past_either_end_is_held_at_that_end
          above = render_meter(value: 90, min: 20, max: 60)
          below = render_meter(value: 5, min: 20, max: 60)

          assert_equal ["60", "100%", "width: 100.0%"],
                       [above["aria-valuenow"], above.at_css('[data-slot="meter-value"]').text,
                        above.at_css('[data-slot="meter-indicator"]')["style"]]
          assert_equal ["20", "0%", "width: 0.0%"],
                       [below["aria-valuenow"], below.at_css('[data-slot="meter-value"]').text,
                        below.at_css('[data-slot="meter-indicator"]')["style"]]
        end

        def test_value_text_replaces_the_percentage
          meter = render_meter(value: 3, max: 4, value_text: "3 of 4 seats")

          assert_equal "3 of 4 seats", meter.at_css('[data-slot="meter-value"]').text
          refute meter.key?("aria-valuetext"), "ARIA 1.2 deprecated aria-valuetext on role=meter"
        end

        def test_show_value_false_leaves_the_readout_out
          meter = render_meter(value: 30, show_value: false)

          assert_nil meter.at_css('[data-slot="meter-value"]')
          assert meter.at_css('[data-slot="meter-indicator"]'), "the bar still renders"
        end

        def test_a_blank_label_raises
          error = assert_raises(ArgumentError) { render_inline(Component.new(value: 1, label: "  ")) }

          assert_equal "Meter requires label: (the meter's accessible name)", error.message
        end

        # A range of no width has no share to show.
        def test_a_max_that_does_not_exceed_min_raises
          [20, 10].each do |max|
            error = assert_raises(ArgumentError) { render_meter(value: 20, min: 20, max: max) }

            assert_equal "Meter max: must exceed min:", error.message
          end
        end
      end
    end
  end
end
