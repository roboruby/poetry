# frozen_string_literal: true

require "test_helper"
require "poetry/core/cli"
require "json"
require "open3"
require "stringio"
require "tmpdir"

module Poetry
  module Core
    # The command line's door: how a line is read, what an answer and a
    # refusal look like in text and as JSON, and the promises a script may
    # rely on (the envelope, the exit status, the error codes).
    class CLITest < Minitest::Test
      # Every code that has shipped. Add a code here when it ships; never
      # delete one - a script branches on these.
      SHIPPED = %w[ERR_UNKNOWN_COMMAND ERR_UNKNOWN_OPTION ERR_MISSING_ARGUMENT ERR_INVALID_ARGUMENT
                   ERR_JSON_UNSUPPORTED ERR_COMMAND_FAILED ERR_UNKNOWN ERR_CONFLICT].freeze

      # Commands to read lines against, added once.
      CLI.command("probe") do |command|
        command.summary = "Echoes what it was given"
        command.description = "For the tests of the door."
        command.tools = ["probe_tool"]
        command.arguments = [
          CLI::Argument.new(name: "kind", required: true, choices: %w[one two], description: "which"),
          CLI::Argument.new(name: "words", required: false, rest: true, description: "the rest")
        ]
        command.options = [CLI::Option.new(name: "limit", type: :integer, description: "how many"),
                           CLI::Option.new(name: "detail", type: :string, choices: %w[brief full],
                                           description: "how much"),
                           CLI::Option.new(name: "quiet", type: :boolean, description: "say less")]
        command.examples = ["bin/poetry probe one"]
        command.run = ->(input) { CLI::Result.new(type: "probe", text: input.inspect, data: input) }
      end
      CLI.command("probe-paths") do |command|
        command.summary = "Takes several paths"
        command.arguments = [CLI::Argument.new(name: "paths", required: true, rest: true, list: true)]
        command.run = ->(input) { CLI::Result.new(type: "probe-paths", text: input["paths"].join("|")) }
      end
      CLI.command("probe-verdict") do |command|
        command.summary = "Answers with a failing verdict"
        command.run = ->(_input) { CLI::Result.new(type: "probe-verdict", text: "FAIL - 1 error", ok: false) }
      end
      CLI.command("probe-refuses") do |command|
        command.summary = "Refuses"
        command.run = lambda do |_input|
          why = CLI::Suggestion.new(run: "bin/poetry help", reason: "why")
          raise CLI::Failure.new("nothing was written", code: "ERR_COMMAND_FAILED", suggestions: [why])
        end
      end
      CLI.command("probe-breaks") do |command|
        command.summary = "Raises something unexpected"
        command.run = ->(_input) { raise ArgumentError, "a fault inside" }
      end
      CLI.command("probe-silent") do |command|
        command.summary = "Serves, and prints nothing of its own"
        command.json = false
        command.run = ->(_input) { CLI::Result.new(type: "probe-silent", text: nil) }
      end
      CLI.elsewhere("probe-add", run: "bin/rails g poetry:add <name>", summary: "Copy a component into the app")
      CLI.elsewhere("probe-list", run: "bin/rails poetry:list", summary: "List what is installed")
      CLI.also_called("probe-describe" => "probe", "probes" => "probe", "qzxw" => "probe")

      # One line, run: the exit status, what was printed, what went to the error stream.
      def run_line(*words)
        out = StringIO.new
        err = StringIO.new
        status = CLI.run(words, out: out, err: err)
        [status, out.string, err.string]
      end

      # One line run with --json: the status and the parsed document.
      def run_json(*words)
        status, out, err = run_line(*words, "--json")

        assert_empty err, "nothing goes to the error stream under --json"
        [status, JSON.parse(out)]
      end

      # --- reading a line ---

      def test_arguments_are_matched_in_order_and_a_rest_argument_takes_a_sentence
        status, out, = run_line("probe", "one", "a", "pricing", "page")

        assert_equal 0, status
        assert_equal({ "kind" => "one", "words" => "a pricing page" }.inspect, out.chomp)
      end

      def test_a_list_argument_keeps_its_words_apart
        _status, out, = run_line("probe-paths", "app/views/a.html.erb", "app/views/b c.html.erb")

        assert_equal "app/views/a.html.erb|app/views/b c.html.erb", out.chomp
      end

      def test_options_are_typed_and_may_be_written_three_ways
        _status, data = run_json("probe", "one", "--limit", "3", "--detail=full", "--quiet")

        assert_equal({ "kind" => "one", "limit" => 3, "detail" => "full", "quiet" => true }, data["data"])
      end

      def test_a_word_after_an_option_that_takes_no_value_is_still_an_argument
        _status, data = run_json("probe", "one", "--quiet", "later", "words")

        assert_equal "later words", data.dig("data", "words")
        assert data.dig("data", "quiet")
      end

      def test_two_dashes_end_the_options
        _status, out, = run_line("probe-paths", "--", "--not-an-option")

        assert_equal "--not-an-option", out.chomp
      end

      def test_the_options_every_command_takes_may_sit_anywhere
        first, = run_json("--json", "probe", "one")
        last, = run_json("probe", "one", "--json")

        assert_equal [0, 0], [first, last]
      end

      # --- refusals ---

      def test_each_refusal_of_a_line_has_its_code_and_says_what_the_command_takes
        { ["probe", "one", "--nope"] => "ERR_UNKNOWN_OPTION", ["probe"] => "ERR_MISSING_ARGUMENT",
          ["probe", ""] => "ERR_MISSING_ARGUMENT", %w[probe three] => "ERR_INVALID_ARGUMENT",
          ["probe", "one", "--limit", "many"] => "ERR_INVALID_ARGUMENT",
          ["probe", "one", "--limit"] => "ERR_MISSING_ARGUMENT",
          ["probe", "one", "--detail", "huge"] => "ERR_INVALID_ARGUMENT",
          ["probe", "one", "--quiet=yes"] => "ERR_INVALID_ARGUMENT",
          %w[probe-verdict extra] => "ERR_INVALID_ARGUMENT" }.each do |line, code|
          status, data = run_json(*line)

          assert_equal 1, status, line.inspect
          assert_equal code, data["code"], line.inspect
          assert_match(%r{\Abin/poetry probe}, data.dig("suggestions", 0, "run"), "the usage line, to run again")
        end
      end

      def test_an_unknown_word_names_the_command_it_stands_for_and_keeps_the_rest
        status, _out, err = run_line("probe-describe", "one", "--quiet")

        assert_equal 1, status
        assert_includes err, %(Error: "probe-describe" is not a command)
        assert_includes err, "bin/poetry probe one --quiet  (what probe-describe is called here)"
      end

      def test_a_word_for_a_job_done_elsewhere_names_the_line_that_does_it
        _status, data = run_json("probe-add", "button")

        assert_equal "ERR_UNKNOWN_COMMAND", data["code"]
        assert_equal "bin/rails g poetry:add <name>", data.dig("suggestions", 0, "run")
        assert_includes data.dig("suggestions", 0, "reason"), "not a bin/poetry command yet"
      end

      def test_a_mistyped_command_gets_the_nearest_name_and_a_strange_word_gets_help
        _status, near = run_json("manifst")
        _status, far = run_json("zzzzzzzz")

        assert_equal "bin/poetry manifest", near.dig("suggestions", 0, "run")
        assert_equal "bin/poetry help", far.dig("suggestions", 0, "run")
      end

      def test_an_option_where_a_command_belongs_is_refused
        status, data = run_json("--limit", "3")

        assert_equal 1, status
        assert_equal "ERR_UNKNOWN_OPTION", data["code"]
      end

      def test_a_command_that_cannot_answer_as_json_says_so_before_it_runs
        status, data = run_json("probe-silent")

        assert_equal 1, status
        assert_equal "ERR_JSON_UNSUPPORTED", data["code"]
      end

      # --- the envelope and the exit status ---

      def test_a_success_is_one_document_of_four_members
        status, data = run_json("probe", "one")

        assert_equal 0, status
        assert_equal %w[poetry type data meta], data.keys
        assert_equal [CLI::ENVELOPE, "probe"], data.values_at("poetry", "type")
        assert_equal({ "version" => Poetry::Core::VERSION, "ok" => true }, data["meta"])
      end

      def test_a_command_with_nothing_structured_answers_with_its_text
        _status, data = run_json("probe-verdict")

        assert_equal({ "text" => "FAIL - 1 error" }, data["data"])
      end

      def test_a_failing_verdict_is_an_answer_with_exit_one_in_both_forms
        text_status, out, err = run_line("probe-verdict")
        json_status, data = run_json("probe-verdict")

        assert_equal [1, 1], [text_status, json_status]
        assert_equal "FAIL - 1 error\n", out
        assert_empty err
        refute data.dig("meta", "ok")
        refute data.key?("error")
      end

      def test_a_refusal_is_one_document_with_a_code_and_what_to_run
        status, data = run_json("probe-refuses")

        assert_equal 1, status
        assert_equal %w[poetry error code suggestions], data.keys
        assert_equal ["nothing was written", "ERR_COMMAND_FAILED"], data.values_at("error", "code")
        assert_equal [{ "run" => "bin/poetry help", "reason" => "why" }], data["suggestions"]
      end

      def test_a_refusal_in_text_goes_to_the_error_stream_and_prints_nothing_else
        status, out, err = run_line("probe-refuses")

        assert_equal 1, status
        assert_empty out
        assert_equal "Error: nothing was written\n\n  bin/poetry help  (why)\n", err
      end

      def test_a_fault_inside_a_command_is_a_refusal_never_a_stack_trace
        status, data = run_json("probe-breaks")
        _status, _out, err = run_line("probe-breaks")

        assert_equal 1, status
        assert_equal ["ArgumentError: a fault inside", "ERR_UNKNOWN"], data.values_at("error", "code")
        assert_equal "Error: ArgumentError: a fault inside\n", err
      end

      def test_a_code_no_one_registered_is_never_printed
        failure = CLI::Failure.new("x", code: "ENOENT")

        assert_equal "ERR_UNKNOWN", failure.code
      end

      def test_the_error_codes_only_grow
        assert_empty SHIPPED - CLI::ERROR_CODES.keys, "a shipped code was removed"
        assert_empty CLI::ERROR_CODES.keys - SHIPPED, "a new code: add it to SHIPPED in the commit that ships it"
      end

      def test_an_answer_with_no_text_prints_nothing
        status, out, err = run_line("probe-silent")

        assert_equal [0, "", ""], [status, out, err]
      end

      def test_each_refusal_of_a_line_says_in_words_what_was_wrong
        usage = "bin/poetry probe <kind> [<words...>] [--limit <value>] [--detail <value>] [--quiet]"
        { ["probe", "one", "--nope"] => "probe takes no --nope", ["probe"] => "probe needs <kind>",
          %w[probe three] => 'kind is one of one, two, not "three"',
          ["probe", "one", "--limit", "many"] => '--limit takes a whole number, not "many"',
          ["probe", "one", "--limit"] => "--limit needs a value",
          ["probe", "one", "--detail", "huge"] => '--detail is one of brief, full, not "huge"',
          ["probe", "one", "--quiet=yes"] => "--quiet takes no value" }.each do |line, message|
          _status, data = run_json(*line)

          assert_equal message, data["error"], line.inspect
          assert_equal [{ "run" => usage, "reason" => "what probe takes" }], data["suggestions"], line.inspect
        end
      end

      def test_what_cannot_be_served_says_why_and_what_to_run_in_its_place
        answers = %w[probe-silent probe-breaks nosuch probe-add].to_h { |word| [word, run_json(word).last] }

        assert_equal ["ERR_JSON_UNSUPPORTED", "probe-silent cannot answer as JSON",
                      [{ "run" => "bin/poetry probe-silent", "reason" => "the same command, as text" }]],
                     answers["probe-silent"].values_at("code", "error", "suggestions")
        assert_equal ["ERR_UNKNOWN", "ArgumentError: a fault inside"],
                     answers["probe-breaks"].values_at("code", "error")
        assert_equal ['"nosuch" is not a command', [{ "run" => "bin/poetry help", "reason" => "every command" }]],
                     answers["nosuch"].values_at("error", "suggestions")
        assert_equal({ "run" => "bin/rails g poetry:add <name>",
                       "reason" => "Copy a component into the app - not a bin/poetry command yet" },
                     answers["probe-add"]["suggestions"].first)
      end

      def test_an_option_s_value_is_everything_after_its_first_equals_sign
        %w[full=x full=].each do |value|
          _status, data = run_json("probe", "one", "--detail=#{value}")

          assert_equal "--detail is one of brief, full, not #{value.inspect}", data["error"]
        end
      end

      def test_a_whole_number_is_read_in_base_ten
        _status, data = run_json("probe", "one", "--limit", "010")

        assert_equal 10, data.dig("data", "limit")
        %w[0x10 1a].each do |value|
          status, refused = run_json("probe", "one", "--limit", value)

          assert_equal [1, "--limit takes a whole number, not #{value.inspect}"], [status, refused["error"]]
        end
      end

      # --- help, the version and the manifest ---

      def test_no_words_at_all_is_the_list_of_every_command
        status, out, = run_line

        assert_equal 0, status
        assert_includes out, "Usage: bin/poetry <command> [arguments] [--json]"
        CLI.commands.each_value do |command|
          assert_match(/^  #{Regexp.escape(command.name)}\s+#{Regexp.escape(command.summary)}$/, out)
        end
        assert_includes out, "Through Rails for now:"
        assert_match(%r{^  bin/rails g poetry:add <name>\s+Copy a component into the app$}, out)
      end

      def test_help_for_a_command_is_the_same_asked_either_way
        _status, asked, = run_line("help", "probe")
        _status, flagged, = run_line("probe", "--help")

        assert_equal asked, flagged
        assert_includes asked, "bin/poetry probe <kind> [<words...>] [--limit <value>] [--detail <value>] [--quiet]"
        assert_includes asked, "For the tests of the door."
        assert_match(/^  kind   which \(one, two\)$/, asked)
        assert_match(/^  --detail  how much \(brief, full\)$/, asked)
        assert_includes asked, "The same answer through the MCP server: probe_tool"
        assert_includes asked, "  bin/poetry probe one"
      end

      def test_help_answers_as_json_too
        _status, all = run_json("help")
        _status, one = run_json("probe", "--help")

        assert_equal "help", all["type"]
        assert_equal "probe", one.dig("data", "name")
        assert_equal(%w[limit detail quiet], one.dig("data", "options").map { |option| option["name"] })
      end

      def test_help_for_a_word_that_is_no_command_is_a_refusal
        status, data = run_json("help", "nonsense-word")

        assert_equal 1, status
        assert_equal "ERR_UNKNOWN_COMMAND", data["code"]
      end

      def test_the_version_is_asked_three_ways
        expected = "poetry #{Poetry::Core::VERSION}\n"

        [%w[version], %w[--version], %w[-V]].each { |line| assert_equal expected, run_line(*line)[1] }
        assert_equal Poetry::Core::VERSION, run_json("--version")[1].dig("data", "version")
      end

      def test_the_manifest_is_the_whole_command_line_as_data
        _status, data = run_json("manifest")
        manifest = data["data"]

        assert_equal ["poetry", Poetry::Core::VERSION, CLI::ENVELOPE, "bin/poetry"],
                     manifest.values_at("name", "version", "envelope", "run")
        assert_equal(CLI.commands.keys, manifest["commands"].map { |command| command["name"] })
        assert_equal(CLI::ERROR_CODES.keys, manifest["errorCodes"].map { |entry| entry["code"] })
        assert_equal(%w[--json --help --version], manifest["globalOptions"].map { |option| option["flag"] })
        probe = manifest["commands"].find { |command| command["name"] == "probe" }

        assert_equal [{ "name" => "kind", "required" => true, "description" => "which", "choices" => %w[one two] },
                      { "name" => "words", "required" => false, "rest" => true, "description" => "the rest" }],
                     probe["arguments"]
        assert_equal [false, false, true, ["probe_tool"]], probe.values_at("writes", "app", "json", "tools")
        assert_includes manifest["elsewhere"], { "word" => "probe-add", "run" => "bin/rails g poetry:add <name>",
                                                 "summary" => "Copy a component into the app" }
      end

      def test_the_manifest_carries_a_command_and_each_of_its_tables_whole
        _status, data = run_json("manifest")
        manifest = data["data"]
        probe, paths = %w[probe probe-paths].map { |name| manifest["commands"].find { |entry| entry["name"] == name } }

        assert_equal %w[name summary description arguments options examples tools writes app json], probe.keys
        assert_equal ["Echoes what it was given", "For the tests of the door.", ["bin/poetry probe one"]],
                     probe.values_at("summary", "description", "examples")
        assert_equal [{ "name" => "limit", "type" => "integer", "description" => "how many" },
                      { "name" => "detail", "type" => "string", "description" => "how much",
                        "choices" => %w[brief full] },
                      { "name" => "quiet", "type" => "boolean", "description" => "say less" }], probe["options"]
        refute paths.key?("description"), "what a command does not have is left out, not null"
        assert_equal({ "flag" => "--help", "description" => "What a command takes" }, manifest["globalOptions"][1])
        assert_equal({ "code" => "ERR_UNKNOWN_COMMAND", "meaning" => "the first word is not a command" },
                     manifest["errorCodes"].first)
        assert_equal({ "0" => "the command succeeded", "1" => "it failed, or its verdict is a failing one" },
                     manifest["exit"])
      end

      def test_the_overview_opens_with_the_usage_and_closes_with_the_options_and_the_exit_status
        _status, out, = run_line
        lines = out.lines(chomp: true)

        assert_equal ["poetry #{Poetry::Core::VERSION} - Poetry from the command line", "",
                      "Usage: bin/poetry <command> [arguments] [--json]", "", "Commands:"], lines.first(5)
        assert_equal ["", "Through Rails for now:"], lines[lines.index("Through Rails for now:") - 1, 2]
        assert_equal ["", "Options for every command:",
                      "  --json     Answer as one JSON document (the shapes: bin/poetry manifest --json)",
                      "  --help     What a command takes", "  --version  The version that answers", "",
                      "What one command takes: bin/poetry help <command>",
                      "Exit status: 0 when the command succeeded, 1 when it failed or its verdict is a failing one."],
                     lines.last(8)
        assert_equal ["", "The whole of it, with options and error codes: bin/poetry manifest --json"],
                     run_line("manifest")[1].lines(chomp: true).last(2)
      end

      def test_the_manifest_in_text_is_one_line_for_each_command
        _status, out, = run_line("manifest")

        assert_includes out, "probe: Echoes what it was given"
        assert_includes out, "bin/poetry manifest --json"
      end

      # --- what it never does ---

      # A caller that holds the input open and says nothing must not be waited on.
      # --- what the tests above did not ask ---

      def test_a_line_given_as_symbols_and_numbers_is_read_as_its_words
        _status, data = run_json(:probe, :one, 2)

        assert_equal({ "kind" => "one", "words" => "2" }, data["data"])
      end

      # Under the C locale a word with an accent arrives tagged as bytes.
      def test_a_word_is_read_as_utf8_whatever_it_was_tagged_and_the_callers_word_is_left_alone
        bytes = "caf\xC3\xA9".b
        _status, data = run_json("probe", "one", bytes)
        _status, out, = run_line("probe", "one", bytes)

        assert_equal({ "kind" => "one", "words" => "café" }, data["data"])
        assert_equal({ "kind" => "one", "words" => "café" }.inspect, out.chomp)
        assert_equal Encoding::BINARY, bytes.encoding
      end

      def test_a_word_whose_bytes_are_not_utf8_is_refused_by_name_wherever_it_stands
        bad = "\xFF".b
        help = [{ "run" => "bin/poetry help", "reason" => "every command" }]
        [["probe", "one", bad], [bad], ["probe", "--limit", bad], ["--json", bad, "probe"],
         ["probe-breaks", bad]].each do |line|
          status, data = run_json(*line)

          assert_equal [1, %("\\xFF" is not UTF-8 text), "ERR_INVALID_ARGUMENT", help],
                       [status, *data.values_at("error", "code", "suggestions")], line.inspect
        end
        _status, _out, err = run_line("probe", "one", "\xFE".b, bad)

        assert_equal %(Error: "\\xFE" is not UTF-8 text\n\n  bin/poetry help  (every command)\n), err,
                     "the first of them is the one named"
      end

      def test_after_two_dashes_an_option_of_every_command_is_a_word_too
        status, out, = run_line("probe", "one", "--", "--json", "--help")

        assert_equal 0, status
        assert_equal %({"kind" => "one", "words" => "--json --help"}\n), out
      end

      def test_an_option_keeps_the_value_written_with_it_and_never_takes_another_option_for_one
        _status, written = run_json("probe", "one", "--limit=3", "more")
        _status, bare = run_json("probe", "one", "--limit", "--quiet")

        assert_equal({ "kind" => "one", "words" => "more", "limit" => 3 }, written["data"])
        assert_equal ["ERR_MISSING_ARGUMENT", "--limit needs a value"], bare.values_at("code", "error")
      end

      def test_a_value_or_an_argument_that_is_blank_is_missing
        ["--detail=", "--detail=  "].each do |blank|
          assert_equal "--detail needs a value", run_json("probe", "one", blank)[1]["error"], blank
        end
        assert_equal "--detail needs a value", run_json("probe", "one", "--detail", " ")[1]["error"]
        assert_equal "probe needs <kind>", run_json("probe", "  ")[1]["error"]
      end

      def test_a_switch_given_a_value_is_refused_and_bare_it_is_on
        _status, on = run_json("probe", "one", "--quiet")
        _status, valued = run_json("probe", "one", "--quiet=yes")

        assert on.dig("data", "quiet")
        assert_equal ["ERR_INVALID_ARGUMENT", "--quiet takes no value"], valued.values_at("code", "error")
      end

      def test_a_word_too_many_is_named_and_it_is_the_first_of_them
        _status, data = run_json("probe-verdict", "extra", "more")

        assert_equal ["ERR_INVALID_ARGUMENT", %(probe-verdict takes no "extra")], data.values_at("code", "error")
      end

      def test_the_option_refused_where_a_command_belongs_is_the_first_word
        _status, data = run_json("--limit", "3")

        assert_equal "--limit is not an option of bin/poetry; a command comes first", data["error"]
        assert_equal [{ "run" => "bin/poetry help", "reason" => "every command" }], data["suggestions"]
      end

      def test_each_answer_of_the_door_s_own_commands_names_its_type
        types = [%w[help probe], %w[manifest], %w[version]].map { |words| run_json(*words).last["type"] }

        assert_equal %w[help manifest version], types
      end

      def test_a_word_that_stands_for_a_command_is_answered_with_that_command_once
        _status, near = run_json("probes", "one")
        _status, far = run_json("qzxw")

        assert_equal [{ "run" => "bin/poetry probe one", "reason" => "what probes is called here" }],
                     near["suggestions"]
        assert_equal [{ "run" => "bin/poetry probe", "reason" => "what qzxw is called here" }], far["suggestions"]
      end

      def test_of_two_commands_with_a_similar_name_the_nearer_is_offered
        _status, data = run_json("probe-refus")

        assert_equal [{ "run" => "bin/poetry probe-refuses", "reason" => "a command with a similar name" }],
                     data["suggestions"]
      end

      def test_a_refusal_with_nothing_to_suggest_has_no_suggestions_member
        _status, data = run_json("probe-breaks")

        assert_equal %w[poetry error code], data.keys
      end

      def test_a_line_that_cannot_be_read_at_all_is_a_refusal_too
        out = StringIO.new
        err = StringIO.new

        assert_equal 1, CLI.run(nil, out: out, err: err)
        assert_empty out.string
        assert_match(/\AError: NoMethodError: /, err.string)
      end

      def test_the_commands_are_listed_once_and_the_same_ones_every_time_they_are_asked_for
        assert_same CLI.commands.fetch("help"), CLI.commands.fetch("help")
      end

      def test_the_list_of_commands_is_set_in_columns_and_says_how_to_read_on
        _status, out, = run_line

        assert_includes out, "\n  probe          Echoes what it was given\n"
        assert_includes out, "\n  version        The version that answers\n"
        assert_includes out, "\nThrough Rails for now:\n  " \
                             "bin/rails g poetry:add <name>  Copy a component into the app\n  " \
                             "bin/rails poetry:list          List what is installed\n"
        assert_operator out, :end_with?, <<~TEXT

          Options for every command:
            --json     Answer as one JSON document (the shapes: bin/poetry manifest --json)
            --help     What a command takes
            --version  The version that answers

          What one command takes: bin/poetry help <command>
          Exit status: 0 when the command succeeded, 1 when it failed or its verdict is a failing one.
        TEXT
      end

      def test_help_for_a_command_says_only_what_the_command_has
        _status, bare, = run_line("help", "probe-verdict")
        _status, listed, = run_line("help", "probe-paths")

        assert_equal <<~TEXT, bare
          bin/poetry probe-verdict

          Answers with a failing verdict

          Exit status: 0 when it succeeded, 1 when it failed or its verdict is a failing one.
        TEXT
        assert_equal <<~TEXT, listed
          bin/poetry probe-paths <paths...>

          Takes several paths

          Arguments:
            paths

          Exit status: 0 when it succeeded, 1 when it failed or its verdict is a failing one.
        TEXT
      end

      def test_help_for_a_command_with_everything_is_set_out_in_full
        _status, out, = run_line("help", "probe")

        assert_equal <<~TEXT, out
          bin/poetry probe <kind> [<words...>] [--limit <value>] [--detail <value>] [--quiet]

          Echoes what it was given

          For the tests of the door.

          Arguments:
            kind   which (one, two)
            words  the rest

          Options:
            --limit   how many
            --detail  how much (brief, full)
            --quiet   say less

          The same answer through the MCP server: probe_tool

          Examples:
            bin/poetry probe one

          Exit status: 0 when it succeeded, 1 when it failed or its verdict is a failing one.
        TEXT
      end

      def test_the_manifest_says_which_arguments_take_several_words_and_shows_each_command_s_examples
        _status, data = run_json("manifest")
        commands = data.dig("data", "commands").to_h { |command| [command["name"], command] }

        assert_equal [{ "name" => "paths", "required" => true, "rest" => true, "list" => true }],
                     commands.dig("probe-paths", "arguments")
        assert_equal({ "name" => "kind", "required" => true, "description" => "which", "choices" => %w[one two] },
                     commands.dig("probe", "arguments", 0))
        examples = commands.values_at("help", "manifest", "version").map { |command| command["examples"] }

        assert_equal [["bin/poetry help", "bin/poetry help show"], ["bin/poetry manifest --json"],
                      ["bin/poetry version"]], examples
      end

      # --- the door with other gems beside it, in a process of its own ---

      def test_a_gem_s_commands_and_jobs_are_there_whichever_is_asked_for_first
        extension = <<~RUBY
          Poetry::Core::CLI.elsewhere("ext-job", run: "bin/rails ext:job", summary: "A job of the extension")
        RUBY
        out, err, status = door_with("poetry/ui/cli.rb" => extension) { "puts Poetry::Core::CLI.jobs_elsewhere.keys.inspect" }

        assert_predicate status, :success?, err
        assert_equal %(["ext-job"]), out.strip
      end

      def test_a_gem_whose_commands_cannot_load_is_a_failure_not_a_gem_that_is_absent
        _out, err, status = door_with("poetry/ui/cli.rb" => %(require "poetry/ui/no_such_file"\n)) do
          "Poetry::Core::CLI.commands"
        end

        refute_predicate status, :success?
        assert_includes err, "poetry/ui/no_such_file"
      end

      def test_with_no_gem_beside_it_the_door_lists_no_jobs_done_elsewhere
        out, err, status = door_with({}) { "Poetry::Core::CLI.run([])" }

        assert_predicate status, :success?, err
        refute_includes out, "Through Rails for now:"
        assert_includes out, "\nCommands:\n  help      Every command, or what one command takes\n"
      end

      def test_without_the_spell_checker_a_mistyped_command_still_gets_help
        _out, err, status = door_with({}, "--disable=did_you_mean") { 'exit Poetry::Core::CLI.run(["hlep"])' }

        assert_equal 1, status.exitstatus
        assert_includes err, %(Error: "hlep" is not a command)
        assert_includes err, "bin/poetry help  (every command)"
      end

      def test_no_command_of_the_door_reads_standard_input
        held = Object.new
        def held.method_missing(name, *) = raise("the command line read standard input (#{name})")
        def held.respond_to_missing?(*) = true
        original = $stdin
        $stdin = held
        [[], %w[help], %w[help probe], %w[manifest --json], %w[version], %w[probe one],
         %w[nonsense-word]].each do |line|
          run_line(*line)
        end
      ensure
        $stdin = original
      end

      # The door answers on the standard library alone: nothing of the
      # framework is loaded to print help, the version or the manifest.
      def test_the_door_loads_nothing_of_the_framework
        script = <<~RUBY
          require "poetry/core/cli"
          require "stringio"
          [%w[--version], %w[help], %w[manifest --json], %w[nonsense]].each do |line|
            Poetry::Core::CLI.run(line, out: StringIO.new, err: StringIO.new)
          end
          heavy = $LOADED_FEATURES.grep(/active_support|action_view|view_component|zeitwerk|tailwind_merge|poetry\\/core\\.rb/)
          puts heavy.size
        RUBY
        out, err, status = Open3.capture3("ruby", "-I", Poetry::Core.root.join("lib").to_s, "-e", script)

        assert_predicate status, :success?, err
        assert_equal "0", out.strip, "the door loaded part of the framework"
      end

      def test_the_executable_runs_a_line_and_exits_with_its_status
        exe = Poetry::Core.root.join("exe/poetry").to_s
        lib = Poetry::Core.root.join("lib").to_s
        out, _err, known = Open3.capture3("ruby", "-I", lib, exe, "--version")
        _out, err, unknown = Open3.capture3("ruby", "-I", lib, exe, "nonsense-word")

        assert_equal ["poetry #{Poetry::Core::VERSION}\n", 0], [out, known.exitstatus]
        assert_equal 1, unknown.exitstatus
        assert_includes err, %(Error: "nonsense-word" is not a command)
      end

      # Started with no locale, Ruby reads a file as US-ASCII and stops at
      # the first accent in it. The executable sets UTF-8 before a command
      # reads anything, and reads the line's own words as UTF-8.
      def test_the_executable_reads_utf8_where_no_locale_is_set
        command = <<~RUBY
          Poetry::Core::CLI.command("reads") do |command|
            command.summary = "Says how files are read, and the word it was given"
            command.arguments = [Poetry::Core::CLI::Argument.new(name: "word", required: true)]
            command.run = lambda do |input|
              Poetry::Core::CLI::Result.new(type: "reads", text: Encoding.default_external.name + " " + input["word"])
            end
          end
        RUBY
        Dir.mktmpdir do |dir|
          FileUtils.mkdir_p(File.join(dir, "poetry/agent"))
          File.write(File.join(dir, "poetry/agent/cli.rb"), command)
          out, err, status = Open3.capture3({ "LANG" => "C", "LC_ALL" => "C" }, "ruby", "-I", dir, "-I",
                                            Poetry::Core.root.join("lib").to_s,
                                            Poetry::Core.root.join("exe/poetry").to_s, "reads", "café")

          assert_equal ["UTF-8 café\n", "", 0], [out.force_encoding(Encoding::UTF_8), err, status.exitstatus]
        end
      end

      # The door in a process of its own, with these files beside it as other
      # gems would be (a path under lib => its text): what the script printed,
      # the error stream, and the status.
      def door_with(files, *flags)
        Dir.mktmpdir do |dir|
          files.each do |path, text|
            FileUtils.mkdir_p(File.dirname(File.join(dir, path)))
            File.write(File.join(dir, path), text)
          end
          script = %(require "poetry/core/cli"\n#{yield}\n)
          Open3.capture3("ruby", *flags, "-I", dir, "-I", Poetry::Core.root.join("lib").to_s, "-e", script)
        end
      end

      # --- the app it works in ---

      def test_the_app_is_where_the_bundles_gemfile_is_and_else_the_folder_it_started_in
        original = ENV.fetch("BUNDLE_GEMFILE", nil)
        Dir.mktmpdir do |dir|
          gemfile = File.join(dir, "Gemfile")
          File.write(gemfile, "")
          ENV["BUNDLE_GEMFILE"] = gemfile

          assert_equal File.realpath(dir), File.realpath(CLI.app_root)

          ENV["BUNDLE_GEMFILE"] = File.join(dir, "no-such-Gemfile")

          assert_equal Dir.pwd, CLI.app_root
        end
        ENV.delete("BUNDLE_GEMFILE")

        assert_equal Dir.pwd, CLI.app_root
      ensure
        ENV["BUNDLE_GEMFILE"] = original
      end
    end
  end
end
