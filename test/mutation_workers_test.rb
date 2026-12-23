# frozen_string_literal: true

require "test_helper"
require "timeout"
require_relative "support/gate_pool"
require_relative "support/gate_tree"
require_relative "../tools/mutation/runner"

# The workers of a mutation run (workers.rb): a run given no count takes
# them from the machine's pool of slots, held here by real processes, and
# mutineer is started with the count the run holds.
class MutationWorkersTest < Minitest::Test
  include GateTree
  include GatePool

  Workers = Mutation::Workers
  # Writes down how it was started and the slots it was told are held for it.
  BUNDLE = "#!/bin/sh\necho \"$* held=${HEAVY_SLOTS_HELD:-none}\" > \"$STARTED\"\n"

  def test_a_run_given_no_count_holds_the_free_slots_and_tells_mutineer_that_many
    in_machine_pool(3) do |pool|
      held = Workers.hold(request, processors: 3) { |jobs, env| [jobs, env, pool.holders.map(&:last)] }

      assert_equal [%w[--jobs 3], { "HEAVY_SLOTS_HELD" => "3" }, ["bin/mutation poetry-core"] * 3], held
      assert_empty pool.holders
    end
  end

  def test_a_run_holds_no_more_slots_than_mutineer_would_start_workers
    in_machine_pool(6) do |pool|
      said = capture_io { @held = Workers.hold(request, processors: 2) { |jobs, _env| [jobs, pool.holders.size] } }

      assert_equal [%w[--jobs 2], 2], @held
      assert_equal ["", ""], said, "it runs the workers it would have run"
    end
  end

  def test_a_run_takes_what_the_other_jobs_left_and_says_so
    in_machine_pool(4) do |pool|
      hold_elsewhere(pool, want: 2)
      jobs = nil
      said = capture_io { jobs = Workers.hold(request, processors: 4) { |flags, _env| flags } }.last

      assert_equal %w[--jobs 2], jobs
      assert_equal "[poetry] 2 jobs: the slots free in the machine's pool\n", said
    end
  end

  # A run can last an hour: a gate started beside one finds slots free.
  def test_a_run_leaves_a_quarter_of_the_pool_to_the_other_jobs
    in_machine_pool(8) do |pool|
      assert_equal [%w[--jobs 6], 6], Workers.hold(request, processors: 8) { |jobs, _env| [jobs, pool.holders.size] }
      assert_equal([1, 2, 3, 3, 12], [1, 2, 3, 4, 16].map { |size| Workers.asked(99, size) })
    end
  end

  def test_a_run_waits_until_half_of_the_workers_it_would_start_are_free
    in_machine_pool(4) do |pool|
      holder = hold_elsewhere(pool, want: 3)
      run = Thread.new { Workers.hold(request, processors: 4) { |jobs, _env| jobs } }

      assert_nil run.join(0.5), "one slot is free, and it waits for two"
      release(holder)

      assert_equal %w[--jobs 3], Timeout.timeout(10) { run.value }
    end
  end

  # The caller has chosen: the run starts at once, in a pool another job fills.
  def test_a_run_given_a_count_takes_no_slot_and_is_started_as_it_was_asked
    in_machine_pool(2) do |pool|
      hold_elsewhere(pool, want: 2)

      assert_equal [[], {}], Timeout.timeout(5) { Workers.hold(request("--jobs", "8")) { |jobs, env| [jobs, env] } }
      assert_equal [[], {}], Timeout.timeout(5) { Workers.hold(request("--jobs=8")) { |jobs, env| [jobs, env] } }
      assert_equal 2, pool.holders.size
    end
  end

  def test_with_the_pool_switched_off_a_run_is_started_as_it_was_before_there_was_one
    in_machine_pool(2) do |pool|
      with_env("HEAVY_SLOTS" => "off") do
        assert_equal [[], {}], Workers.hold(request, processors: 8) { |jobs, env| [jobs, env] }
      end

      refute_path_exists pool.dir
    end
  end

  def test_a_run_started_by_a_job_that_holds_slots_uses_those_and_takes_none_of_its_own
    in_machine_pool(4) do |pool|
      with_env("HEAVY_SLOTS_HELD" => "2") do
        capture_io { @held = Workers.hold(request, processors: 4) { |jobs, _env| [jobs, pool.holders.size] } }

        assert_equal [%w[--jobs 2], 0], @held
      end
    end
  end

  def test_mutineer_is_started_with_the_workers_the_run_holds
    in_machine_pool(3) do |pool|
      started = started_by_a_run(File.dirname(pool.dir), request)

      assert_match(%r{\Aexec ruby -I/a/tool/lib /a/tool/bin/mutineer run lib/a\.rb .* --jobs 3 held=3\n\z}, started)
    end
  end

  def test_mutineer_is_started_with_the_count_the_caller_chose_and_told_of_no_slots
    in_machine_pool(3) do |pool|
      started = started_by_a_run(File.dirname(pool.dir), request("--jobs", "8"))

      assert_match(/ --jobs 8 held=none\n\z/, started)
      refute_includes started, "--jobs 3"
    end
  end

  private

  # A pool of that size as the machine's own, for the block.
  def in_machine_pool(size)
    in_pool(size) do |pool|
      with_env("HEAVY_SLOTS" => size.to_s, "HEAVY_SLOTS_DIR" => pool.dir, "HEAVY_SLOTS_HELD" => nil) { yield pool }
    end
  end

  def request(*extra) = Mutation::Request.new("poetry-core", %w[lib/a.rb], nil, false, false, extra)

  # Runs Mutation.mutate with a `bundle` that only writes down how it was
  # started. mutineer is not in this bundle, so a folder stands for it.
  #
  # @return [String] the command line mutineer was started with, and the slots it was told are held
  def started_by_a_run(dir, request)
    File.write(File.join(dir, "bundle"), BUNDLE, perm: 0o755)
    with_env("PATH" => "#{dir}#{File::PATH_SEPARATOR}#{ENV.fetch("PATH")}", "STARTED" => File.join(dir, "started")) do
      capture_io { with_tool("/a/tool") { Mutation.mutate(dir, request, nil, judges: []) } }
    end
    File.read(File.join(dir, "started"))
  end

  def with_tool(folder)
    found = Mutation.method(:mutineer)
    Mutation.define_singleton_method(:mutineer) { folder }
    yield
  ensure
    Mutation.define_singleton_method(:mutineer, found)
  end
end
