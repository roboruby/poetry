# frozen_string_literal: true

require "json"
require_relative "version"

module Poetry
  module Core
    # The command line: `bin/poetry`, one front door over what Poetry does
    # from a terminal. This file is the door itself - the list of commands,
    # how a line is read, how an answer is printed - and holds no command of
    # its own beyond help, the version and the manifest. Each gem in the
    # bundle adds its commands from a file of its own ({EXTENSIONS}).
    #
    # WHO CALLS IT. An agent running it in a subprocess, with nobody
    # watching; a person at a terminal reads the same output. So it never
    # asks a question and never reads standard input, prints no color, and
    # prints the same bytes to a terminal and to a pipe.
    #
    # THE CONTRACT, which a script may rely on:
    #
    # - `--json` on every command answers with one JSON document on standard
    #   output. Success is `{poetry, type, data, meta}`; failure is
    #   `{poetry, error, code, suggestions}`. Nothing else is printed.
    # - The exit status is 0 or 1: 1 for an error, and for a command whose
    #   answer is a failing verdict (a check that says FAIL). It is the same
    #   with and without `--json`.
    # - An error's `code` is one of {ERROR_CODES}. The list only grows: the
    #   wording of an error may change, its code never does.
    # - Every command a refusal or an answer prints starts with {RUNNER} and
    #   runs as printed.
    #
    # It loads nothing of the framework: the door answers `--help`,
    # `--version` and `manifest` on the standard library alone, and a command
    # loads what it needs when it runs.
    #
    # @example The executable
    #   exit Poetry::Core::CLI.run(ARGV)
    # @example A gem adding a command (lib/poetry/<gem>/cli.rb)
    #   Poetry::Core::CLI.command("icons") do |command|
    #     command.summary = "An icon by what it should mean"
    #     command.arguments = [Poetry::Core::CLI::Argument.new(name: "meaning", required: true, rest: true)]
    #     command.run = ->(input) { Poetry::Core::CLI::Result.new(type: "icons", text: find(input["meaning"])) }
    #   end
    module CLI
      # The version of the JSON envelope, in its `poetry` member. It moves
      # only when a member is removed or changes meaning.
      ENVELOPE = 1
      # How a command is written in everything this prints: the app's own
      # launcher, which runs the version the app's bundle holds.
      RUNNER = "bin/poetry"
      # The files that add commands, one for each gem that has any, in the
      # order help lists them. One the bundle does not hold is passed over.
      EXTENSIONS = %w[poetry/agent/cli poetry/ui/cli poetry/figma/cli].freeze
      # Every code an error can carry, with what it means. Append-only: a
      # code that has shipped keeps its meaning and is never removed.
      ERROR_CODES = {
        "ERR_UNKNOWN_COMMAND" => "the first word is not a command",
        "ERR_UNKNOWN_OPTION" => "the command does not take that option",
        "ERR_MISSING_ARGUMENT" => "an argument the command needs was not given, or was empty",
        "ERR_INVALID_ARGUMENT" => "an argument or an option's value is not one the command accepts",
        "ERR_JSON_UNSUPPORTED" => "the command cannot answer as JSON",
        "ERR_COMMAND_FAILED" => "the command ran and could not answer",
        "ERR_UNKNOWN" => "something failed that the command did not expect",
        "ERR_CONFLICT" => "the command would overwrite a file the app changed; nothing was written"
      }.freeze
      # The options every command takes.
      GLOBAL_OPTIONS = {
        "--json" => "Answer as one JSON document (the shapes: #{RUNNER} manifest --json)",
        "--help" => "What a command takes",
        "--version" => "The version that answers"
      }.freeze

      # One command. `run` takes the parsed input (a Hash of argument and
      # option names to values) and returns a {Result}, or raises {Failure}.
      # `tools` names the MCP tools that give the same answer, when there
      # are any; `writes` and `app` say whether it changes files and whether
      # it boots the app.
      Command = Struct.new(:name, :summary, :description, :arguments, :options, :examples, :tools, :writes, :app,
                           :json, :run, keyword_init: true) do
        # The command as the manifest carries it.
        def to_h
          { "name" => name, "summary" => summary, "description" => description,
            "arguments" => arguments.map(&:to_h), "options" => options.map(&:to_h),
            "examples" => examples, "tools" => tools, "writes" => writes, "app" => app, "json" => json }.compact
        end

        # The usage line: the command, its arguments, then its options.
        def usage
          words = arguments.map do |argument|
            word = argument.rest ? "<#{argument.name}...>" : "<#{argument.name}>"
            argument.required ? word : "[#{word}]"
          end
          flags = options.map { |option| option.type == :boolean ? "[--#{option.name}]" : "[--#{option.name} <value>]" }
          [RUNNER, name, *words, *flags].join(" ")
        end
      end

      # A positional argument. `rest` takes every remaining word, joined by
      # spaces, so a sentence needs no quotes; with `list` the words stay
      # apart, as an Array (several paths).
      Argument = Struct.new(:name, :required, :rest, :list, :description, :choices, keyword_init: true) do
        # The argument as the manifest carries it.
        def to_h
          { "name" => name, "required" => required ? true : false, "rest" => rest ? true : nil,
            "list" => list ? true : nil, "description" => description, "choices" => choices }.compact
        end
      end

      # A named option: `--name value`, or `--name` alone for a boolean.
      Option = Struct.new(:name, :type, :description, :choices, keyword_init: true) do
        # The option as the manifest carries it.
        def to_h
          { "name" => name, "type" => type.to_s, "description" => description, "choices" => choices }.compact
        end
      end

      # A command's answer. `text` is what a person reads; `data` is what
      # `--json` carries (the text itself when the command has nothing more
      # structured). `ok: false` is a failing verdict: the answer is printed
      # as an answer and the exit status is 1.
      Result = Struct.new(:type, :text, :data, :ok, keyword_init: true) do
        # Whether the answer is a passing one (true unless said otherwise).
        def ok? = ok != false
      end

      # A suggestion beside an error: a command to run, and why.
      Suggestion = Struct.new(:run, :reason, keyword_init: true)

      # An error a command or the door answers with: a message, a code from
      # {ERROR_CODES}, and the commands that would work.
      class Failure < StandardError
        # The code a script branches on.
        #
        # @return [String] one of ERROR_CODES
        attr_reader :code
        # What to run in its place.
        #
        # @return [Array<Suggestion>]
        attr_reader :suggestions

        # A failure with its code and what to run.
        #
        # @param message [String] what went wrong, in one sentence
        # @param code [String] one of ERROR_CODES
        # @param suggestions [Array<Suggestion>] commands that would work
        def initialize(message, code: "ERR_COMMAND_FAILED", suggestions: [])
          super(message)
          @code = ERROR_CODES.key?(code) ? code : "ERR_UNKNOWN"
          @suggestions = suggestions
        end
      end

      @commands = {}
      @elsewhere = {}
      @words = {}
      @loaded = false

      class << self
        # Adds a command. The block fills in a {Command}; what it leaves out
        # is empty.
        #
        # @param name [String] the word after `bin/poetry`
        # @yieldparam command [Command] the command to describe
        # @return [Command]
        def command(name)
          entry = Command.new(name: name, arguments: [], options: [], examples: [], tools: [], writes: false,
                              app: false, json: true)
          yield entry
          @commands[name] = entry
        end

        # Says where a job is done while it has no command of its own: a
        # generator or a rake task. Help lists it, and typing the word names it.
        #
        # @param word [String] the word a person would type
        # @param run [String] the line that does the job today
        # @param summary [String] what it does
        def elsewhere(word, run:, summary:)
          @elsewhere[word] = { "word" => word, "run" => run, "summary" => summary }
        end

        # Maps a word other tools use onto the command that does that job.
        #
        # @param words [Hash{String => String}] the word, and the command line after `bin/poetry`
        def also_called(words)
          @words.merge!(words)
        end

        # Every command, by name, with each gem's added.
        #
        # @return [Hash{String => Command}]
        def commands
          load_extensions
          @commands
        end

        # The jobs done elsewhere for now, by word.
        #
        # @return [Hash{String => Hash}]
        def jobs_elsewhere
          load_extensions
          @elsewhere
        end

        # The app the command line is working in: where the bundle's Gemfile
        # is when the launcher set one, so a command started by its full path
        # from another folder still reads its own app; else the folder it
        # was started in.
        #
        # @return [String]
        def app_root
          gemfile = ENV.fetch("BUNDLE_GEMFILE", nil)
          gemfile && File.file?(gemfile) ? File.dirname(File.expand_path(gemfile)) : Dir.pwd
        end

        # The whole command line as data: what `manifest --json` answers
        # with, and what the docs page and the tests are made from.
        #
        # @return [Hash]
        def manifest
          { "name" => "poetry", "version" => Poetry::Core::VERSION, "envelope" => ENVELOPE, "run" => RUNNER,
            "globalOptions" => GLOBAL_OPTIONS.map { |flag, text| { "flag" => flag, "description" => text } },
            "commands" => commands.values.map(&:to_h),
            "elsewhere" => jobs_elsewhere.values,
            "errorCodes" => ERROR_CODES.map { |code, meaning| { "code" => code, "meaning" => meaning } },
            "exit" => { "0" => "the command succeeded", "1" => "it failed, or its verdict is a failing one" } }
        end

        # Runs one command line and returns the exit status. Never raises
        # and never reads standard input.
        #
        # @param argv [Array<String>] the words after `bin/poetry`
        # @param out [IO] where answers go
        # @param err [IO] where an error's text goes (nothing, under --json)
        # @return [Integer] 0 or 1
        def run(argv, out: $stdout, err: $stderr)
          line = Line.new(argv)
          answer(line, out)
        rescue Failure => e
          refuse(e, line, out, err)
        rescue StandardError => e
          refuse(Failure.new("#{e.class}: #{e.message}", code: "ERR_UNKNOWN"), line, out, err)
        end

        private

        # Requires each gem's commands once. A gem the bundle does not hold
        # is passed over; a fault inside a gem's file is not.
        def load_extensions
          return if @loaded

          @loaded = true
          builtin
          EXTENSIONS.each do |file|
            require file
          rescue LoadError => e
            raise unless e.path == file
          end
        end

        # The door's own three commands.
        def builtin
          command("help") do |entry|
            entry.summary = "Every command, or what one command takes"
            entry.arguments = [Argument.new(name: "command", required: false, description: "the command to describe")]
            entry.examples = ["#{RUNNER} help", "#{RUNNER} help show"]
            entry.run = ->(input) { help(input["command"]) }
          end
          command("manifest") do |entry|
            entry.summary = "The whole command line as data: commands, options, error codes"
            entry.examples = ["#{RUNNER} manifest --json"]
            entry.run = ->(_input) { Result.new(type: "manifest", data: manifest, text: manifest_text) }
          end
          command("version") do |entry|
            entry.summary = "The version that answers"
            entry.examples = ["#{RUNNER} version"]
            entry.run = ->(_input) { version }
          end
        end

        # Works one parsed line out to an answer on `out` and a status.
        def answer(line, out)
          raise unreadable(line.unreadable) if line.unreadable

          result =
            if line.version? then version
            elsif line.stray then raise stray(line.stray)
            elsif line.command.nil? then help(nil)
            else
              entry = commands[line.command] or raise unknown(line.command, line.words)
              line.help? ? help(entry.name) : execute(entry, line)
            end
          print_result(result, line, out)
          result.ok? ? 0 : 1
        end

        # Runs a command on its parsed input.
        def execute(entry, line)
          if line.json? && !entry.json
            as_text = suggest(entry.name, "the same command, as text")
            raise Failure.new("#{entry.name} cannot answer as JSON", code: "ERR_JSON_UNSUPPORTED",
                                                                     suggestions: [as_text])
          end
          entry.run.call(line.input_for(entry))
        end

        # Prints an answer: the envelope under --json, else its text.
        def print_result(result, line, out)
          if line.json?
            data = result.data || { "text" => result.text.to_s }
            meta = { "version" => Poetry::Core::VERSION, "ok" => result.ok? }
            out.puts JSON.pretty_generate("poetry" => ENVELOPE, "type" => result.type, "data" => data, "meta" => meta)
          elsif result.text
            out.puts result.text.chomp
          end
        end

        # Prints an error and returns 1: the envelope on `out` under --json,
        # else the message and what to run on `err`.
        def refuse(failure, line, out, err)
          suggestions = failure.suggestions.map { |entry| { "run" => entry.run, "reason" => entry.reason } }
          if line&.json?
            envelope = { "poetry" => ENVELOPE, "error" => failure.message, "code" => failure.code }
            envelope["suggestions"] = suggestions unless suggestions.empty?
            out.puts JSON.pretty_generate(envelope)
          else
            err.puts "Error: #{failure.message}"
            err.puts "" unless suggestions.empty?
            suggestions.each { |entry| err.puts "  #{entry["run"]}  (#{entry["reason"]})" }
          end
          1
        end

        # A suggestion to run a command line of this tool.
        def suggest(words, reason)
          Suggestion.new(run: "#{RUNNER} #{words}", reason: reason)
        end

        # The error for a first word that is no command: the command another
        # tool's word stands for, the job done elsewhere, the nearest name.
        def unknown(word, rest)
          suggestions = []
          if (meant = @words[word])
            suggestions << suggest([meant, *rest].join(" ").strip, "what #{word} is called here")
          end
          if (job = jobs_elsewhere[word])
            suggestions << Suggestion.new(run: job["run"], reason: "#{job["summary"]} - not a #{RUNNER} command yet")
          end
          near = nearest(word)
          suggestions << suggest(near, "a command with a similar name") if near && near != @words[word]
          suggestions << suggest("help", "every command") if suggestions.empty?
          Failure.new("#{word.inspect} is not a command", code: "ERR_UNKNOWN_COMMAND", suggestions: suggestions)
        end

        # The error for a word whose bytes are not UTF-8, which nothing
        # here can read.
        def unreadable(word)
          Failure.new("#{word.inspect} is not UTF-8 text",
                      code: "ERR_INVALID_ARGUMENT", suggestions: [suggest("help", "every command")])
        end

        # The error for an option given where a command belongs.
        def stray(option)
          Failure.new("#{option} is not an option of #{RUNNER}; a command comes first",
                      code: "ERR_UNKNOWN_OPTION", suggestions: [suggest("help", "every command")])
        end

        # The command name nearest a mistyped word, if one is near.
        def nearest(word)
          return unless defined?(DidYouMean::SpellChecker)

          DidYouMean::SpellChecker.new(dictionary: commands.keys).correct(word).first
        end

        # The version, as an answer.
        def version
          Result.new(type: "version", data: { "version" => Poetry::Core::VERSION },
                     text: "poetry #{Poetry::Core::VERSION}")
        end

        # Help for the whole command line, or for one command.
        def help(name)
          return Result.new(type: "help", data: manifest, text: overview) if name.nil?

          entry = commands[name] or raise unknown(name, [])
          Result.new(type: "help", data: entry.to_h, text: describe(entry))
        end

        # The first screen: every command on one line each.
        def overview
          width = commands.keys.map(&:size).max
          lines = ["poetry #{Poetry::Core::VERSION} - Poetry from the command line", "",
                   "Usage: #{RUNNER} <command> [arguments] [--json]", "", "Commands:"]
          commands.each_value { |entry| lines << "  #{entry.name.ljust(width)}  #{entry.summary}" }
          unless jobs_elsewhere.empty?
            lines << "" << "Through Rails for now:"
            reach = jobs_elsewhere.values.map { |job| job["run"].size }.max
            jobs_elsewhere.each_value { |job| lines << "  #{job["run"].ljust(reach)}  #{job["summary"]}" }
          end
          lines << "" << "Options for every command:"
          GLOBAL_OPTIONS.each { |flag, text| lines << "  #{flag.ljust(9)}  #{text}" }
          lines << "" << "What one command takes: #{RUNNER} help <command>"
          lines << "Exit status: 0 when the command succeeded, 1 when it failed or its verdict is a failing one."
          lines.join("\n")
        end

        # One command in full: usage, what it takes, examples.
        def describe(entry)
          lines = [entry.usage, "", entry.summary]
          lines << "" << entry.description if entry.description
          lines.concat(taking("Arguments:", entry.arguments, &:name))
          lines.concat(taking("Options:", entry.options) { |option| "--#{option.name}" })
          lines << "" << "The same answer through the MCP server: #{entry.tools.join(", ")}" unless entry.tools.empty?
          unless entry.examples.empty?
            lines << "" << "Examples:"
            entry.examples.each { |example| lines << "  #{example}" }
          end
          lines << "" << "Exit status: 0 when it succeeded, 1 when it failed or its verdict is a failing one."
          lines.join("\n")
        end

        # A titled list of arguments or options, one line each; nothing when there are none.
        def taking(title, items)
          return [] if items.empty?

          width = items.map { |item| yield(item).size }.max
          ["", title] + items.map do |item|
            choices = item.choices ? " (#{item.choices.join(", ")})" : ""
            "  #{yield(item).ljust(width)}  #{item.description}#{choices}".rstrip
          end
        end

        # The manifest for a person: one line per command, and where the data is.
        def manifest_text
          lines = commands.values.map { |entry| "#{entry.name}: #{entry.summary}" }
          lines << "" << "The whole of it, with options and error codes: #{RUNNER} manifest --json"
          lines.join("\n")
        end
      end

      # One command line, read. The options every command takes (`--json`,
      # `--help`, `--version`) may sit anywhere; the first other word is the
      # command, and what follows it is that command's own arguments and
      # options, read by {#input_for} once the command is known - so a word
      # after an option that takes no value stays an argument.
      #
      # @api private
      class Line
        # The options every command takes, by the name they are kept under.
        GLOBAL = { "--json" => :json, "--help" => :help, "-h" => :help, "--version" => :version,
                   "-V" => :version }.freeze

        # The command: the first word that is not an option.
        #
        # @return [String, nil]
        attr_reader :command
        # Everything after the command, as given.
        #
        # @return [Array<String>]
        attr_reader :words
        # The first word whose bytes are not UTF-8, which nothing takes.
        #
        # @return [String, nil]
        attr_reader :unreadable

        # Reads the words after `bin/poetry` as UTF-8, whatever the locale
        # tagged them with: under the C locale a word with an accent arrives
        # as bytes.
        #
        # @param argv [Array<String>] the words, as the shell passed them
        def initialize(argv)
          @flags = {}
          tokens = argv.map { |word| String.new(word.to_s, encoding: Encoding::UTF_8) }
          @unreadable = tokens.find { |token| !token.valid_encoding? }
          closed = tokens.index("--") || tokens.size
          kept = tokens.each_with_index.reject do |token, index|
            index < closed && GLOBAL.key?(token) && (@flags[GLOBAL.fetch(token)] = true)
          end
          @words = kept.map(&:first)
          @command = @words.shift unless @words.first.to_s.start_with?("-")
        end

        # Whether the answer is to be one JSON document.
        def json? = @flags.key?(:json)
        # Whether help was asked for.
        def help? = @flags.key?(:help)
        # Whether the version was asked for.
        def version? = @flags.key?(:version)

        # An option given with no command before it, which nothing takes.
        #
        # @return [String, nil]
        def stray
          @words.first if @command.nil?
        end

        # The input a command's `run` receives: its arguments and options by
        # name. Raises {Failure} for anything the command does not take.
        #
        # @param entry [Command] the command the line names
        # @return [Hash{String => Object}]
        def input_for(entry)
          positional, given = sort(entry)
          input = arguments_for(entry, positional)
          given.each { |option, value| input[option.name] = typed(entry, option, value) }
          input
        end

        private

        # The words after the command, sorted into positional words and the
        # options given with their raw values. `--` ends the options.
        def sort(entry)
          tokens = @words.dup
          positional = []
          given = {}
          until tokens.empty?
            token = tokens.shift
            if token == "--" then positional.concat(tokens.shift(tokens.size))
            elsif token.start_with?("--") then given.store(*option(entry, token, tokens))
            else positional << token
            end
          end
          [positional, given]
        end

        # One `--name`, `--name=value` or `--name value`, as the option and its raw value.
        def option(entry, token, tokens)
          name, value = token.delete_prefix("--").split("=", 2)
          found = entry.options.find { |candidate| candidate.name == name } or raise stray_option(entry, name)
          return [found, value.nil?] if found.type == :boolean

          value = tokens.shift if value.nil? && !tokens.first.to_s.start_with?("--")
          raise missing_value(entry, found) if value.nil? || value.strip.empty?

          [found, value]
        end

        # The positional words, matched to the command's arguments in order.
        def arguments_for(entry, positional)
          input = {}
          entry.arguments.each do |argument|
            words = argument.rest ? positional.shift(positional.size) : [positional.shift].compact
            if words.join.strip.empty?
              raise missing(entry, argument) if argument.required

              next
            end
            value = argument.list ? words : words.join(" ")
            choose(entry, argument.name, argument.choices, value) unless argument.list
            input[argument.name] = value
          end
          return input if positional.empty?

          raise Failure.new("#{entry.name} takes no #{positional.first.inspect}", code: "ERR_INVALID_ARGUMENT",
                                                                                  suggestions: [usage(entry)])
        end

        # An option's value in its declared type.
        def typed(entry, option, value)
          case option.type
          when :boolean
            return true if value == true

            raise Failure.new("--#{option.name} takes no value", code: "ERR_INVALID_ARGUMENT",
                                                                 suggestions: [usage(entry)])
          when :integer then whole(entry, option, value)
          else
            choose(entry, "--#{option.name}", option.choices, value)
            value
          end
        end

        # A whole number from an option's value, or the refusal.
        def whole(entry, option, value)
          Integer(value.to_s, 10)
        rescue ArgumentError
          raise Failure.new("--#{option.name} takes a whole number, not #{value.inspect}",
                            code: "ERR_INVALID_ARGUMENT", suggestions: [usage(entry)])
        end

        # Refuses a value outside the choices the command declares.
        def choose(entry, name, choices, value)
          return if choices.nil? || choices.include?(value)

          raise Failure.new("#{name} is one of #{choices.join(", ")}, not #{value.inspect}",
                            code: "ERR_INVALID_ARGUMENT", suggestions: [usage(entry)])
        end

        # The suggestion every refusal of a line carries: what the command takes.
        def usage(entry) = Suggestion.new(run: entry.usage, reason: "what #{entry.name} takes")

        # The refusal for an argument the command needs and did not get.
        def missing(entry, argument)
          Failure.new("#{entry.name} needs <#{argument.name}>", code: "ERR_MISSING_ARGUMENT",
                                                                suggestions: [usage(entry)])
        end

        # The refusal for an option given with no value.
        def missing_value(entry, option)
          Failure.new("--#{option.name} needs a value", code: "ERR_MISSING_ARGUMENT", suggestions: [usage(entry)])
        end

        # The refusal for an option the command does not take.
        def stray_option(entry, name)
          Failure.new("#{entry.name} takes no --#{name}", code: "ERR_UNKNOWN_OPTION", suggestions: [usage(entry)])
        end
      end
    end
  end
end
