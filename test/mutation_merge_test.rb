# frozen_string_literal: true

require "test_helper"
require_relative "../tools/mutation/runner"
require_relative "support/mutation_reports"

# The two reports of a held run whose survivors were judged again, merged
# (merge.rb), and what the verdict then says (reading.rb).
class MutationMergeTest < Minitest::Test
  include MutationReports

  Merge = Mutation::Merge
  Reading = Mutation::Reading

  def test_what_the_second_run_killed_is_killed_and_the_rest_stands
    merged = Merge.reports(first, second(killed: %w[s1 s2 t1], survived: %w[s3]), files: FILES)

    assert_equal [%w[s3], %w[e1]], [ids(merged["survivors"]), ids(merged["no_verdict"])]
    assert_equal %w[s1 s2 t1], ids(merged["killed"]) - ids(first["killed"])
  end

  def test_the_merged_report_names_each_mutant_judged_again_and_how_it_went
    judged = Merge.reports(first, second(killed: %w[s1 s2 t1], survived: %w[s3]), files: FILES)["rejudged"]

    assert_equal [Mutation::Alone::JOBS, FILES, nil], judged.values_at("jobs", "files", "failure")
    assert_equal([%w[s1 killed], %w[s2 killed], %w[s3 survived], %w[t1 killed]],
                 judged["mutants"].map { |row| row.values_at("id", "alone") })
  end

  def test_the_merged_counts_are_the_first_with_what_the_second_run_killed_killed
    merged = Merge.reports(first, second(killed: %w[s1 s2 t1], survived: %w[s3]), files: FILES)

    assert_equal({ "total" => 28, "killed" => 25, "survived" => 1, "no_coverage" => 1, "errored" => 1, "timeout" => 0,
                   "no_verdict" => 1, "attempted" => 27, "score" => 96.2 }, merged["summary"])
    assert_equal [source(MENUS, 3, 0), source("lib/a.rb", 1, 1), source("lib/b.rb", 1, 0), source("lib/c.rb", 20, 0)],
                 merged["per_source"]
  end

  def test_the_verdict_fails_on_what_survived_alone_too_and_says_how_many_went_each_way
    merged = Merge.reports(first, second(killed: %w[s1 s2 t1], survived: %w[s3]), files: FILES)
    verdict = Reading.judge(merged, held: true)

    assert_equal 1, verdict.status
    assert_includes verdict.lines.first, "28 mutants, 25 killed, 1 survived"
    assert_equal ["  survived lib/a.rb:5 statement_removal",
                  "2 survived under load and were killed when judged alone (#{MENUS})",
                  "1 timed out under load and was killed when judged alone (lib/b.rb)",
                  "1 survived alone too (lib/a.rb)",
                  "1 mutants were not killed where none may be"], verdict.lines.drop(1)
  end

  def test_a_run_whose_survivors_were_all_killed_alone_holds_and_says_so
    verdict = Reading.judge(Merge.reports(first, second(killed: %w[s1 s2 s3 t1]), files: FILES), held: true)

    assert_equal 0, verdict.status
    assert_includes verdict.lines, "3 survived under load and were killed when judged alone (#{MENUS}, lib/a.rb)"
  end

  def test_a_mutant_the_second_run_did_not_reach_stands
    verdict = Reading.judge(Merge.reports(first, second(killed: %w[s1 s2 s3]), files: FILES), held: true)

    assert_equal 1, verdict.status
    assert_includes verdict.lines, "1 timed out and was not reached when judged alone (lib/b.rb)"
  end

  def test_a_second_run_that_is_not_trusted_settles_nothing
    merged = Merge.reports(first, nil, files: FILES, failure: "the run alone wrote no report")

    assert_equal first, merged.except("rejudged")
    assert_equal ["4 were judged again alone, but the run alone wrote no report: they stand",
                  "4 mutants were not killed where none may be"], Reading.judge(merged, held: true).lines.last(2)
  end

  def test_a_report_judged_once_says_nothing_of_a_second_judgement
    assert_empty Reading.rejudged(first)
  end
end
