# frozen_string_literal: true

module Mutation
  # What a finished run means: mutineer's JSON report, read for the line to
  # print and the exit status.
  module Reading
    # The share of mutants that may time out before the run means nothing.
    TIMEOUTS_ALLOWED = 0.05
    # A file with this many survivors and no mutant killed was loaded after
    # its mutants (see boot.rb), not left untested.
    NEVER_KILLED = 10
    # How a run ended: the exit status and the lines to print.
    Verdict = Struct.new(:status, :lines)

    module_function

    # Reads a finished report. A whole run is a report and never fails on a
    # survivor; a run of changed lines does. A mutant that crashes the test
    # files while they load is "errored" to mutineer, with no verdict: here
    # that is a declaration refusing the mutant, so it is counted and not held.
    #
    # @param report [Hash] mutineer's JSON report
    # @param since [Boolean] whether the run was of changed lines
    # @return [Verdict] status 0, 1 for survivors on changed lines, 3 for a run that measured nothing
    def judge(report, since:)
      problem = harness_problem(report)
      return Verdict.new(3, [counts(report), problem]) if problem

      unsettled = tally(report).values_at("survived", "timeout").sum
      return Verdict.new(0, [counts(report), *worst(report)]) unless since && unsettled.positive?

      Verdict.new(1, [counts(report), *survivors(report), "#{unsettled} mutants on the changed lines were not killed"])
    end

    # @param report [Hash]
    # @return [Array<String>] one line for each survivor
    def survivors(report)
      report.fetch("survivors", []).map { |m| "  survived #{m["file"]}:#{m["line"]} #{m["operator"]}" }
    end

    # @param report [Hash]
    # @return [Hash{String => Integer}] the summary's counts, zero for one it does not hold
    def tally(report)
      Hash.new(0).merge(report.fetch("summary").select { |_key, value| value.is_a?(Integer) })
    end

    # @param report [Hash]
    # @return [String, nil] why the run measured nothing, when it did not
    def harness_problem(report)
      late = report.fetch("per_source", []).select { |row| row["killed"].zero? && row["survived"] >= NEVER_KILLED }
      files = late.map { |row| row["file"] }.join(", ")
      return "no mutant was killed in #{files}: loaded after the mutant?" if late.any?

      timeouts, attempted = tally(report).values_at("timeout", "attempted")
      return unless timeouts > attempted * TIMEOUTS_ALLOWED

      "#{timeouts} of #{attempted} mutants timed out: too many for the rest to mean much"
    end

    # @param report [Hash]
    # @return [String] the run in one line
    def counts(report)
      numbers = tally(report).slice(*%w[total killed survived no_coverage errored timeout]).transform_keys(&:to_sym)
      format("%<total>d mutants, %<killed>d killed, %<survived>d survived, %<no_coverage>d no test reaches, " \
             "%<errored>d errored, %<timeout>d timed out, score %<score>s",
             total: 0, killed: 0, survived: 0, no_coverage: 0, errored: 0, timeout: 0, **numbers,
             score: report.dig("summary", "score").inspect)
    end

    # The files with the most survivors, for a whole run's report.
    #
    # @param report [Hash]
    # @return [Array<String>]
    def worst(report)
      rows = report.fetch("per_source", []).select { |row| row["survived"].positive? }
      rows.max_by(5) { |row| row["survived"] }.map { |row| "  #{row["survived"]} survived in #{row["file"]}" }
    end
  end
end
