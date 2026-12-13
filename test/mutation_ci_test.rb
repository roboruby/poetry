# frozen_string_literal: true

require "test_helper"
require_relative "../tools/mutation/ci"

# What the mutation workflow asks before it runs: the gems a change owes a
# run in, the installs a fresh runner needs for them, and the release of the
# tool. The workflow itself runs on GitHub.
class MutationCITest < Minitest::Test
  CI = Mutation::CI

  def test_the_gems_a_change_owes_a_run_in_are_named_once_each
    paths = %w[gems/poetry-ui/lib/poetry/ui/b.rb gems/poetry-ui/test/x_test.rb gems/poetry-charts/lib/axis.rb
               gems/gone/lib/a.rb README.md]

    with_paths(paths) { assert_equal %w[poetry-charts poetry-ui], CI.owed("HEAD~1") }
  end

  def test_a_change_that_owes_nothing_names_no_gem
    with_paths(%w[README.md gems/poetry-ui/CHANGELOG.md]) { assert_empty CI.owed("HEAD~1") }
  end

  def test_each_gem_gets_its_bundle_and_the_package_its_tests_read_once
    assert_equal [["gems/poetry-ui", %w[bundle install]], ["gems/poetry-core", %w[bundle install]],
                  ["gems/poetry-charts", %w[bundle install]], ["gems/poetry-core", %w[npm ci]],
                  ["gems/poetry-charts", %w[npm ci]]],
                 CI.commands(%w[poetry-ui poetry-core poetry-charts])
  end

  def test_the_command_line_names_the_guards_the_owed_gems_and_the_release
    guarded, = capture_io { assert_equal 0, CI.main(%w[guarded]) }
    owed, = with_paths(%w[gems/poetry-core/lib/poetry/core/x.rb]) { capture_io { CI.main(%w[owed HEAD~1]) } }
    release, = capture_io { CI.main(%w[mutineer]) }

    assert_equal Mutation::Settings.guarded.keys.sort, JSON.parse(guarded)
    assert_equal ["poetry-core\n", "#{Mutation::VERSION}\n"], [owed, release]
  end

  def test_a_command_it_does_not_know_or_one_missing_its_argument_gets_the_usage
    [%w[nonsense], %w[owed], %w[install], %w[mutineer extra]].each do |argv|
      _out, err = capture_io { assert_equal 2, CI.main(argv) }

      assert_equal "#{CI::USAGE}\n", err
    end
  end

  # The pull request's job restores each guard's weekly map in a step of its
  # own; a gem that holds a guard and has none runs its whole guard.
  def test_the_workflow_restores_the_map_of_every_gem_that_holds_a_guard
    workflow = YAML.safe_load_file(File.join(Mutation::ROOT, ".github/workflows/mutation.yml"))
    restored = workflow.dig("jobs", "owed", "steps").filter_map { |step| step.dig("with", "restore-keys") }

    assert_equal(Mutation::Settings.guarded.keys.sort.map { |gem| "mutation-map-#{gem}-" }, restored.sort)
  end

  private

  # The block, with the change's paths given rather than read from git.
  def with_paths(paths)
    owed = Mutation::Owed.singleton_class
    owed.alias_method(:read_paths, :paths)
    owed.remove_method(:paths)
    owed.define_method(:paths) { |_ref| paths }
    yield
  ensure
    owed.remove_method(:paths)
    owed.alias_method(:paths, :read_paths)
    owed.remove_method(:read_paths)
  end
end
