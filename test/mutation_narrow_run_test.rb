# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require_relative "../tools/mutation/runner"

# What a narrowed guard is given and keeps (narrow.rb): the tests of its
# run, the whole guard's map, the files it reads from git, and the coverage
# cache of each kind of run. mutation_narrow_test.rb has what a change
# reaches.
class MutationNarrowRunTest < Minitest::Test
  Narrow = Mutation::Narrow

  NOW = Time.utc(2026, 12, 10, 12)
  LINES = { "app/a.rb:3" => %w[test/a_test.rb test/shared_test.rb], "app/b.rb:7" => %w[test/shared_test.rb],
            "lib/c.rb:2" => %w[test/c_test.rb] }.freeze
  MAP = Narrow::Map.new({ "map" => LINES }, {})
  RUN = Mutation.parse(%w[poetry-ui --guarded --narrow HEAD~1])

  # Each mutant gets some of the tests the whole guard would give it, so
  # what a narrowed run kills the whole guard kills.
  def test_a_narrowed_run_is_given_the_tests_that_ran_a_line_of_its_files
    assert_equal %w[--test test/a_test.rb --test test/shared_test.rb], Narrow.judges(MAP, %w[app/a.rb])
    assert_equal %w[--test test/c_test.rb], Narrow.judges(MAP, %w[lib/c.rb])
  end

  def test_a_narrowed_run_whose_files_the_map_names_no_test_of_is_given_the_gem_s_own
    assert_nil Narrow.judges(MAP, %w[lib/none.rb])
    assert_nil Narrow.judges(nil, %w[app/a.rb])
  end

  def test_the_map_reads_which_guarded_files_a_test_ran_a_line_of
    assert_equal %w[app/a.rb app/b.rb], MAP.reached("test/shared_test.rb")
    assert_empty MAP.reached("test/none_test.rb")
  end

  def test_no_map_is_kept_where_the_whole_guard_wrote_none
    Dir.mktmpdir do |dir|
      Narrow.record("poetry-ui", dir, now: NOW)

      assert_nil Narrow.map(dir)
    end
  end

  def test_a_whole_guard_leaves_its_map_with_when_and_of_which_commit_it_was_made
    in_guard do |dir|
      made = Narrow.map(dir).made

      assert_equal [NOW.iso8601, `git -C #{Mutation::ROOT} rev-parse HEAD`.strip], made.values_at("at", "commit")
      assert_equal LINES, Narrow.map(dir).lines
    end
  end

  def test_a_whole_guard_leaves_with_its_map_the_test_map_it_was_made_over
    in_guard do |dir|
      assert_equal Narrow.pairing(Narrow.settings_at("HEAD", "poetry-ui")), Narrow.map(dir).made["pairing"]
    end
  end

  def test_a_file_at_a_ref_is_read_from_git
    assert_equal File.read(File.join(Mutation::ROOT, "LICENSE.txt")), Narrow.shown("HEAD", "LICENSE.txt")
    assert_nil Narrow.shown("HEAD", "no/such/file.rb")
  end

  def test_a_file_is_fingerprinted_as_mutineer_fingerprints_a_test
    assert_equal Digest::SHA256.hexdigest("3\0abc"), Narrow.fingerprint("abc")
    assert_nil Narrow.fingerprint(nil)
  end

  # Each guard keeps a cache of its own, so a run of changed lines does not
  # take the whole guard's map, nor a narrowed guard.
  def test_each_kind_of_run_has_its_own_coverage_cache
    runs = [%w[poetry-ui], %w[poetry-ui --since HEAD~1], %w[poetry-ui --guarded],
            %w[poetry-ui --guarded --narrow HEAD~1], %w[poetry-ui --guarded -- --cache-dir .mutineer/x]]
    caches = runs.map { |argv| Mutation.parse(argv).cache }

    assert_equal [".mutineer", ".mutineer", Narrow::GUARD, Narrow::NARROWED, ".mutineer/x"], caches
  end

  def test_only_a_guard_names_its_cache_to_mutineer_and_never_over_one_the_run_names
    assert_empty Mutation.parse(%w[poetry-ui]).cache_flags
    assert_equal ["--cache-dir", Narrow::GUARD], Mutation.parse(%w[poetry-ui --guarded]).cache_flags
    assert_empty Mutation.parse(%w[poetry-ui --guarded -- --cache-dir=.mutineer/x]).cache_flags
  end

  def test_a_narrowed_guard_is_a_guard
    _out, err = capture_io { assert_equal 2, Mutation.run(%w[poetry-ui --narrow HEAD~1]) }

    assert_includes err, "--guarded [--narrow REF]"
  end

  # The pictures owe nothing because no test of a mutation run reads them.
  def test_no_test_of_a_gem_that_holds_guarded_files_reads_the_pictures
    Mutation::Settings.guarded.each_key do |gem|
      readers = tests_of(gem).select { |test| File.read(test).include?(Narrow::PICTURES.delete_suffix("/")) }

      assert_empty readers, "#{gem}: these tests read the pictures, so a picture's change can change a verdict"
    end
  end

  # mutineer calls an entry that matches no mutant of a run stale, and most
  # of a gem's entries are of files outside a narrowed run.
  def test_a_narrowed_run_is_given_only_the_ignore_entries_of_its_files
    Dir.mktmpdir do |dir|
      during = nil
      _out, err = capture_io { Mutation::Ignores.cut(RUN, dir, own.drop(1)) { during = ignored(dir) } }

      assert_equal own.first(1), during
      assert_equal own, ignored(dir)
      assert_includes err, "#{own.size - 1} ignore entries match no mutant of these files"
    end
  end

  def test_the_gem_s_own_ignore_entries_are_written_back_when_a_narrowed_run_breaks
    Dir.mktmpdir do |dir|
      _out, err = capture_io { assert_raises(RuntimeError) { Mutation::Ignores.cut(RUN, dir, []) { raise "the run broke" } } }

      assert_equal own, ignored(dir)
      assert_empty err
    end
  end

  private

  def in_guard
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(File.join(dir, Narrow::GUARD))
      File.write(File.join(dir, Narrow::GUARD, "coverage.json"), JSON.generate("map" => LINES))
      Narrow.record("poetry-ui", dir, now: NOW)
      yield dir
    end
  end

  # @return [Array<String>] the ids of poetry-ui's own ignore entries
  def own = Mutation::Settings.read("poetry-ui")["ignore"].map { |entry| entry["id"] }

  # @return [Array<String>] the ids of the ignore entries written for a run in the directory
  def ignored(dir) = YAML.safe_load_file(File.join(dir, ".mutineer.yml"))["ignore"].map { |entry| entry["id"] }

  # @return [Array<String>] the Ruby files under the globs the gem's Rake task runs, as absolute paths
  def tests_of(gem)
    dir = File.join(Mutation::ROOT, "gems", gem)
    Mutation.test_globs(File.read(File.join(dir, "Rakefile"))).flat_map do |glob|
      pattern = File.directory?(File.join(dir, glob)) ? "#{glob}/**/*.rb" : glob
      Dir.glob(pattern, base: dir).map { |test| File.join(dir, test) }
    end
  end
end
