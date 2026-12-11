# frozen_string_literal: true

require "fileutils"
require "json"

module Mutation
  # The ignore entries a narrowed guard is given (narrow.rb). mutineer calls
  # an entry that matches no mutant of a run stale, and most of a gem's
  # entries are of files outside a narrowed run. So the run is given only
  # the entries that match a mutant of its files, as mutineer's dry run of
  # them tells, and the gem's own settings are written back after it. An
  # entry of its files that went stale is not lost: its mutant survives the
  # run, or is gone and the next whole guard says so.
  module Ignores
    module_function

    # Runs the block with the gem's ignore entries cut to those of the run's files.
    #
    # @param run [Request] the narrowed run
    # @param dir [String] the gem's directory
    # @param outside [Array<String>] the ids of the entries that match no mutant of the run's files
    # @return [Object] the block's value
    def cut(run, dir, outside = unmatched(run, dir))
      Settings.install(run.gem, dir, ignore: kept(run.gem, outside))
      yield
    ensure
      Settings.install(run.gem, dir)
    end

    # @param gem [String]
    # @param outside [Array<String>] the ids of the entries that match no mutant of the run's files
    # @return [Array<Hash>] the gem's ignore entries but those, which it says it leaves out
    def kept(gem, outside)
      entries = Array(Settings.read(gem)["ignore"])
      given = entries.reject { |entry| outside.include?(entry["id"]) }
      left = entries.size - given.size
      warn "[poetry] #{left} ignore entries match no mutant of these files: left out of the run" if left.positive?
      given
    end

    # @param run [Request] the narrowed run
    # @param dir [String] the gem's directory
    # @return [Array<String>] the ignore entries mutineer's dry run of the run's files matched to no mutant,
    #   none when it could not tell
    def unmatched(run, dir)
      listing = File.join(dir, Narrow::NARROWED, "candidates.json")
      FileUtils.mkdir_p(File.dirname(listing))
      FileUtils.rm_f(listing)
      system(UNBUNDLED, *Mutation.command(run.sources, run, listing), "--dry-run",
             chdir: dir, out: File::NULL, err: File::NULL)
      JSON.parse(File.read(listing)).dig("summary", "unmatched_ignores").to_a
    rescue Errno::ENOENT, JSON::ParserError
      []
    end
  end
end
