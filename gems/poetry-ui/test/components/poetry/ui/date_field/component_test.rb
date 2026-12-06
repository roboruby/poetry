# frozen_string_literal: true

require "test_helper"

module Poetry
  module Ui
    module DateField
      # The native input is the form value with or without JavaScript, so
      # what a form needs is on it: the date, its bounds and its states.
      # The root and the segment row repeat the states a theme styles.
      class ComponentTest < ViewComponent::TestCase
        VALUE = "data-poetry--core--date-field-"

        def test_a_bare_field_is_a_date_input_with_its_name_and_nothing_else
          root, group, input = parts(name: "due_on")
          optional = %w[value min max aria-label aria-invalid aria-describedby required disabled readonly]

          assert_equal %w[date due_on], [input["type"], input["name"]]
          assert_equal(%w[date-field date-field-group date-field-input],
                       [root, group, input].map { |part| part["data-slot"] })
          assert_empty(optional.select { |name| input.key?(name) })
          assert_empty(%w[data-disabled data-invalid aria-label aria-disabled].select do |name|
            root.key?(name) || group.key?(name)
          end)
          assert_equal [Style.css, Style.css(:group), "group"], [root["class"], group["class"], group["role"]]
        end

        # The segments are read as one group under the field's name, and a
        # disabled field's group says it is disabled before its segments do.
        def test_the_segment_row_is_a_group_named_by_the_label_and_disabled_with_the_field
          named = parts(name: "d", label: "Event date")[1]
          disabled = parts(name: "d", label: "Due on", disabled: true)[1]
          [TimeField::Component, DateTimeField::Component].each do |kind|
            row = render_inline(kind.new(name: "t", label: "Doors open", disabled: true)).at_css("[role=group]")

            assert_equal ["Doors open", "true"], row.to_h.values_at("aria-label", "aria-disabled"), kind.name
          end

          assert_equal ["group", "Event date", nil], named.to_h.values_at("role", "aria-label", "aria-disabled")
          assert_equal ["group", "Due on", "true"], disabled.to_h.values_at("role", "aria-label", "aria-disabled")
        end

        def test_a_date_or_a_string_is_written_as_an_iso_date_and_each_bound_alone
          input = parts(name: "d", value: Date.new(2026, 6, 12), min: "2026-06-01", max: Date.new(2026, 6, 30)).last
          earliest = parts(name: "d", min: Date.new(2026, 6, 1)).last
          latest = parts(name: "d", max: "2026-06-30").last

          assert_equal %w[2026-06-12 2026-06-01 2026-06-30], [input["value"], input["min"], input["max"]]
          assert_equal ["2026-06-01", nil], [earliest["min"], earliest["max"]]
          assert_equal [nil, "2026-06-30"], [latest["min"], latest["max"]]
        end

        def test_the_states_are_on_the_input_and_the_two_a_theme_styles_on_the_root_and_the_row
          root, group, input = parts(name: "d", required: true, disabled: true, readonly: true, invalid: true)

          assert_equal([true, true, true], %w[required disabled readonly].map { |name| input.key?(name) })
          assert_equal(["", "", "", ""],
                       [root, group].flat_map { |part| [part["data-disabled"], part["data-invalid"]] })
        end

        # A disabled control is out of the form: nothing about it is announced as wrong.
        def test_an_invalid_field_says_so_unless_it_is_disabled
          said = [{ invalid: true }, { invalid: true, disabled: true }, { disabled: true }, {}].map do |states|
            parts(name: "d", **states).last["aria-invalid"]
          end

          assert_equal ["true", nil, nil, nil], said
        end

        def test_a_label_names_the_row_and_the_input_and_the_hint_describes_the_input
          _root, group, input = parts(name: "d", id: "due", label: "Due date", described_by: "due-hint")

          assert_equal ["Due date", "Due date", "due-hint", "due"],
                       [group["aria-label"], input["aria-label"], input["aria-describedby"], input["id"]]
        end

        def test_a_blank_label_or_hint_id_is_no_attribute
          _root, group, input = parts(name: "d", label: " ", described_by: "")

          assert_equal [false, false, false],
                       [group.key?("aria-label"), input.key?("aria-label"), input.key?("aria-describedby")]
        end

        def test_a_moment_is_written_as_its_date
          input = parts(name: "d", value: Time.utc(2026, 6, 12, 23, 59), min: DateTime.new(2026, 6, 1, 8)).last

          assert_equal %w[2026-06-12 2026-06-01], [input["value"], input["min"]]
        end

        def test_the_first_arrow_press_lands_on_the_placeholder_given_or_on_today
          given = [Date.new(2026, 1, 2), "2026-01-02"].map do |placeholder|
            parts(name: "d", placeholder_value: placeholder).first["#{VALUE}placeholder-value"]
          end
          today = travel_to(Time.zone.local(2026, 3, 4, 9)) { parts(name: "d").first["#{VALUE}placeholder-value"] }

          assert_equal %w[2026-01-02 2026-01-02 2026-03-04], [*given, today]
        end

        def test_the_controller_is_told_the_locale_only_when_one_is_pinned
          pinned = parts(name: "d", locale: "pt-PT").first
          free = parts(name: "d").first

          assert_equal ["pt-PT", false], [pinned["#{VALUE}locale-value"], free.key?("#{VALUE}locale-value")]
        end

        def test_the_segments_names_and_placeholders_reach_the_controller_as_json
          root = parts(name: "d").first
          names = JSON.parse(root["#{VALUE}labels-value"])
          placeholders = JSON.parse(root["#{VALUE}placeholders-value"])

          assert_equal %w[empty year month day hour minute second dayPeriod], names.keys
          assert_equal [I18n.t("poetry.date_field.empty"), I18n.t("poetry.date_field.day_period")],
                       names.values_at("empty", "dayPeriod")
          assert_equal %w[year month day hour minute second], placeholders.keys
          assert_equal I18n.t("poetry.date_field.placeholder_year"), placeholders["year"]
          assert_empty((names.values + placeholders.values).reject { |text| text.is_a?(String) && text.present? })
        end

        private

        # The root, the segment row and the native input of a field.
        def parts(**)
          root = render_inline(Component.new(**)).at_css('[data-slot="date-field"]')
          [root, root.at_css('[data-slot="date-field-group"]'), root.at_css("input")]
        end
      end
    end
  end
end
