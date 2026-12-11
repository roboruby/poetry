# frozen_string_literal: true

module Mutation
  # What a change reaches of a gem's guard (narrow.rb runs what it decides):
  # the guarded files to judge, or why the whole guard. It decides from what
  # was read, so each rule is tested without git or a tree.
  module Reach
    # The change since a ref, as read from git.
    #
    # - paths: the paths changed since the ref, inside the gem;
    # - ref: the ref;
    # - before and after: the gem's settings at the ref and at HEAD;
    # - at_ref: a test's path to its fingerprint at the ref, nil where it was not;
    # - at_map: a test's path to whether it was there when the map was made.
    Change = Struct.new(:paths, :ref, :before, :after, :at_ref, :at_map)

    module_function

    # @param map [Narrow::Map, nil] the whole guard's map
    # @param change [Change]
    # @param guarded [Array<String>] the gem's guarded files now
    # @param now [Time]
    # @return [Narrow::Plan]
    def decide(map, change, guarded, now)
      why = unusable(map, guarded, now, change.after) || resettled(change.before, change.after)
      why ? Narrow::Plan.new([], why) : planned(map, change, guarded)
    end

    # @param map [Narrow::Map]
    # @param change [Change]
    # @param guarded [Array<String>]
    # @return [Narrow::Plan] the files newly guarded, changed, or reached by a changed test, or why the whole guard
    def planned(map, change, guarded)
      files = added(change) | (change.paths & guarded)
      change.paths.each do |path|
        reached = reach(map, path, change)
        return Narrow::Plan.new([], reached) if reached.is_a?(String)

        files |= reached
      end
      Narrow::Plan.new(files.sort, nil)
    end

    # @param change [Change]
    # @return [Array<String>] the files the change newly guards
    def added(change) = Array(change.after["guarded"]) - Array(change.before["guarded"])

    # @param map [Narrow::Map, nil]
    # @param guarded [Array<String>]
    # @param now [Time]
    # @param settings [Hash] the gem's settings at HEAD
    # @return [String, nil] why the map cannot narrow this guard, when it cannot
    def unusable(map, guarded, now, settings)
      return "there is no map of a whole guard in this tree yet" unless map

      aged(map, now) || unmatched(map, guarded, settings) || uncovered(map)
    end

    # @param map [Narrow::Map]
    # @param now [Time]
    # @return [String, nil] the map's age, when it is past a week (Matt's forty-fifth decision)
    def aged(map, now)
      age = now - Time.iso8601(map.made.fetch("at"))
      "the map of the whole guard is #{(age / 86_400).floor} days old" if age > Narrow::WEEK
    end

    # @param map [Narrow::Map]
    # @param guarded [Array<String>]
    # @param settings [Hash] the gem's settings at HEAD
    # @return [String, nil] what the map was made over that the guard is not, when anything
    def unmatched(map, guarded, settings)
      return "the guarded files are not the ones the map was made over" if map.sources.sort != guarded.sort

      "the test map changed since the map was made" if map.made["pairing"] != Narrow.pairing(settings)
    end

    # @param map [Narrow::Map]
    # @return [String, nil] the tests the map holds no coverage of, when there are any
    def uncovered(map)
      failed = Array(map.cache["failed_test_files"])
      "the map holds no coverage of #{failed.join(", ")}" if failed.any?
    end

    # @param before [Hash] the gem's settings at the ref
    # @param after [Hash] at HEAD
    # @return [String, nil] why a change to the settings needs the whole guard, when it does
    def resettled(before, after)
      return "the settings' test map or copied files changed" if Narrow.pairing(before) != Narrow.pairing(after)

      ids = ->(settings) { Array(settings["ignore"]).map { |entry| entry["id"] } }
      gone = ids.call(before) - ids.call(after)
      "an ignore entry was removed (#{gone.join(", ")})" if gone.any?
    end

    # What one changed path brings to the guard. A guarded file that changed
    # is in the plan already; a path outside test/, and the pictures, bring
    # nothing.
    #
    # @param map [Narrow::Map]
    # @param path [String] inside the gem
    # @param change [Change]
    # @return [Array<String>, String] the guarded files it reaches, or why the whole guard
    def reach(map, path, change)
      return [] if !path.start_with?("test/") || path.start_with?(Narrow::PICTURES)
      return "#{path} is read by the tests and is not one of them" unless path.end_with?("_test.rb")

      tested(map, path, change)
    end

    # A test that changed or went: a new one only adds kills; one the map
    # knows brings what it ran, if the map knew it as it was at the ref.
    #
    # @param map [Narrow::Map]
    # @param path [String] a test file inside the gem
    # @param change [Change]
    # @return [Array<String>, String] the guarded files it reaches, or why the whole guard
    def tested(map, path, change)
      was = change.at_ref.call(path)
      return [] if was.nil?
      return unknown(path, change) unless map.tests.key?(path)
      return "#{path} at #{change.ref} is not the test the map was made of" if map.tests[path] != was

      map.reached(path)
    end

    # @param path [String] a test the map does not know, which was there at the ref
    # @param change [Change]
    # @return [Array<String>, String] nothing when it was outside the guard's tests then, else why the whole guard
    def unknown(path, change)
      change.at_map.call(path) ? [] : "#{path} came after the map was made"
    end
  end
end
