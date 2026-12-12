# frozen_string_literal: true

module Bench
  # The comparison as a table: each side's best of the rounds, and each
  # block's time and objects side by side with the head's change on the base.
  module Table
    # Each column's width; a negative one is set to the left.
    WIDTHS = [-20, 9, 9, 8, 10, 10, 8].freeze

    module_function

    # @param rounds [Array<Hash>] one side's runs, each block's ms, objects and bytes
    # @return [Hash] per block, the fastest time and the fewest objects of the rounds
    def best(rounds)
      rounds.reduce do |kept, round|
        kept.merge(round) do |_name, first, second|
          first.merge("ms" => [first["ms"], second["ms"]].min, "objects" => [first["objects"], second["objects"]].min)
        end
      end
    end

    # @param sides [Array(Hash, Hash)] the base's and the head's best, by block
    # @param title [String] the line above the table
    # @return [String] the table: the blocks both trees have, their total, then the notes
    def report(sides, title)
      base, head = sides
      names = base.keys & head.keys
      totals = sides.map { |side| total(side, names) }
      ["", title, header, *names.map { |name| row(name, base[name], head[name]) }, row("all", *totals),
       *notes(base, head, names)].join("\n")
    end

    # @return [String] the columns' names
    def header = columns("block", "base ms", "head ms", "cpu", "base obj", "head obj", "objects")

    # @return [String] one block's line: the times, the objects and the change in each
    def row(name, before, after)
      columns(name, format("%.2f", before["ms"]), format("%.2f", after["ms"]), change(before["ms"], after["ms"]),
              before["objects"], after["objects"], change(before["objects"], after["objects"]))
    end

    # @return [String] the cells, each to its column's width
    def columns(*cells)
      cells.zip(WIDTHS).map { |cell, width| width.negative? ? cell.to_s.ljust(-width) : cell.to_s.rjust(width) }
           .join(" ")
    end

    # @return [String] the head's change on the base, in percent
    def change(before, after)
      before.zero? ? "-" : format("%+.1f%%", 100.0 * (after - before) / before)
    end

    # @return [Hash] the blocks' summed time and objects
    def total(side, names)
      { "ms" => names.sum { |name| side[name]["ms"] }, "objects" => names.sum { |name| side[name]["objects"] } }
    end

    # @return [Array<String>] blocks only one tree has, and blocks the two render differently
    def notes(base, head, names)
      differ = names.reject { |name| base[name]["bytes"] == head[name]["bytes"] }
      alone(base, head, "the base") + alone(head, base, "the head") +
        (differ.any? ? ["rendered to a different size: #{differ.join(", ")}"] : [])
    end

    # @return [Array<String>] the blocks of one side the other lacks
    def alone(side, other, label) = (side.keys - other.keys).map { |name| "#{name}: only in #{label}" }
  end
end
