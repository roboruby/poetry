# frozen_string_literal: true

require "poetry/core/cli"
require_relative "version"
require_relative "mcp/tools"

module Poetry
  module Agent
    # The reading commands of `bin/poetry`. Each one is a tool of the MCP
    # server reached from a shell: its options are the tool's own inputs,
    # read from the roster ({MCP::TOOLS}), and its answer is the tool's
    # answer, asked of the same server the MCP transport serves. Nothing here
    # decides anything the server does not, so the two cannot disagree.
    #
    # Loading this file loads the roster and nothing else of the gem; the
    # server is assembled the first time a command runs.
    #
    #   bin/poetry start a pricing page with three plans
    #   bin/poetry show button --detail full
    #   bin/poetry check app/views/orders/index.html.erb
    #
    # `check` is the one command with a run of its own (poetry/agent/cli/check):
    # the sweep `bin/rails poetry:check` makes, over files or the whole app,
    # with the options that task takes as environment switches. `search` is
    # the one command no tool answers: the server's own search over
    # everything it names (poetry/agent/cli/search).
    module CLI
      # Each tool as the command line that reaches it. An answer written for
      # an MCP caller names tools; the command line adds what to type.
      TOOL_COMMANDS = {
        "compose" => "start <brief>",
        "build_page" => "build <intent>",
        "list_components" => "list",
        "describe_component" => "show <name>",
        "list_blocks" => "list blocks",
        "describe_block" => "show <name> --block",
        "list_recipes" => "list recipes",
        "find_icon" => "icons <meaning>",
        "get_skill" => "guide <skill> --file <path>",
        "guidance" => "guide <topic>",
        "check" => "check <paths>",
        "report_feedback" => "feedback <in one line>",
        "screenshot" => "screenshot <path>"
      }.freeze
      # How an answer mentions a tool whose name is an ordinary word.
      PLAIN_NAMES = { "check" => /\bcheck tool\b/, "compose" => /\bcall compose\b/,
                      "guidance" => /\bguidance tool\b/, "screenshot" => /\bscreenshot tool\b/ }.freeze
      # What `list` lists, and the tool for each.
      LISTS = { "components" => "list_components", "blocks" => "list_blocks", "recipes" => "list_recipes" }.freeze
      # The skills `guide` serves by name; any other word is a guidance topic.
      SKILLS = MCP::TOOLS.find do |tool|
        tool["name"] == "get_skill"
      end.dig("inputSchema", "properties", "name", "enum").freeze
      # An answer that says the thing asked for does not exist: an error here.
      MISS = /\A(?:\w+: )?no such /
      # A tool input's JSON type as an option's type; anything else is a string.
      OPTION_TYPES = { "integer" => :integer, "boolean" => :boolean }.freeze
      # What `check` takes beyond the check tool's inputs: the rake task's
      # environment switches as options, and the run that boots the app.
      CHECK_OPTIONS = [
        Poetry::Core::CLI::Option.new(
          name: "since", type: :string,
          description: "a revision to set the run against (HEAD, main, a commit): a warning a file already " \
                       "held there is counted and not listed"
        ),
        Poetry::Core::CLI::Option.new(
          name: "changed", type: :boolean,
          description: "only the files changed since the revision (HEAD unless --since names one), and the " \
                       "ones git does not track yet"
        ),
        Poetry::Core::CLI::Option.new(name: "design", type: :boolean,
                                      description: "add the design tier's warnings"),
        Poetry::Core::CLI::Option.new(
          name: "boot", type: :boolean,
          description: "boot the app for the run (bin/rails poetry:check): slower, and it knows the app's " \
                       "components as loaded, every icon set it registers and the compiler it renders with"
        )
      ].freeze

      module_function

      # Asks the server one tool call and returns its text. The call goes
      # through the server's own request handling, so the arguments are
      # checked against the tool's schema as an MCP call's are.
      #
      # @param tool [String] the tool's name
      # @param arguments [Hash] what the tool is asked, by input name
      # @return [String] the answer's text
      # @raise [Poetry::Core::CLI::Failure] when the tool refuses or errors
      def ask(tool, arguments)
        response = server.handle("jsonrpc" => "2.0", "id" => 1, "method" => "tools/call",
                                 "params" => { "name" => tool, "arguments" => arguments })
        if (error = response["error"])
          raise failure(error["message"].to_s, tool, code: "ERR_INVALID_ARGUMENT")
        end

        text = response.dig("result", "content").filter_map { |part| part["text"] }.join("\n")
        raise failure(text, tool, code: refusal_code(text)) if response.dig("result", "isError")
        raise failure(text, tool, code: "ERR_INVALID_ARGUMENT") if text.match?(MISS)

        text
      end

      # The code for a tool's refusal, read from how the server words it: a
      # value off the tool's schema, an argument it needs (left out, or
      # blank), or anything else.
      # @api private
      def refusal_code(text)
        return "ERR_INVALID_ARGUMENT" if text.start_with?("Invalid arguments")
        return "ERR_MISSING_ARGUMENT" if text.match?(/missing required argument/i)

        "ERR_COMMAND_FAILED"
      end

      # The server the commands ask: the one assembly the MCP transports
      # serve, for the app the command line is working in. Built once. A
      # command answers once and exits, so it loads the server alone
      # (poetry/agent/mcp_server, none of the HTTP mount, the sign-in or
      # the agent protocols) and asks for no handshake text, which only
      # `initialize` reads. It reads and never renders, so the gems load
      # standing alone (poetry/core/standalone): no Rails, no ViewComponent.
      # A tool's answer is the same either way.
      #
      # @return [Poetry::Agent::MCP::Server]
      def server
        @server ||= begin
          require "poetry/core/standalone"
          require "poetry/agent/mcp_server"
          MCP::Bundled.assemble(root: nil, app_root: Poetry::Core::CLI.app_root, instructions: false)
        end
      end

      # A tool's answer as a command's result: the text, then the commands
      # for the tools the text names. `--json` carries the text, the tool
      # and those commands apart.
      #
      # @param type [String] the result's type (the command's name)
      # @param tool [String] the tool that answered
      # @param text [String] its answer
      # @param passed [Boolean] false for a failing verdict
      # @return [Poetry::Core::CLI::Result]
      def result(type, tool, text, passed: true)
        commands = commands_named_in(text)
        shown = commands.empty? ? text : "#{text.chomp}\n\n#{legend(commands)}"
        Poetry::Core::CLI::Result.new(type: type, text: shown, ok: passed,
                                      data: { "text" => text, "tool" => tool, "commands" => commands })
      end

      # The tools an answer names, each with the command line that reaches it.
      #
      # @param text [String] a tool's answer
      # @return [Hash{String => String}]
      def commands_named_in(text)
        named = TOOL_COMMANDS.select do |tool, _line|
          text.match?(PLAIN_NAMES.fetch(tool) { /\b#{Regexp.escape(tool)}\b/ })
        end
        named.transform_values { |line| "#{Poetry::Core::CLI::RUNNER} #{line}" }
      end

      # The line that tells a reader at a terminal what to type for each tool named.
      # @api private
      def legend(commands)
        "From a terminal: #{commands.map { |tool, line| "#{tool} is `#{line}`" }.join("; ")}."
      end

      # A refusal carrying the tool's own words and where to look next.
      # @api private
      def failure(message, tool, code: "ERR_COMMAND_FAILED")
        lists = commands_named_in(message).map do |name, line|
          Poetry::Core::CLI::Suggestion.new(run: line, reason: "what the answer calls #{name}")
        end
        Poetry::Core::CLI::Failure.new(message, code: code, suggestions: lists.empty? ? [help_for(tool)] : lists)
      end

      # The suggestion to read a tool's command.
      # @api private
      def help_for(tool)
        word = TOOL_COMMANDS.fetch(tool).split.first
        Poetry::Core::CLI::Suggestion.new(run: "#{Poetry::Core::CLI::RUNNER} help #{word}",
                                          reason: "what #{word} takes")
      end

      # A tool's inputs as a command's options, in the roster's order, less
      # the ones the command takes as arguments. The descriptions and the
      # choices are the tool's own.
      #
      # @param tool [String] the tool's name
      # @param except [Array<String>] inputs the command takes another way
      # @return [Array<Poetry::Core::CLI::Option>]
      def options_of(tool, except: [])
        inputs(tool).except(*except).map do |name, spec|
          Poetry::Core::CLI::Option.new(name: name, type: OPTION_TYPES.fetch(spec["type"], :string),
                                        description: spec["description"], choices: spec["enum"])
        end
      end

      # A tool's declared inputs, by name.
      # @api private
      def inputs(tool)
        MCP::TOOLS.find { |entry| entry["name"] == tool }.dig("inputSchema", "properties") || {}
      end

      # An argument that takes every remaining word.
      # @api private
      def words(name, description, required: false)
        Poetry::Core::CLI::Argument.new(name: name, required: required, rest: true, description: description)
      end

      # The input keys a tool takes, picked from a command's parsed input.
      # @api private
      def given(input, *names)
        input.slice(*names).compact
      end
    end
  end
end

Poetry::Core::CLI.command("start") do |command|
  cli = Poetry::Agent::CLI
  command.summary = "Where to begin: the block to adapt, or the components, for a brief"
  command.tools = ["compose"]
  command.arguments = [cli.words("brief", cli.inputs("compose").dig("brief", "description"))]
  command.examples = ["bin/poetry start a pricing page with three plans"]
  command.run = ->(input) { cli.result("start", "compose", cli.ask("compose", cli.given(input, "brief"))) }
end

Poetry::Core::CLI.command("build") do |command|
  cli = Poetry::Agent::CLI
  command.summary = "The guided build of a whole page, one step for each call"
  command.tools = ["build_page"]
  command.arguments = [cli.words("intent", cli.inputs("build_page").dig("intent", "description"))]
  command.options = cli.options_of("build_page", except: ["intent"])
  command.examples = ["bin/poetry build an orders dashboard", "bin/poetry build an orders dashboard --step plan"]
  command.run = lambda do |input|
    cli.result("build", "build_page", cli.ask("build_page", cli.given(input, "intent", "step", "source")))
  end
end

Poetry::Core::CLI.command("list") do |command|
  cli = Poetry::Agent::CLI
  command.summary = "Every component, with its helper and what it is for; or the blocks, or the recipes"
  command.tools = cli::LISTS.values
  command.arguments = [Poetry::Core::CLI::Argument.new(name: "kind", required: false, choices: cli::LISTS.keys,
                                                       description: "what to list (components when left out)")]
  command.examples = ["bin/poetry list", "bin/poetry list blocks", "bin/poetry list recipes"]
  command.run = lambda do |input|
    tool = cli::LISTS.fetch(input.fetch("kind", "components"))
    cli.result("list", tool, cli.ask(tool, {}))
  end
end

Poetry::Core::CLI.command("show") do |command|
  cli = Poetry::Agent::CLI
  command.summary = "One component's contract, or one block's contract and source; several names in one call"
  command.description = "A component's answer is what a call needs: what it requires, its options with their " \
                        "values, its slots. It ends with the line that prints the rest (the rules, known " \
                        "problems, parts and wiring) and says how much that is. A name that is neither a " \
                        "component nor a block is refused with the names it most likely meant."
  command.tools = %w[describe_component describe_block]
  command.arguments = [Poetry::Core::CLI::Argument.new(
    name: "name", required: true, rest: true, list: true,
    description: "a component (button) or a block (pricing); several are answered in one call"
  )]
  command.options = cli.options_of("describe_component", except: ["name"]) +
                    [Poetry::Core::CLI::Option.new(name: "block", type: :boolean,
                                                   description: "the block of that name, where a component shares it")]
  command.examples = ["bin/poetry show button", "bin/poetry show badge data_table stat",
                      "bin/poetry show button --detail full", "bin/poetry show pricing"]
  command.run = lambda do |input|
    require_relative "cli/show"
    cli::Show.run(input)
  end
end

Poetry::Core::CLI.command("search") do |command|
  cli = Poetry::Agent::CLI
  command.summary = "What Poetry calls the thing you have a word for, and the command that reads it"
  command.description = "One list over the components, the blocks, the recipes, the written guidance and the " \
                        "icons, best first, each line led by the command that reads it. A word from elsewhere " \
                        "finds its name here (modal, snackbar, navbar), and a word nothing holds is read as " \
                        "the name nearest it. For a whole task, `bin/poetry start` is the first move."
  command.arguments = [cli.words("words", "what you are looking for, in your own words", required: true)]
  command.options = [
    Poetry::Core::CLI::Option.new(name: "limit", type: :integer,
                                  description: "how many results to print (10 when left out)"),
    Poetry::Core::CLI::Option.new(name: "kind", type: :string, choices: %w[component block recipe guide icon],
                                  description: "results of one kind alone")
  ]
  command.examples = ["bin/poetry search modal", "bin/poetry search date picker --kind component",
                      "bin/poetry search pricing --limit 3"]
  command.run = lambda do |input|
    require_relative "cli/search"
    cli::Search.run(input)
  end
end

Poetry::Core::CLI.command("icons") do |command|
  cli = Poetry::Agent::CLI
  command.summary = "An icon by what it should mean, from the app's icon set"
  command.tools = ["find_icon"]
  command.arguments = [cli.words("meaning", cli.inputs("find_icon").dig("query", "description"), required: true)]
  command.options = cli.options_of("find_icon", except: ["query"])
  command.examples = ["bin/poetry icons delete", "bin/poetry icons external link --limit 3"]
  command.run = lambda do |input|
    arguments = { "query" => input["meaning"] }.merge(cli.given(input, "limit"))
    cli.result("icons", "find_icon", cli.ask("find_icon", arguments))
  end
end

Poetry::Core::CLI.command("guide") do |command|
  cli = Poetry::Agent::CLI
  command.summary = "The written guidance: the usage skill, another skill, one of its files, or a topic"
  command.tools = %w[get_skill guidance]
  command.arguments = [Poetry::Core::CLI::Argument.new(
    name: "name", required: false,
    description: "a skill (#{cli::SKILLS.join(", ")}) or a guidance topic; the usage skill when left out"
  )]
  command.options = cli.options_of("get_skill", except: ["name"])
  command.examples = ["bin/poetry guide", "bin/poetry guide deciding",
                      "bin/poetry guide poetry-design --file references/audit.md"]
  command.run = lambda do |input|
    name = input["name"]
    if name.nil? || cli::SKILLS.include?(name)
      cli.result("guide", "get_skill", cli.ask("get_skill", cli.given(input, "name", "file")))
    else
      cli.result("guide", "guidance", cli.ask("guidance", { "topic" => name }))
    end
  end
end

Poetry::Core::CLI.command("check") do |command|
  cli = Poetry::Agent::CLI
  command.summary = "The linter's verdict on templates of the app: PASS or FAIL, with each finding"
  command.description = "The run `bin/rails poetry:check` makes, from the committed files: the app is not " \
                        "booted, so an edit is checked in a fraction of the time. Named files are checked alone; " \
                        "with none, the whole app is swept, and the findings that belong to no one template " \
                        "are added. --boot hands the run to the app itself."
  command.tools = ["check"]
  command.arguments = [Poetry::Core::CLI::Argument.new(
    name: "paths", required: false, rest: true, list: true,
    description: "templates of the app, from its root; the whole app when left out"
  )]
  command.options = cli.options_of("check", except: %w[path paths]) + cli::CHECK_OPTIONS
  command.examples = ["bin/poetry check", "bin/poetry check app/views/orders/index.html.erb",
                      "bin/poetry check app/views/orders/index.html.erb --since HEAD",
                      "bin/poetry check --changed", "bin/poetry check --changed --boot"]
  command.run = lambda do |input|
    require "poetry/core/standalone"
    require "poetry/core"
    require_relative "cli/check"
    cli::Check.run(input)
  end
end

Poetry::Core::CLI.command("feedback") do |command|
  cli = Poetry::Agent::CLI
  command.summary = "A link that reports what got in the way or could be better. Nothing is sent"
  command.tools = ["report_feedback"]
  command.arguments = [
    cli.words("summary", cli.inputs("report_feedback").dig("summary", "description"), required: true)
  ]
  command.options = cli.options_of("report_feedback", except: ["summary"])
  command.examples = ["bin/poetry feedback Badge has no warning variant --kind variant --component badge",
                      "bin/poetry feedback The check passed a page that raises --kind check"]
  command.run = lambda do |input|
    arguments = cli.given(input, "summary", "kind", "component", "wanted", "workaround")
    cli.result("feedback", "report_feedback", cli.ask("report_feedback", arguments))
  end
end

Poetry::Core::CLI.command("screenshot") do |command|
  cli = Poetry::Agent::CLI
  command.summary = "A picture of a page of the running app, saved to a file"
  command.tools = ["screenshot"]
  command.writes = true
  command.arguments = [Poetry::Core::CLI::Argument.new(
    name: "path", required: true, description: cli.inputs("screenshot").dig("path", "description")
  )]
  command.options = cli.options_of("screenshot", except: ["path"])
  command.examples = ["bin/poetry screenshot /orders", "bin/poetry screenshot /orders --height 1600"]
  command.run = lambda do |input|
    cli.result("screenshot", "screenshot", cli.ask("screenshot", cli.given(input, "path", "width", "height")))
  end
end

Poetry::Core::CLI.command("mcp") do |command|
  command.summary = "The MCP server over standard input and output, for a tool that cannot run commands"
  command.description = "The same server `bundle exec poetry-agent` starts. Started by its full path " \
                        "(/path/to/app/bin/poetry mcp) it serves that app from any folder."
  command.json = false
  command.examples = ["bin/poetry mcp"]
  command.run = lambda do |_input|
    require "poetry/agent"
    Poetry::Agent::MCP::Bundled.server(root: nil, app_root: Poetry::Core::CLI.app_root).serve
    Poetry::Core::CLI::Result.new(type: "mcp", text: nil)
  end
end

Poetry::Core::CLI.also_called(
  "compose" => "start", "new" => "start", "begin" => "start",
  "describe" => "show", "info" => "show", "view" => "show", "get" => "show", "component" => "show", "block" => "show",
  "ls" => "list", "components" => "list", "blocks" => "list blocks", "recipes" => "list recipes",
  "icon" => "icons", "lint" => "check", "skill" => "guide", "docs" => "guide", "guidance" => "guide",
  "report" => "feedback", "gap" => "feedback", "bug" => "feedback", "suggest" => "feedback", "issue" => "feedback",
  "serve" => "mcp", "server" => "mcp", "picture" => "screenshot",
  "find" => "search", "lookup" => "search", "query" => "search"
)
