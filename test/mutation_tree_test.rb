# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require_relative "../tools/mutation/runner"

# The tree a run happens in: one for each checkout, and held by one run at
# a time. A second run into a held tree stops at once and says who holds it.
class MutationTreeTest < Minitest::Test
  Tree = Mutation::Tree

  def test_each_checkout_has_a_tree_of_its_own_under_the_temporary_folder
    one = Tree.default("/work/poetry")

    refute_equal one, Tree.default("/work/poetry-feature")
    assert_equal one, Tree.default("/work/poetry")
    assert_match %r{\A#{Regexp.escape(Dir.tmpdir)}/poetry-mutation-\h{8}\z}, one
  end

  def test_the_tree_is_this_checkout_s_unless_one_is_named
    with_tree(nil) { assert_equal Tree.default(Mutation::ROOT), Tree.path }
    with_tree("/elsewhere/tree") { assert_equal "/elsewhere/tree", Tree.path }
  end

  def test_a_second_run_into_a_held_tree_is_refused_at_once_and_told_who_holds_it
    in_tree do |tree|
      holder = hold_elsewhere("bin/mutation poetry-ui --guarded")
      error = assert_raises(Tree::Busy) { Tree.hold("bin/mutation poetry-core") { :ran } }

      assert_includes error.message, "held by process #{holder} (bin/mutation poetry-ui --guarded, since "
      assert_includes error.message, "POETRY_MUTATION_TREE=#{tree}-2 bin/mutation poetry-core"
    end
  end

  def test_a_run_refused_ends_with_status_2_before_it_touches_the_tree
    in_tree do |tree|
      holder = hold_elsewhere("bin/mutation poetry-ui --guarded")

      assert_output(nil, /held by process #{holder}/) { assert_equal 2, Mutation.run(%w[poetry-core --guarded]) }
      refute_path_exists tree
    end
  end

  # A run in place takes no lock: what a change since HEAD owes is nothing,
  # and it says so though another process holds the tree.
  def test_a_run_in_place_takes_no_lock
    in_tree do
      hold_elsewhere("bin/mutation poetry-ui")

      assert_output(/nothing changed since HEAD/) { assert_equal 0, Mutation.run(%w[--since HEAD --here]) }
    end
  end

  def test_the_tree_is_free_again_once_its_holder_has_ended
    in_tree do
      release(hold_elsewhere("bin/mutation poetry-ui"))

      assert_equal :ran, Tree.hold("bin/mutation poetry-core") { :ran }
    end
  end

  # Two runs started together: the one refused can read the lock before the
  # one that took it has written itself in, over what a run that has ended
  # wrote. The lock names no one once its run is done, and a process that
  # has ended is never named.
  def test_a_lock_names_no_one_once_its_run_has_ended_nor_a_process_that_has_ended
    in_tree do |tree|
      Tree.hold("bin/mutation poetry-core") { :ran }

      assert_empty File.read("#{tree}.lock")
      File.write("#{tree}.lock", "#{ended_process}\n2026-12-09 23:35:00\nbin/mutation poetry-core\n")

      assert_empty(File.open("#{tree}.lock") { |lock| Tree.holder(lock) })
    end
  end

  # `bin/mutation --since REF` runs each gem in the one process that holds
  # the tree, and must not lock itself out.
  def test_a_run_inside_a_run_of_the_same_process_already_holds_the_tree
    in_tree do
      inner = Tree.hold("bin/mutation --since HEAD~1") { Tree.hold("bin/mutation poetry-core") { :inner } }

      assert_equal :inner, inner
      assert_empty Tree.holding
    end
  end

  private

  def with_tree(dir)
    before = ENV.fetch("POETRY_MUTATION_TREE", nil)
    dir ? ENV.store("POETRY_MUTATION_TREE", dir) : ENV.delete("POETRY_MUTATION_TREE")
    yield
  ensure
    before ? ENV.store("POETRY_MUTATION_TREE", before) : ENV.delete("POETRY_MUTATION_TREE")
  end

  # A tree in a folder of its own for the block, and the processes holding
  # it released after.
  def in_tree
    Dir.mktmpdir do |dir|
      with_tree(File.join(dir, "tree")) { yield File.join(dir, "tree") }
    ensure
      @holders.to_a.each { |pid| release(pid) }
    end
  end

  # Holds the tree in a process of its own until it is released.
  #
  # @return [Integer] that process
  def hold_elsewhere(command)
    held, holding = IO.pipe
    wait, go = IO.pipe
    pid = fork { holder(command, holding, wait, [held, go]) }
    [holding, wait].each(&:close)
    (@releases ||= {})[pid] = go
    (@holders ||= []) << pid

    assert_equal "held\n", held.gets
    pid
  end

  def holder(command, holding, wait, others)
    others.each(&:close)
    Tree.hold(command) do
      holding.puts "held"
      wait.read
    end
    exit!(0)
  end

  # @return [Integer] the pid of a process that has ended
  def ended_process
    pid = Process.spawn("true")
    Process.wait(pid)
    pid
  end

  def release(pid)
    go = @releases.delete(pid) or return
    go.close
    Process.wait(pid)
  end
end
