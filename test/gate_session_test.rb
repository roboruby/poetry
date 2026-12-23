# frozen_string_literal: true

require "test_helper"
require "json"
require_relative "support/gate_runs"

# A whole run of the gate (session.rb) over a small family: what it runs
# for a change and what it says. gate_remembered_test.rb has what it takes
# from the store, gate_run_test.rb how the units are run.
class GateSessionTest < Minitest::Test
  include GateRuns

  UI = "gems/poetry-ui/lib/ui.rb"

  def test_a_change_runs_the_units_it_reaches_and_no_other
    in_gated_tree do |root|
      write(root, UI, "UI = 2\n")
      status, said = gate(root, "--since", "HEAD")

      assert_equal 0, status
      assert_equal ["bundle #{File.basename(root)}", "bundle poetry-docs", "bundle poetry-ui"].sort, ran.sort
      assert_includes said, "gate: passed (3 ran now, 0 passed earlier)"
    end
  end

  def test_it_says_why_each_unit_runs_and_what_each_did_as_it_ended
    in_gated_tree do |root|
      write(root, UI, "UI = 2\n")
      said = gate(root, "--since", "HEAD").last

      assert_match(/^gate: 1 paths changed since HEAD \(HEAD \h{8}\)$/, said)
      assert_match(/^poetry-docs +to run +its bundle has poetry-ui$/, said)
      assert_match(/^poetry-ui exit 0 \(\d+ s\)$/, said)
    end
  end

  def test_it_closes_with_what_ran_now_what_passed_earlier_and_what_was_not_reached
    in_gated_tree do |root|
      gate(root, "poetry-ui")
      write(root, "gems/poetry-docs/app/docs.rb", "DOCS = 2\n")
      closing = gate(root, "--since", "HEAD", "poetry-core", "poetry-docs", "poetry-ui").last.lines(chomp: true).last(4)

      assert_match(/\Aran now: poetry-docs exit 0 \(\d+ s\)\z/, closing.first)
      assert_equal ["passed earlier: none", "not reached: poetry-core, poetry-ui"], closing[1, 2]
      assert_equal "gate: passed (1 ran now, 0 passed earlier)", closing.last
    end
  end

  def test_the_closing_lines_name_what_ran_in_the_plan_s_order_whichever_started_first
    in_gated_tree do |root|
      write(@beside, "store/seconds.json", JSON.generate("poetry-core" => 5, "poetry-ui" => 50))
      closing = gate(root, "poetry-core", "poetry-ui", "--jobs", "1").last.lines(chomp: true).last(4)

      assert_equal ["bundle poetry-ui", "bundle poetry-core"], ran
      assert_match(/\Aran now: poetry-core exit 0 \(\d+ s\), poetry-ui exit 0 \(\d+ s\)\z/, closing.first)
    end
  end

  def test_many_units_not_reached_are_counted_and_the_plan_names_them
    in_gated_tree do |root|
      write(root, "lib/poetry.rb", "module Poetry; VERSION = 1; end\n")
      said = gate(root, "--since", "HEAD").last

      assert_includes said, "not reached: 4 of 5 units (--plan names them)\n"
      assert_includes said, "gate: passed (1 ran now, 0 passed earlier)"
    end
  end

  def test_a_unit_that_fails_fails_the_gate_and_is_run_again_next_time
    in_gated_tree do |root|
      write(root, "gems/poetry-ui/.during", "exit 3\n")
      status, said = gate(root, "--since", "HEAD")
      forget_calls

      assert_equal 1, status
      assert_includes said, "gate: FAILED: poetry-ui (exit 3, #{@beside}/logs/poetry-ui.log)"
      assert_equal [1, ["bundle poetry-ui"]], [gate(root, "--since", "HEAD").first, ran]
    end
  end

  def test_no_change_reaches_nothing_and_passes
    in_gated_tree do |root|
      status, said = gate(root, "--since", "HEAD")

      assert_equal [0, []], [status, ran]
      assert_includes said, "gate: 0 paths changed since HEAD"
      assert_includes said, "gate: passed (0 ran now, 0 passed earlier)"
    end
  end

  def test_a_unit_named_with_a_ref_runs_only_when_the_change_reaches_it
    in_gated_tree do |root|
      write(root, UI, "UI = 2\n")
      said = gate(root, "--since", "HEAD", "poetry-core", "poetry-docs").last

      assert_equal ["bundle poetry-docs"], ran
      assert_match(/^not reached: poetry-core$/, said)
    end
  end

  def test_every_unit_runs_when_all_are_asked_for
    in_gated_tree do |root|
      status, said = gate(root, "--all")

      assert_equal [0, 5], [status, ran.size]
      assert_match(/^gate: every unit \(HEAD \h{8}\)$/, said)
    end
  end

  def test_a_command_line_that_asks_for_nothing_or_for_no_unit_at_a_time_is_a_usage_error
    in_gated_tree do |root|
      assert_equal [2, "gate: usage:"], refused(root)
      assert_equal [2, "gate: --jobs"], refused(root, "--all", "--jobs", "0")
      assert_equal [2, "gate: invalid"], refused(root, "--sinse", "HEAD")
    end
  end

  def test_a_unit_or_a_ref_it_does_not_know_is_a_usage_error_and_runs_nothing
    in_gated_tree do |root|
      assert_equal [2, "gate: no"], refused(root, "poetry-none")
      assert_equal [2, "gate: git"], refused(root, "--since", "no-such-ref")
      assert_empty ran
    end
  end

  private

  # @return [Array(Integer, String)] the exit status of a gate that ran nothing, and how what it said starts
  def refused(root, *arguments)
    status = nil
    said = capture_io { status = Gate.run(arguments, root: root) }.last
    [status, said[/\Agate: \S+/]]
  end
end
