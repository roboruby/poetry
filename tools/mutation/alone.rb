# frozen_string_literal: true

module Mutation
  # A second judgement of the mutants a held run did not kill, before they
  # fail it. On a loaded machine a mutant can stand that its tests kill: of
  # nine survivors of one guarded run of poetry-ui, a run of their file
  # alone killed eight. So when a run of changed lines or of guarded files
  # ends with survivors or timeouts, mutineer judges just those mutants once
  # more: in a run of only their files and of the tests that ran a line of
  # them, with every other mutant of those files ignored by its id, with few
  # workers, and with a coverage cache of its own, so the cache of the run
  # stays as it was. A mutant fails the run only if that run does not kill
  # it either.
  #
  # The run's report is then the two merged (merge.rb): what the second run
  # killed is counted as killed, and a `rejudged` entry names each mutant
  # judged again and how it ended. The first report is kept beside it
  # (FIRST), and the second in the cache of its own (CACHE).
  module Alone
    # Workers of the second run: few, so it does not load the machine as the
    # run did, and more than one, so a long list of mutants still ends. A run
    # given fewer (`-- --jobs 1`) gives its second run as many.
    JOBS = 2
    # The second run's coverage cache and report, inside the gem's directory.
    CACHE = ".mutineer/alone"
    # Where the run's own report is kept once the merged one takes its place.
    FIRST = ".mutineer/first-report.json"
    # The lists of mutineer's report that hold a mutant by its id.
    LISTS = %w[survivors killed no_coverage uncapturable unplaceable ran_at_load no_verdict ignored].freeze
    # Why the second run ignores a mutant the run settled.
    SETTLED = "settled by the run whose survivors this one judges alone"

    module_function

    # Reads a finished run's report. A held run that measured what it says
    # and left mutants not killed has them judged again, and its report
    # becomes the two merged, written in the place of its own.
    #
    # @param request [Request] the run
    # @param dir [String] the gem's directory
    # @param path [String] the run's report
    # @param dropped [Array<String>] the test files mutineer dropped from the run
    # @param unlocked [Array<String>] the gems the run took out of the gem's lock
    # @return [Hash] the report to read: the run's, or the two merged
    def judge(request, dir, path, dropped:, unlocked:)
      first = JSON.parse(File.read(path))
      FileUtils.rm_f(File.join(dir, FIRST))
      return first unless owed?(request, first, dropped, unlocked)

      merged = again(request, dir, first)
      FileUtils.mv(path, File.join(dir, FIRST))
      File.write(path, JSON.generate(merged))
      merged
    end

    # @param request [Request]
    # @param report [Hash]
    # @param dropped [Array<String>]
    # @param unlocked [Array<String>]
    # @return [Boolean] whether the run's mutants not killed are judged again
    def owed?(request, report, dropped, unlocked)
      request.held? && Reading.unsettled(report).positive? &&
        Reading.problem(report, dropped: dropped, unlocked: unlocked).nil?
    end

    # Judges the run's mutants not killed in a run of their own.
    #
    # @param request [Request]
    # @param dir [String]
    # @param first [Hash] the run's report
    # @return [Hash] the two merged
    def again(request, dir, first)
      rows = unsettled(first)
      files = rows.map { |row| row["file"] }.uniq.sort
      jobs = jobs(request.extra)
      say(rows, files, jobs)
      second = nil
      lost = Tree.lock_lost(dir) { second = rerun(request, dir, files, others(first, files)) }
      Merge.reports(first, read(second), files: files, failure: failure(second, lost), jobs: jobs)
    end

    # @param rows [Array<Hash>] the mutants judged again
    # @param files [Array<String>] their files
    # @param jobs [Integer] the workers of the second run
    # @return [void]
    def say(rows, files, jobs)
      warn "[poetry] #{rows.size} mutants were not killed: judging them alone, #{jobs} jobs, in #{files.join(", ")}"
    end

    # @param path [String, nil] a report's path
    # @return [Hash, nil] the report, when there is one
    def read(path)
      path && JSON.parse(File.read(path))
    end

    # @param extra [Array<String>] the run's flags for mutineer
    # @return [Integer] the workers of the second run: JOBS, or fewer when the run was given fewer
    def jobs(extra)
      given = extra.each_cons(2).filter_map { |flag, value| value if flag == "--jobs" }
      given += extra.filter_map { |flag| flag[/\A--jobs=(\d+)\z/, 1] }
      [Integer(given.last || JOBS, exception: false) || JOBS, JOBS].min
    end

    # The second run: the run's request narrowed to the files, with its own
    # cache and fewer workers, and the gem's settings ignoring every mutant
    # the run settled. The gem's own settings are written back after it.
    #
    # @param request [Request]
    # @param dir [String]
    # @param files [Array<String>] the files of the mutants to judge again
    # @param ignore [Array<Hash>] the ignore entries of the second run
    # @return [String, nil] its report's path, when one was written
    def rerun(request, dir, files, ignore)
      settings = Settings.install(request.gem, dir, ignore: ignore)
      extra = [*request.extra, "--jobs", jobs(request.extra).to_s, "--cache-dir", CACHE]
      alone = Request.new(request.gem, files, request.since, false, request.here, extra)
      Mutation.mutate(dir, alone, settings, report: File.join(dir, CACHE, "report.json"),
                                            judges: judges(dir, files, request.cache))
    ensure
      Settings.install(request.gem, dir)
    end

    # The tests of the second run: the ones that ran a line of the files in
    # the run, read from the run's coverage cache. A mutant is judged by the
    # tests that ran its line, so the second run needs no other, and
    # captures only these.
    #
    # @param dir [String]
    # @param files [Array<String>]
    # @param cache [String] the run's coverage cache, inside the gem's directory
    # @return [Array<String>, nil] flags for mutineer, or nil, for the run's own tests, when the cache names none
    def judges(dir, files, cache = Mutation::CACHE)
      cache = File.join(dir, cache, "coverage.json")
      map = File.exist?(cache) ? JSON.parse(File.read(cache)).fetch("map", {}) : {}
      tests = map.select { |line, _| files.include?(line.sub(/:\d+\z/, "")) }.values.flatten.uniq.sort
      tests.flat_map { |test| ["--test", test] } unless tests.empty?
    end

    # @param second [String, nil] the second run's report
    # @param lost [Array<String>] the gems the second run took out of the gem's lock
    # @return [String, nil] why the second run's kills are not trusted, when they are not
    def failure(second, lost)
      return "the run alone wrote no report" unless second

      "the run alone took gems out of the gem's lock, so a kill there may be nothing loading" if lost.any?
    end

    # @param report [Hash] a run's report
    # @return [Array<Hash>] the mutants it did not kill where none may stand, survivors then
    #   timeouts, each with what it was ("was")
    def unsettled(report)
      survived = report.fetch("survivors", []).map { |row| row.merge("was" => "survived") }
      late = report.fetch("no_verdict", []).select { |row| row["status"] == "timeout" }
      survived + late.map { |row| row.merge("was" => "timed out") }
    end

    # The ignore entries of the second run: every mutant of the files that
    # the run settled, and the repeats mutineer dropped as copies of one.
    #
    # @param report [Hash] the run's report
    # @param files [Array<String>] the files judged again
    # @return [Array<Hash>] entries of mutineer's `ignore:`, an id and a reason each
    def others(report, files)
      open = unsettled(report).map { |row| row["id"] }
      settled = within(report, files).reject { |row| open.include?(row["id"]) }
      ids = settled.flat_map { |row| [row["id"], *row["copies"]] }.uniq - open
      ids.map { |id| { "id" => id, "reason" => SETTLED } }
    end

    # @param report [Hash]
    # @param files [Array<String>]
    # @return [Array<Hash>] every mutant of the report in those files
    def within(report, files)
      LISTS.flat_map { |key| report.fetch(key, []) }.select { |row| files.include?(row["file"]) }
    end
  end
end
