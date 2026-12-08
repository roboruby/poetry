# frozen_string_literal: true

require "date"

module Poetry
  module Ui
    # Reads the date values a calendar-style component accepts (Calendar,
    # DatePicker): a single value as a Date, and a range as its two ends
    # from a Range, a pair, a start and end hash, or one starting value.
    module DateParsing
      private

      # A value as a Date, parsed from text. nil or blank text is no date, as
      # Rails' own date type reads it; a DateTime is its day, as a Time is:
      # days are compared with ==.
      def to_date(value)
        return if value.blank?
        return value.to_date if value.is_a?(Date)

        Date.parse(value.to_s)
      end

      # A preselected range: Date..Date, [start, end], or {start:, end:}. A
      # Range is read by its begin and end, so one with no end starts the
      # span as a single value does.
      def parse_range(value)
        case value
        when Range then [to_date(value.begin), last_day(value)]
        when Array then [to_date(value[0]), to_date(value[1])]
        when Hash
          pair = value.symbolize_keys
          [to_date(pair[:start]), to_date(pair[:end])]
        else
          [to_date(value), nil] # a single value (or none) starts the range
        end
      end

      # A Range's last day. Three dots leave the end out, so the span ends
      # the day before, unless the end falls inside its day: a stay that
      # ends at noon on the 15th still reaches the 15th.
      def last_day(range)
        last = to_date(range.end)
        return last unless last && range.exclude_end?

        within = range.end.respond_to?(:seconds_since_midnight) && range.end.seconds_since_midnight.positive?
        within ? last : last - 1
      end
    end
  end
end
