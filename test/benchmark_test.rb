# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require_relative "../tools/benchmark/compare"

# bin/benchmark's own decisions: what a command line asks for, which trees
# it runs, each side's best of the rounds, and the table it prints. The
# runs themselves boot poetry-ui's test app in each tree, and are proven by
# running it.
class BenchmarkTest < Minitest::Test
  Table = Bench::Table

  def test_with_no_tree_named_the_last_commit_is_set_against_the_working_tree
    assert_equal ["HEAD", Bench::ROOT, 7, 20, nil, [false, true]], Bench.parse([]).to_a
  end

  def test_a_command_line_names_the_trees_the_rounds_the_renders_the_blocks_and_the_modes
    options = Bench.parse(%w[0.2.0 main --rounds 5 --renders 50 --only dash --no-yjit])

    assert_equal ["0.2.0", "main", 5, 50, "dash", [false]], options.to_a
    assert_equal [true], Bench.parse(%w[--yjit-only]).modes
    assert_equal "0.2.0", Bench.parse(%w[0.2.0]).base
  end

  def test_three_trees_are_refused
    error = assert_raises(Bench::Failure) { Bench.parse(%w[a b c]) }

    assert_equal "two trees at most, BASE and HEAD, not 3", error.message
  end

  def test_a_folder_of_the_family_is_run_as_it_is
    made = []

    assert_equal Bench::ROOT, Bench.checkout(Bench::ROOT, made)
    assert_empty made
  end

  def test_neither_a_folder_nor_a_ref_stops_the_run_in_words
    _out, err = capture_io { assert_equal 1, Bench.run(%w[no-such-ref-of-poetry]) }

    assert_equal "benchmark: no-such-ref-of-poetry is neither a checkout of the family nor a ref of this one\n", err
  end

  def test_a_worktree_takes_this_checkout_s_lockfiles_where_it_has_the_gem
    lock = File.join(Bench::ROOT, "gems/poetry-ui/Gemfile.lock")
    skip "this checkout has no installed bundle" unless File.exist?(lock)

    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(File.join(dir, "gems/poetry-ui"))
      Bench.take_locks(dir)

      assert_equal ["gems/poetry-ui/Gemfile.lock"], Dir.glob("gems/*/Gemfile.lock", base: dir)
      assert_equal File.read(lock),
                   File.read(File.join(dir, "gems/poetry-ui/Gemfile.lock"))
    end
  end

  def test_the_runner_runs_under_the_tree_s_bundle_with_yjit_when_asked
    options = Bench.parse(%w[--renders 7 --only dash])

    assert_equal ["bundle", "exec", RbConfig.ruby, "--yjit", Bench::RUNNER, "--json", "out.json", "--renders", "7",
                  "--only", "dash"], Bench.command("out.json", true, options)
    refute_includes Bench.command("out.json", false, Bench.parse([])), "--yjit"
  end

  def test_each_side_keeps_its_fastest_time_and_fewest_objects_per_block
    rounds = [{ "a" => block(3.0, 100, 10), "b" => block(1.0, 50, 5) },
              { "a" => block(2.0, 101, 10), "b" => block(1.5, 49, 5) }]

    assert_equal({ "a" => block(2.0, 100, 10), "b" => block(1.0, 49, 5) }, Table.best(rounds))
  end

  def test_a_table_is_its_title_its_columns_then_a_line_per_block_and_the_total
    lines = table.lines.map(&:rstrip)

    assert_equal ["", "a title", Table.header], lines.first(3)
    assert_equal(%w[a b all], lines[3, 3].map { |line| line.split.first })
  end

  def test_each_line_sets_the_times_and_objects_side_by_side_with_their_change
    lines = table.lines.map(&:rstrip)

    assert_equal "a                         2.00      1.50   -25.0%        100        100    +0.0%", lines[3]
    assert_equal "all                       3.00      2.50   -16.7%        150        160    +6.7%", lines[5]
  end

  def test_the_notes_name_a_block_one_tree_lacks_and_one_rendered_to_another_size
    assert_equal ["gone: only in the base", "new: only in the head", "rendered to a different size: b"],
                 table.lines.drop(6).map(&:rstrip)
  end

  def test_a_title_names_the_mode_the_ruby_the_rounds_and_the_renders
    assert_equal "YJIT off, Ruby #{RUBY_VERSION} (the best of 7 rounds of 20 renders, CPU milliseconds)",
                 Bench.title(false, Bench.parse([]))
  end

  def test_a_change_on_nothing_is_no_percentage
    assert_equal "-", Table.change(0, 5)
    assert_equal "+100.0%", Table.change(1, 2)
  end

  private

  def table
    base = { "a" => block(2.0, 100, 10), "b" => block(1.0, 50, 5), "gone" => block(1.0, 1, 1) }
    head = { "a" => block(1.5, 100, 10), "b" => block(1.0, 60, 6), "new" => block(1.0, 1, 1) }
    Table.report([base, head], "a title")
  end

  def block(milliseconds, objects, bytes) = { "ms" => milliseconds, "objects" => objects, "bytes" => bytes }
end
