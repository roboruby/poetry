# frozen_string_literal: true

require "test_helper"
require_relative "../tools/mutation/ci"

# What the mutation workflow asks before it runs a gem's whole guard: the
# gems that hold one, the installs a fresh runner needs, and the release of
# the tool. The workflow itself runs on GitHub, weekly and by hand.
class MutationCITest < Minitest::Test
  CI = Mutation::CI

  def test_each_gem_gets_its_bundle_and_the_package_its_tests_read_once
    assert_equal [["gems/poetry-ui", %w[bundle install]], ["gems/poetry-core", %w[bundle install]],
                  ["gems/poetry-charts", %w[bundle install]], ["gems/poetry-core", %w[npm ci]],
                  ["gems/poetry-charts", %w[npm ci]]],
                 CI.commands(%w[poetry-ui poetry-core poetry-charts])
  end

  def test_the_command_line_names_the_guards_and_the_release
    guarded, = capture_io { assert_equal 0, CI.main(%w[guarded]) }
    release, = capture_io { CI.main(%w[mutineer]) }

    assert_equal Mutation::Settings.guarded.keys.sort, JSON.parse(guarded)
    assert_equal "#{Mutation::VERSION}\n", release
  end

  def test_a_command_it_does_not_know_or_one_missing_its_argument_gets_the_usage
    [%w[nonsense], %w[owed HEAD], %w[install], %w[mutineer extra]].each do |argv|
      _out, err = capture_io { assert_equal 2, CI.main(argv) }

      assert_equal "#{CI::USAGE}\n", err
    end
  end

  # The gate is local, before each landing (Matt's fifty-fifth decision):
  # the workflow runs once a week and by hand, never on a pull request.
  def test_the_workflow_never_runs_on_a_pull_request
    workflow = YAML.safe_load_file(File.join(Mutation::ROOT, ".github/workflows/mutation.yml"))
    triggers = workflow.fetch(true) { workflow.fetch("on") } # YAML 1.1 reads the key on as true

    assert_equal %w[schedule workflow_dispatch], triggers.keys.sort
  end
end
