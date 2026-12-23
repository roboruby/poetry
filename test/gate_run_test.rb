# frozen_string_literal: true

require "test_helper"
require "json"
require_relative "support/gate_runs"

# How the gate runs a unit (run.rb): its commands, in its folder and its
# folder's own bundle, to a log of its own. gate_run_together_test.rb has
# how many run at once.
class GateRunTest < Minitest::Test
  include GateRuns

  def test_each_unit_runs_its_commands_in_its_own_folder
    in_gated_tree do |root|
      gate(root, "--all")

      assert_equal ["bundle exec rake in poetry-core", "npm test in poetry-core"],
                   calls.grep(/ in poetry-core /).map { |call| call[/\A.* in \S+/] }.sort
    end
  end

  def test_each_unit_has_a_log_of_its_own_that_holds_its_commands_and_what_they_printed
    in_gated_tree do |root|
      gate(root, "--all")

      assert_equal "$ bundle exec rake\noutput of bundle exec rake\n", File.read("#{@beside}/logs/poetry-ui.log")
      assert_equal "$ npm test\noutput of npm test\n", File.read("#{@beside}/logs/npm-poetry-core.log")
    end
  end

  def test_the_logs_are_under_the_checkout_s_tmp_unless_the_command_line_names_a_folder
    in_gated_tree do |root|
      said = StringIO.new
      Gate::Session.new(root, Gate.parse(%w[poetry-ui]), said, versions: MACHINE).call

      assert_match(%r{^running 1, 2 at a time; logs in #{root}/tmp/gate/\d{8}-\d{6}$}, said.string)
      assert_equal 1, Dir.glob("#{root}/tmp/gate/*/poetry-ui.log").size
    end
  end

  def test_a_unit_runs_in_its_folder_s_own_bundle_whatever_started_the_gate
    in_gated_tree do |root|
      gate(root, "poetry-ui")

      assert_equal "/another/Gemfile", ENV.fetch("BUNDLE_GEMFILE")
      assert_equal ["bundle exec rake in poetry-ui workers= gemfile=none"], calls
    end
  end

  def test_the_units_that_took_longest_last_time_start_first_after_the_ones_never_timed
    in_gated_tree do |root|
      write(@beside, "store/seconds.json", JSON.generate("poetry-core" => 5, "poetry-ui" => 50, "root" => 11))
      gate(root, "--all", "--jobs", "1")

      assert_equal ["bundle poetry-docs", "npm poetry-core", "bundle poetry-ui", "bundle #{File.basename(root)}",
                    "bundle poetry-core"], ran
    end
  end

  def test_a_unit_s_later_step_does_not_run_once_one_failed
    in_gated_tree do |root|
      write(root, Gate::Units::CI, GateTree::CI.sub("gems/poetry-core }", "gems/poetry-core, typecheck: true }"))
      write(root, "gems/poetry-core/.during", "[ \"$name\" = npm ] && exit 4\n")
      status, said = gate(root, "npm-poetry-core")

      assert_equal 1, status
      assert_match(%r{^npm-poetry-core exit 4 \(\d+ s\)  #{@beside}/logs/npm-poetry-core\.log$}, said)
      assert_equal ["npm run typecheck in poetry-core workers=4 gemfile=none"], calls
    end
  end

  def test_a_command_the_machine_does_not_have_fails_its_unit_as_not_found
    in_gated_tree do |root|
      unit = Gate::Unit.new(**Gate::Units::RAKE, name: "none", dir: ".", steps: [%w[no-such-command-of-the-gate]])
      run = Gate::Run.new(root: root, logs: "#{@beside}/logs", jobs: 1, out: StringIO.new)

      assert_equal [127], run.call([unit]).map(&:status)
      assert_includes File.read(run.log(unit)), "No such file or directory"
    end
  end
end
