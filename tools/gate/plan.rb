# frozen_string_literal: true

require "time"

module Gate
  # What the gate is about to do with each unit, and why: run it, take the
  # pass it remembers, or leave it out because the change does not reach
  # it. `bin/gate --plan` prints this and runs nothing.
  class Plan
    # One unit's line of the plan.
    #
    # - why: why the change reaches the unit, nil when it does not;
    # - key: what a pass of it is remembered for, as the tree stands;
    # - pass: the pass remembered for that key, when there is one.
    Entry = Struct.new(:unit, :why, :key, :pass) do
      # @return [Symbol] :run, :passed or :unreached
      def state
        return :unreached unless why

        pass ? :passed : :run
      end
    end
    # What each state is called in the plan.
    STATES = { run: "to run", passed: "passed earlier", unreached: "not reached" }.freeze

    # @return [Array<Entry>] a line for every unit
    attr_reader :entries

    # @param entries [Array<Entry>]
    def initialize(entries)
      @entries = entries
    end

    # @return [Array<Entry>] the units to run now
    def to_run = entries.select { |entry| entry.state == :run }

    # @return [Array<Entry>] the units that passed earlier on this content
    def passed = entries.select { |entry| entry.state == :passed }

    # @return [Array<Entry>] the units the change does not reach
    def unreached = entries.select { |entry| entry.state == :unreached }

    # @param states [Array<Symbol>] the states to list, in that order
    # @return [Array<String>] the plan, a line for a unit: its name, what happens to it, and why
    def lines(states = STATES.keys)
      width = entries.map { |entry| entry.unit.name.size }.max.to_i
      states.flat_map { |state| entries.select { |entry| entry.state == state } }.map { |entry| line(entry, width) }
    end

    # @param pass [Hash] a pass as the store keeps it
    # @return [String] when it passed and on which commit
    def self.earlier(pass)
      at = Time.iso8601(pass.fetch("at")).localtime.strftime("%F %H:%M")
      pending = pass["uncommitted"] ? ", with changes not yet committed" : ""
      "passed #{at} on #{pass.fetch("commit")[0, 8]}#{pending}"
    end

    private

    def line(entry, width)
      "#{entry.unit.name.ljust(width)}  #{STATES.fetch(entry.state).ljust(14)}  #{said(entry)}".rstrip
    end

    def said(entry)
      return "" unless entry.why

      entry.pass ? "#{entry.why}; #{self.class.earlier(entry.pass)}" : entry.why
    end
  end
end
