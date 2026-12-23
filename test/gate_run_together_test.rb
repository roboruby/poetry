# frozen_string_literal: true

require "test_helper"
require "rbconfig"
require "timeout"
require_relative "support/gate_runs"

# How the gate's units share the machine (run.rb, slots.rb): how many run
# at once, the slots each holds and is told, and that the gate ends what
# it started.
class GateRunTogetherTest < Minitest::Test
  include GateRuns

  RUNNER = File.expand_path("../tools/gate/runner", __dir__)
  GEMS = %w[poetry-core poetry-ui poetry-docs].freeze
  # Says when it starts and when it ends, with a moment between.
  TRACED = "echo in >> \"$GATE_TRACE\"\nsleep 0.1\necho out >> \"$GATE_TRACE\"\n"
  # Says when it starts, and ends once three have started or ten seconds have passed.
  TOGETHER = <<~SH
    echo in >> "$GATE_TRACE"
    tries=0
    while [ "$(grep -c in "$GATE_TRACE")" -lt 3 ] && [ "$tries" -lt 500 ]; do
      sleep 0.02
      tries=$((tries + 1))
    done
    echo out >> "$GATE_TRACE"
  SH
  # Starts a process of its own, says which, and waits for it.
  WAITING = "sleep 60 &\necho $! > \"$GATE_TRACE\"\nwait\n"

  def test_a_unit_whose_tests_fork_workers_is_told_the_slots_it_was_granted
    in_gated_tree(slots: "3") do |root|
      gate(root, "poetry-docs", "npm-poetry-core", "--jobs", "1")

      assert_equal(["workers=3"] * 2, calls.map { |call| call[/workers=\d*/] }, "each asks for more of a pool of three")
    end
  end

  def test_with_the_pool_switched_off_a_unit_is_told_what_it_asked_for
    in_gated_tree(slots: "off") do |root|
      gate(root, "poetry-docs", "poetry-ui")

      assert_equal ["workers=", "workers=4"], calls.map { |call| call[/workers=\d*/] }.sort
      refute_path_exists "#{@beside}/slots"
    end
  end

  # A unit that takes the pool's last slot leaves the next one waiting,
  # whatever --jobs allows.
  def test_units_wait_for_slots_of_the_pool
    in_gated_tree(slots: "1") do |root|
      GEMS.first(2).each { |gem| write(root, "gems/#{gem}/.during", TRACED) }
      gate(root, *GEMS.first(2), "--jobs", "2")

      assert_equal %w[in out in out], trace
    end
  end

  def test_no_more_units_run_at_once_than_jobs_allows
    in_gated_tree do |root|
      GEMS.each { |gem| write(root, "gems/#{gem}/.during", TRACED) }
      gate(root, *GEMS, "--jobs", "1")

      assert_equal %w[in out] * 3, trace
    end
  end

  def test_as_many_units_run_at_once_as_jobs_allows
    in_gated_tree do |root|
      GEMS.each { |gem| write(root, "gems/#{gem}/.during", TOGETHER) }
      gate(root, *GEMS, "--jobs", "3")

      assert_equal %w[in in in out out out], trace
    end
  end

  # The units are in process groups of their own, so the gate is what
  # ends them.
  def test_a_gate_that_is_interrupted_ends_what_its_units_started_and_starts_no_other
    in_gated_tree do |root|
      write(root, "gems/poetry-core/.during", WAITING)
      gate = spawn_gate(root, "poetry-core", "poetry-ui", "--jobs", "1")
      started = started_by_unit
      Process.kill("INT", gate)

      assert_equal 130, Timeout.timeout(20) { Process.wait2(gate) }.last.exitstatus
      assert_raises(Errno::ESRCH) { Timeout.timeout(5) { sleep 0.05 while Process.kill(0, started) } }
      assert_equal ["bundle poetry-core"], ran
    end
  end

  private

  def in_gated_tree(**)
    super do |root|
      with_env("GATE_TRACE" => "#{@beside}/trace") { yield root }
    end
  end

  def trace = File.exist?("#{@beside}/trace") ? File.readlines("#{@beside}/trace", chomp: true) : []

  # The gate in a process of its own, as bin/gate starts it.
  #
  # @return [Integer] that process
  def spawn_gate(root, *)
    script = "require #{RUNNER.dump}; exit Gate.run(ARGV, root: #{root.dump})"
    Process.spawn(Gate::Run::CLEAN, RbConfig.ruby, "-e", script, *, "--logs", "#{@beside}/logs",
                  out: File::NULL, err: File::NULL)
  end

  # @return [Integer] the process a waiting unit started, once it says which
  def started_by_unit
    Timeout.timeout(20) { sleep 0.05 until trace.any? }
    trace.first.to_i
  end
end
