# frozen_string_literal: true

require "test_helper"
require_relative "../../../eval/probes"
require_relative "../../../eval/reveal"

module Poetry
  module Eval
    # The parts of the behaviour tier that need no browser: how steps fold
    # into a verdict, and the committed record of the frozen arms. The
    # probe itself is proved in a browser by `rake eval:probe:self_test`.
    class ProbesTest < Minitest::Test
      def test_a_task_passes_only_when_every_step_held_and_a_failure_names_the_first_one
        all = Probes::STEPS.to_h { |step| [step, true] }

        assert_equal all.merge("pass" => true, "note" => nil), Probes.verdict(all)

        stuck = Probes.verdict(all.merge("escape_closes" => false, "focus_returns" => false))

        refute stuck["pass"]
        assert_equal "failed: Escape takes it away again", stuck["note"]
      end

      def test_a_probe_that_could_not_run_is_a_failure_with_its_reason
        record = Probes.verdict({}, "no visible trigger to use")

        refute record["pass"]
        assert_equal "no visible trigger to use", record["note"]
        assert_equal [false] * Probes::STEPS.size, record.values_at(*Probes::STEPS)
      end

      def test_the_summary_counts_passes_by_arm
        results = { "dialog" => { "a" => { "pass" => true }, "b" => { "pass" => false } },
                    "menu" => { "a" => { "pass" => true }, "b" => { "pass" => true } } }

        assert_equal "a: 2 of 2 pass; b: 1 of 2 pass", Probes.summary(results)
      end

      def test_the_committed_record_covers_every_task_with_a_trigger_and_this_librarys_arm_passes_each
        record = JSON.parse(Poetry::Ui.root.join("eval/probes.json").read)

        assert_equal Probes::STEPS, record["steps"]
        assert_equal REVEAL.keys.sort, record["tasks"].keys.sort
        record["tasks"].each do |task, arms|
          assert arms.dig("poetry", "pass"), "#{task}: #{arms.dig("poetry", "note")}"
        end
      end
    end
  end
end
