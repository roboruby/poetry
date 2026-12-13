# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require_relative "../tools/mutation/runner"

# A guard's floor: the files and ignore entries it carries, read on every
# rake, and the mutants a whole guard holds, read at its end.
class MutationFloorTest < Minitest::Test
  Floor = Mutation::Floor
  FLOOR = { "files" => 2, "mutants" => 99, "ignores" => 1 }.freeze

  # The rake's check, on the gems as they are.
  def test_every_gem_that_holds_a_guard_carries_the_floor_of_it
    problems = Mutation::Settings.guarded.keys.flat_map { |gem| Floor.problems(gem, Mutation::Settings.read(gem)) }

    assert_empty problems
  end

  def test_a_gem_with_no_guard_owes_no_floor
    assert_empty Floor.problems("poetry-x", { "tests" => [] })
  end

  def test_a_guard_with_no_floor_or_another_floor_is_said
    assert_equal ["poetry-x holds a guard and no floor (files, mutants, ignores under floor: in its settings)"],
                 Floor.problems("poetry-x", own)
    assert_equal ["poetry-x's floor names files, mutants, not files, mutants, ignores"],
                 Floor.problems("poetry-x", own("floor" => FLOOR.except("ignores")))
  end

  def test_files_and_ignore_entries_that_agree_with_the_floor_are_right
    assert_empty Floor.problems("poetry-x", own("floor" => FLOOR))
  end

  def test_a_file_out_of_the_guard_is_a_floor_to_lower_in_a_commit_of_its_own
    assert_equal ["poetry-x guards 1 files, and its floor says 2: lower the floor to 1 in the commit that does " \
                  "it, a commit of its own that says why"],
                 Floor.problems("poetry-x", own("guarded" => %w[lib/a.rb], "floor" => FLOOR))
  end

  def test_an_ignore_entry_added_is_a_floor_to_raise
    entries = [{ "id" => "a" }, { "id" => "b" }]

    assert_equal ["poetry-x carries 2 ignore entries, and its floor says 1: raise the floor to 2 in the same commit"],
                 Floor.problems("poetry-x", own("ignore" => entries, "floor" => FLOOR))
  end

  def test_a_whole_guard_under_its_mutants_floor_fails_and_says_what_to_do
    out, = capture_io { assert_equal 1, held(98) }

    assert_equal "poetry-x: the guard holds 98 mutants, under its floor of 99: code left a guarded file, or a " \
                 "file left the guard. Lower the floor (to 98) in a commit of its own that says why.\n", out
  end

  def test_a_whole_guard_at_or_over_its_floor_holds
    at, = capture_io { assert_equal 0, held(100) }
    over, = capture_io { assert_equal 0, held(300) }

    assert_equal "poetry-x: the guard holds 100 mutants, at or over its floor of 99.\n", at
    assert_equal "poetry-x: the guard holds 300 mutants, over its floor of 99: raise it to 297.\n", over
  end

  def test_with_no_floor_or_no_report_nothing_is_read
    assert_equal 0, Floor.held("poetry-x", nil, "/nowhere/report.json")
    assert_equal 0, Floor.held("poetry-x", FLOOR, "/nowhere/report.json")
  end

  def test_the_floor_is_one_in_a_hundred_under_what_was_measured
    assert_equal [99, 934, 4, 0], [Floor.margin(100), Floor.margin(943), Floor.margin(4), Floor.margin(0)]
  end

  def test_the_settings_a_run_writes_leave_the_floor_out_and_the_run_keeps_it
    Dir.mktmpdir do |dir|
      settings = with_settings(own("floor" => FLOOR, "tests" => [])) { Mutation::Settings.install("poetry-x", dir) }

      assert_equal FLOOR, settings.floor
      refute_includes File.read(File.join(dir, ".mutineer.yml")), "floor"
    end
  end

  private

  def own(overrides = {}) = { "guarded" => %w[lib/a.rb lib/b.rb], "ignore" => [{ "id" => "a" }] }.merge(overrides)

  def held(total)
    Dir.mktmpdir do |dir|
      report = File.join(dir, "report.json")
      File.write(report, JSON.generate("summary" => { "total" => total }))
      Floor.held("poetry-x", FLOOR, report)
    end
  end

  # The block, with poetry-x's settings given rather than read from a file.
  def with_settings(settings)
    singleton = Mutation::Settings.singleton_class
    singleton.alias_method(:read_settings, :read)
    singleton.remove_method(:read)
    singleton.define_method(:read) { |_gem| JSON.parse(JSON.generate(settings)) }
    yield
  ensure
    singleton.remove_method(:read)
    singleton.alias_method(:read, :read_settings)
    singleton.remove_method(:read_settings)
  end
end
