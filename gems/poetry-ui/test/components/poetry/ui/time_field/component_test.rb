# frozen_string_literal: true

require "test_helper"

module Poetry
  module Ui
    module TimeField
      # A date field that holds a time of day: the native input's type, the
      # wire format, and what the controller is told about seconds and the
      # hour cycle.
      class ComponentTest < ViewComponent::TestCase
        VALUE = "data-poetry--core--date-field-"
        NOON = Time.utc(2026, 6, 12, 9, 5, 7)

        def test_it_is_a_time_input_in_its_own_slots
          root = field(name: "starts_at")

          assert_equal %w[time starts_at time-field-input],
                       root.at_css("input").to_h.values_at("type", "name", "data-slot")
          assert_equal "time-field-group", root.at_css("span")["data-slot"]
        end

        def test_a_time_is_written_in_hours_and_minutes_and_with_seconds_when_asked
          short = field(name: "t", value: NOON, min: "08:00", max: NOON).at_css("input")
          long = field(name: "t", value: NOON, seconds: true).at_css("input")

          assert_equal %w[09:05 08:00 09:05], short.to_h.values_at("value", "min", "max")
          assert_equal "09:05:07", long["value"]
        end

        def test_the_first_arrow_press_lands_on_the_placeholder_given_or_on_noon
          given = [{}, { seconds: true }, { placeholder_value: NOON }, { placeholder_value: NOON, seconds: true },
                   { placeholder_value: "07:30" }]
          placeholders = given.map { |options| field(name: "t", **options)["#{VALUE}placeholder-value"] }

          assert_equal %w[12:00 12:00:00 09:05 09:05:07 07:30], placeholders
        end

        def test_the_controller_is_told_of_seconds_and_a_pinned_hour_cycle_only_when_they_are_set
          plain = field(name: "t")
          set = field(name: "t", seconds: true, hour_cycle: "h23")

          assert_equal [false, false], [plain.key?("#{VALUE}seconds-value"), plain.key?("#{VALUE}hour-cycle-value")]
          assert_equal %w[true h23], [set["#{VALUE}seconds-value"], set["#{VALUE}hour-cycle-value"]]
        end

        private

        # The root of a rendered field.
        def field(**)
          render_inline(Component.new(**)).at_css('[data-slot="time-field"]')
        end
      end
    end
  end
end
