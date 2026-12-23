# frozen_string_literal: true

require "fileutils"
require_relative "slots"

module Gate
  # What one unit did: its exit status, its seconds (the wait for slots is
  # not in them), its log, and why its pass was not remembered when it was
  # not.
  Result = Struct.new(:unit, :status, :seconds, :log, :note) do
    # @return [Boolean]
    def passed? = status.zero?

    # @return [String] what the gate prints as the unit ends: its exit status, its seconds, its log when it failed
    def line
      "#{unit.name} exit #{status} (#{seconds} s)#{"  #{log}" unless passed?}#{"  #{note}" if note}"
    end
  end

  # Runs units: each in its own folder, with the caller's Bundler settings
  # dropped, to a log of its own, a few at a time (`--jobs`), the ones that
  # took longest last time first. A unit holds the slots it asks for from
  # the machine's pool while it runs (slots.rb), and is told how many it
  # was granted in the variables its table names. Each step's exit status
  # decides: nothing is read from what a unit prints.
  class Run
    # A unit runs in its folder's own bundle, whatever started the gate.
    CLEAN = { "BUNDLE_GEMFILE" => nil, "BUNDLE_LOCKFILE" => nil, "BUNDLE_BIN_PATH" => nil, "BUNDLER_VERSION" => nil,
              "BUNDLER_SETUP" => nil, "RUBYOPT" => nil, "RUBYLIB" => nil, "GEM_HOME" => nil, "GEM_PATH" => nil }.freeze
    # Seconds a unit is given to end once it has been told to.
    GRACE = 10
    # The status of a step that was not started because the gate was told to end.
    STOPPED = 130

    # @param root [String] the checkout
    # @param logs [String] the folder of the logs
    # @param jobs [Integer] the units run at once
    # @param out [IO] where each unit's line goes as it ends
    def initialize(root:, logs:, jobs:, out:)
      @root = root
      @logs = logs
      @jobs = jobs
      @out = out
      @said = Mutex.new
      @running = {}
      @stopping = false
    end

    # Runs the units and gives each result to the block as its unit ends;
    # what the block answers is the result's note.
    #
    # @param units [Array<Unit>] in the order they are to start
    # @yieldparam result [Result]
    # @return [Array<Result>]
    def call(units, &)
      FileUtils.mkdir_p(@logs)
      queue = units.each_with_object(Queue.new) { |unit, waiting| waiting << unit }.close
      workers = Array.new([@jobs, units.size].min) { Thread.new { work(queue, &) } }
      workers.flat_map(&:value)
    rescue SignalException, StandardError
      stop(queue, workers)
      raise
    end

    # @param unit [Unit]
    # @return [String] the unit's log
    def log(unit) = File.join(@logs, "#{unit.name}.log")

    private

    def work(queue)
      results = []
      while (unit = queue.pop)
        result = hold(unit)
        result.note = yield(result) if block_given?
        say(result.line)
        results << result
      end
      results
    end

    # Runs one unit holding its slots.
    def hold(unit)
      waiting = -> { say("#{unit.name} waits for a slot of the machine's pool") }
      Slots.take(want: unit.slots, label: "bin/gate #{unit.name}", on_wait: waiting) do |granted|
        started = clock
        status = steps(unit, environment(unit, granted))
        Result.new(unit, status, (clock - started).round, log(unit))
      end
    end

    # @return [Integer] the status of the first step that failed, or 0
    def steps(unit, env)
      unit.steps.each do |command|
        status = step(unit, command, env)
        return status unless status.zero?
      end
      0
    end

    def step(unit, command, env)
      return STOPPED if @stopping

      File.write(log(unit), "$ #{command.join(" ")}\n", mode: "a")
      pid = Process.spawn(env, *command, chdir: File.join(@root, unit.dir), in: File::NULL, out: [log(unit), "a"],
                                         err: %i[child out], pgroup: true)
      ended(pid)
    rescue Errno::ENOENT, Errno::EACCES => e
      File.write(log(unit), "#{e.message}\n", mode: "a")
      127
    end

    # @return [Integer] the process's exit status, 128 and the signal's number when a signal ended it
    def ended(pid)
      @running[pid] = true
      status = Process.wait2(pid).last
      status.exitstatus || (128 + status.termsig)
    ensure
      @running.delete(pid)
    end

    def environment(unit, granted)
      given = unit.env.transform_values { |value| value.gsub("{slots}", granted.to_s) }
      CLEAN.merge(Slots.held_by_parent(granted), given)
    end

    def say(text)
      @said.synchronize do
        @out.puts text
        @out.flush
      end
    end

    # Ends what is running: no unit starts after this, and each running one
    # is told to end with everything it started, then made to once GRACE
    # seconds have passed.
    def stop(queue, workers)
      @stopping = true
      queue.clear
      tell("TERM")
      started = clock
      sleep 0.05 while @running.any? && clock - started < GRACE
      tell("KILL")
      workers.each(&:kill)
    end

    # Sends a signal to every running unit's process group.
    def tell(signal)
      @running.dup.each_key do |pid|
        Process.kill(signal, -pid)
      rescue Errno::ESRCH, Errno::EPERM
        nil
      end
    end

    def clock = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  end
end
