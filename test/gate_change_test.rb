# frozen_string_literal: true

require "test_helper"
require_relative "support/gate_tree"
require_relative "../tools/gate/runner"

# What counts as the change `bin/gate --since REF` gates (Reach.changed):
# what differs between the ref and HEAD, what is not committed, and what
# git does not know yet.
class GateChangeTest < Minitest::Test
  include GateTree

  CORE = "gems/poetry-core/lib/core.rb"
  NEW = "gems/poetry-docs/app/new.rb"
  UI = "gems/poetry-ui/lib/ui.rb"

  def test_the_change_is_what_differs_from_the_ref_with_what_is_not_committed_and_what_git_does_not_know
    in_tree do |root|
      write(root, UI, "UI = 2\n")
      commit(root, "a change")
      write(root, CORE, "CORE = 2\n")
      write(root, NEW, "")

      assert_equal [CORE, NEW, UI], Gate::Reach.changed(root, "HEAD~1")
      assert_equal [CORE, NEW], Gate::Reach.changed(root, "HEAD")
    end
  end

  def test_a_file_git_ignores_is_no_part_of_the_change
    in_tree do |root|
      write(root, "tmp/gate/run.log", "ignored")
      write(root, "gems/poetry-ui/Gemfile.lock", "ignored")

      assert_empty Gate::Reach.changed(root, "HEAD")
    end
  end

  def test_a_file_moved_counts_where_it_was_and_where_it_is
    in_tree do |root|
      git(root, "mv", CORE, "gems/poetry-ui/lib/core.rb")
      commit(root, "moved")

      assert_equal [CORE, "gems/poetry-ui/lib/core.rb"], Gate::Reach.changed(root, "HEAD~1")
    end
  end

  def test_a_ref_git_does_not_know_stops_the_gate
    in_tree do |root|
      failure = assert_raises(Gate::Failure) { Gate::Reach.changed(root, "no-such-ref") }

      assert_match(/\Agit diff: .*no-such-ref/, failure.message)
      assert_equal 1, failure.message.lines.size
    end
  end
end
