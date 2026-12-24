# frozen_string_literal: true

require "etc"
require_relative "../gate/slots"

module Mutation
  # The workers of a run. mutineer starts one for every processor unless it
  # is told a count, whatever else the machine is running. A run given no
  # count takes its workers from the machine's pool of slots instead
  # (tools/gate/slots.rb), which the gates and every other heavy job share.
  # It asks for one slot a worker, but never for the last quarter of the
  # pool: a run can last an hour, and a gate started beside one that held
  # every slot would wait until it ended. It waits for half of what it asks
  # for, five minutes at most (the pool's patience: after that it needs a
  # single slot), holds the free slots up to the count it asked for, and
  # tells mutineer the count it holds.
  #
  # A run given a count (`-- --jobs N`) is started as it was asked and takes
  # no slot: the caller has chosen. The second judgement of a held run's
  # survivors (alone.rb) names its own few workers, and is such a run.
  # HEAVY_SLOTS=off switches the pool off, and every run then starts as it
  # did before there was one.
  module Workers
    # The share of the pool a run leaves to the other jobs: one slot in four.
    SHARE_LEFT = 4
    # What a run that finds the pool held says while it waits.
    WAITING = "[poetry] waiting for slots of the machine's pool (bin/heavy --status says who holds them)"

    module_function

    # Starts mutineer holding the run's workers, and waits for it.
    #
    # @param request [Request]
    # @param env [Hash{String => String, nil}] what mutineer is started with
    # @param line [Array<String>] its command line
    # @param dir [String] the gem's directory
    # @return [Boolean, nil] whether it ended well, nil when it could not be started
    def start(request, env, line, dir)
      hold(request) { |jobs, held| system(env.merge(held), *line, *jobs, chdir: dir) }
    end

    # Runs the block holding the run's workers.
    #
    # @param request [Request]
    # @param processors [Integer] the workers mutineer starts when it is told no count
    # @yieldparam jobs [Array<String>] the flag that tells mutineer its workers, when the run holds slots
    # @yieldparam held [Hash{String => String}] what tells the run's processes that they are counted
    # @return [Object] what the block returns
    def hold(request, processors: Etc.nprocessors)
      return yield([], {}) if chosen?(request.extra) || Gate::Slots.off?

      want = asked(processors)
      Gate::Slots.take(want: want, at_least: (want / 2.0).ceil, label: "bin/mutation #{request.gem}",
                       on_wait: -> { warn WAITING }) do |granted|
        warn "[poetry] #{granted} jobs: the slots free in the machine's pool" if granted < want
        yield(["--jobs", granted.to_s], Gate::Slots.held_by_parent(granted))
      end
    end

    # @param processors [Integer] the workers mutineer starts when it is told no count
    # @param size [Integer] the pool's slots
    # @return [Integer] the slots a run asks for: one a worker, up to the pool but for the share it
    #   leaves, and one at least
    def asked(processors, size = Gate::Slots.size) = processors.clamp(1, [size - (size / SHARE_LEFT), 1].max)

    # @param extra [Array<String>] the run's flags for mutineer
    # @return [Boolean] whether they name a count of workers
    def chosen?(extra) = extra.any? { |flag| flag == "--jobs" || flag.start_with?("--jobs=") }
  end
end
