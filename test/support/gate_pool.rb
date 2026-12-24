# frozen_string_literal: true

require "tmpdir"
require_relative "../../tools/gate/slots"

# A pool of slots in a folder of the test's own, and processes that hold
# its slots until the test lets them go (gate_slots_test.rb).
module GatePool
  private

  # A pool for the block, and the processes holding its slots released after.
  #
  # @param size [Integer] how many slots the pool has
  # @param patience [Numeric] seconds a job waits for the fewest slots it named
  # @yieldparam pool [Gate::Slots::Pool]
  def in_pool(size, patience: Gate::Slots::Pool::PATIENCE)
    Dir.mktmpdir do |dir|
      yield Gate::Slots::Pool.new(dir: File.join(dir, "slots"), size: size, notice: 0.1, patience: patience)
    ensure
      @releases.to_h.each_key { |pid| release(pid) }
    end
  end

  # @param pool [Gate::Slots::Pool]
  # @param extra [Hash{String => String, nil}] what else the block's environment names
  # @return [Hash{String => String, nil}] the environment in which that pool is the machine's own, with
  #   no slots held by a parent and no wait named but the pool's
  def machine(pool, extra = {})
    { "HEAVY_SLOTS" => pool.size.to_s, "HEAVY_SLOTS_DIR" => pool.dir, "HEAVY_SLOTS_HELD" => nil,
      "HEAVY_SLOTS_PATIENCE" => nil }.merge(extra)
  end

  # Holds slots in a process of its own until it is released.
  #
  # @return [Integer] that process
  def hold_elsewhere(pool, want:, label: "a job")
    held, holding = IO.pipe
    wait, go = IO.pipe
    pid = fork { holder(pool, { want: want, at_least: want, label: label }, holding, wait, [held, go]) }
    [holding, wait].each(&:close)
    (@releases ||= {})[pid] = go

    assert_equal "held\n", held.gets
    pid
  end

  def holder(pool, asked, holding, wait, others)
    others.each(&:close)
    pool.take(**asked) do
      holding.puts "held"
      wait.read
    end
    exit!(0)
  end

  def release(pid)
    go = @releases.delete(pid) or return
    go.close
    Process.wait(pid)
  rescue Errno::ECHILD
    nil
  end

  # Takes the whole pool in this process, writes that it is in, then that it is out.
  def whole_pool(pool, log)
    pool.take(want: pool.size, at_least: pool.size) do
      File.write(log, "in\n", mode: "a")
      sleep 0.05
      File.write(log, "out\n", mode: "a")
    end
    exit!(0)
  end
end
