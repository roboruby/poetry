# frozen_string_literal: true

module Poetry
  module Agent
    module CLI
      # The run of `bin/poetry show`: one component's contract or one
      # block's source, or several in one call. Each answer is the
      # describe tool's own; what the command line adds is the line that
      # prints the rest of a component (its rules, known problems, parts
      # and wiring, with how many there are), and, for a name that is none,
      # the names it most likely meant.
      #
      # @api private
      module Show
        # What the full answer adds to the one printed by default, by how
        # its lines begin, in the order the rest is described.
        REST = { "- RULE:" => "rule", "- TROUBLE:" => "known problem", "- part [" => "part", "- tool " => "tool",
                 "- wiring " => "wiring" }.freeze

        module_function

        # Shows each name and returns the answer.
        #
        # @param input [Hash] the command's parsed input (`name`, and maybe `detail` and `block`)
        # @return [Poetry::Core::CLI::Result]
        # @raise [Poetry::Core::CLI::Failure] when a name is neither a component nor a block
        def run(input)
          shown = Array(input.fetch("name")).uniq.map { |name| one(name, input) }
          base = CLI.result("show", shown.first.fetch("tool"), shown.map { |answer| answer.fetch("text") }.join("\n\n"))
          rest = shown.filter_map { |answer| answer["more"] }
          data = base.data
          data = data.merge("more" => rest.first) if shown.one? && rest.any?
          data = data.merge("shown" => shown) unless shown.one?
          lines = rest.map { |more| "The rest of #{more["name"]} (#{more["holds"]}): #{more["run"]}" }
          Poetry::Core::CLI::Result.new(type: "show", data: data, text: [base.text.chomp, *lines].join("\n"))
        end

        # One name's answer: the tool that gave it, its text, and the line for the rest.
        # @api private
        def one(name, input)
          return block(name) if input["block"]

          text = CLI.ask("describe_component", CLI.given(input, "detail").merge("name" => name))
          { "name" => name, "tool" => "describe_component", "text" => text,
            "more" => more(name, input.fetch("detail", "detailed"), text) }.compact
        rescue Poetry::Core::CLI::Failure => e
          # A name that is no component may be a block: the same word, the other list.
          begin
            block(name)
          rescue Poetry::Core::CLI::Failure
            raise missing(name, e)
          end
        end

        # A block's answer.
        # @api private
        def block(name)
          { "name" => name, "tool" => "describe_block", "text" => CLI.ask("describe_block", { "name" => name }) }
        end

        # What a component's answer leaves out, and the line that prints
        # it: the contract after a summary, and after the contract the
        # rules, known problems, parts, tools and wiring, counted. Nothing when the answer
        # is already the whole of it.
        # @api private
        def more(name, detail, text)
          run = "#{Poetry::Core::CLI::RUNNER} show #{name}"
          return if detail == "full"
          return { "name" => name, "holds" => "its options and slots", "run" => run } if detail == "brief"

          added = CLI.ask("describe_component", { "name" => name, "detail" => "full" }).lines - text.lines
          return if added.empty?

          counts = REST.filter_map do |start, word|
            count = added.count { |line| line.start_with?(start) }
            next if count.zero?

            word == "wiring" ? word : "#{count} #{word}#{"s" if count > 1}"
          end
          holds = counts.empty? ? "#{added.size} more line#{"s" if added.size > 1}" : counts.join(", ")
          { "name" => name, "holds" => holds, "run" => "#{run} --detail full" }
        end

        # The refusal for a name that is neither: the server's own words,
        # then the names it most likely meant, then where every name is.
        # @api private
        def missing(name, error)
          meant = CLI.server.search.named(name).map do |result|
            Poetry::Core::CLI::Suggestion.new(run: result.run, reason: "a #{result.kind} #{name.inspect} may mean")
          end
          Poetry::Core::CLI::Failure.new(error.message, code: error.code, suggestions: meant + error.suggestions)
        end
      end
    end
  end
end
