# frozen_string_literal: true

require "test_helper"

module Poetry
  module Ui
    module DateTimeField
      # A date field that holds a date and a time of day in one control.
      class ComponentTest < ViewComponent::TestCase
        VALUE = "data-poetry--core--date-field-"
        MOMENT = Time.utc(2026, 6, 12, 9, 5, 7)

        def test_it_is_a_datetime_local_input_in_its_own_slots
          root = field(name: "starts_at")

          assert_equal %w[datetime-local starts_at date-time-field-input],
                       root.at_css("input").to_h.values_at("type", "name", "data-slot")
          assert_equal "date-time-field-group", root.at_css("span")["data-slot"]
        end

        def test_a_moment_is_written_to_the_minute_and_with_seconds_when_asked
          short = field(name: "t", value: MOMENT, min: "2026-06-01T00:00", max: MOMENT).at_css("input")
          long = field(name: "t", value: MOMENT, seconds: true).at_css("input")

          assert_equal %w[2026-06-12T09:05 2026-06-01T00:00 2026-06-12T09:05],
                       short.to_h.values_at("value", "min", "max")
          assert_equal "2026-06-12T09:05:07", long["value"]
        end

        def test_the_first_arrow_press_lands_on_the_placeholder_given_or_on_noon_today
          today = travel_to(Time.zone.local(2026, 3, 4, 9)) do
            [{}, { seconds: true }].map { |given| field(name: "t", **given)["#{VALUE}placeholder-value"] }
          end
          given = [{ placeholder_value: MOMENT }, { placeholder_value: MOMENT, seconds: true }].map do |options|
            field(name: "t", **options)["#{VALUE}placeholder-value"]
          end

          assert_equal %w[2026-03-04T12:00 2026-03-04T12:00:00], today
          assert_equal %w[2026-06-12T09:05 2026-06-12T09:05:07], given
        end

        def test_the_controller_is_told_of_seconds_and_a_pinned_hour_cycle_only_when_they_are_set
          plain = field(name: "t")
          set = field(name: "t", seconds: true, hour_cycle: "h12")

          assert_equal [false, false], [plain.key?("#{VALUE}seconds-value"), plain.key?("#{VALUE}hour-cycle-value")]
          assert_equal %w[true h12], [set["#{VALUE}seconds-value"], set["#{VALUE}hour-cycle-value"]]
        end

        private

        # The root of a rendered field.
        def field(**)
          render_inline(Component.new(**)).at_css('[data-slot="date-time-field"]')
        end
      end
    end
  end
end
