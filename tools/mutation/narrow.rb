# frozen_string_literal: true

require "digest"
require "English"
require "json"
require "time"
require "yaml"
require_relative "ignores"
require_relative "reach"

module Mutation
  # The guard a change owes, narrowed to the guarded files it can reach
  # (`bin/mutation <gem> --guarded --narrow REF`, which `bin/mutation --since
  # REF` runs). A guard is owed for two reasons: a guarded file that changed
  # has its mutants to judge again, and a test that changed may have stopped
  # killing what it killed. So the narrowed guard judges each guarded file
  # that changed, and each guarded file that a changed or removed test ran a
  # line of in the coverage map of the gem's last whole guard. A new test
  # file and a new ignore entry only add kills, and owe nothing. The pictures
  # under test/visual_baselines/ are read by no test of a run.
  #
  # The whole guard runs instead when the narrowing cannot tell what a change
  # reaches: a change under test/ that is not a test file (the test helper,
  # support, the dummy app, fixtures), a change to the settings' test map or
  # copied files, a removed ignore entry, guarded files the map was not made
  # over, a test the map knew in another state than at the ref, or no map. It
  # runs too once the map is a week old (Matt's forty-fifth decision): a
  # changed guarded file is judged alone, and a mutant of another file whose
  # tests reach it through that one could stand unnoticed until then. The
  # whole guard makes the map again, in a cache of its own (GUARD), so a run
  # of changed lines does not take its place. Reach decides; this runs it.
  #
  # A narrowed run is given the tests that ran a line of its files in the
  # map, and nothing else: each of its mutants gets some of the tests the
  # whole guard would give it, so what it kills the whole guard kills. One
  # that does not hold is not believed on its own: the whole guard decides.
  module Narrow
    # The whole guard's coverage cache, inside the gem's directory.
    GUARD = ".mutineer/guard"
    # A narrowed guard's, so the whole guard's map stays as it was.
    NARROWED = ".mutineer/narrow"
    # Beside the whole guard's map: when it was made, of which commit, over
    # which test map.
    MADE = "made.json"
    # The age at which a map no longer narrows a guard, in seconds.
    WEEK = 7 * 24 * 60 * 60
    # The pictures the walks compare. No test of a mutation run reads them
    # (test/mutation_narrow_run_test.rb holds that).
    PICTURES = "test/visual_baselines/"
    # The keys of a gem's settings that say which tests a run is given.
    PAIRING = %w[tests copied].freeze

    # What a change owes: the files to judge, or why the whole guard.
    Plan = Struct.new(:files, :whole)
    # The whole guard's map: mutineer's coverage cache and MADE.
    Map = Struct.new(:cache, :made) do
      # @return [Hash{String => Array<String>}] each guarded file's lines, "file:line", to the tests that ran them
      def lines = cache.fetch("map", {})

      # @return [Hash{String => String}] each test of the run to its fingerprint when the map was made
      def tests = cache.fetch("tests", {})

      # @return [Array<String>] the files the map was made over
      def sources = cache.fetch("sources", {}).keys

      # @param test [String]
      # @return [Array<String>] the guarded files it ran a line of
      def reached(test)
        lines.select { |_line, tests| tests.include?(test) }.keys.map { |line| Narrow.file(line) }.uniq
      end
    end

    module_function

    # Runs the guard a narrowed request owes: none, the files the change
    # reaches, or the whole guard.
    #
    # @param request [Request] guarded, with the ref in `narrow`
    # @param dir [String] the gem's directory in the tree of the run
    # @param settings [Settings::Gem]
    # @return [Integer] the exit status
    def settle(request, dir, settings)
      plan = plan(request.gem, dir, request.narrow, settings.guarded)
      return whole(request, dir, settings, plan.whole) if plan.whole

      if plan.files.empty?
        puts "#{request.gem}: the change reaches no guarded file"
        return 0
      end

      narrowed(request, dir, settings, plan.files)
    end

    # @param request [Request]
    # @param dir [String]
    # @param settings [Settings::Gem]
    # @param files [Array<String>] the guarded files the change reaches
    # @return [Integer] the narrowed run's status, or the whole guard's when the narrowed one did not hold
    def narrowed(request, dir, settings, files)
      warn "[poetry] the guard, narrowed to the #{files.size} guarded files the change since #{request.narrow} " \
           "reaches: #{files.join(", ")}"
      run = Request.new(request.gem, files, nil, true, request.here, request.extra, request.narrow)
      status = Ignores.cut(run, dir) { Mutation.judge(run, dir, settings, judges: judges(map(dir), files)) }
      return status if status.zero?

      whole(request, dir, settings, "the narrowed guard did not hold, and what it kills the whole guard kills")
    end

    # @param request [Request]
    # @param dir [String]
    # @param settings [Settings::Gem]
    # @param why [String]
    # @return [Integer] the whole guard's status
    def whole(request, dir, settings, why)
      warn "[poetry] the whole guard: #{why}"
      Mutation.judge(Request.new(request.gem, [], nil, true, request.here, request.extra), dir, settings)
    end

    # @param gem [String]
    # @param dir [String]
    # @param ref [String]
    # @param guarded [Array<String>] the gem's guarded files now
    # @param now [Time]
    # @return [Plan]
    def plan(gem, dir, ref, guarded, now: Time.now)
      map = map(dir)
      Reach.decide(map, change(gem, ref, map), guarded, now)
    end

    # @param gem [String]
    # @param ref [String]
    # @param map [Map, nil]
    # @return [Reach::Change] the change since the ref, read from git
    def change(gem, ref, map)
      inside = "gems/#{gem}/"
      Reach::Change.new(changed(inside, ref), ref, settings_at(ref, gem), settings_at("HEAD", gem),
                        ->(test) { fingerprint(shown(ref, "#{inside}#{test}")) },
                        ->(test) { !map.nil? && !shown(map.made["commit"], "#{inside}#{test}").nil? })
    end

    # @param inside [String] the gem's directory from the repository's root, with a slash
    # @param ref [String]
    # @return [Array<String>] the paths changed since the ref inside the gem, from the gem's directory
    def changed(inside, ref)
      Owed.paths(ref).filter_map { |path| path.delete_prefix(inside) if path.start_with?(inside) }
    end

    # @param map [Map, nil]
    # @param files [Array<String>]
    # @return [Array<String>, nil] flags naming the tests that ran a line of the files, or nil when the map names none
    def judges(map, files)
      tests = map ? map.lines.select { |line, _| files.include?(file(line)) }.values.flatten.uniq.sort : []
      tests.flat_map { |test| ["--test", test] } unless tests.empty?
    end

    # @param dir [String] the gem's directory
    # @return [Map, nil] the whole guard's map, when there is one with its MADE
    def map(dir)
      cache, made = ["coverage.json", MADE].map { |name| File.join(dir, GUARD, name) }
      return unless File.exist?(cache) && File.exist?(made)

      Map.new(JSON.parse(File.read(cache)), JSON.parse(File.read(made)))
    rescue JSON::ParserError
      nil
    end

    # Writes MADE beside the map a whole guard just made.
    #
    # @param gem [String]
    # @param dir [String]
    # @param now [Time]
    # @return [void]
    def record(gem, dir, now: Time.now)
      return unless File.exist?(File.join(dir, GUARD, "coverage.json"))

      made = { "commit" => `git -C #{ROOT} rev-parse HEAD`.strip, "at" => now.utc.iso8601,
               "pairing" => pairing(settings_at("HEAD", gem)) }
      File.write(File.join(dir, GUARD, MADE), JSON.generate(made))
    end

    # @param ref [String]
    # @param gem [String]
    # @return [Hash] the gem's settings as committed at the ref, or none
    def settings_at(ref, gem)
      YAML.safe_load(shown(ref, Settings.path(gem).delete_prefix("#{ROOT}/")).to_s) || {}
    end

    # @param settings [Hash] a gem's settings
    # @return [String] a digest of the keys that say which tests a run is given
    def pairing(settings)
      Digest::SHA256.hexdigest(JSON.generate(settings.slice(*PAIRING)))
    end

    # @param line [String] "file:line"
    # @return [String] the file
    def file(line) = line.sub(/:\d+\z/, "")

    # @param bytes [String, nil] a file's content
    # @return [String, nil] its fingerprint as mutineer records a test's, nil for none
    def fingerprint(bytes)
      bytes && Digest::SHA256.hexdigest("#{bytes.bytesize}\0#{bytes}")
    end

    # @param ref [String]
    # @param path [String] from the repository's root
    # @return [String, nil] the file's bytes at the ref, nil where it was not
    def shown(ref, path)
      bytes = IO.popen(["git", "-C", ROOT, "show", "#{ref}:#{path}"], "rb", err: File::NULL, &:read)
      bytes if $CHILD_STATUS.success?
    end
  end
end
