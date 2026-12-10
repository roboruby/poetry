# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require_relative "../tools/mutation/runner"
require_relative "support/mutation_reports"

# The second judgement of a held run's survivors (alone.rb): which mutants
# it judges again, and what the second run is given (mutation_merge_test.rb
# has how its report merges into the first).
class MutationAloneTest < Minitest::Test
  include MutationReports

  Alone = Mutation::Alone

  def test_the_mutants_not_killed_are_the_survivors_and_the_timeouts
    assert_equal([%w[s1 survived], %w[s2 survived], %w[s3 survived], ["t1", "timed out"]],
                 Alone.unsettled(first).map { |row| row.values_at("id", "was") })
  end

  # mutineer never runs an ignored mutant, so ignoring the rest of the
  # files' mutants by id leaves the second run just the ones to judge.
  def test_the_second_run_ignores_every_other_mutant_of_their_files_and_its_copies
    entries = Alone.others(first, FILES)

    assert_equal %w[e1 i1 k1 k1copy k6 n1], ids(entries).sort
    assert(entries.all? { |entry| entry["reason"] == Alone::SETTLED })
  end

  # A mutant is judged by the tests that ran its line, so the second run is
  # given only the tests that ran a line of its files in the run.
  def test_the_second_run_is_given_the_tests_that_ran_a_line_of_its_files
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(File.join(dir, ".mutineer"))
      map = { "#{MENUS}:10" => %w[test/menu_test.rb test/a_test.rb], "#{MENUS}:20" => %w[test/menu_test.rb],
              "lib/c.rb:3" => %w[test/c_test.rb] }
      File.write(File.join(dir, ".mutineer", "coverage.json"), JSON.generate("map" => map))

      assert_equal %w[--test test/a_test.rb --test test/menu_test.rb], Alone.judges(dir, [MENUS])
      assert_nil Alone.judges(dir, ["lib/none.rb"])
      assert_nil Alone.judges(File.join(dir, "none"), [MENUS])
    end
  end

  def test_the_second_run_takes_two_workers_and_never_more_than_the_run_was_given
    given = [[], %w[--jobs 16], %w[--jobs 1 --test x], %w[--jobs=1]]

    assert_equal([2, 2, 1, 1], given.map { |extra| Alone.jobs(extra) })
  end

  # A second run that wrote no report, or whose kills may be nothing
  # loading, is not trusted.
  def test_a_second_run_is_not_trusted_when_it_wrote_no_report_or_took_gems_out_of_the_lock
    assert_equal "the run alone wrote no report", Alone.failure(nil, [])
    assert_includes Alone.failure("report.json", %w[rails]), "a kill there may be nothing loading"
    assert_nil Alone.failure("report.json", [])
  end

  def test_only_a_held_run_that_measured_what_it_says_and_left_mutants_not_killed_is_judged_again
    held = Mutation.parse(%w[poetry-ui --guarded])

    assert Alone.owed?(held, first, [], [])
    refute Alone.owed?(Mutation.parse(%w[poetry-ui]), first, [], []), "a report-only run stays as it is"
    refute Alone.owed?(held, first, ["test/slow_test.rb"], []), "a run that dropped a test file is stopped first"
  end
end
