# frozen_string_literal: true

require "test_helper"
require_relative "support/gate_runs"

# What the gate takes from its store instead of running (session.rb,
# store.rb): a unit that passed on exactly this content, in any checkout,
# and never one whose content it cannot vouch for.
class GateRememberedTest < Minitest::Test
  include GateRuns

  UI = "gems/poetry-ui/lib/ui.rb"
  PLANNED = /^poetry-ui +passed earlier +poetry-ui changed; passed \d{4}-\d\d-\d\d \d\d:\d\d on \h{8}, with changes/

  def test_the_same_content_is_not_run_again
    in_gated_tree do |root|
      write(root, UI, "UI = 2\n")
      gate(root, "--since", "HEAD")
      forget_calls
      status, said = gate(root, "--since", "HEAD")

      assert_equal [0, []], [status, ran]
      assert_includes said, "gate: passed (0 ran now, 3 passed earlier)"
    end
  end

  def test_the_gate_says_when_a_unit_passed_and_on_which_commit
    in_gated_tree do |root|
      write(root, UI, "UI = 2\n")
      said = Array.new(2) { gate(root, "--since", "HEAD").last }.last
      head = git(root, "rev-parse", "HEAD")[0, 8]

      assert_match(PLANNED, said)
      assert_match(/^passed earlier: poetry-docs \(passed .* on #{head}, with changes not yet committed\), /, said)
      assert_match(/^ran now: none$/, said)
    end
  end

  def test_a_pass_stands_once_the_change_is_committed
    in_gated_tree do |root|
      write(root, UI, "UI = 2\n")
      gate(root, "--since", "HEAD")
      commit(root, "the change")
      forget_calls

      assert_equal [0, []], [gate(root, "--since", "HEAD~1").first, ran]
    end
  end

  def test_a_pass_falls_with_the_next_change_to_what_the_unit_reads
    in_gated_tree do |root|
      gate(root, "--all")
      forget_calls
      write(root, "gems/poetry-docs/app/docs.rb", "DOCS = 2\n")

      assert_equal 0, gate(root, "--all", "--jobs", "1").first
      assert_equal ["bundle poetry-docs", "bundle #{File.basename(root)}"], ran
    end
  end

  # The store is the machine's: a second worktree of the same commit does
  # not pay for what the first one ran.
  def test_a_pass_stands_in_another_checkout_that_holds_the_same_files
    in_gated_tree do |root|
      gate(root, "--all")
      forget_calls
      git(root, "clone", "--quiet", root, "#{@beside}/other")
      status, said = gate("#{@beside}/other", "--all")

      assert_equal [0, []], [status, ran]
      assert_includes said, "gate: passed (0 ran now, 5 passed earlier)"
    end
  end

  def test_fresh_runs_what_passed_earlier_and_still_remembers_what_passes
    in_gated_tree do |root|
      gate(root, "--all")
      forget_calls
      said = gate(root, "--all", "--fresh").last

      assert_equal 5, ran.size
      assert_includes said, "gate: passed (5 ran now, 0 passed earlier)"
      assert_includes gate(root, "--all").last, "gate: passed (0 ran now, 5 passed earlier)"
    end
  end

  # What ran is neither the content it started on nor the content now.
  def test_a_unit_whose_files_change_while_it_runs_is_not_remembered
    in_gated_tree do |root|
      write(root, "gems/poetry-ui/.during", "echo '# more' >> lib/ui.rb\n")
      status, said = gate(root, "poetry-ui")

      assert_equal 0, status
      assert_includes said, " s)  #{Gate::Session::MOVED}\n"
      assert_includes gate(root, "poetry-ui").last, "gate: passed (1 ran now, 0 passed earlier)"
    end
  end

  def test_a_unit_that_reads_a_folder_outside_the_tree_is_run_every_time
    in_gated_tree do |root|
      with_env("POETRY_COMMUNITY_REGISTRY" => "/a/registry") do
        said = Array.new(2) { gate(root, "poetry-docs", "poetry-ui").last }.last

        assert_match(/^poetry-docs exit 0 \(\d+ s\)  not remembered: it reads POETRY_COMMUNITY_REGISTRY$/, said)
        assert_includes said, "gate: passed (1 ran now, 1 passed earlier)"
      end
    end
  end

  def test_a_failure_is_never_remembered
    in_gated_tree do |root|
      write(root, "gems/poetry-ui/.during", "exit 3\n")
      gate(root, "poetry-ui")

      refute_path_exists "#{@beside}/store/passes"
      assert_equal 1, gate(root, "poetry-ui").first
    end
  end
end
