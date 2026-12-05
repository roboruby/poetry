# frozen_string_literal: true

module Poetry
  module Agent
    module CLI
      # The run of `bin/poetry search`: the server's own search
      # ({MCP::Server#search}), printed one result to a line with the
      # command that reads it first, so every line runs as printed. The
      # list is capped, and a capped list says how many there were.
      #
      # @api private
      module Search
        # How long a summary is printed before it is cut.
        SUMMARY = 96
        # A query of this many words or more reads as a task, and `start` is named for it.
        TASK = 4

        module_function

        # Searches for the words and returns the answer.
        #
        # @param input [Hash] the command's parsed input (`words`, and maybe `limit` and `kind`)
        # @return [Poetry::Core::CLI::Result]
        # @raise [Poetry::Core::CLI::Failure] for a limit that is not a count
        def run(input)
          query = input.fetch("words")
          search = CLI.server.search
          limit = limit_of(input)
          found = search.find(query, kind: input["kind"])
          read = search.reading(query).reject { |written, searched| written == searched }
          data = { "query" => query, "read_as" => read, "count" => found.size,
                   "results" => found.first([limit, found.size].min).map(&:to_h) }
          data["more"] = more(query, input["kind"], found.size) if found.size > limit
          data["start"] = "#{Poetry::Core::CLI::RUNNER} start #{query}" if query.split.size >= TASK
          Poetry::Core::CLI::Result.new(type: "search", data: data, text: text_of(data))
        end

        # How many results to print: the option, or the search's own count.
        # @api private
        def limit_of(input)
          limit = input.fetch("limit", MCP::Search::LIMIT)
          return limit if limit.positive?

          help = Poetry::Core::CLI::Suggestion.new(run: "#{Poetry::Core::CLI::RUNNER} help search",
                                                   reason: "what search takes")
          raise Poetry::Core::CLI::Failure.new("--limit takes a count of 1 or more, not #{limit}",
                                               code: "ERR_INVALID_ARGUMENT", suggestions: [help])
        end

        # The line that prints every result of a capped list.
        # @api private
        def more(query, kind, count)
          "#{Poetry::Core::CLI::RUNNER} search #{query}#{" --kind #{kind}" if kind} --limit #{count}"
        end

        # The answer as text: how many there were, each result on a line
        # led by the command that reads it, then the line for the rest.
        # @api private
        def text_of(data)
          results = data.fetch("results")
          lines = data.fetch("read_as").map { |written, read| "#{written.inspect} was read as #{read.inspect}." }
          return [*lines, nothing(data.fetch("query"))].join("\n") if results.empty?

          lines << heading(data, results.size)
          width = results.map { |result| result["run"].size }.max
          results.each do |result|
            lines << "  #{result["run"].ljust(width)}  #{result["kind"]}: #{cut(result["summary"])}"
          end
          lines << "#{data["count"] - results.size} more: #{data["more"]}" if data["more"]
          lines << "A whole task? #{data["start"]} names the block to adapt, or the components." if data["start"]
          lines.join("\n")
        end

        # The first line: the count, and how many of them follow.
        # @api private
        def heading(data, shown)
          count = data.fetch("count")
          found = "#{count} result#{"s" unless count == 1} for #{data.fetch("query").inspect}"
          count > shown ? "#{found}; the best #{shown}:" : "#{found}, best first:"
        end

        # What to print when nothing answers, with where else to look.
        # @api private
        def nothing(query)
          runner = Poetry::Core::CLI::RUNNER
          ["Nothing here answers #{query.inspect}.",
           "  #{runner} start <the task>  where to begin a whole page or section",
           "  #{runner} list              every component, one line each"].join("\n")
        end

        # A summary on one line, cut where it runs long.
        # @api private
        def cut(summary)
          line = summary.to_s.gsub(/\s+/, " ").strip
          line.size > SUMMARY ? "#{line[0, SUMMARY - 3].rstrip}..." : line
        end
      end
    end
  end
end
