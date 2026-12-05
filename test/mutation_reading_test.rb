# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require_relative "../tools/mutation/runner"

# How bin/mutation reads a finished report: what is only a report, what
# fails a run, and what means the run measured less than it says.
class MutationReadingTest < Minitest::Test
  Reading = Mutation::Reading

  def test_a_whole_run_is_a_report_and_names_the_files_with_the_most_survivors
    verdict = Reading.judge(report(killed: 8, survived: 2, files: { "lib/a.rb" => [8, 2] }), held: false)

    assert_equal 0, verdict.status
    assert_includes verdict.lines.first, "10 mutants, 8 killed, 2 survived"
    assert_includes verdict.lines, "  2 survived in lib/a.rb"
  end

  def test_a_survivor_where_none_may_be_fails_and_is_named
    survivor = { "file" => "lib/a.rb", "line" => 85, "operator" => "statement_removal" }
    verdict = Reading.judge(report(killed: 3, survived: 1, survivors: [survivor]), held: true)

    assert_equal 1, verdict.status
    assert_includes verdict.lines, "  survived lib/a.rb:85 statement_removal"
  end

  # A mutant that crashes the test files while they load has no verdict to
  # mutineer. Here that is a declaration refusing the mutant.
  def test_mutants_that_crashed_at_load_pass
    verdict = Reading.judge(report(killed: 2, errored: 2), held: true)

    assert_equal 0, verdict.status
    assert_includes verdict.lines.first, "2 errored"
  end

  def test_a_run_where_too_many_mutants_timed_out_measured_nothing
    verdict = Reading.judge(report(killed: 80, timeout: 20), held: false)

    assert_equal 3, verdict.status
    assert_includes verdict.lines.last, "20 of 100 mutants timed out"
  end

  def test_one_timeout_where_no_mutant_may_survive_is_not_a_pass
    assert_equal 1, Reading.judge(report(killed: 99, timeout: 1), held: true).status
  end

  # The mark of a file loaded after its mutants: many of them, none killed.
  def test_a_file_none_of_whose_mutants_was_killed_stops_the_run
    files = { "lib/cli.rb" => [0, 40], "lib/a.rb" => [9, 1] }
    verdict = Reading.judge(report(killed: 9, survived: 41, files: files), held: false)

    assert_equal 3, verdict.status
    assert_includes verdict.lines.last, "no mutant was killed in lib/cli.rb"
  end

  # mutineer drops a test file that takes too long alone and says so only in
  # passing; what that file would have killed then reads as survived.
  def test_a_test_file_dropped_from_the_run_stops_it
    verdict = Reading.judge(report(killed: 8, survived: 2), held: false, dropped: ["test/slow_test.rb"])

    assert_equal 3, verdict.status
    assert_includes verdict.lines.last, "mutineer dropped test/slow_test.rb"
  end

  # A test that starts Bundler under the run's bundle makes it write the
  # gem's lock again; what is judged after that can read as killed because
  # nothing loads.
  def test_a_run_that_took_gems_out_of_the_gem_s_lock_stops_it
    verdict = Reading.judge(report(killed: 10), held: true, unlocked: %w[rails poetry-core])

    assert_equal 3, verdict.status
    assert_includes verdict.lines.last, "again without 2 of its gems"
    assert_equal 0, Reading.judge(report(killed: 10), held: true, unlocked: []).status
  end

  def test_the_dropped_test_files_are_read_from_mutineer_s_cache
    Dir.mktmpdir do |dir|
      assert_empty Reading.dropped(dir)

      FileUtils.mkdir_p(File.join(dir, ".mutineer"))
      cache = JSON.generate("failed_test_files" => ["test/slow_test.rb"])
      File.write(File.join(dir, ".mutineer", "coverage.json"), cache)

      assert_equal ["test/slow_test.rb"], Reading.dropped(dir)
    end
  end

  def test_sources_with_no_test_mapped_to_them_are_counted_not_hidden
    counted = report(killed: 8, survived: 2)
    counted["summary"].merge!("unpaired_sources" => 21, "unpaired_mutants" => 884)
    lines = Reading.judge(counted, held: false).lines

    assert_includes lines, "  left out, with no test mapped to them: 21 files, 884 mutants"
  end

  private

  def report(survivors: [], files: {}, **counts)
    total = counts.values.sum
    { "summary" => { "total" => total, "attempted" => total, "no_coverage" => 0, "score" => 80.0,
                     **counts.transform_keys(&:to_s) },
      "survivors" => survivors,
      "per_source" => files.map { |file, (dead, alive)| { "file" => file, "killed" => dead, "survived" => alive } } }
  end
end
