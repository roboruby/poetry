# frozen_string_literal: true

require "test_helper"
require "poetry/agent/cli"
require "json"
require "open3"
require "stringio"
require "tmpdir"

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
                       "guidance" => %w[topic], "check" => %w[path paths], "report_gap" => %w[summary],
                       "screenshot" => %w[path] }.freeze
      # Options a command has that are no input of a tool.
      OWN_OPTIONS = { "show" => %w[block] }.freeze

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
          %w[gap Badge has no warning variant --kind variant --component badge] =>
            ["report_gap",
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
        status, data = run_json("show", "buton")
        text_status, out, err = run_line("show", "buton")

        assert_equal [1, 1], [status, text_status]
        assert_equal "ERR_INVALID_ARGUMENT", data["code"]
        assert_includes data["error"], %(no such component: "buton")
        assert_equal [{ "run" => "bin/poetry list", "reason" => "what the answer calls list_components" }],
                     data["suggestions"]
        assert_empty out
        assert_includes err, "bin/poetry list  (what the answer calls list_components)"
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

      def test_check_with_nothing_to_check_is_the_tools_own_refusal
        status, data = run_json("check")

        assert_equal 1, status
        assert_equal "ERR_MISSING_ARGUMENT", data["code"]
        assert_includes data["error"], "check: missing required argument"
        assert_equal "bin/poetry help check", data.dig("suggestions", 0, "run")
      end

      def test_check_reads_templates_of_the_app_it_is_working_in
        in_app("app/views/orders/index.html.erb" => %(<%= poetry_button(variant: :nope) { "Pay" } %>\n),
               "app/views/orders/show.html.erb" => %(<%= poetry_button { "Pay" } %>\n)) do
          bad, failed = run_json("check", "app/views/orders/index.html.erb", "app/views/orders/show.html.erb")
          good, = run_json("check", "app/views/orders/show.html.erb")
          gone, missing = run_json("check", "app/views/orders/none.html.erb")

          assert_equal [1, 0, 1], [bad, good, gone]
          assert_includes failed.dig("data", "text"), "app/views/orders/index.html.erb:1"
          assert_equal "ERR_INVALID_ARGUMENT", missing["code"]
          assert_includes missing["error"], "no such file in the app"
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

      def test_gap_sends_nothing
        _status, out, = run_line("gap", "Badge", "has", "no", "warning", "variant")

        assert_includes out, "Nothing was sent."
        assert_includes out, "issues/new?template=gap.yml"
      end

      def test_the_server_command_cannot_answer_as_json_and_says_so
        status, data = run_json("mcp")

        assert_equal 1, status
        assert_equal "ERR_JSON_UNSUPPORTED", data["code"]
      end

      def test_the_words_other_tools_use_name_the_command_here
        { %w[describe button] => "bin/poetry show button", %w[lint app/views] => "bin/poetry check app/views",
          %w[compose a page] => "bin/poetry start a page",
          %w[blocks] => "bin/poetry list blocks" }.each do |line, meant|
          status, data = run_json(*line)

          assert_equal 1, status
          assert_equal meant, data.dig("suggestions", 0, "run")
        end
      end

      def test_every_example_in_help_runs_as_printed
        in_app("app/views/orders/index.html.erb" => %(<%= poetry_button { "Pay" } %>\n),
               "app/views/orders/show.html.erb" => %(<%= poetry_button { "Pay" } %>\n)) do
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
         %w[check --source x], %w[gap something missing], %w[show buton]].each { |line| run_line(*line) }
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
        %w[start build list show icons guide check gap screenshot mcp].each { |name| assert_match(/^  #{name}\s/, out) }
        assert_includes out, "The same answer through the MCP server: describe_component, describe_block"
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
          yield
        end
      ensure
        ENV["BUNDLE_GEMFILE"] = original
        CLI.instance_variable_set(:@server, nil)
      end
    end
  end
end
