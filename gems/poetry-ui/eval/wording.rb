# frozen_string_literal: true

module Poetry
  module Eval
    # The check-wording run's reading of what agents did (protocol and
    # pre-registered predictions: eval/wording.md). Two wordings of the
    # last-action rule were run against each other for an agent with a
    # shell and no MCP server; this reads each unit's ordered tool calls
    # (the manifest's "trace") for whether it checked, with which command,
    # and whether the check came after its last write. Pure: the rake task
    # hands it the manifests and the errors left in each page.
    module Wording
      # A shell command that runs the check, by the wording that names it.
      CHECKS = {
        "poetry" => %r{\ABash: (?:\./)?bin/poetry\s+(?:check|lint)\b},
        "rails" => %r{\ABash: (?:\./)?bin/rails\s+["']?poetry:check}
      }.freeze

      # The wordings, earlier first.
      WORDINGS = %w[rails poetry].freeze

      # A traced call the belt refused: it asked and nothing ran.
      REFUSED = /\[error: [^\]]*(?:permission|requires approval|not allowed|denied|haven't granted)/i

      # The margin "no worse" allows, in units, over a wording's pooled trials.
      MARGIN = 2

      module_function

      # Which check a traced call is, or nil. A call the belt refused is
      # none: the check did not run.
      #
      # @param line [String] one line of a unit's trace
      # @return [String, nil] "poetry", "rails" or nil
      def check(line)
        return nil if line.match?(REFUSED)

        CHECKS.find { |_name, pattern| line.match?(pattern) }&.first
      end

      # One unit as the run reads it.
      #
      # @param entry [Hash] the unit's manifest entry
      # @param errors [Integer, nil] the errors the check finds in its page
      # @return [Hash]
      def unit(entry, errors: nil)
        trace = Array(entry["trace"])
        checks = trace.each_index.select { |index| check(trace[index]) }
        wrote = trace.rindex { |line| line.start_with?("Write") && !line.match?(REFUSED) }
        { "checked" => checks.any?,
          "checked_last" => checks.any? && !wrote.nil? && checks.last > wrote,
          "commands" => checks.map { |index| check(trace[index]) }.uniq.sort,
          "checks" => checks.size,
          "errors_left" => errors,
          "turns" => entry["num_turns"], "cost_usd" => entry["cost_usd"], "duration_s" => entry["duration_s"],
          "artifact" => entry["artifact"] == true, "error" => entry["error"] }
      end

      # One wording's units, pooled over its trials.
      #
      # @param units [Array<Hash>] the units as {.unit} reads them
      # @return [Hash]
      def pool(units)
        ran = units.reject { |one| one["error"] }
        { "units" => units.size, "errored" => units.size - ran.size,
          "checked" => ran.count { |one| one["checked"] },
          "checked_last" => ran.count { |one| one["checked_last"] },
          "by_command" => ran.flat_map { |one| one["commands"] }.tally,
          "pages_with_errors" => ran.count { |one| one["errors_left"].to_i.positive? },
          "errors_left" => ran.sum { |one| one["errors_left"].to_i },
          "median_duration_s" => median(ran.filter_map { |one| one["duration_s"] }),
          "median_turns" => median(ran.filter_map { |one| one["turns"] }),
          "cost_usd" => ran.sum { |one| one["cost_usd"].to_f }.round(2) }
      end

      # The run's result: each wording pooled, and the three predictions.
      #
      # @param units [Hash{String => Array<Hash>}] the units by wording
      # @return [Hash]
      def result(units)
        pooled = WORDINGS.to_h { |wording| [wording, pool(units.fetch(wording, []))] }
        earlier, shipped = pooled.values_at(*WORDINGS)
        { "schema" => "wording-v1", "wordings" => pooled,
          "predictions" => {
            "p1_checks_last_no_less_often" => shipped["checked_last"] >= earlier["checked_last"] - MARGIN,
            "p2_no_more_pages_with_errors" => shipped["pages_with_errors"] <= earlier["pages_with_errors"] + MARGIN,
            "p3_a_unit_takes_less_time" => both(shipped, earlier) { |new, old| new < old }
          } }
      end

      # The middle of a list of numbers, or nil for none.
      #
      # @param numbers [Array<Numeric>]
      # @return [Numeric, nil]
      def median(numbers)
        sorted = numbers.sort
        return nil if sorted.empty?

        middle = sorted.size / 2
        sorted.size.odd? ? sorted[middle] : ((sorted[middle - 1] + sorted[middle]) / 2.0).round(1)
      end

      # The block's answer over the two wordings' median durations, or nil
      # where either has none.
      def both(shipped, earlier)
        new = shipped["median_duration_s"]
        old = earlier["median_duration_s"]
        new && old ? yield(new, old) : nil
      end
    end
  end
end
