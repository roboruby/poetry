# frozen_string_literal: true

require "test_helper"
require_relative "support/gate_runs"

# What `bin/gate --plan` prints (plan.rb), and that it runs nothing.
class GatePlanTest < Minitest::Test
  include GateRuns

  PASS = { "unit" => "poetry-docs", "at" => "2026-12-23T06:27:47Z",
           "commit" => "3ea00d0730ec327ae549e7a33f9e86ee039679b0", "uncommitted" => false }.freeze
  AT = Time.utc(2026, 12, 23, 6, 27, 47).localtime.strftime("%F %H:%M")
  PLAN = Gate::Plan.new([Gate::Plan::Entry.new(Gate::Unit.new(name: "poetry-ui")),
                         Gate::Plan::Entry.new(Gate::Unit.new(name: "poetry-motion"), "poetry-motion changed", "a"),
                         Gate::Plan::Entry.new(Gate::Unit.new(name: "poetry-docs"), "its bundle has poetry-motion",
                                               "b", PASS)])

  def test_the_plan_says_when_a_unit_passed_and_on_which_commit
    assert_equal "passed #{AT} on 3ea00d07", Gate::Plan.earlier(PASS)
    assert_equal "passed #{AT} on 3ea00d07, with changes not yet committed",
                 Gate::Plan.earlier(PASS.merge("uncommitted" => true))
  end

  def test_the_plan_lists_what_runs_then_what_passed_earlier_then_what_is_not_reached
    assert_equal ["poetry-motion  to run          poetry-motion changed",
                  "poetry-docs    passed earlier  its bundle has poetry-motion; passed #{AT} on 3ea00d07",
                  "poetry-ui      not reached"], PLAN.lines
  end

  def test_the_plan_knows_which_units_run_which_passed_earlier_and_which_are_not_reached
    assert_equal %w[poetry-motion], names(PLAN.to_run)
    assert_equal %w[poetry-docs], names(PLAN.passed)
    assert_equal %w[poetry-ui], names(PLAN.unreached)
  end

  def test_the_plan_of_a_change_says_why_each_unit_runs_and_runs_nothing
    in_gated_tree do |root|
      write(root, "gems/poetry-core/lib/core.rb", "CORE = 2\n")
      status, said = gate(root, "--since", "HEAD", "--plan")

      assert_equal [0, []], [status, ran]
      assert_equal ["poetry-core      to run          poetry-core changed",
                    "poetry-docs      to run          its bundle has poetry-core",
                    "poetry-ui        to run          its bundle has poetry-core",
                    "root             to run          #{Gate::Reach::ANYTHING}",
                    "npm-poetry-core  to run          poetry-core changed"], said.lines(chomp: true).drop(1)
    end
  end

  def test_the_plan_says_which_units_passed_earlier_on_this_content
    in_gated_tree do |root|
      gate(root, "poetry-ui")
      forget_calls
      status, said = gate(root, "--all", "--plan")

      assert_equal [0, []], [status, ran]
      assert_match(/^poetry-ui +passed earlier +--all; passed \d{4}-\d\d-\d\d \d\d:\d\d on \h{8}$/, said)
      assert_match(/^poetry-docs +to run +--all$/, said)
    end
  end

  def test_the_plan_names_the_units_a_change_does_not_reach_and_a_run_leaves_them_to_its_closing_lines
    in_gated_tree do |root|
      write(root, "gems/poetry-docs/app/docs.rb", "DOCS = 2\n")
      planned = gate(root, "--since", "HEAD", "--plan").last
      run = gate(root, "--since", "HEAD").last

      assert_match(/^poetry-core +not reached$/, planned)
      refute_match(/^poetry-core +not reached$/, run)
      assert_match(/^not reached: poetry-core, poetry-ui, npm-poetry-core$/, run)
    end
  end

  private

  def names(entries) = entries.map { |entry| entry.unit.name }
end
