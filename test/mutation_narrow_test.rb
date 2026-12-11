# frozen_string_literal: true

require "test_helper"
require_relative "../tools/mutation/runner"

# What a change reaches of a gem's guard (reach.rb): the guarded files each
# kind of change brings, and when the whole guard runs instead.
# mutation_narrow_run_test.rb has what a narrowed run is given and keeps.
class MutationNarrowTest < Minitest::Test
  Narrow = Mutation::Narrow

  GUARDED = %w[app/a.rb app/b.rb lib/c.rb].freeze
  NOW = Time.utc(2026, 12, 10, 12)
  SETTINGS = { "guarded" => GUARDED, "tests" => [{ "sources" => "app/**/*.rb", "tests" => "test/app/**/*_test.rb" }],
               "ignore" => [{ "id" => "aaa", "reason" => "r" }] }.freeze
  LINES = { "app/a.rb:3" => %w[test/a_test.rb test/shared_test.rb], "app/b.rb:7" => %w[test/shared_test.rb],
            "lib/c.rb:2" => %w[test/c_test.rb] }.freeze
  PRINTS = { "test/a_test.rb" => "fa", "test/shared_test.rb" => "fs", "test/c_test.rb" => "fc",
             "test/quiet_test.rb" => "fq" }.freeze
  GIVEN = { paths: [], map: nil, guarded: GUARDED, before: SETTINGS, after: SETTINGS, at_ref: PRINTS,
            at_map: true }.freeze

  def test_a_changed_guarded_file_is_judged_alone
    assert_plan %w[app/b.rb], paths: %w[app/b.rb]
  end

  # A test that changed may have stopped killing what it killed: what it ran
  # a line of in the map is judged again.
  def test_a_changed_test_brings_the_guarded_files_it_ran_a_line_of
    assert_plan %w[app/a.rb app/b.rb], paths: %w[test/shared_test.rb]
    assert_plan %w[app/a.rb lib/c.rb], paths: %w[test/a_test.rb lib/c.rb]
    assert_plan [], paths: %w[test/quiet_test.rb]
  end

  def test_a_new_test_and_a_new_ignore_entry_only_add_kills_and_owe_nothing
    added = SETTINGS.merge("ignore" => SETTINGS["ignore"] + [{ "id" => "bbb", "reason" => "r" }])

    assert_plan [], paths: %w[test/new_test.rb], at_ref: {}
    assert_plan [], after: added
  end

  def test_a_newly_guarded_file_is_judged
    assert_plan %w[lib/c.rb], before: SETTINGS.merge("guarded" => GUARDED - %w[lib/c.rb])
  end

  def test_the_pictures_and_what_is_neither_a_test_nor_guarded_owe_nothing
    assert_plan [], paths: %w[test/visual_baselines/a--default.png test/visual_baselines/.inputs_manifest
                              lib/unguarded.rb README.md app/a.html.erb]
  end

  # The test helper, its support files, the dummy app and the fixtures may
  # change what any test does.
  def test_a_file_the_tests_read_that_is_not_a_test_needs_the_whole_guard
    %w[test/test_helper.rb test/support/stub.rb test/dummy/config/routes.rb test/fixtures/a.yml].each do |path|
      assert_whole "#{path} is read by the tests and is not one of them", paths: [path]
    end
  end

  def test_a_test_the_map_knew_in_another_state_than_at_the_ref_needs_the_whole_guard
    assert_whole "test/a_test.rb at HEAD~1 is not the test the map was made of",
                 paths: %w[test/a_test.rb], at_ref: PRINTS.merge("test/a_test.rb" => "other")
  end

  # A test the map does not know was outside the guard's tests when the map
  # was made, unless it came after.
  def test_a_test_the_map_does_not_know_owes_nothing_unless_it_came_after_the_map
    known = PRINTS.merge("test/outside_test.rb" => "fo")

    assert_plan [], paths: %w[test/outside_test.rb], at_ref: known
    assert_whole "test/outside_test.rb came after the map was made",
                 paths: %w[test/outside_test.rb], at_ref: known, at_map: false
  end

  def test_the_whole_guard_runs_without_a_map_or_with_one_a_week_old
    assert_whole "there is no map of a whole guard in this tree yet", map: :none
    assert_whole "the map of the whole guard is 8 days old", map: map(at: NOW - (8 * 86_400))
    assert_plan [], map: map(at: NOW - (6 * 86_400))
  end

  def test_the_whole_guard_runs_when_the_map_was_made_over_other_files_or_another_test_map
    assert_whole "the guarded files are not the ones the map was made over", guarded: GUARDED + %w[lib/d.rb]
    assert_whole "the test map changed since the map was made", map: map(pairing: "another")
    assert_whole "the map holds no coverage of test/slow_test.rb", map: map(failed: %w[test/slow_test.rb])
  end

  def test_the_whole_guard_runs_when_the_settings_test_map_changed_or_an_ignore_entry_went
    assert_whole "the settings' test map or copied files changed", before: SETTINGS.merge("tests" => [])
    assert_whole "an ignore entry was removed (aaa)", after: SETTINGS.merge("ignore" => [])
  end

  private

  def map(at: NOW - 3600, pairing: Narrow.pairing(SETTINGS), failed: [])
    cache = { "map" => LINES, "tests" => PRINTS, "sources" => GUARDED.to_h { |file| [file, "f-#{file}"] },
              "failed_test_files" => failed }
    Narrow::Map.new(cache, { "at" => at.iso8601, "commit" => "abc", "pairing" => pairing })
  end

  def decide(**asked)
    given = GIVEN.merge(asked)
    map = { nil => self.map, none: nil }.fetch(given[:map], given[:map])
    change = Mutation::Reach::Change.new(given[:paths], "HEAD~1", given[:before], given[:after],
                                         ->(test) { given[:at_ref][test] }, ->(_test) { given[:at_map] })
    Mutation::Reach.decide(map, change, given[:guarded], NOW)
  end

  def assert_plan(files, **)
    plan = decide(**)

    assert_nil plan.whole
    assert_equal files, plan.files
  end

  def assert_whole(why, **)
    plan = decide(**)

    assert_equal why, plan.whole
    assert_empty plan.files
  end
end
