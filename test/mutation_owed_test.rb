# frozen_string_literal: true

require "test_helper"
require_relative "../tools/mutation/runner"

# What a change owes (bin/mutation --since REF with no gem): which gems
# owe their changed lines, and which owe their guarded files in full.
class MutationOwedTest < Minitest::Test
  Owed = Mutation::Owed
  GUARDED = { "poetry-core" => %w[lib/c.rb], "poetry-ui" => %w[app/helpers/a.rb lib/b.rb] }.freeze

  def test_a_gem_whose_ruby_sources_changed_owes_its_changed_lines
    paths = %w[gems/poetry-charts/lib/poetry/charts/axis.rb gems/poetry-charts/app/components/bar/component.rb
               README.md]

    assert_equal [["poetry-charts", :since]], Owed.runs(paths, GUARDED)
  end

  def test_what_is_not_a_ruby_source_of_a_gem_owes_no_changed_lines
    paths = %w[gems/poetry-charts/app/components/bar/component.html.erb gems/poetry-charts/app/javascript/bar.js
               gems/poetry-charts/CHANGELOG.md gems/poetry-charts/test/bar_test.rb gems/poetry-charts/config/routes.rb
               tools/mutation/runner.rb lib/poetry.rb]

    assert_empty Owed.runs(paths, GUARDED)
  end

  def test_a_gem_owes_its_guard_when_a_guarded_file_a_test_or_its_settings_changed
    assert_equal [["poetry-ui", :since], ["poetry-ui", :guarded]], Owed.runs(%w[gems/poetry-ui/lib/b.rb], GUARDED)
    assert_equal [["poetry-ui", :guarded]], Owed.runs(%w[gems/poetry-ui/test/components/x_test.rb], GUARDED)
    assert_equal [["poetry-core", :guarded]], Owed.runs(%w[tools/mutation/gems/poetry-core.yml], GUARDED)
  end

  def test_a_source_the_guard_does_not_hold_owes_its_lines_and_no_guard
    assert_equal [["poetry-ui", :since]], Owed.runs(%w[gems/poetry-ui/lib/other.rb], GUARDED)
  end

  def test_a_gem_that_holds_no_guarded_file_owes_no_guard
    assert_empty Owed.runs(%w[gems/poetry-charts/test/bar_test.rb tools/mutation/gems/poetry-charts.yml], GUARDED)
  end

  def test_the_runs_come_gem_by_gem_lines_before_guard
    paths = %w[gems/poetry-ui/lib/b.rb gems/poetry-core/lib/c.rb]

    assert_equal [["poetry-core", :since], ["poetry-core", :guarded], ["poetry-ui", :since], ["poetry-ui", :guarded]],
                 Owed.runs(paths, GUARDED)
  end

  def test_nothing_differs_between_a_commit_and_itself
    assert_empty Owed.paths("HEAD")
  end

  def test_each_run_is_said_to_have_held_or_not_and_no_run_is_said_too
    ended = [["poetry-ui", :since, 0], ["poetry-ui", :guarded, 1]]

    assert_equal ["poetry-ui since: held", "poetry-ui guarded: NOT held (exit 1)"], Owed.closing(ended, "HEAD~1")
    assert_equal ["nothing changed since HEAD~1 that a mutation run holds"], Owed.closing([], "HEAD~1")
  end

  def test_a_gem_the_change_removed_owes_nothing
    assert_equal [["poetry-core", :since]], Owed.existing([["poetry-core", :since], ["poetry-gone", :since]])
  end
end
