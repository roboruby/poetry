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
    # survivor; a run of changed lines or of guarded files does. A mutant
    # that crashes the test files while they load is "errored" to mutineer,
    # with no verdict: here that is a declaration refusing the mutant, so it
    # is counted and not held. A report that holds a second judgement of the
    # survivors (alone.rb) adds a line for each way it went.
    #
    # @param report [Hash] mutineer's JSON report
    # @param held [Boolean] whether a survivor fails the run
    # @param dropped [Array<String>] the test files mutineer dropped from the run
    # @param unlocked [Array<String>] the gems the run took out of the gem's lock (Tree.lock_lost)
    # @return [Verdict] status 0, 1 for survivors where none may be, 3 for a run that measured less than it says
    def judge(report, held:, dropped: [], unlocked: [])
      trouble = problem(report, dropped: dropped, unlocked: unlocked)
      return Verdict.new(3, [counts(report), trouble]) if trouble

      unsettled = unsettled(report)
      unless held && unsettled.positive?
        return Verdict.new(0, [counts(report), *left_out(report), *worst(report), *rejudged(report)])
      end

      Verdict.new(1, [counts(report), *survivors(report), *rejudged(report),
                      "#{unsettled} mutants were not killed where none may be"])
    end

    # Why a run ended with no report. mutineer says it in words of its own,
    # and where the files named have no test to judge them its words are
    # about a flag: a gem with a map leaves some of its code to a test too
    # slow for a mutant, and its settings say which.
    #
    # @param request [Request]
    # @return [String]
    def silent(request)
      left = Settings.unmapped(request.gem, request.sources)
      said = "#{request.gem}: mutineer wrote no report (it says why above)"
      return said if left.empty?

      "#{said}\n#{request.gem}: no test is mapped to #{left.join(", ")}, so no mutant there can be judged: " \
        "#{Settings.path(request.gem).delete_prefix("#{Mutation::ROOT}/")} says which code is, and why the rest is not"
    end

    # @param report [Hash]
    # @param dropped [Array<String>]
    # @param unlocked [Array<String>]
    # @return [String, nil] why the run measured less than it says, when it did
    def problem(report, dropped: [], unlocked: [])
      dropped_tests(dropped) || lost_lock(unlocked) || harness_problem(report)
    end

    # @param report [Hash]
    # @return [Integer] the mutants neither killed nor excused: survivors and timeouts
    def unsettled(report)
      tally(report).values_at("survived", "timeout").sum
    end

    # The lines of a second judgement of a held run's survivors (alone.rb):
    # how many went each way, with their files. A mutant the second run
    # killed is counted killed in the report, and the run does not fail on it.
    #
    # @param report [Hash]
    # @return [Array<String>]
    def rejudged(report)
      judged = report["rejudged"] or return []
      rows = judged.fetch("mutants")
      return ["#{rows.size} were judged again alone, but #{judged["failure"]}: they stand"] if judged["failure"]

      groups = rows.group_by { |row| [row["was"], row["alone"]] }.sort_by { |(_, alone), _| alone == "killed" ? 0 : 1 }
      groups.map { |(was, alone), group| said(was, alone, group) }
    end

    # @param was [String] what the run made of them: "survived" or "timed out"
    # @param alone [String] what the second run made of them
    # @param group [Array<Hash>] the mutants
    # @return [String]
    def said(was, alone, group)
      were = group.size == 1 ? "was" : "were"
      how = case alone
            when "killed" then "#{was} under load and #{were} killed when judged alone"
            when was then "#{was} alone too"
            when "not judged" then "#{was} and #{were} not reached when judged alone"
            else "#{was} under load and #{alone} when judged alone"
            end
      "#{group.size} #{how} (#{group.map { |row| row["file"] }.uniq.join(", ")})"
    end

    # The test files mutineer dropped from a gem's last run: each took longer
    # alone than it is given, or could not be read. A dropped file kills
    # nothing, and the report itself does not name it; mutineer's cache does.
    #
    # @param dir [String] the gem's directory
    # @param cache [String] the run's coverage cache, inside the gem's directory
    # @return [Array<String>]
    def dropped(dir, cache = Mutation::CACHE)
      cache = File.join(dir, cache, "coverage.json")
      File.exist?(cache) ? JSON.parse(File.read(cache)).fetch("failed_test_files", []) : []
    end

    # @param unlocked [Array<String>] the gems the run took out of the gem's lock
    # @return [String, nil] why its kills are not to be trusted, when it took any
    def lost_lock(unlocked)
      return if unlocked.empty?

      "the run wrote the gem's Gemfile.lock again without #{unlocked.size} of its gems (a test started Bundler " \
        "under the run's bundle), so a mutant judged after that may read as killed because nothing loaded; " \
        "the lock is put back"
    end

    # @param dropped [Array<String>]
    # @return [String, nil]
    def dropped_tests(dropped)
      return if dropped.empty?

      "mutineer dropped #{dropped.join(", ")} from the run, so what only they would kill reads as survived"
    end

    # @param report [Hash]
    # @return [Array<String>] a line for the sources mutineer left out, having no test mapped to them
    def left_out(report)
      files, mutants = tally(report).values_at("unpaired_sources", "unpaired_mutants")
      files.zero? ? [] : ["  left out, with no test mapped to them: #{files} files, #{mutants} mutants"]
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
