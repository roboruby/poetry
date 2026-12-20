# frozen_string_literal: true

require "test_helper"
require "poetry/agent/cli"
require "json"
require "open3"
require "stringio"
require "tmpdir"
require "yaml"
require "fileutils"

module Poetry
  module Agent
    # The reading commands of bin/poetry: each is a tool of the MCP server
    # reached from a shell. What is held here is that the two cannot
    # disagree - every tool has a command, a command's options are the
    # tool's inputs, and its answer is the tool's answer.
    class CLITest < Minitest::Test
      # The inputs a command takes as its arguments, by tool; every other
      # input of the tool is one of the command's options.
      AS_ARGUMENTS = { "compose" => %w[brief], "build_page" => %w[intent], "describe_component" => %w[name],
                       "describe_block" => %w[name], "find_icon" => %w[query], "get_skill" => %w[name],
                       "guidance" => %w[topic], "check" => %w[path paths], "report_feedback" => %w[summary],
                       "screenshot" => %w[path] }.freeze
      # Options a command has that are no input of a tool. check's are the
      # rake task's environment switches and the run that boots the app:
      # the check tool answers for the files it is handed, and the command
      # is also the whole run `bin/rails poetry:check` makes.
      OWN_OPTIONS = { "show" => %w[block], "check" => %w[since changed design boot] }.freeze

      ROOT = Poetry::Core::CLI

      def commands = ROOT.commands.select { |_name, command| command.tools.any? }

      def run_line(*words)
        out = StringIO.new
        err = StringIO.new
        status = ROOT.run(words, out: out, err: err)
        [status, out.string, err.string]
      end

      def run_json(*words)
        status, out, err = run_line(*words, "--json")

        assert_empty err
        [status, JSON.parse(out)]
      end

      # The server's own answer to a tool call, as an MCP client would get it.
      def tool_text(tool, arguments = {})
        response = CLI.server.handle("jsonrpc" => "2.0", "id" => 1, "method" => "tools/call",
                                     "params" => { "name" => tool, "arguments" => arguments })
        response.dig("result", "content").filter_map { |part| part["text"] }.join("\n")
      end

      # --- one roster ---

      def test_every_tool_of_the_server_has_a_command_and_a_line_to_type
        tools = MCP::TOOLS.map { |tool| tool["name"] }

        assert_equal tools.sort, commands.values.flat_map(&:tools).sort
        assert_equal tools.sort, CLI::TOOL_COMMANDS.keys.sort
        CLI::TOOL_COMMANDS.each_value do |line|
          assert ROOT.commands.key?(line.split.first), "#{line.inspect} names no command"
        end
      end

      def test_a_commands_options_are_its_tools_inputs_and_no_input_is_left_out
        commands.each do |name, command|
          inputs = command.tools.flat_map { |tool| CLI.inputs(tool).keys - AS_ARGUMENTS.fetch(tool, []) }.uniq
          options = command.options.map(&:name) - OWN_OPTIONS.fetch(name, [])

          assert_equal inputs.sort, options.sort, "#{name}: options against the inputs of #{command.tools.join(", ")}"
        end
      end

      def test_an_options_description_and_choices_are_the_tools_own
        detail = ROOT.commands.fetch("show").options.find { |candidate| candidate.name == "detail" }
        limit = ROOT.commands.fetch("icons").options.find { |candidate| candidate.name == "limit" }

        assert_equal %w[brief detailed full], CLI.inputs("describe_component").dig("detail", "enum")
        assert_equal %w[brief detailed full], detail.choices
        assert_equal CLI.inputs("find_icon").dig("limit", "description"), limit.description
        refute_nil limit.description
        assert_equal :integer, limit.type
      end

      # A command that writes is a tool that says it writes, and no other is.
      def test_a_command_writes_exactly_when_its_tool_is_not_declared_read_only
        hints = MCP::TOOLS.to_h { |tool| [tool["name"], tool.fetch("annotations")] }

        commands.each do |name, command|
          read_only = command.tools.map { |tool| hints.fetch(tool).fetch("readOnlyHint") }.uniq

          assert_equal [!command.writes], read_only, "#{name}: writes #{command.writes}, its tools' hints #{read_only}"
        end
      end

      # --- the same answer ---

      def test_each_command_answers_with_its_tools_answer
        { %w[start a pricing page with three plans] => ["compose", { "brief" => "a pricing page with three plans" }],
          %w[build an orders dashboard --step plan] =>
            ["build_page", { "intent" => "an orders dashboard", "step" => "plan" }],
          %w[list] => ["list_components", {}], %w[list blocks] => ["list_blocks", {}],
          %w[list recipes] => ["list_recipes", {}],
          %w[show button --detail full] => ["describe_component", { "name" => "button", "detail" => "full" }],
          %w[show pricing --block] => ["describe_block", { "name" => "pricing" }],
          %w[icons external link --limit 3] => ["find_icon", { "query" => "external link", "limit" => 3 }],
          %w[guide] => ["get_skill", {}],
          %w[guide poetry-design --file references/audit.md] =>
            ["get_skill", { "name" => "poetry-design", "file" => "references/audit.md" }],
          %w[guide deciding] => ["guidance", { "topic" => "deciding" }],
          %w[feedback Badge has no warning variant --kind variant --component badge] =>
            ["report_feedback",
             { "summary" => "Badge has no warning variant", "kind" => "variant", "component" => "badge" }] }
          .each do |line, (tool, arguments)|
          status, data = run_json(*line)

          assert_equal 0, status, line.join(" ")
          assert_equal tool_text(tool, arguments), data.dig("data", "text"), line.join(" ")
          assert_equal [line.first, tool], [data["type"], data.dig("data", "tool")]
        end
      end

      def test_the_text_is_the_answer_and_then_what_to_type_for_each_tool_it_names
        _status, data = run_json("start", "a", "pricing", "page")
        _status, out, = run_line("start", "a", "pricing", "page")
        answer = data.dig("data", "text")
        commands = data.dig("data", "commands")

        assert_includes answer, "check tool", "the answer is written for an MCP caller"
        assert_equal "bin/poetry check <paths>", commands.fetch("check")
        assert_equal "#{answer.chomp}\n\nFrom a terminal: " \
                     "#{commands.map { |tool, typed| "#{tool} is `#{typed}`" }.join("; ")}.\n", out
      end

      def test_an_answer_that_names_no_tool_is_printed_as_it_is
        _status, data = run_json("icons", "delete", "--limit", "2")
        _status, out, = run_line("icons", "delete", "--limit", "2")

        assert_empty data.dig("data", "commands")
        assert_equal "#{data.dig("data", "text")}\n", out
      end

      # --- what a command asks, and how a refusal is coded ---

      def test_a_command_asks_its_tool_for_the_tools_inputs_and_nothing_else
        server, asked = answering { "ok" }
        with_server(server) { run_line("icons", "external", "link", "--limit", "3") }

        assert_equal [{ "name" => "find_icon", "arguments" => { "query" => "external link", "limit" => 3 } }], asked
      end

      # The server words a refusal, and the code is read from its words: a
      # value off the schema, an argument that is blank, one left out.
      def test_a_refusal_is_coded_by_what_the_server_says_was_wrong
        refused = [{ "name" => 3 }, { "name" => " " }, {}].map do |arguments|
          assert_raises(ROOT::Failure) { CLI.ask("describe_component", arguments) }
        end

        assert_equal %w[ERR_INVALID_ARGUMENT ERR_MISSING_ARGUMENT ERR_MISSING_ARGUMENT], refused.map(&:code)
        assert_includes refused[1].message, "missing required argument name"
        assert_equal ["bin/poetry help show"], refused.first.suggestions.map(&:run)
      end

      def test_any_other_refusal_is_a_command_that_failed
        server, = answering(error: true) { "screenshot: nothing is answering" }
        _status, data = with_server(server) { run_json("icons", "x") }

        assert_equal ["ERR_COMMAND_FAILED", "screenshot: nothing is answering"], data.values_at("code", "error")
      end

      def test_a_call_the_server_refuses_outright_is_refused_with_its_words
        server = Object.new
        def server.handle(_request) = { "error" => { "code" => -32_603, "message" => "Internal error calling tool" } }
        _status, data = with_server(server) { run_json("icons", "x") }

        assert_equal ["ERR_INVALID_ARGUMENT", "Internal error calling tool",
                      [{ "run" => "bin/poetry help icons", "reason" => "what icons takes" }]],
                     data.values_at("code", "error", "suggestions")
      end

      # An answer in several parts is read as lines, and one that ends its
      # last line gets one blank line before what to type, not two.
      def test_an_answer_in_parts_is_read_as_lines_with_one_blank_line_before_what_to_type
        server = Object.new
        def server.handle(_request)
          parts = ["Run the check tool.", "Then look.\n"].map { |text| { "type" => "text", "text" => text } }
          { "result" => { "content" => parts } }
        end
        _status, out, = with_server(server) { run_line("icons", "x") }

        assert_equal "Run the check tool.\nThen look.\n\nFrom a terminal: check is `bin/poetry check <paths>`.\n", out
      end

      def test_the_server_the_commands_ask_composes_no_handshake_text
        in_app("README" => "x") { assert_nil CLI.server.instructions }
      end

      # --- show ---

      def test_show_finds_a_block_where_no_component_has_the_name
        _status, data = run_json("show", "pricing")

        assert_equal "describe_block", data.dig("data", "tool")
        assert_includes data.dig("data", "text"), "# Pricing (`pricing`)"
      end

      def test_a_name_that_is_neither_is_a_refusal_that_says_where_the_names_are
        status, data = run_json("show", "zzzqq")
        text_status, out, err = run_line("show", "zzzqq")

        assert_equal [1, 1], [status, text_status]
        assert_equal "ERR_INVALID_ARGUMENT", data["code"]
        assert_includes data["error"], %(no such component: "zzzqq")
        assert_equal [{ "run" => "bin/poetry list", "reason" => "what the answer calls list_components" }],
                     data["suggestions"]
        assert_empty out
        assert_includes err, "bin/poetry list  (what the answer calls list_components)"
      end

      # A word from elsewhere, or a slip of the hand, is refused with the
      # names it most likely meant ahead of the whole list.
      def test_a_name_that_is_none_is_offered_the_names_it_may_mean
        status, data = run_json("show", "modal")
        _status, slip = run_json("show", "buton")

        offered = data["suggestions"].map { |entry| entry["run"] }

        assert_equal 1, status
        assert_equal ["bin/poetry show alert_dialog", "bin/poetry show dialog", "bin/poetry show sheet",
                      "bin/poetry list"], offered
        assert_equal %(a component "modal" may mean), data.dig("suggestions", 0, "reason")
        assert_equal %(no such component: "modal" - it may be alert_dialog, dialog or sheet ) +
                     "(list_components has every name)", data["error"], "the server's own answer names them"
        assert_equal "bin/poetry show button", slip.dig("suggestions", 0, "run")
      end

      # The answer printed by default is what a call needs; the command
      # line adds the line that prints the rest, and how much that is.
      def test_show_ends_with_the_line_that_prints_the_rest_and_how_much_it_is
        _status, data = run_json("show", "button")
        _status, out, = run_line("show", "button")
        full = tool_text("describe_component", { "name" => "button", "detail" => "full" })

        assert_equal tool_text("describe_component", { "name" => "button" }), data.dig("data", "text")
        assert_equal "bin/poetry show button --detail full", data.dig("data", "more", "run")
        assert_equal "#{full.scan(/^- RULE:/).size} rules, #{full.scan(/^- part \[/).size} parts",
                     data.dig("data", "more", "holds")
        assert_equal "The rest of button (#{data.dig("data", "more", "holds")}): " \
                     "bin/poetry show button --detail full", out.lines.last.chomp
      end

      def test_the_summary_names_the_contract_and_the_whole_of_it_names_nothing
        _status, brief = run_json("show", "button", "--detail", "brief")
        _status, full = run_json("show", "button", "--detail", "full")
        _status, block = run_json("show", "pricing", "--block")

        assert_equal "bin/poetry show button", brief.dig("data", "more", "run")
        refute full.fetch("data").key?("more")
        refute block.fetch("data").key?("more")
      end

      def test_show_answers_several_names_in_one_call
        status, data = run_json("show", "badge", "stat", "pricing")
        _status, out, = run_line("show", "badge", "stat", "pricing")
        shown = data.dig("data", "shown")
        names, tools, texts = %w[name tool text].map { |key| shown.map { |answer| answer[key] } }
        rest = out.lines.last(2).map { |line| line[/\AThe rest of \w+/] }

        assert_equal 0, status
        assert_equal %w[badge stat pricing], names
        assert_equal %w[describe_component describe_component describe_block], tools
        assert_equal tool_text("describe_component", { "name" => "stat" }), texts[1]
        assert_equal texts.join("\n\n"), data.dig("data", "text")
        assert_equal ["The rest of badge", "The rest of stat"], rest
      end

      def test_one_name_that_is_none_among_several_refuses_the_call
        status, out, err = run_line("show", "badge", "zzzqq")

        assert_equal 1, status
        assert_empty out
        assert_includes err, %(no such component: "zzzqq")
      end

      def test_a_name_given_twice_is_answered_once_and_one_name_is_no_list
        _status, twice = run_json("show", "badge", "badge")
        _status, once = run_json("show", "badge")

        assert_equal once.fetch("data"), twice.fetch("data")
        refute once.fetch("data").key?("shown")
      end

      def test_several_names_are_led_by_the_first_ones_tool_and_carry_no_rest_of_one
        _status, data = run_json("show", "badge", "pricing")

        assert_equal "describe_component", data.dig("data", "tool")
        refute data.fetch("data").key?("more")
      end

      def test_block_asks_for_the_block_even_where_a_component_has_the_name
        status, data = run_json("show", "button", "--block")

        assert_equal 1, status
        assert_includes data["error"], %(no such block: "button")
      end

      # The rest of a component is counted by kind; its wiring is named, not counted.
      def test_the_rest_counts_the_tools_and_names_the_wiring
        _status, data = run_json("show", "dialog")
        full = tool_text("describe_component", { "name" => "dialog", "detail" => "full" })
        rules, parts, tools = ["- RULE:", "- part [", "- tool "].map do |start|
          full.lines.count { |line| line.start_with?(start) }
        end

        assert_operator full.lines.count { |line| line.start_with?("- wiring ") }, :>=, 1
        assert_equal "#{rules} rules, #{parts} parts, #{tools} tools, wiring", data.dig("data", "more", "holds")
      end

      # A component's known problems are counted with its rules, so the
      # line says the full answer holds them.
      def test_the_rest_counts_the_known_problems
        _status, data = run_json("show", "textarea")
        full = tool_text("describe_component", { "name" => "textarea", "detail" => "full" })

        assert_equal(1, full.lines.count { |line| line.start_with?("- TROUBLE:") })
        assert_includes data.dig("data", "more", "holds"), "1 known problem"
        refute_includes data.dig("data", "text"), "TROUBLE:", "the default answer leaves them to the full one"
      end

      # What the full answer adds that is none of the four kinds is counted
      # in lines, and an answer already whole has no rest.
      def test_a_rest_of_no_known_kind_is_counted_in_lines
        rest = ["A note.\n", "A note.\nAnother.\n", ""].map do |added|
          server, = answering do |params|
            "# Thing\n- option a\n#{added if params.dig("arguments", "detail") == "full"}"
          end
          with_server(server) { run_json("show", "thing").last.dig("data", "more") }
        end

        assert_equal(["1 more line", "2 more lines"], rest.first(2).map { |more| more.fetch("holds") })
        assert_nil rest.last
      end

      # A component is asked for, and once more to count its rest; the
      # whole of it, or its summary, is asked for once.
      def test_show_asks_the_server_no_more_than_it_needs
        asks = [[], %w[--detail full], %w[--detail brief]].map do |flags|
          server, asked = recording
          with_server(server) { run_line("show", "button", *flags) }
          asked.size
        end

        assert_equal [2, 1, 1], asks
      end

      def test_show_names_itself_and_says_what_a_summary_leaves_out
        _status, brief = run_json("show", "button", "--detail", "brief")
        _status, whole = run_json("show", "badge", "stat", "--detail", "full")

        assert_equal "show", brief["type"]
        assert_equal({ "name" => "button", "holds" => "its options and slots", "run" => "bin/poetry show button" },
                     brief.dig("data", "more"))
        whole.dig("data", "shown").each { |answer| assert_equal %w[name tool text], answer.keys }
      end

      # --- search ---

      def test_search_leads_each_line_with_the_command_that_reads_it
        status, data = run_json("search", "modal")
        _status, out, = run_line("search", "modal")
        results = data.dig("data", "results")

        assert_equal 0, status
        assert_equal "search", data["type"]
        assert_equal "bin/poetry show alert_dialog", results.first["run"]
        assert_equal %w[kind name run score summary], results.first.keys.sort
        assert_equal %(#{results.size} results for "modal", best first:), out.lines.first.chomp
        results.each_with_index do |result, index|
          assert_operator out.lines[index + 1], :start_with?, "  #{result["run"]} "
          assert_includes out.lines[index + 1], "#{result["kind"]}: "
        end
      end

      def test_a_capped_list_says_how_many_there_were_and_prints_the_rest_as_told
        _status, data = run_json("search", "button", "--limit", "2")
        _status, out, = run_line("search", "button", "--limit", "2")
        count = data.dig("data", "count")
        _status, all = run_json(*data.dig("data", "more").split.drop(1))

        assert_operator count, :>, 2
        assert_equal 2, data.dig("data", "results").size
        assert_equal %(#{count} results for "button"; the best 2:), out.lines.first.chomp
        assert_equal "#{count - 2} more: bin/poetry search button --limit #{count}", out.lines.last.chomp
        assert_equal count, all.dig("data", "results").size
        refute all.fetch("data").key?("more")
      end

      def test_the_searchs_own_count_is_the_one_help_states
        options = ROOT.commands.fetch("search").options.to_h { |option| [option.name, option] }

        require "poetry/agent/mcp_server"

        assert_includes options.fetch("limit").description, "#{MCP::Search::LIMIT} when left out"
        assert_equal MCP::Search::KINDS, options.fetch("kind").choices
      end

      def test_search_says_what_it_read_a_slip_as
        _status, data = run_json("search", "buton")
        _status, out, = run_line("search", "buton")

        assert_equal({ "buton" => "button" }, data.dig("data", "read_as"))
        assert_equal %("buton" was read as "button".), out.lines.first.chomp
      end

      def test_search_that_finds_nothing_succeeds_and_says_where_else_to_look
        status, out, err = run_line("search", "zzzqq")
        _status, data = run_json("search", "zzzqq")

        assert_equal 0, status
        assert_empty err
        assert_equal %(Nothing here answers "zzzqq".), out.lines.first.chomp
        assert_includes out, "bin/poetry start <the task>"
        assert_equal [0, []], [data.dig("data", "count"), data.dig("data", "results")]
      end

      def test_search_names_start_for_what_reads_as_a_whole_task
        _status, data = run_json("search", "status", "page", "uptime", "incident")
        _status, short = run_json("search", "status", "badge")

        assert_equal "bin/poetry start status page uptime incident", data.dig("data", "start")
        refute short.fetch("data").key?("start")
      end

      def test_search_refuses_a_kind_it_does_not_have_and_a_limit_that_is_no_count
        status, data = run_json("search", "button", "--kind", "widget")
        zero, none = run_json("search", "button", "--limit", "0")

        assert_equal [1, 1], [status, zero]
        assert_equal %w[ERR_INVALID_ARGUMENT ERR_INVALID_ARGUMENT], [data["code"], none["code"]]
        assert_includes data["error"], "component, block, recipe, guide, icon"
      end

      def test_searchs_examples_run_as_printed
        command = ROOT.commands.fetch("search")

        refute_empty command.examples
        command.examples.each do |example|
          status, out, err = run_line(*example.split.drop(1))

          assert_equal 0, status, "#{example}: #{err}"
          refute_includes out, "Nothing here answers", example
        end
      end

      def test_a_capped_list_is_the_best_of_the_whole_and_keeps_the_kind_it_was_asked_for
        _status, capped = run_json("search", "button", "--kind", "component", "--limit", "2")
        _status, all = run_json(*capped.dig("data", "more").split.drop(1))

        assert_equal "bin/poetry search button --kind component --limit #{capped.dig("data", "count")}",
                     capped.dig("data", "more")
        assert_operator all.dig("data", "results").size, :>, 2
        assert_equal all.dig("data", "results").first(2), capped.dig("data", "results")
      end

      def test_a_whole_task_is_pointed_at_start_in_the_text_too
        _status, out, = run_line("search", "status", "page", "uptime", "incident")

        assert_equal "A whole task? bin/poetry start status page uptime incident names the block to adapt, " \
                     "or the components.", out.lines.last.chomp
      end

      # A summary is printed on one line, whole up to its length and cut past it.
      def test_a_summary_is_printed_on_one_line_and_cut_only_past_its_length
        require "poetry/agent/mcp/search"
        catalog = MCP::Search.new(
          components: [{ "name" => "wide", "summary" => "w" * 96 }, { "name" => "long", "summary" => "l" * 97 },
                       { "name" => "gaps", "summary" => "one\n   two" }],
          blocks: {}, recipes: [], icons: nil, guides: -> { {} }
        )
        printed = with_server(Struct.new(:search).new(catalog)) do
          %w[wide long gaps].to_h { |word| [word, run_line("search", word)[1].lines[1].chomp] }
        end

        assert_equal "  bin/poetry show wide  component: #{"w" * 96}", printed["wide"]
        assert_equal "  bin/poetry show long  component: #{"l" * 93}...", printed["long"]
        assert_equal "  bin/poetry show gaps  component: one two", printed["gaps"]
      end

      # The first line counts one result in the singular. The line was held
      # by a search of the real guidance that found one file; it finds two
      # since the reference files were cut.
      def test_the_first_line_counts_one_result_in_the_singular
        require "poetry/agent/mcp/search"
        catalog = MCP::Search.new(
          components: [{ "name" => "wide", "summary" => "Broad" }, { "name" => "long", "summary" => "Broad and tall" }],
          blocks: {}, recipes: [], icons: nil, guides: -> { {} }
        )
        first = with_server(Struct.new(:search).new(catalog)) do
          %w[wide broad].to_h { |word| [word, run_line("search", word)[1].lines.first.chomp] }
        end

        assert_equal %(1 result for "wide", best first:), first["wide"]
        assert_equal %(2 results for "broad", best first:), first["broad"]
      end

      def test_a_limit_that_is_no_count_is_refused_in_words_and_nothing_found_says_where_to_look
        _status, none = run_json("search", "button", "--limit", "0")
        _status, out, = run_line("search", "zzzqq")

        assert_equal ["--limit takes a count of 1 or more, not 0",
                      [{ "run" => "bin/poetry help search", "reason" => "what search takes" }]],
                     none.values_at("error", "suggestions")
        assert_equal <<~TEXT, out
          Nothing here answers "zzzqq".
            bin/poetry start <the task>  where to begin a whole page or section
            bin/poetry list              every component, one line each
        TEXT
      end

      def test_a_limit_past_everything_found_prints_everything_found
        _status, all = run_json("search", "button", "--limit", "99999999999999999999999")

        assert_operator all.dig("data", "count"), :>, 1
        assert_equal all.dig("data", "count"), all.dig("data", "results").size
        refute all.fetch("data").key?("more")
      end

      def test_a_summary_loses_the_spaces_around_it_and_the_space_before_where_it_is_cut
        require "poetry/agent/mcp/search"
        catalog = MCP::Search.new(
          components: [{ "name" => "padded", "summary" => "  padded  " },
                       { "name" => "broken", "summary" => "#{"b" * 92} and the rest of it" }],
          blocks: {}, recipes: [], icons: nil, guides: -> { {} }
        )
        printed = with_server(Struct.new(:search).new(catalog)) do
          %w[padded broken].map { |word| run_line("search", word)[1].lines[1].chomp }
        end

        assert_equal ["  bin/poetry show padded  component: padded",
                      "  bin/poetry show broken  component: #{"b" * 92}..."], printed
      end

      # Ruby can be started without its spell checker. A search then reads
      # every word as it was written, and still answers.
      def test_search_answers_where_ruby_was_started_without_its_spell_checker
        script = <<~RUBY
          require "bundler/setup"
          require "poetry/core/cli"
          exit Poetry::Core::CLI.run(%w[search buton --json])
        RUBY
        out, err, status = Open3.capture3({ "BUNDLE_GEMFILE" => Poetry::Agent.root.join("Gemfile").to_s },
                                          "ruby", "--disable=did_you_mean", "-e", script,
                                          chdir: Poetry::Agent.root.to_s)

        assert_predicate status, :success?, err
        assert_empty JSON.parse(out).dig("data", "read_as"), "with the spell checker, buton is read as button"
      end

      # --- check ---

      def test_check_is_a_verdict_and_the_exit_status_says_which
        pass, passed = run_json("check", "--source", %(<%= poetry_button { "Pay" } %>))
        fail_status, failed = run_json("check", "--source", %(<%= poetry_button(variant: :nope) { "Pay" } %>))
        text_status, out, err = run_line("check", "--source", %(<%= poetry_button(variant: :nope) { "Pay" } %>))

        assert_equal [0, true], [pass, passed.dig("meta", "ok")]
        assert_match(/\APASS/, passed.dig("data", "text"))
        assert_equal [1, false], [fail_status, failed.dig("meta", "ok")]
        assert_match(/\AFAIL - 1 error/, failed.dig("data", "text"))
        refute failed.key?("error"), "a failing verdict is an answer, not an error"
        assert_equal 1, text_status
        assert_match(/\AFAIL - 1 error/, out)
        assert_empty err
      end

      BAD = %(<%= poetry_button(variant: :nope) { "Pay" } %>\n)
      GOOD = %(<%= poetry_button { "Pay" } %>\n)
      RAW = %(<div class="bg-red-500">x</div>\n)

      def test_check_reads_templates_of_the_app_it_is_working_in
        in_app("app/views/orders/index.html.erb" => BAD, "app/views/orders/show.html.erb" => GOOD) do
          bad, failed = run_json("check", "app/views/orders/index.html.erb", "app/views/orders/show.html.erb")
          good, = run_json("check", "app/views/orders/show.html.erb")
          gone, missing = run_json("check", "app/views/orders/none.html.erb")
          _away, outside = run_json("check", File.expand_path(__FILE__))

          assert_equal [1, 0, 1], [bad, good, gone]
          assert_includes failed.dig("data", "text"), "app/views/orders/index.html.erb:1"
          assert_equal "ERR_INVALID_ARGUMENT", missing["code"]
          assert_includes missing["error"], "no such file in the app"
          assert_equal "ERR_INVALID_ARGUMENT", outside["code"]
          assert_includes outside["error"], "is outside the app"
        end
      end

      # The findings are fields as well as lines: what a script reads.
      def test_check_as_json_carries_each_finding_as_fields
        in_app("app/views/orders/index.html.erb" => BAD + RAW) do
          status, answer = run_json("check", "app/views/orders/index.html.erb")
          data = answer.fetch("data")
          error, warning = data.fetch("findings")

          assert_equal 1, status
          assert_equal ["FAIL", 1, 1, 0, 1, false],
                       data.values_at("verdict", "errors", "warnings", "known", "files", "booted")
          assert_equal ["unknown-variant", "error", "app/views/orders/index.html.erb", 1],
                       error.values_at("rule", "severity", "file", "line")
          assert_equal ["raw-color", "warning", 2, "bg-destructive"],
                       warning.values_at("rule", "severity", "line", "suggestion")
          assert_match(%r{\AFAIL - 1 error\(s\), 1 warning\(s\)\n- \[error\] app/views/orders/index.html.erb:1: },
                       data.fetch("text"))
        end
      end

      # One run for the command and for the check tool: the same files give
      # the same lines.
      def test_check_of_named_files_is_the_check_tools_answer
        in_app("app/views/orders/index.html.erb" => BAD + RAW, "app/views/orders/show.html.erb" => GOOD,
               "app/components/tile_component.html.erb" => "<% LIMIT = 3 %>\n<div></div>\n") do
          paths = %w[app/views/orders/index.html.erb app/views/orders/show.html.erb
                     app/components/tile_component.html.erb]
          _status, out, = run_line("check", *paths)

          assert_equal tool_text("check", "paths" => paths), out.chomp
          assert_includes out, "this Ruby cannot run inside a template"
        end
      end

      # No path is the whole app, with the findings that belong to no one
      # template; a named file is read alone.
      def test_check_with_no_path_sweeps_the_whole_app
        in_app("app/views/orders/index.html.erb" => BAD, "app/views/orders/show.html.erb" => RAW,
               "config/component_registry.yml" => "not a registry\n") do
          status, answer = run_json("check")
          rules = answer.dig("data", "findings").map { |finding| finding["rule"] }
          _status, named = run_json("check", "app/views/orders/show.html.erb")

          assert_equal 1, status
          assert_equal %w[raw-color registry-invalid unknown-variant], rules.sort
          assert_equal 2, answer.dig("data", "files")
          assert_equal(%w[raw-color], named.dig("data", "findings").map { |finding| finding["rule"] })
        end
      end

      # Set against a revision, a warning the file already held is counted
      # and not listed; --changed reads what changed since, and the files
      # git does not track yet.
      def test_check_since_a_revision_lists_what_the_edit_brought_in
        in_app("app/views/orders/index.html.erb" => RAW, "app/views/orders/show.html.erb" => GOOD) do |app|
          commit_all(app)
          File.write(File.join(app, "app/views/orders/index.html.erb"), %(#{RAW}<p class="text-blue-600">y</p>\n))
          File.write(File.join(app, "app/views/orders/new.html.erb"), BAD)
          _status, since = run_json("check", "app/views/orders/index.html.erb", "--since", "HEAD")
          text = run_line("check", "app/views/orders/index.html.erb", "--since", "HEAD")[1]
          status, changed = run_json("check", "--changed")
          _status, wrong = run_json("check", "--since", "no revision")

          assert_equal [1, 1, "HEAD"], since.fetch("data").values_at("warnings", "known", "since")
          assert_includes text, "text-blue-600"
          refute_includes text, "bg-red-500"
          assert_includes text, "(1 more warning(s) were there at HEAD and are not listed)"
          assert_equal 1, status
          assert_equal 2, changed.dig("data", "files"), "the edited template and the new one"
          assert_equal "ERR_INVALID_ARGUMENT", wrong["code"]
        end
      end

      def test_check_changed_with_nothing_changed_says_so_and_passes
        in_app("app/views/orders/index.html.erb" => BAD) do |app|
          commit_all(app)
          status, out, = run_line("check", "--changed")

          assert_equal 0, status
          assert_equal "PASS - 0 error(s), 0 warning(s)\nNo file changed since HEAD.\n", out
        end
      end

      def test_check_design_adds_the_taste_tier
        page = %(<div class="bg-gradient-to-r from-purple-500 to-pink-500 p-4">x</div>\n)
        in_app("app/views/orders/index.html.erb" => page) do
          plain = run_json("check", "app/views/orders/index.html.erb")[1].dig("data", "findings")
          taste = run_json("check", "app/views/orders/index.html.erb", "--design")[1].dig("data", "findings")

          assert_operator taste.size, :>, plain.size
        end
      end

      # --boot hands the run to the app's own task: its switches as the
      # task reads them, its findings in the command's own shape.
      def test_check_boot_hands_the_run_to_the_apps_own_task
        found = [{ "rule" => "unknown-variant", "severity" => "error", "line" => 1, "message" => "no variant nope" }]
        in_app("app/views/orders/index.html.erb" => BAD) do |app|
          found.first["file"] = File.join(File.realpath(app), "app/views/orders/index.html.erb")
          stub_rails(app, found)
          status, answer = run_json("check", "app/views/orders/index.html.erb", "--boot", "--since", "HEAD")
          asked = File.read(File.join(app, "rails-was-asked")).strip
          _status, comma = run_json("check", "app/views/orders/index.html.erb", "a,b", "--boot")

          assert_equal 1, status
          assert_equal "poetry:check[app/views/orders/index.html.erb] json=1 since=HEAD changed= design=", asked
          assert_equal [true, "FAIL", 1], answer.fetch("data").values_at("booted", "verdict", "errors")
          assert_equal "app/views/orders/index.html.erb", answer.dig("data", "findings", 0, "file")
          assert_equal "ERR_INVALID_ARGUMENT", comma["code"]
        end
      end

      def test_check_boot_says_why_when_the_app_does_not_answer
        in_app("app/views/orders/index.html.erb" => BAD) do |app|
          _status, none = run_json("check", "--boot")
          stub_rails(app, nil)
          _status, broken = run_json("check", "--changed", "--boot")

          assert_equal "ERR_COMMAND_FAILED", none["code"]
          assert_includes none["error"], "has none"
          assert_equal "ERR_COMMAND_FAILED", broken["code"]
          assert_includes broken["error"], "the app's own check did not run (bin/rails poetry:check, exit 1): boom"
        end
      end

      def test_check_of_markup_takes_nothing_that_belongs_to_a_file
        status, data = run_json("check", "--source", "<div></div>", "--since", "HEAD")

        assert_equal 1, status
        assert_equal "ERR_INVALID_ARGUMENT", data["code"]
        assert_includes data["error"], "--source is markup that is in no file"
      end

      # A run from the committed files can be behind the app's code in one
      # place, the app's own components: an error that names one says so.
      def test_check_says_what_a_committed_registry_may_not_know_yet
        tone = { "name" => "tone", "type" => "symbol", "variants" => %w[calm loud], "default" => "calm" }
        pill = { "helper" => "status_pill", "styles" => [tone], "slots" => [], "options" => [] }
        registry = { "components" => { "demo/pill" => pill } }
        in_app("app/views/orders/index.html.erb" => %(<%= status_pill(tone: :shouting) %>\n),
               "config/component_registry.yml" => YAML.dump(registry)) do
          _status, out, = run_line("check", "app/views/orders/index.html.erb")

          assert_includes out, %(tone: "shouting" is not a status_pill tone (calm, loud))
          assert_includes out, "After changing one, run `bin/rails poetry:registry`, or check with --boot."
        end
        in_app("app/views/orders/index.html.erb" => BAD) do
          refute_includes run_line("check", "app/views/orders/index.html.erb")[1], "poetry:registry"
        end
      end

      def test_a_passing_check_says_so_as_a_field_and_an_app_with_no_template_passes_with_no_note
        in_app("app/views/orders/show.html.erb" => GOOD) do
          assert_equal "PASS", run_json("check", "app/views/orders/show.html.erb")[1].dig("data", "verdict")
        end
        in_app("README" => "x") do
          assert_equal "PASS - 0 error(s), 0 warning(s)\n", run_line("check")[1]
        end
      end

      def test_check_changed_with_a_file_changed_does_not_say_none_did
        in_app("app/views/orders/index.html.erb" => GOOD) do |app|
          commit_all(app)
          File.write(File.join(app, "app/views/orders/new.html.erb"), GOOD)

          assert_equal "PASS - 0 error(s), 0 warning(s)\n", run_line("check", "--changed")[1]
        end
      end

      # A finding that names a tool gets the line that says what to type for it.
      def test_check_adds_what_to_type_for_a_tool_a_finding_names
        in_app("app/views/orders/index.html.erb" => %(<button>×</button>\n)) do
          _status, out, = run_line("check", "app/views/orders/index.html.erb", "--design")

          assert_includes out, "find_icon"
          assert_equal "From a terminal: find_icon is `bin/poetry icons <meaning>`.", out.lines.last.chomp
        end
      end

      def test_check_says_how_to_add_the_parser_where_the_bundle_lacks_it
        templates = Poetry::Core::CSS::TemplateClasses
        original = templates.method(:available?)
        templates.define_singleton_method(:available?) { false }
        in_app("app/views/orders/index.html.erb" => GOOD) do
          _status, data = run_json("check", "app/views/orders/index.html.erb")

          assert_equal "ERR_COMMAND_FAILED", data["code"]
          assert_includes data["error"], "the herb gem is required to parse templates"
        end
      ensure
        templates.define_singleton_method(:available?, original)
      end

      # A command line is one command in one process: check loads what it
      # reads from by itself, with no earlier command to have loaded it.
      def test_check_answers_as_the_first_command_of_a_process
        script = <<~RUBY
          require "bundler/setup"
          require "poetry/core/cli"
          ENV["BUNDLE_GEMFILE"] = ARGV.shift
          exit Poetry::Core::CLI.run(ARGV)
        RUBY
        in_app("app/views/orders/index.html.erb" => BAD) do |app|
          out, err, status = Open3.capture3({ "BUNDLE_GEMFILE" => Poetry::Agent.root.join("Gemfile").to_s },
                                            "ruby", "-e", script, File.join(app, "Gemfile"), "check",
                                            "app/views/orders/index.html.erb", chdir: Poetry::Agent.root.to_s)

          assert_equal [1, ""], [status.exitstatus, err]
          assert_equal run_line("check", "app/views/orders/index.html.erb")[1], out
        end
      end

      # A tool that starts a command with an empty environment gives it no
      # locale, and Ruby then reads files as US-ASCII. The executable reads
      # Poetry's files and the line's own words as UTF-8 all the same.
      def test_the_executable_answers_where_no_locale_is_set
        env = { "BUNDLE_GEMFILE" => Poetry::Agent.root.join("Gemfile").to_s, "LANG" => "C", "LC_ALL" => "C" }
        exe = Poetry::Core.root.join("exe/poetry").to_s
        [%w[show button], %w[icons café]].each do |line|
          out, err, status = Open3.capture3(env, "ruby", "-rbundler/setup", exe, *line, chdir: Poetry::Agent.root.to_s)

          assert_equal ["", 0], [err, status.exitstatus], line.join(" ")
          assert_equal run_line(*line)[1], out.force_encoding(Encoding::UTF_8), line.join(" ")
        end
      end

      # --boot: the switches reach the task as it reads them, and the
      # answer says what the run was set against.
      def test_check_boot_hands_over_changed_and_design_and_says_what_the_run_was_set_against
        in_app("app/views/orders/index.html.erb" => GOOD) do |app|
          commit_all(app)
          stub_rails(app, [])
          _status, both = run_json("check", "--changed", "--design", "--boot")
          asked = File.read(File.join(app, "rails-was-asked")).strip
          _status, since = run_json("check", "--boot", "--since", "HEAD~0")
          _status, plain = run_json("check", "--boot")

          assert_equal "poetry:check json=1 since= changed=1 design=1", asked
          assert_equal(["HEAD", "HEAD~0", nil], [both, since, plain].map { |answer| answer.dig("data", "since") })
        end
      end

      def test_check_boot_refuses_a_path_the_task_could_not_be_handed
        in_app("app/views/orders/a,b.html.erb" => GOOD) do |app|
          stub_rails(app, [])
          status, data = run_json("check", "app/views/orders/a,b.html.erb", "--boot")

          assert_equal [1, "ERR_INVALID_ARGUMENT"], [status, data["code"]]
          assert_equal "--boot cannot name a path that holds a comma or a bracket; check it without --boot",
                       data["error"]
          refute_path_exists File.join(app, "rails-was-asked")
        end
      end

      # What the app's task printed is read as findings or not at all: a
      # run that printed nothing and ended well found nothing.
      def test_check_boot_reads_what_the_task_printed_as_findings_or_refuses
        in_app("app/views/orders/index.html.erb" => GOOD) do |app|
          rails_answering(app, "echo")
          nothing, passed = run_json("check", "--boot")
          refused = ["echo '{}'", "echo '[1, 2]'", "echo not json", %(echo '"text"')].map do |shell|
            rails_answering(app, shell)
            run_json("check", "--boot").last
          end

          assert_equal [0, "PASS", []], [nothing, *passed.fetch("data").values_at("verdict", "findings")]
          refused.each do |answer|
            assert_equal "ERR_COMMAND_FAILED", answer["code"]
            assert_includes answer["error"], "the app's own check did not run (bin/rails poetry:check, exit 0)"
          end
        end
      end

      def test_check_boot_quotes_the_last_lines_the_task_said_when_it_failed
        in_app("app/views/orders/index.html.erb" => GOOD) do |app|
          rails_answering(app, "for n in 1 2 3 4 5 6 7; do echo line $n >&2; done; exit 3")
          _status, data = run_json("check", "--boot")

          assert_equal "the app's own check did not run (bin/rails poetry:check, exit 3): " \
                       "line 3\nline 4\nline 5\nline 6\nline 7", data["error"]
        end
      end

      # A booted run knows the app's components as loaded, so it adds no
      # note about the committed registry; a finding with no file has none.
      def test_a_booted_run_adds_no_note_and_a_finding_with_no_file_has_none
        found = [{ "rule" => "app", "severity" => "error", "message" => "status_pill is not what it was" }]
        in_app("app/views/orders/index.html.erb" => GOOD,
               "config/component_registry.yml" => registry_of("status_pill")) do |app|
          stub_rails(app, found)
          _status, answer = run_json("check", "--boot")

          refute answer.dig("data", "findings", 0).key?("file")
          assert_equal "FAIL - 1 error(s), 0 warning(s)\n- [error] : status_pill is not what it was",
                       answer.dig("data", "text")
        end
      end

      def test_the_note_is_added_when_any_error_names_any_of_the_apps_components
        page = %(#{BAD}<%= status_pill(tone: :shouting) %>\n)
        in_app("app/views/orders/index.html.erb" => page,
               "config/component_registry.yml" => registry_of("price_tag", "status_pill")) do
          out = run_line("check", "app/views/orders/index.html.erb")[1]

          assert_match(/\AFAIL - 2 error/, out)
          assert_includes out, "After changing one, run `bin/rails poetry:registry`, or check with --boot."
        end
      end

      def test_checks_refusals_say_what_was_wrong_in_words_and_what_check_takes
        help = [{ "run" => "bin/poetry help check", "reason" => "what check takes" }]
        in_app("app/views/orders/index.html.erb" => GOOD) do |app|
          { %w[check nope.erb nada.erb] => "no such file in the app: nope.erb, nada.erb",
            ["check", "--since", "no revision"] =>
              %(--since "no revision" is not a git revision (HEAD, main, origin/main, a1b2c3d)),
            ["check", "--source", "<p>x</p>", "--since", "HEAD", "--changed"] =>
              "--source is markup that is in no file, so it takes no since, changed",
            %w[check --boot] => "--boot runs the app's own bin/rails, and #{app} has none" }.each do |line, message|
            _status, data = run_json(*line)

            assert_equal [message, help], data.values_at("error", "suggestions"), line.join(" ")
          end
          _status, outside = run_json("check", File.expand_path(__FILE__),
                                      File.expand_path("../../test_helper.rb", __dir__))

          assert_match(/cli_test\.rb, \S*test_helper\.rb is outside the app\z/, outside["error"])
        end
      end

      def test_a_path_that_holds_a_nul_byte_is_a_file_that_is_not_there_with_and_without_boot
        in_app("app/views/orders/index.html.erb" => GOOD) do
          [%W[check app/views/\u0000.erb], %W[check app/views/\u0000.erb --boot]].each do |line|
            status, data = run_json(*line)

            assert_equal [1, "no such file in the app: app/views/\u0000.erb", "ERR_INVALID_ARGUMENT"],
                         [status, *data.values_at("error", "code")], line.inspect
          end
        end
      end

      def test_check_as_json_names_itself_and_carries_every_field
        in_app("app/views/orders/index.html.erb" => GOOD) do
          _status, file = run_json("check", "app/views/orders/index.html.erb")
          _status, markup = run_json("check", "--source", "<p>x</p>")

          assert_equal %w[check check], [file["type"], markup["type"]]
          assert_equal %w[verdict errors warnings known files since booted findings notes text tool commands],
                       file.fetch("data").keys
          assert_equal ["check", [], {}], file.fetch("data").values_at("tool", "notes", "commands")
          assert_equal "check", markup.dig("data", "tool")
        end
      end

      def test_check_boot_names_several_paths_to_the_task_with_commas
        paths = %w[app/views/orders/index.html.erb app/views/orders/show.html.erb]
        in_app(paths.to_h { |path| [path, GOOD] }) do |app|
          stub_rails(app, [])
          run_line("check", *paths, "--boot")

          assert_equal "poetry:check[#{paths.join(",")}] json=1 since= changed= design=",
                       File.read(File.join(app, "rails-was-asked")).strip
        end
      end

      # The note is for an error that names one of the app's components: a
      # warning that names one, or an error that names none, adds nothing.
      def test_a_warning_that_names_one_of_the_apps_components_adds_no_note
        in_app("app/views/orders/index.html.erb" => BAD + RAW,
               "config/component_registry.yml" => registry_of("theme")) do
          out = run_line("check", "app/views/orders/index.html.erb")[1]

          assert_match(/\AFAIL - 1 error\(s\), 1 warning\(s\)/, out)
          assert_includes out, "add one to the theme", "the warning names the app's theme component"
          refute_includes out, "poetry:registry"
        end
      end

      # --- the rest ---

      def test_a_kind_list_does_not_have_is_refused_with_the_kinds_it_has
        status, data = run_json("list", "widgets")

        assert_equal 1, status
        assert_equal "ERR_INVALID_ARGUMENT", data["code"]
        assert_includes data["error"], "components, blocks, recipes"
      end

      # The command line does not repeat the schema: the server checks the
      # call as it checks an MCP client's, and its words are the refusal.
      def test_a_value_off_the_tools_schema_is_refused_by_the_server_itself
        status, data = run_json("icons", "delete", "--limit", "0")

        assert_equal 1, status
        assert_equal "ERR_INVALID_ARGUMENT", data["code"]
        assert_includes data["error"], "/limit"
        assert_equal "bin/poetry help icons", data.dig("suggestions", 0, "run")
      end

      def test_feedback_sends_nothing
        _status, out, = run_line("feedback", "Badge", "has", "no", "warning", "variant")

        assert_includes out, "Nothing was sent."
        assert_includes out, "issues/new?template=feedback.yml"
      end

      # Feedback is more than something missing: each kind is one the tool takes.
      def test_feedback_takes_a_kind_past_what_the_library_lacks
        status, data = run_json("feedback", "The", "check", "passed", "a", "page", "that", "raises", "--kind", "check")
        refused, error = run_json("feedback", "Something", "--kind", "praise")
        kind = ROOT.commands.fetch("feedback").options.find { |option| option.name == "kind" }

        assert_equal 0, status
        assert_includes data.dig("data", "text"), "**Kind:** check"
        assert_equal [1, "ERR_INVALID_ARGUMENT"], [refused, error["code"]]
        assert_equal %w[component variant option block docs bug check tool idea other], kind.choices
        assert_includes kind.description, "check: a finding is wrong, or one is missing"
      end

      # The word the command went by while it reported only what was missing.
      def test_gap_names_feedback
        status, data = run_json("gap", "Badge", "has", "no", "warning", "variant")

        assert_equal 1, status
        assert_equal "bin/poetry feedback Badge has no warning variant", data.dig("suggestions", 0, "run")
      end

      def test_the_server_command_cannot_answer_as_json_and_says_so
        status, data = run_json("mcp")

        assert_equal 1, status
        assert_equal "ERR_JSON_UNSUPPORTED", data["code"]
      end

      def test_the_words_other_tools_use_name_the_command_here
        { %w[describe button] => "bin/poetry show button", %w[lint app/views] => "bin/poetry check app/views",
          %w[compose a page] => "bin/poetry start a page", %w[find modal] => "bin/poetry search modal",
          %w[blocks] => "bin/poetry list blocks" }.each do |line, meant|
          status, data = run_json(*line)

          assert_equal 1, status
          assert_equal meant, data.dig("suggestions", 0, "run")
        end
      end

      def test_every_example_in_help_runs_as_printed
        in_app("app/views/orders/index.html.erb" => %(<%= poetry_button { "Pay" } %>\n),
               "app/views/orders/show.html.erb" => %(<%= poetry_button { "Pay" } %>\n)) do |app|
          commit_all(app)
          stub_rails(app, [])
          commands.except("screenshot").each do |name, command|
            refute_empty command.examples, "#{name} has no example"
            command.examples.each do |example|
              words = example.split
              status, _out, err = run_line(*words.drop(1))

              assert_equal "bin/poetry", words.first, example
              assert_equal 0, status, "#{example}: #{err}"
            end
          end
        end
      end

      # A caller that holds the input open and says nothing must not be waited on.
      def test_no_reading_command_reads_standard_input
        held = Object.new
        def held.method_missing(name, *) = raise("a command read standard input (#{name})")
        def held.respond_to_missing?(*) = true
        original = $stdin
        $stdin = held
        [%w[list], %w[show button], %w[icons delete], %w[guide deciding], %w[start a page], %w[build a page],
         %w[check --source x], %w[feedback something missing], %w[show buton], %w[search modal],
         %w[show badge stat]].each { |line| run_line(*line) }
      ensure
        $stdin = original
      end

      # Help and the manifest come from the roster: the server is not built for them.
      def test_help_lists_the_commands_without_loading_the_server
        script = <<~RUBY
          require "bundler/setup"
          require "poetry/core/cli"
          require "stringio"
          out = StringIO.new
          Poetry::Core::CLI.run(%w[help], out: out, err: StringIO.new)
          Poetry::Core::CLI.run(%w[show --help], out: out, err: StringIO.new)
          Poetry::Core::CLI.run(%w[manifest --json], out: StringIO.new, err: StringIO.new)
          heavy = $LOADED_FEATURES.grep(/mcp\\/server|active_support|view_component|poetry\\/core\\.rb|poetry\\/agent\\.rb/)
          puts heavy.size
          puts out.string
        RUBY
        out, err, status = Open3.capture3({ "BUNDLE_GEMFILE" => Poetry::Agent.root.join("Gemfile").to_s },
                                          "ruby", "-e", script, chdir: Poetry::Agent.root.to_s)

        assert_predicate status, :success?, err
        assert_equal "0", out.lines.first.strip, "help loaded the server or the framework"
        %w[start build list show search icons guide check feedback screenshot mcp].each do |name|
          assert_match(/^  #{name}\s/, out)
        end
        assert_includes out, "The same answer through the MCP server: describe_component, describe_block"
      end

      # The reading commands load the gems standing alone: nothing of
      # Rails, ViewComponent, the option types or the class merger. Each
      # line is run in a process of its own kind and held against the
      # answer this process gives with the whole framework loaded. The
      # check's last tier needs Action View's compiler and loads that one
      # piece itself: left out, a template whose Ruby cannot compile passed.
      LINES = [%w[list], %w[list blocks], %w[list recipes], %w[show button --detail full], %w[show pricing],
               %w[icons external link --limit 3], %w[guide], %w[guide deciding], %w[guide poetry-design],
               %w[start a pricing page with three plans], %w[build an orders dashboard --step plan],
               %w[build an orders dashboard --step probe], %w[feedback Badge has no warning variant],
               %w[show buton], ["check", "--source", BAD], %w[check app/views/orders/index.html.erb],
               %w[check], %w[check --design], %w[show button], %w[show badge stat pricing], %w[show modal],
               %w[search modal confirm delete], %w[search buton], %w[search forms --kind guide],
               %w[search delete --limit 3]].freeze

      def test_the_reading_commands_answer_alone_as_they_do_with_the_framework_loaded
        script = <<~RUBY
          require "bundler/setup"
          require "poetry/core/cli"
          require "stringio"
          require "json"
          ENV["BUNDLE_GEMFILE"] = ARGV.shift
          answers = JSON.parse(ARGV.shift).map do |line|
            out = StringIO.new
            err = StringIO.new
            [Poetry::Core::CLI.run(line, out: out, err: err), out.string, err.string]
          end
          heavy = $LOADED_FEATURES.grep(%r{/(view_component|railties|actionpack|activemodel|tailwind_merge)-})
          puts JSON.generate("answers" => answers, "heavy" => heavy, "standalone" => Poetry::Core.standalone?)
        RUBY
        in_app("app/views/orders/index.html.erb" => "<% LIMIT = 3 %>\n#{BAD}#{RAW}",
               "app/views/orders/show.html.erb" => GOOD) do |app|
          out, err, status = Open3.capture3({ "BUNDLE_GEMFILE" => Poetry::Agent.root.join("Gemfile").to_s },
                                            "ruby", "-e", script, File.join(app, "Gemfile"), JSON.generate(LINES),
                                            chdir: Poetry::Agent.root.to_s)

          assert_predicate status, :success?, err
          alone = JSON.parse(out)

          assert alone.fetch("standalone")
          assert_empty alone.fetch("heavy"), "a reading command loaded part of the framework"
          LINES.zip(alone.fetch("answers")).each do |line, answer|
            assert_equal run_line(*line), answer, "bin/poetry #{line.join(" ")}"
          end
          assert_includes alone.fetch("answers")[LINES.index(%w[check app/views/orders/index.html.erb])][1],
                          "this Ruby cannot run inside a template"
        end
      end

      # A command answers once and exits, so what it loads is its cost. It
      # loads the server and nothing of the HTTP mount, the sign-in or the
      # agent protocols, composes no handshake text, and reads the recipes
      # only for the command that lists them - and the answer is the one the
      # whole of poetry/agent gives.
      def test_a_reading_command_loads_the_server_alone_and_answers_as_the_whole_gem_does
        script = <<~RUBY
          require "bundler/setup"
          require "poetry/core/cli"
          require "stringio"
          out = StringIO.new
          status = Poetry::Core::CLI.run(%w[show button], out: out, err: StringIO.new)
          server = Poetry::Agent::CLI.server
          extra = $LOADED_FEATURES.grep(%r{poetry/agent/(agui|a2ui|apps|webmcp|engine|mcp/http|mcp/auth)|poetry/agent\\.rb})
          puts [status, extra.size, server.instructions.inspect,
                server.instance_variable_get(:@recipes).respond_to?(:call)].join(" ")
          puts out.string
        RUBY
        out, err, status = Open3.capture3({ "BUNDLE_GEMFILE" => Poetry::Agent.root.join("Gemfile").to_s },
                                          "ruby", "-e", script, chdir: Poetry::Agent.root.to_s)

        assert_predicate status, :success?, err
        assert_equal "0 0 nil true", out.lines.first.strip,
                     "exit status, files loaded beyond the server, the handshake text, recipes still unread"
        assert_equal run_line("show", "button")[1], out.lines.drop(1).join
      end

      def test_the_executable_serves_mcp_for_the_app_its_launcher_belongs_to
        requests = [{ "jsonrpc" => "2.0", "id" => 1, "method" => "tools/list" }]
        stdout, stderr, status = Open3.capture3(
          { "BUNDLE_GEMFILE" => Poetry::Agent.root.join("Gemfile").to_s },
          "bundle", "exec", "ruby", Poetry::Core.root.join("exe/poetry").to_s, "mcp",
          stdin_data: "#{requests.map { |request| JSON.generate(request) }.join("\n")}\n", chdir: Dir.tmpdir
        )

        assert_predicate status, :success?, stderr
        assert_equal MCP::TOOLS.size, JSON.parse(stdout.lines.first).dig("result", "tools").size
      end

      private

      # Runs the block with the command line working in a throwaway app
      # that holds the given files: the app is where the bundle's Gemfile is.
      def in_app(files)
        original = ENV.fetch("BUNDLE_GEMFILE", nil)
        Dir.mktmpdir do |dir|
          File.write(File.join(dir, "Gemfile"), "")
          files.each do |path, content|
            FileUtils.mkdir_p(File.dirname(File.join(dir, path)))
            File.write(File.join(dir, path), content)
          end
          ENV["BUNDLE_GEMFILE"] = File.join(dir, "Gemfile")
          CLI.instance_variable_set(:@server, nil)
          yield dir
        end
      ensure
        ENV["BUNDLE_GEMFILE"] = original
        CLI.instance_variable_set(:@server, nil)
      end

      # Runs the block with the commands asking this server in place of the bundle's.
      def with_server(server)
        original = CLI.method(:server)
        CLI.define_singleton_method(:server) { server }
        yield
      ensure
        CLI.define_singleton_method(:server, original)
      end

      # A server that answers every tool call with the text the block gives
      # for it, and the list of what it was asked.
      def answering(error: false)
        asked = []
        server = Object.new
        server.define_singleton_method(:handle) do |request|
          asked << request.fetch("params")
          answer = yield(request.fetch("params"))
          { "result" => { "isError" => error, "content" => [{ "type" => "text", "text" => answer }] } }
        end
        [server, asked]
      end

      # The bundle's own server, with the list of what it was asked.
      def recording
        real = CLI.server
        asked = []
        server = Object.new
        server.define_singleton_method(:handle) do |request|
          asked << request.fetch("params")
          real.handle(request)
        end
        [server, asked]
      end

      # A committed registry of the app's own components, one for each
      # helper, each with one tone.
      def registry_of(*helpers)
        tone = { "name" => "tone", "type" => "symbol", "variants" => %w[calm loud], "default" => "calm" }
        components = helpers.to_h do |helper|
          ["demo/#{helper}", { "helper" => helper, "styles" => [tone], "slots" => [], "options" => [] }]
        end
        YAML.dump("components" => components)
      end

      # Makes the app a repository with everything in it committed.
      def commit_all(app)
        env = { "GIT_AUTHOR_NAME" => "t", "GIT_AUTHOR_EMAIL" => "t@example.com",
                "GIT_COMMITTER_NAME" => "t", "GIT_COMMITTER_EMAIL" => "t@example.com" }
        [%w[init -q], %w[add -A], %w[commit -q -m first]].each do |words|
          _out, err, status = Open3.capture3(env, "git", *words, chdir: app)
          raise "git #{words.first}: #{err}" unless status.success?
        end
      end

      # A bin/rails that answers the check task with these findings (nil: it
      # fails), and records the task and the switches it was run with.
      def stub_rails(app, findings)
        rails_answering(app, findings ? "echo '#{JSON.generate(findings)}'" : "echo boom >&2; exit 1")
      end

      # A bin/rails that records the task and the switches it was run with,
      # then runs this line of shell as its answer.
      def rails_answering(app, shell)
        FileUtils.mkdir_p(File.join(app, "bin"))
        File.write(File.join(app, "bin/rails"), <<~SH)
          #!/bin/sh
          echo "$1 json=$POETRY_CHECK_JSON since=$POETRY_CHECK_SINCE changed=$POETRY_CHECK_CHANGED design=$POETRY_CHECK_DESIGN" > rails-was-asked
          #{shell}
        SH
        File.chmod(0o755, File.join(app, "bin/rails"))
      end
    end
  end
end
