# frozen_string_literal: true

module Poetry
  module Eval
    # The routing run's reading of what agents did (protocol and
    # pre-registered predictions: eval/routing.md). Two forms of the usage
    # skill's routing paragraph were run against each other for an agent
    # with a shell and no MCP server: the shipped one sends it to a
    # family's reference file, the other to `bin/poetry show` for one
    # component. This reads each unit's manifest entry (its cost, its
    # trace, the characters its tools handed it) beside what the check
    # finds in its page. Pure: the rake task hands it the manifests and
    # the findings.
    module Routing
      # The routes, shipped first.
      ROUTES = %w[family show].freeze

      # A traced call the belt refused: it asked and nothing ran.
      REFUSED = /\[error: [^\]]*(?:permission|requires approval|not allowed|denied|haven't granted)/i

      # The commands a unit is counted by, each by how its traced call begins.
      COMMANDS = %w[show search start check].to_h do |name|
        [name, %r{\ABash: (?:\./)?bin/poetry\s+#{name}\b}]
      end.freeze

      # A traced read of one of the usage skill's family reference files.
      FAMILY_FILE = %r{\ARead: \.claude/skills/poetry/references/([a-z_]+)\.md}

      # The cost the routed text has to save, as a share of the shipped text's.
      SAVING = 0.20
      # The margin "no more pages with an error" allows, in units, over a route's pooled trials.
      MARGIN = 2

      module_function

      # One unit as the run reads it.
      #
      # @param entry [Hash] the unit's manifest entry
      # @param findings [Hash, nil] what the check finds in its page
      #   (`"errors"`, `"warnings"`, `"design"`), or nil for no page
      # @return [Hash]
      def unit(entry, findings: nil)
        trace = Array(entry["trace"]).grep_v(REFUSED)
        reading = entry["reading"] || {}
        { "cost_usd" => entry["cost_usd"], "turns" => entry["num_turns"], "duration_s" => entry["duration_s"],
          "read_family" => reading["family"], "read_command_line" => reading["command_line"],
          "read_all" => reading["all"],
          "family_files" => trace.filter_map { |line| line[FAMILY_FILE, 1] }.uniq.sort,
          "commands" => COMMANDS.transform_values { |pattern| trace.count { |line| line.match?(pattern) } },
          "errors_left" => findings&.fetch("errors"), "warnings_left" => findings&.fetch("warnings"),
          "design_left" => findings&.fetch("design"),
          "artifact" => entry["artifact"] == true, "error" => entry["error"] }
      end

      # One route's units, pooled over its trials.
      #
      # @param units [Array<Hash>] the units as {.unit} reads them
      # @return [Hash]
      def pool(units)
        ran = units.reject { |one| one["error"] }
        { "units" => units.size, "errored" => units.size - ran.size,
          "cost_usd" => ran.sum { |one| one["cost_usd"].to_f }.round(2),
          "mean_cost_usd" => mean(ran.filter_map { |one| one["cost_usd"] })&.round(3),
          "median_turns" => median(ran.filter_map { |one| one["turns"] }),
          "median_duration_s" => median(ran.filter_map { |one| one["duration_s"] }),
          "mean_read_family" => mean(ran.filter_map { |one| one["read_family"] })&.round,
          "mean_read_command_line" => mean(ran.filter_map { |one| one["read_command_line"] })&.round,
          "mean_read_all" => mean(ran.filter_map { |one| one["read_all"] })&.round,
          "opened_a_family_file" => ran.count { |one| one["family_files"].any? },
          "ran" => COMMANDS.keys.to_h { |name| [name, ran.count { |one| one.dig("commands", name).to_i.positive? }] },
          "pages_with_errors" => ran.count { |one| one["errors_left"].to_i.positive? },
          "errors_left" => ran.sum { |one| one["errors_left"].to_i },
          "warnings_left" => ran.sum { |one| one["warnings_left"].to_i },
          "design_left" => ran.sum { |one| one["design_left"].to_i },
          "no_page" => ran.count { |one| !one["artifact"] } }
      end

      # The run's result: each route pooled, and the predictions.
      #
      # @param units [Hash{String => Array<Hash>}] the units by route
      # @return [Hash]
      def result(units)
        pooled = ROUTES.to_h { |route| [route, pool(units.fetch(route, []))] }
        shipped, routed = pooled.values_at(*ROUTES)
        warnings = [routed, shipped].map { |route| route["warnings_left"] + route["design_left"] }
        { "schema" => "routing-v1", "routes" => pooled,
          "predictions" => {
            "r1_a_unit_costs_a_fifth_less" =>
              both(routed, shipped, "mean_cost_usd") { |new, old| new <= old * (1 - SAVING) },
            "r2_half_the_family_files_read" =>
              both(routed, shipped, "mean_read_family") { |new, old| new <= old / 2.0 },
            "r3_no_more_pages_with_errors" => routed["pages_with_errors"] <= shipped["pages_with_errors"] + MARGIN,
            "r4_no_more_warnings_left" => warnings.first <= (warnings.last * 1.25) + MARGIN
          } }
      end

      # The mean of a list of numbers, or nil for none.
      #
      # @param numbers [Array<Numeric>]
      # @return [Float, nil]
      def mean(numbers) = numbers.empty? ? nil : numbers.sum.to_f / numbers.size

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

      # The block's answer over one measure of the two routes, or nil
      # where either has none.
      def both(routed, shipped, key)
        new = routed[key]
        old = shipped[key]
        new && old ? yield(new, old) : nil
      end
    end
  end
end
