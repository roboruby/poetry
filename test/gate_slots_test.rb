# frozen_string_literal: true

require "test_helper"
require "timeout"
require_relative "support/gate_pool"
require_relative "support/gate_tree"

# The machine-wide pool of slots (slots.rb), held and waited for by real
# processes: what a job is granted, that it waits while too few are free,
# and that a process which dies frees what it held.
class GateSlotsTest < Minitest::Test
  include GateTree
  include GatePool

  Slots = Gate::Slots

  def test_a_job_holds_what_it_wants_of_a_free_pool_and_never_more_than_the_pool_has
    in_pool(3) do |pool|
      assert_equal 2, pool.take(want: 2) { |granted| granted }
      assert_equal 3, pool.take(want: 9) { |granted| granted }
      assert_empty pool.holders
    end
  end

  def test_a_second_job_is_granted_what_the_first_left
    in_pool(3) do |pool|
      holder = hold_elsewhere(pool, want: 2, label: "bin/mutation poetry-ui")

      assert_equal 1, pool.take(want: 3) { |granted| granted }
      assert_equal [holder.to_s, "bin/mutation poetry-ui"], pool.holders.first.values_at(0, 2)
      assert_equal 2, pool.holders.size
    end
  end

  def test_a_job_waits_until_as_many_as_it_needs_are_free_and_says_so_once
    in_pool(3) do |pool|
      holder = hold_elsewhere(pool, want: 2)
      told = []
      waiter = Thread.new { pool.take(want: 3, at_least: 2, on_wait: -> { told << :waiting }) { |granted| granted } }

      assert_nil waiter.join(0.6), "two slots are held, so two are not free"
      release(holder)

      assert_equal [3, [:waiting]], [waiter.value, told]
    end
  end

  def test_a_process_that_dies_frees_its_slots
    in_pool(2) do |pool|
      holder = hold_elsewhere(pool, want: 2)
      Process.kill("KILL", holder)
      Process.wait(holder)

      assert_equal 2, Timeout.timeout(5) { pool.take(want: 2, at_least: 2) { |granted| granted } }
      assert_empty pool.holders
    end
  end

  # Each needs the whole pool. Taken slot by slot with no taker's lock,
  # two of them could each hold a part of it and wait on the other for ever.
  def test_jobs_that_each_need_the_whole_pool_run_one_after_another
    in_pool(3) do |pool|
      log = File.join(pool.dir, "log")
      jobs = Array.new(4) { fork { whole_pool(pool, log) } }
      Timeout.timeout(30) { jobs.each { |job| Process.wait(job) } }

      assert_equal %w[in out] * 4, File.readlines(log, chomp: true)
    end
  end

  def test_the_pool_is_the_environment_s_and_one_slot_for_a_processor_unless_it_names_a_count
    with_env("HEAVY_SLOTS" => "5", "HEAVY_SLOTS_DIR" => "/elsewhere/slots", "HEAVY_SLOTS_PATIENCE" => "7.5") do
      assert_equal [5, "/elsewhere/slots", 7.5], [Slots.size, Slots.dir, Slots.patience]
    end
    with_env("HEAVY_SLOTS" => nil, "HEAVY_SLOTS_DIR" => nil, "HEAVY_SLOTS_PATIENCE" => nil) do
      assert_equal [Etc.nprocessors, Gate::Caches.dir("heavy-slots"), 300], [Slots.size, Slots.dir, Slots.patience]
    end
    assert_equal([300, 0.0], %w[-1 0].map { |named| with_env("HEAVY_SLOTS_PATIENCE" => named) { Slots.patience } })
  end

  def test_switched_off_a_job_is_granted_what_it_asked_for_and_takes_no_slot
    Dir.mktmpdir do |dir|
      with_env("HEAVY_SLOTS" => "off", "HEAVY_SLOTS_DIR" => File.join(dir, "slots"), "HEAVY_SLOTS_HELD" => nil) do
        assert_equal 64, Slots.take(want: 64) { |granted| granted }
        assert_empty Slots.held_by_parent(64)
      end

      refute_path_exists File.join(dir, "slots")
    end
  end

  # Its parent holds the slots it runs in: a pool the parent fills would
  # never free up for it.
  def test_a_job_started_by_one_that_holds_slots_takes_none_of_its_own
    in_pool(2) do |pool|
      hold_elsewhere(pool, want: 2)
      with_env("HEAVY_SLOTS" => "2", "HEAVY_SLOTS_DIR" => pool.dir, "HEAVY_SLOTS_HELD" => "2") do
        assert_equal 2, Timeout.timeout(5) { Slots.take(want: 4) { |granted| granted } }
        assert_equal({ "HEAVY_SLOTS_HELD" => "2" }, Slots.held_by_parent(2))
      end
    end
  end
end
