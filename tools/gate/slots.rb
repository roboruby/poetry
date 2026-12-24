# frozen_string_literal: true

require "etc"
require "fileutils"
require "rbconfig"

module Gate
  # A machine-wide limit on heavy jobs. Several sessions share one machine,
  # and each gate, browser proof and mutation run used to choose its own
  # worker count: one gate took 2,298 seconds of test time run four gems at
  # a time and 1,253 run two at a time, on eight processors that other
  # sessions were loading too. A pool of slots is what they share now, one
  # slot for a processor unless HEAVY_SLOTS names another count. A job
  # takes as many slots as the processors it is about to load, and waits
  # while too few are free.
  #
  #   Gate::Slots.take(want: 4) { |granted| run_with(granted) }
  #   bin/heavy --want 4 -- npx vitest run --maxWorkers={slots}
  #
  # A slot is a lock file under HEAVY_SLOTS_DIR, or in the user's cache
  # folder (dir), held with flock: the lock goes with the process however
  # it ends, so a job that dies frees its slots. A job takes its slots
  # while it alone holds the taker lock, so two jobs never wait on each
  # other with part of what each needs. One that needs a single slot keeps
  # the taker lock while none is free: the jobs after it wait behind it,
  # none of them could start, and the next slot freed is its own. One that
  # needs more and finds too few lets the lock go and looks again a moment
  # later, so a job that fits in what is free starts past it: kept through
  # that wait, the lock held every later job behind a run that waited for
  # three slots while a long job held six of the eight, and three sessions'
  # gates stood still for half an hour. Jobs that fit could pass such a job
  # for ever, so it waits for the fewest it named only so long (five
  # minutes, or HEAVY_SLOTS_PATIENCE seconds): after that it needs a single
  # slot, as the other jobs do, and starts with the slots that are free.
  # Only the job that holds the taker lock has a place: the jobs that wait
  # for the lock get it in no fixed order.
  #
  # HEAVY_SLOTS=off takes no slot and grants what was asked for. A job
  # started by one that holds slots (HEAVY_SLOTS_HELD, which bin/gate and
  # bin/heavy set for what they run) takes none of its own either: it is
  # counted already, and a pool its parent holds would never free up for it.
  module Slots
    # The count of slots, or "off".
    COUNT = "HEAVY_SLOTS"
    # Where the lock files are.
    FOLDER = "HEAVY_SLOTS_DIR"
    # The slots the job that started this one holds for it.
    HELD = "HEAVY_SLOTS_HELD"
    # Seconds a job waits for the fewest slots it named, when not the pool's own five minutes.
    WAIT = "HEAVY_SLOTS_PATIENCE"

    module_function

    # Runs the block holding slots of the machine's pool.
    #
    # @param want [Integer] the slots to hold when that many are free
    # @param at_least [Integer] the fewest to start with, until the job has waited out the pool's patience
    # @param label [String] what is running, for a job that finds the pool held
    # @param on_wait [Proc, nil] called once, when the job has waited a moment
    # @yieldparam granted [Integer] the slots held: from at_least to want, or fewer after a long wait
    # @return [Object] what the block returns
    def take(want:, at_least: 1, label: $PROGRAM_NAME, on_wait: nil, &)
      return yield(want) if off?
      return yield([want, held].min) if held

      pool.take(want: want, at_least: at_least, label: label, on_wait: on_wait, &)
    end

    # @return [Boolean] whether HEAVY_SLOTS switches the pool off
    def off? = ENV[COUNT] == "off"

    # @return [Integer, nil] the slots the job that started this one holds for it
    def held
      count = Integer(ENV.fetch(HELD, nil), exception: false)
      count if count&.positive?
    end

    # @param granted [Integer] the slots a job holds
    # @return [Hash{String => String}] what tells the processes it starts that they are counted
    def held_by_parent(granted) = off? ? {} : { HELD => granted.to_s }

    # @return [Pool] the machine's pool, as the environment sets it
    def pool = Pool.new(dir: dir, size: size, patience: patience)

    # @return [Numeric] the seconds a job waits for the fewest slots it named: the pool's own, unless
    #   HEAVY_SLOTS_PATIENCE names a count
    def patience
      seconds = Float(ENV.fetch(WAIT, nil), exception: false)
      seconds && !seconds.negative? ? seconds : Pool::PATIENCE
    end

    # @return [Integer] one slot for a processor, unless HEAVY_SLOTS names a count
    def size
      count = Integer(ENV.fetch(COUNT, nil), exception: false)
      count&.positive? ? count : Etc.nprocessors
    end

    # @return [String] the folder of the lock files
    def dir = ENV.fetch(FOLDER) { Caches.dir("heavy-slots") }

    # A pool of slots in one folder.
    class Pool
      # Seconds between two looks at the slots while too few are free.
      POLL = 0.2
      # Seconds a job waits before it says that it is waiting.
      NOTICE = 2
      # Seconds a job waits for the fewest slots it named before it starts with the ones that are free.
      PATIENCE = 300
      # The lock a job holds for each look at the slots, and through its wait when it needs a single slot.
      TAKER = "taker.lock"

      # @return [String] the folder of the lock files
      attr_reader :dir
      # @return [Integer] how many slots there are
      attr_reader :size

      # @param dir [String]
      # @param size [Integer]
      # @param notice [Numeric] seconds a job waits before it says so
      # @param patience [Numeric] seconds a job waits for the fewest slots it named
      def initialize(dir:, size:, notice: NOTICE, patience: PATIENCE)
        @dir = dir
        @size = size
        @notice = notice
        @patience = patience
      end

      # Waits until at_least slots are free, then holds up to want of the
      # free ones for the block. A job that has waited out the pool's
      # patience needs a single slot.
      #
      # @param want [Integer] held when that many are free, and never more than the pool has
      # @param at_least [Integer] the fewest to start with, until the job has waited out the pool's patience
      # @param label [String] what is running, written into each slot held
      # @param on_wait [Proc, nil] called once, when the job has waited a moment
      # @yieldparam granted [Integer]
      # @return [Object] what the block returns
      def take(want:, at_least: 1, label: $PROGRAM_NAME, on_wait: nil)
        want = want.clamp(1, size)
        slots = acquire(want, at_least.clamp(1, want), label, once(on_wait))
        yield slots.size
      ensure
        slots&.each { |slot| release(slot) }
      end

      # @return [Array<Array(String, String, String)>] the process, the time and the label of each slot a
      #   running process holds
      def holders
        (1..size).filter_map do |number|
          lines = File.exist?(path(number)) ? File.readlines(path(number), chomp: true) : []
          lines.first(3) if lines.size >= 3 && alive?(lines.first.to_i)
        end
      end

      private

      # @return [Array<File>] the slots taken, each locked and signed
      def acquire(want, at_least, label, notice)
        FileUtils.mkdir_p(dir)
        since = clock
        patiently(since, notice) do
          alone { found(want, fewest(at_least, since), since, notice)&.each { |slot| sign(slot, label) } }
        end
      end

      # Runs the block while this job alone holds the taker lock.
      #
      # @return [Object, nil] what the block returns, or nil when another job holds the lock
      def alone
        File.open(File.join(dir, TAKER), File::RDWR | File::CREAT, 0o644) do |taker|
          yield if taker.flock(File::LOCK_EX | File::LOCK_NB)
        end
      end

      # What a job that holds the taker lock finds free. One that needs a
      # single slot waits here, the lock kept, until a slot is free. One
      # that needs more looks once.
      #
      # @return [Array<File>, nil] the slots, each locked, or nil when fewer than it needs are free
      def found(want, fewest, since, notice)
        return free(want, fewest) if fewest > 1

        patiently(since, notice) { free(want, 1) }
      end

      # @return [Integer] the fewest slots a job starts with: what it named, and one once it has
      #   waited out the pool's patience
      def fewest(at_least, since) = clock - since > @patience ? 1 : at_least

      # Asks again until the block answers, soon at first and then every
      # POLL seconds, and tells the notice once the job has waited a moment.
      def patiently(since, notice)
        pause = POLL / 64
        loop do
          answer = yield
          return answer if answer

          notice.call if clock - since > @notice
          sleep(pause = [pause * 2, POLL].min)
        end
      end

      # @return [Array<File>, nil] at_least to want slots nobody holds, locked, or nil while too few are free
      def free(want, at_least)
        slots = (1..size).each_with_object([]) do |number, taken|
          break taken if taken.size == want

          slot = File.new(path(number), File::RDWR | File::CREAT, 0o644)
          slot.flock(File::LOCK_EX | File::LOCK_NB) ? taken << slot : slot.close
        end
        return slots if slots.size >= at_least

        slots.each(&:close)
        nil
      end

      def sign(slot, label)
        slot.truncate(0)
        slot.rewind
        slot.write("#{Process.pid}\n#{Time.now.strftime("%F %T")}\n#{label}\n")
        slot.flush
      end

      def release(slot)
        slot.truncate(0)
        slot.close
      end

      def path(number) = File.join(dir, "slot-#{number}.lock")

      # @return [Proc] the notice, which does its work the first time only
      def once(notice)
        told = false
        lambda do
          notice&.call unless told
          told = true
        end
      end

      def clock = Process.clock_gettime(Process::CLOCK_MONOTONIC)

      def alive?(pid)
        pid.positive? && Process.kill(0, pid) == 1
      rescue Errno::ESRCH
        false
      rescue Errno::EPERM
        true
      end
    end
  end

  # Where a tool keeps what every checkout on the machine shares.
  module Caches
    # @param name [String] a tool's own folder
    # @return [String] that folder among the user's caches: ~/Library/Caches on a Mac, elsewhere
    #   XDG_CACHE_HOME or ~/.cache
    def self.dir(name)
      return File.join(Dir.home, "Library", "Caches", name) if RbConfig::CONFIG["host_os"].include?("darwin")

      File.join(ENV.fetch("XDG_CACHE_HOME") { File.join(Dir.home, ".cache") }, name)
    end
  end
end
