# frozen_string_literal: true

require "test_helper"
require_relative "../tools/mutation/runner"

# The second judgement of a held run's survivors (alone.rb): what the
# second run is given, how its report merges into the first, and what the
# verdict then says.
class MutationAloneTest < Minitest::Test
  Alone = Mutation::Alone
  Reading = Mutation::Reading
  MENUS = "app/components/poetry/ui/menus.rb"
  FILES = [MENUS, "lib/a.rb", "lib/b.rb"].freeze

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

  def test_what_the_second_run_killed_is_killed_and_the_rest_stands
    merged = Alone.merge(first, second(killed: %w[s1 s2 t1], survived: %w[s3]), files: FILES)

    assert_equal [%w[s3], %w[e1]], [ids(merged["survivors"]), ids(merged["no_verdict"])]
    assert_equal %w[s1 s2 t1], ids(merged["killed"]) - ids(first["killed"])
  end

  def test_the_merged_report_names_each_mutant_judged_again_and_how_it_went
    judged = Alone.merge(first, second(killed: %w[s1 s2 t1], survived: %w[s3]), files: FILES)["rejudged"]

    assert_equal [Alone::JOBS, FILES, nil], judged.values_at("jobs", "files", "failure")
    assert_equal([%w[s1 killed], %w[s2 killed], %w[s3 survived], %w[t1 killed]],
                 judged["mutants"].map { |row| row.values_at("id", "alone") })
  end

  def test_the_merged_counts_are_the_first_with_what_the_second_run_killed_killed
    merged = Alone.merge(first, second(killed: %w[s1 s2 t1], survived: %w[s3]), files: FILES)

    assert_equal({ "total" => 28, "killed" => 25, "survived" => 1, "no_coverage" => 1, "errored" => 1, "timeout" => 0,
                   "no_verdict" => 1, "attempted" => 27, "score" => 96.2 }, merged["summary"])
    assert_equal [source(MENUS, 3, 0), source("lib/a.rb", 1, 1), source("lib/b.rb", 1, 0), source("lib/c.rb", 20, 0)],
                 merged["per_source"]
  end

  def test_the_verdict_fails_on_what_survived_alone_too_and_says_how_many_went_each_way
    merged = Alone.merge(first, second(killed: %w[s1 s2 t1], survived: %w[s3]), files: FILES)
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
    verdict = Reading.judge(Alone.merge(first, second(killed: %w[s1 s2 s3 t1]), files: FILES), held: true)

    assert_equal 0, verdict.status
    assert_includes verdict.lines, "3 survived under load and were killed when judged alone (#{MENUS}, lib/a.rb)"
  end

  def test_a_mutant_the_second_run_did_not_reach_stands
    verdict = Reading.judge(Alone.merge(first, second(killed: %w[s1 s2 s3]), files: FILES), held: true)

    assert_equal 1, verdict.status
    assert_includes verdict.lines, "1 timed out and was not reached when judged alone (lib/b.rb)"
  end

  # A second run that wrote no report, or whose kills may be nothing
  # loading, settles nothing.
  def test_a_second_run_that_is_not_trusted_settles_nothing
    merged = Alone.merge(first, nil, files: FILES, failure: Alone.failure(nil, []))

    assert_equal first, merged.except("rejudged")
    assert_equal ["4 were judged again alone, but the run alone wrote no report: they stand",
                  "4 mutants were not killed where none may be"], Reading.judge(merged, held: true).lines.last(2)
  end

  def test_a_second_run_is_not_trusted_when_it_took_gems_out_of_the_lock
    assert_includes Alone.failure("report.json", %w[rails]), "a kill there may be nothing loading"
    assert_nil Alone.failure("report.json", [])
  end

  def test_a_report_judged_once_says_nothing_of_a_second_judgement
    assert_empty Reading.rejudged(first)
  end

  private

  # Under load: three survivors, two of them in one file, and a timeout.
  def first
    { "summary" => { "total" => 28, "killed" => 22, "survived" => 3, "no_coverage" => 1, "errored" => 1,
                     "timeout" => 1, "no_verdict" => 2, "attempted" => 27, "score" => 88.0 },
      "survivors" => [mutant("s1", MENUS, 10), mutant("s2", MENUS, 20), mutant("s3", "lib/a.rb", 5, ["s3copy"])],
      "no_verdict" => [mutant("e1", MENUS, 30).merge("status" => "error"),
                       mutant("t1", "lib/b.rb", 7).merge("status" => "timeout")],
      "killed" => killed, "no_coverage" => [mutant("n1", MENUS, 40)], "ignored" => [mutant("i1", "lib/a.rb", 8)],
      "per_source" => [source(MENUS, 1, 2), source("lib/a.rb", 1, 1), source("lib/b.rb", 0, 0),
                       source("lib/c.rb", 20, 0)] }
  end

  def killed
    [mutant("k1", MENUS, 11, ["k1copy"]), *(1..20).map { |n| mutant("c#{n}", "lib/c.rb", n) },
     mutant("k6", "lib/a.rb", 6)]
  end

  def mutant(id, file, line, copies = nil)
    { "id" => id, "file" => file, "line" => line, "operator" => "statement_removal", "copies" => copies }.compact
  end

  def source(file, killed, survived)
    reached = killed + survived
    { "file" => file, "killed" => killed, "survived" => survived,
      "score" => reached.positive? ? (killed * 100.0 / reached).round(1) : nil }
  end

  def second(killed:, survived: [])
    { "killed" => killed.map { |id| { "id" => id, "file" => "x", "diff" => "alone" } },
      "survivors" => survived.map { |id| { "id" => id } }, "no_verdict" => [] }
  end

  def ids(rows)
    rows.map { |row| row["id"] }
  end
end
