# frozen_string_literal: true

module Mutation
  # What a change owes. `bin/mutation --since REF`, with no gem named, reads
  # the paths changed since the ref and runs what holds the line for them:
  #
  # - the changed lines of every gem whose Ruby sources changed, where a
  #   survivor fails;
  # - the guard of every gem that holds some, when one of its guarded files
  #   changed, or a test of the gem, or the gem's settings here. A test that
  #   changed may have stopped killing what it killed. The guard is narrowed
  #   to the guarded files the change reaches (narrow.rb).
  #
  # The runs are the ones `bin/mutation <gem> --since REF` and
  # `bin/mutation <gem> --guarded --narrow REF` make; this only works out
  # which, runs them one after another, and says at the end which held.
  module Owed
    # A Ruby source of a gem, by its path inside the gem.
    SOURCE = %r{\A(lib|app)/.+\.rb\z}
    # A path inside a gem, from the repository's root.
    INSIDE = %r{\Agems/([^/]+)/(.+)\z}
    # A gem's settings, from the repository's root.
    SETTINGS = %r{\Atools/mutation/gems/([^/]+)\.yml\z}

    module_function

    # Runs what the change since the request's ref owes.
    #
    # @param request [Request] with a ref and no gem
    # @return [Integer] the worst exit status of the runs, 0 when nothing is owed
    def settle(request)
      runs = existing(runs(paths(request.since), Settings.guarded))
      ended = runs.map { |gem, kind| [gem, kind, Mutation.run(argv(request, gem, kind))] }
      puts closing(ended, request.since)
      ended.map(&:last).max.to_i
    end

    # @param ended [Array<Array(String, Symbol, Integer)>] each run and how it ended
    # @param ref [String]
    # @return [Array<String>] the lines that close the check
    def closing(ended, ref)
      return ["nothing changed since #{ref} that a mutation run holds"] if ended.empty?

      ended.map { |run| said(*run) }
    end

    # @param runs [Array<Array(String, Symbol)>]
    # @return [Array<Array(String, Symbol)>] the runs of gems that are still there: a change may remove one
    def existing(runs)
      runs.select { |gem, _kind| Dir.exist?(File.join(ROOT, "gems", gem)) }
    end

    # @param gem [String]
    # @param kind [Symbol]
    # @param status [Integer] how the run ended
    # @return [String] the line that says so
    def said(gem, kind, status)
      "#{gem} #{kind}: #{status.zero? ? "held" : "NOT held (exit #{status})"}"
    end

    # @param request [Request]
    # @param gem [String]
    # @param kind [Symbol] :since or :guarded
    # @return [Array<String>] the command line of that one run
    def argv(request, gem, kind)
      asked = kind == :since ? ["--since", request.since] : ["--guarded", "--narrow", request.since]
      [gem, *asked, *("--here" if request.here), "--", *request.extra]
    end

    # @param ref [String] a commit, a branch or a tag
    # @return [Array<String>] the paths that differ between the ref and HEAD
    def paths(ref)
      `git -C #{ROOT} diff --name-only #{ref} HEAD`.lines.map(&:chomp)
    end

    # @param paths [Array<String>] changed paths, from the repository's root
    # @param guarded [Hash{String => Array<String>}] the guarded files of each gem that holds some
    # @return [Array<Array(String, Symbol)>] a gem and what it owes, :since or :guarded, gem by gem
    def runs(paths, guarded)
      touched = touched(paths)
      resettled = paths.filter_map { |path| path[SETTINGS, 1] }
      (touched.keys | resettled).sort.flat_map do |gem|
        of(gem, touched.fetch(gem, []), guarded.fetch(gem, []), resettled.include?(gem))
      end
    end

    # @param paths [Array<String>]
    # @return [Hash{String => Array<String>}] each touched gem's changed paths, from inside the gem
    def touched(paths)
      pairs = paths.filter_map { |path| path.match(INSIDE)&.captures }
      pairs.group_by(&:first).transform_values { |found| found.map(&:last) }
    end

    # @param gem [String]
    # @param changed [Array<String>] its changed paths
    # @param held [Array<String>] its guarded files
    # @param resettled [Boolean] whether its settings changed
    # @return [Array<Array(String, Symbol)>] what that gem owes: its lines, then its guard
    def of(gem, changed, held, resettled)
      tested = changed.any? { |path| path.start_with?("test/") }
      guard = held.any? && (resettled || tested || changed.intersect?(held))
      [([gem, :since] if changed.grep(SOURCE).any?), ([gem, :guarded] if guard)].compact
    end
  end
end
