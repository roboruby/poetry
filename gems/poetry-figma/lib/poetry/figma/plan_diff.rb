# frozen_string_literal: true

require "digest"
require "json"
require "time"

module Poetry
  module Figma
    # What applying a plan would change in the file, against the record of
    # the last push (`bin/poetry figma push --dry-run`): each component the
    # plan adds, or whose variants it changes, adds or drops (a variant is
    # rebuilt when its hash changes), and whether the variables differ. The
    # applier never deletes a main component, so one the library no longer
    # has stays in the file; a push of named components says nothing of the
    # others.
    #
    # @example
    #   diff = Poetry::Figma::PlanDiff.new(JSON.parse(File.read("pushed.json")), plan)
    #   diff.changes # => [{"id" => "poetry/ui/badge", "action" => "update", "changed" => 3, ...}]
    class PlanDiff
      # The record of what a push applied, merged over the one before it (a
      # push of named components replaces only theirs).
      #
      # @param plan [Hash]
      # @param before [Hash, nil] the record before this push
      # @param at [Time]
      # @return [Hash]
      def self.record(plan, before = nil, at: Time.now)
        components = (before || {}).fetch("components", {}).merge(index(plan))
        { "library" => plan["theme"], "mode" => plan["mode"], "pushed" => at.utc.iso8601,
          "variables" => variables(plan), "components" => components }
      end

      # The library a file holds after a push of some of its components (what `pull` maps a designer's edits
      # through and `capture` places instances from): the plan pushed before, each of its components the new
      # plan has replaced in place and the new ones after; text styles and icons from both, the new plan's
      # first; the rest (the variables, the theme) the new plan's.
      #
      # @param before [Hash, nil] the library after the last push
      # @param plan [Hash] the plan just pushed
      # @return [Hash]
      def self.merge(before, plan)
        return plan unless before

        fresh = plan.fetch("components").to_h { |component| [component["id"], component] }
        kept = before.fetch("components").map { |component| fresh.delete(component["id"]) || component }
        plan.merge("components" => kept + fresh.values,
                   "textStyles" => (plan["textStyles"].to_a + before["textStyles"].to_a).uniq { it["id"] },
                   "icons" => (plan["icons"].to_a + before["icons"].to_a).uniq { it["id"] })
      end

      # Each component's variants by key, with their hashes.
      #
      # @param plan [Hash]
      # @return [Hash{String => Hash{String => String}}]
      def self.index(plan)
        plan.fetch("components").to_h do |component|
          [component["id"], component["variants"].to_h { |variant| [variant["key"], variant["hash"]] }]
        end
      end

      # The variables' digest: their collections, modes and values.
      #
      # @param plan [Hash]
      # @return [String]
      def self.variables(plan)
        Digest::SHA256.hexdigest(JSON.generate(plan["collections"]))[0, 16]
      end

      # @param before [Hash, nil] the record of the last push, nil before the first
      # @param plan [Hash] the plan about to be applied
      def initialize(before, plan)
        @before = before || {}
        @plan = plan
      end

      # The components the push would add or rebuild, in the plan's order.
      #
      # @return [Array<Hash>] each with id, name, action ("add" or "update") and its variants
      #   changed, added and gone
      def changes
        known = @before.fetch("components", {})
        @plan.fetch("components").filter_map do |component|
          now = component["variants"].to_h { |variant| [variant["key"], variant["hash"]] }
          was = known[component["id"]]
          unless was
            next { "id" => component["id"], "name" => component["name"], "action" => "add", "variants" => now.size }
          end
          next if was == now

          { "id" => component["id"], "name" => component["name"], "action" => "update",
            "changed" => now.count { |key, hash| was.key?(key) && was[key] != hash },
            "added" => (now.keys - was.keys).size, "gone" => (was.keys - now.keys).size }
        end
      end

      # How many of the plan's components the push would leave as they are.
      #
      # @return [Integer]
      def unchanged
        @plan.fetch("components").size - changes.size
      end

      # Whether the variables differ from the last push's (always, before the first).
      #
      # @return [Boolean]
      def variables_changed?
        @before["variables"] != self.class.variables(@plan)
      end
    end
  end
end
