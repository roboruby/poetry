# frozen_string_literal: true

require "json"

module Mutation
  # A guard's floor (Matt's fifty-fourth decision). A guard holds its files at
  # no survivor by construction, so what can slip is the guard itself: a file
  # taken out of it, code taken out of its files, or an ignore entry added.
  # Each gem that holds a guard keeps, under `floor:` in its settings, the
  # number of guarded files, the mutants a whole guard holds and the ignore
  # entries it carries.
  #
  # - The files and the ignore entries are the floor's exactly, read on every
  #   rake (test/mutation_floor_test.rb): a commit that changes either
  #   changes the floor in the same commit, where it shows.
  # - The mutants are read at the end of a whole guard: under the floor
  #   fails it. The floor is one in a hundred under what was measured, the
  #   coverage floors' one point, so a little dead code can go.
  #
  # Raising a floor is routine. Lowering one (a file out of the guard, code
  # out of its files past the margin) is a commit of its own that says why.
  module Floor
    # What a floor holds.
    KEYS = %w[files mutants ignores].freeze

    module_function

    # @param gem [String]
    # @param own [Hash] the gem's settings as they are written
    # @return [Array<String>] what is wrong with the floor beside the guard, or nothing
    def problems(gem, own)
      guarded = Array(own["guarded"])
      return [] if guarded.empty?

      floor = own["floor"]
      shape = shape(gem, floor)
      return [shape] if shape

      [said(gem, "guards", guarded.size, floor["files"], "files"),
       said(gem, "carries", Array(own["ignore"]).size, floor["ignores"], "ignore entries")].compact
    end

    # @return [String, nil] what is wrong with the floor's own keys, or nothing
    def shape(gem, floor)
      return "#{gem} holds a guard and no floor (#{KEYS.join(", ")} under floor: in its settings)" unless floor

      "#{gem}'s floor names #{floor.keys.sort.join(", ")}, not #{KEYS.join(", ")}" unless floor.keys.sort == KEYS.sort
    end

    # @return [String, nil] how a count differs from its floor, and what to do, or nothing when they agree
    def said(gem, verb, count, floor, what)
      return if count == floor

      found = "#{gem} #{verb} #{count} #{what}, and its floor says #{floor}"
      return "#{found}: raise the floor to #{count} in the same commit" if count > floor

      "#{found}: lower the floor to #{count} in the commit that does it, a commit of its own that says why"
    end

    # Reads a whole guard's report against the floor.
    #
    # @param gem [String]
    # @param floor [Hash, nil] the gem's floor
    # @param report [String] the guard's report
    # @return [Integer] the exit status: 0, or 1 when the guard holds fewer mutants than its floor
    def held(gem, floor, report)
      return 0 unless floor && File.exist?(report)

      total = JSON.parse(File.read(report)).dig("summary", "total").to_i
      puts verdict(gem, total, floor.fetch("mutants"))
      total < floor.fetch("mutants") ? 1 : 0
    end

    # @return [String] the guard's mutants against the floor's
    def verdict(gem, total, floor)
      if total < floor
        "#{gem}: the guard holds #{total} mutants, under its floor of #{floor}: code left a guarded file, or a file " \
          "left the guard. Lower the floor (to #{margin(total)}) in a commit of its own that says why."
      elsif margin(total) > floor
        "#{gem}: the guard holds #{total} mutants, over its floor of #{floor}: raise it to #{margin(total)}."
      else
        "#{gem}: the guard holds #{total} mutants, at or over its floor of #{floor}."
      end
    end

    # @param total [Integer] mutants a whole guard measured
    # @return [Integer] the floor for them: one in a hundred under
    def margin(total) = total - (total / 100)
  end
end
