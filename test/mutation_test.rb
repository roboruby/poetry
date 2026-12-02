# frozen_string_literal: true

require "test_helper"
require_relative "../tools/mutation/runner"

# bin/mutation's own decisions: what a command line asks for, which tests a
# gem's run may use, and how a finished report is read. The run itself needs
# mutineer and a gem's bundle, and is proven on the gems.
class MutationTest < Minitest::Test
  GEMS = File.expand_path("../gems", __dir__)

  def test_a_command_line_names_the_gem_its_sources_and_the_changed_lines
    request = Mutation.parse(%w[poetry-core lib/a.rb app --since HEAD~1 --here -- --jobs 4])

    assert_equal ["poetry-core", %w[lib/a.rb app], "HEAD~1", true, %w[--jobs 4]], request.to_a
  end

  def test_a_bare_gem_is_the_whole_gem_in_a_tree_of_its_own
    assert_equal ["poetry-ui", [], nil, false, []], Mutation.parse(%w[poetry-ui]).to_a
  end

  def test_the_tests_are_the_ones_the_gem_s_rake_task_runs
    narrowed = %(Minitest::TestTask.create do |t|\n  t.test_globs = ["test/{components,poetry}/**/*_test.rb"]\nend\n)

    assert_equal ["test/{components,poetry}/**/*_test.rb"], Mutation.test_globs(narrowed)
    assert_equal ["test"], Mutation.test_globs("Minitest::TestTask.create\n")
  end

  # A Rakefile written another way would fall back to the whole test folder
  # without a word, and the apps a generator test leaves behind would be
  # run as tests.
  def test_every_gem_that_narrows_its_tests_is_read
    narrowing = Dir.glob(File.join(GEMS, "*/Rakefile")).select { |rakefile| File.read(rakefile).include?("test_globs") }

    refute_empty narrowing
    narrowing.each do |rakefile|
      globs = Mutation.test_globs(File.read(rakefile))

      refute_equal ["test"], globs, rakefile
      globs.each { |glob| refute_empty Dir.glob(glob, base: File.dirname(rakefile)), "#{rakefile}: #{glob}" }
    end
  end

  def test_a_whole_run_is_a_report_and_names_the_files_with_the_most_survivors
    verdict = Mutation::Reading.judge(report(killed: 8, survived: 2, files: { "lib/a.rb" => [8, 2] }), since: false)

    assert_equal 0, verdict.status
    assert_includes verdict.lines.first, "10 mutants, 8 killed, 2 survived"
    assert_includes verdict.lines, "  2 survived in lib/a.rb"
  end

  def test_a_survivor_on_a_changed_line_fails_and_is_named
    survivor = { "file" => "lib/a.rb", "line" => 85, "operator" => "statement_removal" }
    verdict = Mutation::Reading.judge(report(killed: 3, survived: 1, survivors: [survivor]), since: true)

    assert_equal 1, verdict.status
    assert_includes verdict.lines, "  survived lib/a.rb:85 statement_removal"
  end

  # A mutant that crashes the test files while they load has no verdict to
  # mutineer. Here that is a declaration refusing the mutant.
  def test_changed_lines_whose_mutants_crashed_at_load_pass
    verdict = Mutation::Reading.judge(report(killed: 2, errored: 2), since: true)

    assert_equal 0, verdict.status
    assert_includes verdict.lines.first, "2 errored"
  end

  def test_a_run_where_too_many_mutants_timed_out_measured_nothing
    verdict = Mutation::Reading.judge(report(killed: 80, timeout: 20), since: false)

    assert_equal 3, verdict.status
    assert_includes verdict.lines.last, "20 of 100 mutants timed out"
  end

  def test_one_timeout_on_changed_lines_is_not_a_pass
    assert_equal 1, Mutation::Reading.judge(report(killed: 99, timeout: 1), since: true).status
  end

  # The mark of a file loaded after its mutants: many of them, none killed.
  def test_a_file_none_of_whose_mutants_was_killed_stops_the_run
    files = { "lib/cli.rb" => [0, 40], "lib/a.rb" => [9, 1] }
    verdict = Mutation::Reading.judge(report(killed: 9, survived: 41, files: files), since: false)

    assert_equal 3, verdict.status
    assert_includes verdict.lines.last, "no mutant was killed in lib/cli.rb"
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
