# frozen_string_literal: true

require "English"
require "optparse"
require_relative "slots"

module Gate
  # bin/heavy: any command, run while it holds slots of the machine's pool
  # (slots.rb), so a script in another repository shares the limit with the
  # gates and the mutation runs here.
  #
  #   bin/heavy -- bundle exec rake                       # one slot
  #   bin/heavy --want 4 -- npx vitest run --maxWorkers={slots}
  #   bin/heavy --want 6 --at-least 2 -- bin/proofs --workers {slots}
  #   bin/heavy --status                                  # who holds the slots now
  #
  # It waits until `--at-least` slots are free (one unless named), holds up
  # to `--want` of the free ones, and puts the count it was granted in the
  # place of each literal `{slots}` in the command's words. A command that
  # has waited five minutes for its `--at-least` needs a single slot from
  # then on, and starts with the slots that are free (slots.rb), so
  # `{slots}` can be fewer than `--at-least`. It ends with the command's own
  # exit status, 127 when the command cannot be started.
  module Heavy
    USAGE = "usage: bin/heavy [--want N] [--at-least N] -- command...\n       bin/heavy --status"
    # The signals handed on to the command. An interrupt from the keyboard
    # reaches it without help, and is only kept from ending this process first.
    FORWARDED = %w[TERM HUP QUIT].freeze

    module_function

    # @param argv [Array<String>]
    # @return [Integer] the command's exit status, or 2 for a command line it does not know
    def run(argv)
      options = { want: 1, at_least: 1 }
      command = parser(options).order(argv)
      return status if options[:status]
      return fail_with(USAGE) if command.empty?

      hold(command, options)
    rescue OptionParser::ParseError => e
      fail_with("heavy: #{e.message}\n#{USAGE}")
    end

    # @param options [Hash] filled in as the flags are read
    # @return [OptionParser]
    def parser(options)
      OptionParser.new do |parser|
        parser.on("--want N", Integer) { |count| options[:want] = count }
        parser.on("--at-least N", Integer) { |count| options[:at_least] = count }
        parser.on("--status") { options[:status] = true }
      end
    end

    # Runs the command holding its slots.
    #
    # @param command [Array<String>]
    # @param options [Hash] the slots wanted, and the fewest to start with
    # @return [Integer] the command's exit status
    def hold(command, options)
      waiting = -> { warn "heavy: waiting for slots (#{held})" }
      Slots.take(want: options[:want], at_least: options[:at_least], label: command.join(" "),
                 on_wait: waiting) do |granted|
        execute(command.map { |word| word.gsub("{slots}", granted.to_s) }, granted)
      end
    end

    # @param command [Array<String>] with the granted count in place
    # @param granted [Integer]
    # @return [Integer] its exit status, 128 and the signal's number when a signal ended it
    def execute(command, granted)
      pid = Process.spawn(Slots.held_by_parent(granted), [command.first, command.first], *command.drop(1))
      FORWARDED.each { |signal| trap(signal) { hand_on(signal, pid) } }
      trap("INT") { nil }
      Process.wait(pid)
      $CHILD_STATUS.exitstatus || (128 + $CHILD_STATUS.termsig)
    rescue Errno::ENOENT, Errno::EACCES => e
      fail_with("heavy: #{e.message}", 127)
    end

    # @param signal [String]
    # @param pid [Integer] the command's process
    # @return [void]
    def hand_on(signal, pid)
      Process.kill(signal, pid)
    rescue Errno::ESRCH
      nil
    end

    # Says who holds the slots.
    #
    # @return [Integer] 0
    def status
      return puts("the pool is off (#{Slots::COUNT}=off)").to_i if Slots.off?

      puts(held, Slots.pool.holders.map { |pid, since, label| "  process #{pid}, since #{since}: #{label}" })
      0
    end

    # @return [String] how much of the pool is held, and where it is
    def held
      pool = Slots.pool
      "#{pool.holders.size} of #{pool.size} slots held, in #{pool.dir}"
    end

    # @param message [String]
    # @param status [Integer]
    # @return [Integer] the status
    def fail_with(message, status = 2)
      warn message
      status
    end
  end
end
