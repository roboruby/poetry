# frozen_string_literal: true

require "digest"
require "json"
require "time"

module Poetry
  module Figma
    # What applying a plan would change in the file, against the record of
    # the last push (`bin/poetry figma push --dry-run`): each component the
    # plan adds, or whose variants it changes, adds or drops (a variant is
    # rebuilt when its hash changes), and each variable whose values differ.
    # A push of named components carries only the sizes they use, so each
    # variable is recorded on its own and compared only where the plan has
    # it: a single digest of them all said a push of Badge would set the
    # variables when none had changed (2026-12-13). The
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
        # A record from before variables were kept one by one has a single digest, which says nothing of each.
        kept = (before || {})["variables"]
        kept = {} unless kept.is_a?(Hash)
        { "library" => plan["theme"], "mode" => plan["mode"], "pushed" => at.utc.iso8601,
          "variables" => kept.merge(variables(plan)), "components" => components }
      end

      # The library a file holds after a push of some of its components (what `pull` maps a designer's edits
      # through and `capture` places instances from): the plan pushed before, each of its components the new
      # plan has replaced in place and the new ones after; text styles and icons from both, the new plan's
      # first; each collection's variables from both, the new plan's in place of the old (a push of named
      # components carries only the sizes they use); the rest (the theme, the mode) the new plan's.
      #
      # @param before [Hash, nil] the library after the last push
      # @param plan [Hash] the plan just pushed
      # @return [Hash]
      def self.merge(before, plan)
        return plan unless before

        fresh = plan.fetch("components").to_h { |component| [component["id"], component] }
        kept = before.fetch("components").map { |component| fresh.delete(component["id"]) || component }
        plan.merge("components" => kept + fresh.values,
                   "collections" => collections(before["collections"], plan["collections"]),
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

      # Each variable's values in every mode, by its id (`color/primary`, `size/spacing/2`), as a short digest.
      #
      # @param plan [Hash]
      # @return [Hash{String => String}]
      def self.variables(plan)
        Array(plan["collections"]).flat_map { |collection| Array(collection["variables"]) }.to_h do |variable|
          [variable["id"], Digest::SHA256.hexdigest(JSON.generate(variable["values"]))[0, 16]]
        end
      end

      # The collections of two plans, each collection's variables merged by id: the old order kept, a
      # variable in both taken from the new, the new ones after.
      #
      # @param kept [Array<Hash>, nil] the collections before
      # @param fresh [Array<Hash>, nil] the new plan's
      # @return [Array<Hash>]
      def self.collections(kept, fresh)
        merged = Array(kept).to_h { |collection| [collection["name"], collection] }
        Array(fresh).each do |collection|
          old = merged[collection["name"]]
          next merged[collection["name"]] = collection unless old

          now = Array(collection["variables"]).to_h { |variable| [variable["id"], variable] }
          variables = Array(old["variables"]).map { |variable| now.delete(variable["id"]) || variable } + now.values
          merged[collection["name"]] = collection.merge("variables" => variables)
        end
        merged.values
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

      # The plan's variables whose values differ from the last push's, by id; one the record lacks is new.
      #
      # @return [Array<String>]
      def changed_variables
        kept = @before["variables"].is_a?(Hash) ? @before["variables"] : {}
        self.class.variables(@plan).reject { |id, digest| kept[id] == digest }.keys
      end

      # Whether the push would set any variable: always before the first push (or against a record from
      # before variables were kept one by one), else when one of the plan's differs.
      #
      # @return [Boolean]
      def variables_changed?
        !@before["variables"].is_a?(Hash) || !changed_variables.empty?
      end
    end
  end
end
