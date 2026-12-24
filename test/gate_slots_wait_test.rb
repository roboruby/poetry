# frozen_string_literal: true

require "test_helper"
require "timeout"
require_relative "support/gate_pool"
require_relative "support/gate_tree"
require_relative "../tools/mutation/runner"

# What a job does that finds fewer slots free than it needs (slots.rb),
# among real processes: a job that fits starts past one that waits for
# more, that one waits only so long, and one that waits for a single slot
# keeps its place.
class GateSlotsWaitTest < Minitest::Test
  include GateTree
  include GatePool

  # Made to wait behind it, every later job stood still for as long as a
  # long job held most of the pool.
  def test_a_job_that_fits_in_what_is_free_starts_past_one_that_waits_for_more
    in_pool(3) do |pool|
      holder = hold_elsewhere(pool, want: 2)
      waiter = Thread.new { pool.take(want: 3, at_least: 2) { |granted| granted } }

      assert_nil waiter.join(0.4), "one slot is free, and it waits for two"
      assert_equal 1, Timeout.timeout(10) { pool.take(want: 1) { |granted| granted } }
      release(holder)

      assert_equal 3, Timeout.timeout(10) { waiter.value }
    end
  end

  # Jobs that fit in the free slots could pass it for ever.
  def test_a_job_that_has_waited_out_the_pool_s_patience_starts_with_the_slots_that_are_free
    in_pool(3, patience: 0.5) do |pool|
      hold_elsewhere(pool, want: 2)
      since = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      granted = Timeout.timeout(10) { pool.take(want: 3, at_least: 2) { |count| count } }

      assert_equal 1, granted
      assert_operator Process.clock_gettime(Process::CLOCK_MONOTONIC) - since, :>, 0.5
    end
  end

  def test_its_patience_over_a_job_still_waits_while_no_slot_is_free_and_says_so_once
    in_pool(2, patience: 0) do |pool|
      holder = hold_elsewhere(pool, want: 2)
      told = []
      waiter = Thread.new { pool.take(want: 2, at_least: 2, on_wait: -> { told << :waiting }) { |granted| granted } }

      assert_nil waiter.join(0.6), "both slots are held"
      release(holder)

      assert_equal [2, [:waiting]], [Timeout.timeout(10) { waiter.value }, told]
    end
  end

  # None of the jobs behind it could start, and the next slot freed is its
  # own: a job started the moment the slot is free looks at once, between
  # two looks of the one that waited.
  def test_a_job_that_waits_for_one_slot_keeps_its_place_before_a_job_started_after_it
    in_pool(1) do |pool|
      holder = hold_elsewhere(pool, want: 1)
      first = one_slot(pool, :first)

      assert_nil first.join(0.6), "the slot is held"
      refute taker_free?(pool), "it keeps the taker lock while it waits"
      release(holder)
      Timeout.timeout(20) { [first, one_slot(pool, :later)].each(&:join) }

      assert_equal %i[first later], Array.new(2) { @order.pop }
    end
  end

  def test_a_mutation_run_that_has_waited_out_the_pool_s_patience_starts_with_the_workers_that_are_free
    in_pool(4) do |pool|
      hold_elsewhere(pool, want: 3)
      said = with_env(machine(pool, "HEAVY_SLOTS_PATIENCE" => "0.3")) do
        capture_io { @jobs = Timeout.timeout(20) { Mutation::Workers.hold(request, processors: 4) { |jobs, _env| jobs } } }
      end

      assert_equal [%w[--jobs 1], "[poetry] 1 jobs: the slots free in the machine's pool\n"], [@jobs, said.last]
    end
  end

  private

  # Takes one slot in a thread of its own, and writes its name down when it holds it.
  #
  # @return [Thread]
  def one_slot(pool, name)
    order = (@order ||= Queue.new)
    Thread.new { pool.take(want: 1) { order << name } }
  end

  # @return [Boolean] whether no job holds the pool's taker lock
  def taker_free?(pool)
    taker = File.join(pool.dir, Gate::Slots::Pool::TAKER)
    File.open(taker) { |lock| lock.flock(File::LOCK_EX | File::LOCK_NB) } != false
  end

  def request = Mutation::Request.new("poetry-core", %w[lib/a.rb], nil, false, false, [])
end
