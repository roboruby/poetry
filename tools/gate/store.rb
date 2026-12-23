# frozen_string_literal: true

require "fileutils"
require "json"
require "securerandom"
require "time"
require_relative "slots"

module Gate
  # The passes the gate remembers: one small JSON file for a key (key.rb),
  # which says which unit passed, when, on which commit and in which
  # checkout. Only passes are kept, so a failure is always run again.
  #
  # The store is under POETRY_GATE_CACHE, or in the user's cache folder
  # (~/Library/Caches/poetry-gate on a Mac), and every checkout on the
  # machine shares it on purpose: a key holds the content it was earned on,
  # so a pass in one worktree stands in another that holds the same files
  # under the same Ruby and locked gems. A file is written beside its place
  # and moved into it, so a reader never finds half of one. A pass not
  # touched for KEPT days is removed.
  #
  # The store also keeps how long each unit last took (SECONDS), which only
  # orders a run: the slow units start first.
  class Store
    # Where the store is, when the environment says.
    FOLDER = "POETRY_GATE_CACHE"
    # Days a pass is kept.
    KEPT = 60
    # Each unit's last seconds, by its name.
    SECONDS = "seconds.json"

    # @return [String] the store's folder
    attr_reader :dir

    # @param dir [String]
    def initialize(dir = ENV.fetch(FOLDER) { Caches.dir("poetry-gate") })
      @dir = dir
    end

    # @param key [String]
    # @return [Hash, nil] the pass remembered for the key, when there is one
    def pass(key) = read(path(key))

    # Remembers a pass, and how long the unit took.
    #
    # @param key [String]
    # @param pass [Hash] the unit, the time, the commit, the checkout, the seconds
    # @return [void]
    def record(key, pass)
      write(path(key), pass.merge("key" => key))
      write(File.join(dir, SECONDS), seconds.merge(pass.fetch("unit") => pass.fetch("seconds")))
    end

    # @return [Hash{String => Numeric}] each unit's last seconds
    def seconds = read(File.join(dir, SECONDS)) || {}

    # Removes the passes older than KEPT days.
    #
    # @param now [Time]
    # @return [void]
    def prune(now = Time.now)
      Dir.glob(File.join(dir, "passes", "*.json")).each do |file|
        FileUtils.rm_f(file) if now - File.mtime(file) > KEPT * 86_400
      end
    end

    private

    def path(key) = File.join(dir, "passes", "#{key}.json")

    def read(file)
      JSON.parse(File.read(file))
    rescue Errno::ENOENT, JSON::ParserError
      nil
    end

    def write(file, data)
      FileUtils.mkdir_p(File.dirname(file))
      beside = "#{file}.#{Process.pid}.#{SecureRandom.hex(4)}.tmp"
      File.write(beside, JSON.generate(data))
      File.rename(beside, file)
    end
  end
end
