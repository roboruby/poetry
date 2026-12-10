# frozen_string_literal: true

module Mutation
  # The two reports of a held run whose survivors were judged again
  # (alone.rb), merged into one: a mutant the second run killed is counted
  # killed, in the lists, the summary and its file's row, and a `rejudged`
  # entry names each mutant judged again and how it ended. Every other
  # mutant stands as the first run left it.
  module Merge
    module_function

    # Merges the second run into the first: a mutant the second run killed
    # is killed, and every other stands as the first run left it.
    #
    # @param first [Hash] the run's report
    # @param second [Hash, nil] the second run's report, nil when it wrote none
    # @param files [Array<String>] the files judged again
    # @param failure [String, nil] why the second run's kills are not trusted
    # @param jobs [Integer] the workers the second run took
    # @return [Hash] the first report, with what the second killed killed and a `rejudged` entry
    def reports(first, second, files:, failure: nil, jobs: Alone::JOBS)
      said = failure ? {} : outcomes(second)
      rows = Alone.unsettled(first).map do |row|
        row.slice("id", "file", "line", "operator", "was").merge("alone" => said.fetch(row["id"], "not judged"))
      end
      merged = Marshal.load(Marshal.dump(first))
      cleared = rows.select { |row| row["alone"] == "killed" }
      settle(merged, cleared, second) if cleared.any?
      merged.merge("rejudged" => { "jobs" => jobs, "files" => files, "failure" => failure, "mutants" => rows })
    end

    # @param second [Hash, nil] the second run's report
    # @return [Hash{String => String}] what it says of each mutant it judged, by id
    def outcomes(second)
      return {} unless second

      plain = { "killed" => "killed", "survivors" => "survived" }.flat_map do |key, said|
        second.fetch(key, []).map { |row| [row["id"], said] }
      end
      late = second.fetch("no_verdict", []).map do |row|
        [row["id"], row["status"] == "timeout" ? "timed out" : "errored"]
      end
      (plain + late).to_h
    end

    # Counts the mutants the second run killed as killed: in the lists, then
    # in the summary and their files' rows.
    #
    # @param merged [Hash] the report being merged, changed in place
    # @param cleared [Array<Hash>] the mutants the second run killed
    # @param second [Hash] the second run's report
    # @return [void]
    def settle(merged, cleared, second)
      ids = cleared.map { |row| row["id"] }
      %w[survivors no_verdict].each { |key| merged[key] = Array(merged[key]) - of(merged[key], ids) }
      merged["killed"] = Array(merged["killed"]) + of(second["killed"], ids)
      recount(merged, cleared)
    end

    # @param rows [Array<Hash>, nil] a list of a report
    # @param ids [Array<String>]
    # @return [Array<Hash>] its rows of those mutants
    def of(rows, ids)
      Array(rows).select { |row| ids.include?(row["id"]) }
    end

    # @param merged [Hash] the report being merged, changed in place
    # @param cleared [Array<Hash>] the mutants the second run killed
    # @return [void]
    def recount(merged, cleared)
      count(merged.fetch("summary"), cleared)
      cleared.group_by { |row| row["file"] }.each do |file, rows|
        count(Array(merged["per_source"]).find { |source| source["file"] == file }, rows)
      end
    end

    # @param tally [Hash, nil] the summary or one file's row, changed in place
    # @param rows [Array<Hash>] mutants now killed
    # @return [void]
    def count(tally, rows)
      return unless tally

      late = rows.count { |row| row["was"] == "timed out" }
      tally["killed"] += rows.size
      tally["survived"] -= rows.size - late
      %w[timeout no_verdict].each { |key| tally[key] -= late if tally[key].is_a?(Integer) }
      tally["score"] = score(tally)
    end

    # @param tally [Hash]
    # @return [Float] the share of the mutants a test reached that were killed, as mutineer gives it
    def score(tally)
      (tally["killed"] * 100.0 / (tally["killed"] + tally["survived"])).round(1)
    end
  end
end
