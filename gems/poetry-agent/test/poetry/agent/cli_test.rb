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
        FileUtils.mkdir_p(File.join(app, "bin"))
        answer = findings ? "echo '#{JSON.generate(findings)}'" : "echo boom >&2; exit 1"
        File.write(File.join(app, "bin/rails"), <<~SH)
          #!/bin/sh
          echo "$1 json=$POETRY_CHECK_JSON since=$POETRY_CHECK_SINCE changed=$POETRY_CHECK_CHANGED design=$POETRY_CHECK_DESIGN" > rails-was-asked
          #{answer}
        SH
        File.chmod(0o755, File.join(app, "bin/rails"))
      end
    end
  end
end
