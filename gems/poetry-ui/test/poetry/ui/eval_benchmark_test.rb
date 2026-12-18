# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "open3"
require_relative "../../../eval/runner"
require_relative "../../../eval/judge"
require_relative "../../../eval/benchmark"

module Poetry
  module Ui
    # The generated-arm benchmark's pure surfaces: the hermeticity
    # invariant, the one-prompt rule, the aggregate math behind the
    # pre-registered predictions, and the runner's swappable-corpus seam.
    # The claude CLI seam (claude_generate) is exercised by the run itself,
    # receipts-first, not here.
    class EvalBenchmarkTest < Minitest::Test
      ARMS = %w[poetry raw_tailwind].freeze

      # --- hermeticity ----------------------------------------------------

      def test_assert_hermetic_passes_a_clean_tree_and_prompt
        Dir.mktmpdir("bench-hermetic") do |dir|
          File.write(File.join(dir, "AGENTS.md"), "Rails + Tailwind. Hand-authored UI.")

          assert_nil Poetry::Eval::Benchmark.assert_hermetic!(Pathname(dir), prompt: "build a card")
        end
      end

      def test_assert_hermetic_raises_on_file_body_leak
        Dir.mktmpdir("bench-hermetic") do |dir|
          File.write(File.join(dir, "AGENTS.md"), "Uses the Poetry component library.")

          error = assert_raises(Poetry::Eval::Benchmark::HermeticityError) do
            Poetry::Eval::Benchmark.assert_hermetic!(Pathname(dir))
          end

          assert_match(/file body AGENTS.md/, error.message)
        end
      end

      def test_assert_hermetic_raises_on_file_name_and_prompt_leaks
        Dir.mktmpdir("bench-hermetic") do |dir|
          File.write(File.join(dir, "poetry-notes.txt"), "clean body")

          assert_raises(Poetry::Eval::Benchmark::HermeticityError) do
            Poetry::Eval::Benchmark.assert_hermetic!(Pathname(dir))
          end
        end
        Dir.mktmpdir("bench-hermetic") do |dir|
          assert_raises(Poetry::Eval::Benchmark::HermeticityError) do
            Poetry::Eval::Benchmark.assert_hermetic!(Pathname(dir), prompt: "use the poetry_card helper")
          end
        end
      end

      # --- the guided treatment (the toolbelt asymmetry) -------------------

      def with_env(vars)
        prior = vars.to_h { |key, _| [key, ENV.fetch(key, nil)] }
        vars.each { |key, value| ENV[key] = value }
        yield
      ensure
        prior.each { |key, value| ENV[key] = value }
      end

      def test_build_page_belt_and_guided_routing_are_orthogonal
        # Neither flag: the standing belt, no build_page (the standing spec).
        with_env("POETRY_BENCH_BUILD_PAGE" => nil, "POETRY_BENCH_GUIDED" => nil) do
          refute_includes Poetry::Eval::Benchmark.toolbelt("poetry"), "build_page"
        end
        # Availability WITHOUT routing = the guided-eval control: build_page
        # is allowed in the belt (no denied attempts) but not routed.
        with_env("POETRY_BENCH_BUILD_PAGE" => "1", "POETRY_BENCH_GUIDED" => nil) do
          assert_predicate Poetry::Eval::Benchmark, :build_page_available?
          refute_predicate Poetry::Eval::Benchmark, :guided?
          assert_includes Poetry::Eval::Benchmark.toolbelt("poetry"), "mcp__poetry__build_page"
          assert_includes Poetry::Eval::Benchmark.toolbelt("poetry"), "mcp__poetry__compose", "ADDS, never replaces"
        end
        # Routing implies availability (the treatment).
        with_env("POETRY_BENCH_BUILD_PAGE" => nil, "POETRY_BENCH_GUIDED" => "1") do
          assert_includes Poetry::Eval::Benchmark.toolbelt("poetry"), "mcp__poetry__build_page"
        end
      end

      def test_the_installed_treatment_is_off_unless_asked_and_adds_the_icon_lookup
        with_env("POETRY_BENCH_INSTALLED" => nil, "POETRY_BENCH_BUILD_PAGE" => nil, "POETRY_BENCH_GUIDED" => nil) do
          assert_equal Poetry::Eval::Benchmark::TOOLBELTS.fetch("poetry"), Poetry::Eval::Benchmark.toolbelt("poetry")
        end
        with_env("POETRY_BENCH_INSTALLED" => "1", "POETRY_BENCH_BUILD_PAGE" => nil, "POETRY_BENCH_GUIDED" => "1") do
          belt = Poetry::Eval::Benchmark.toolbelt("poetry")

          assert_includes belt, "mcp__poetry__find_icon"
          assert_includes belt, "mcp__poetry__build_page", "the knobs add up"
          assert_equal Poetry::Eval::Benchmark::TOOLBELTS.fetch("raw_tailwind"),
                       Poetry::Eval::Benchmark.toolbelt("raw_tailwind"), "the other arm's belt never moves"
        end
      end

      def test_the_hosts_server_runs_out_of_a_bundle_that_ships_its_executable
        Dir.mktmpdir("bench-mcp") do |dir|
          bench = Poetry::Eval::Benchmark.new(results_root: File.join(dir, "results"),
                                              hosts_root: File.join(dir, "hosts"))
          bench.build_hosts!
          server = JSON.parse(bench.host_root("poetry").join(".mcp.json").read).dig("mcpServers", "poetry")
          gemfile = Pathname(server.dig("env", "BUNDLE_GEMFILE"))

          assert_equal %w[exec poetry-agent], server["args"].first(2)
          assert_path_exists gemfile
          assert_path_exists gemfile.dirname.join("exe/poetry-agent"), "the bundle's own gem ships the executable"
          assert_equal "#{gemfile}.lock", server.dig("env", "BUNDLE_LOCKFILE"), "never this gem's inherited lockfile"
          refute_path_exists bench.host_root("raw_tailwind").join(".mcp.json")
        end
      end

      def test_a_brand_is_stated_in_both_hosts_and_becomes_the_primary_the_pages_are_captured_with
        Dir.mktmpdir("bench-brand") do |dir|
          bench = Poetry::Eval::Benchmark.new(results_root: File.join(dir, "results"),
                                              hosts_root: File.join(dir, "hosts"))
          with_env("POETRY_BENCH_BRAND" => nil) { bench.build_hosts! }
          notes = %w[poetry raw_tailwind].to_h { |arm| [arm, bench.host_root(arm).join("AGENTS.md")] }

          notes.each_value { |file| refute_includes file.read, "brand color" }

          with_env("POETRY_BENCH_BRAND" => "indigo") { bench.build_hosts! }

          notes.each_value do |file|
            assert_includes file.read, "brand color is indigo (Tailwind's indigo-600, #4f46e5)"
          end
          assert_includes notes["poetry"].read, "The theme's `primary` token is that color"
          assert_includes notes["raw_tailwind"].read, "use it as the accent"
        end
        css = Poetry::Eval::Benchmark.brand_css("indigo")

        assert_includes css, ":root { --primary: oklch(0.511 0.262 276.966); --primary-foreground: oklch(0.985 0 0); }"
        assert_includes css, ".dark { --primary: "
        with_env("POETRY_BENCH_BRAND" => nil) { assert_nil Poetry::Eval::Benchmark.brand }
        with_env("POETRY_BENCH_BRAND" => "teal") { assert_raises(ArgumentError) { Poetry::Eval::Benchmark.brand } }
      end

      # --- the check-wording run (eval/wording.md) ---

      SHELL = { "POETRY_BENCH_SHELL" => "1", "POETRY_BENCH_INSTALLED" => nil, "POETRY_BENCH_GUIDED" => nil,
                "POETRY_BENCH_BUILD_PAGE" => nil }.freeze

      def shell_host(wording)
        require "rails/generators"
        Dir.mktmpdir("bench-shell") do |dir|
          bench = Poetry::Eval::Benchmark.new(results_root: File.join(dir, "results"),
                                              hosts_root: File.join(dir, "hosts"))
          with_env(SHELL.merge("POETRY_BENCH_CHECK_WORDING" => wording)) do
            bench.build_hosts!
            yield bench.host_root("poetry")
          end
        end
      end

      def test_the_shell_belt_is_a_shell_and_no_mcp_server
        with_env(SHELL) do
          belt = Poetry::Eval::Benchmark.toolbelt("poetry")

          assert_equal "Read,Glob,Grep,Write,Edit,MultiEdit,Skill,Bash(bin/poetry:*),Bash(./bin/poetry:*)," \
                       "Bash(bin/rails:*),Bash(./bin/rails:*)", belt
          refute_includes belt, "mcp__"
          assert_equal "Read,Glob,Grep,Write,Skill", Poetry::Eval::Benchmark.toolbelt("raw_tailwind")
        end
        with_env(SHELL.merge("POETRY_BENCH_SHELL" => nil)) do
          assert_includes Poetry::Eval::Benchmark.toolbelt("poetry"), "mcp__poetry__check"
        end
      end

      def test_the_shell_host_has_the_two_commands_and_nothing_of_the_server
        shell_host("poetry") do |host|
          notes = host.join("AGENTS.md").read

          refute_path_exists host.join(".mcp.json")
          refute_path_exists host.join("bin/check")
          refute_path_exists host.join("bin/poetry-check-hook")
          %w[bin/poetry bin/rails].each do |command|
            assert_predicate host.join(command), :executable?
            assert_predicate Open3.capture3("ruby", "-c", host.join(command).to_s).last, :success?
          end
          assert_includes notes, "No MCP server is configured."
          refute_includes notes, "bin/check"
          assert_includes notes, "Check comes LAST: `bin/poetry check <the files you wrote>`"
        end
      end

      # With the installed treatment the shell host carries the hook, and
      # the hook's bin/poetry is still the command line itself.
      def test_the_shell_host_can_carry_the_installed_hook
        require "rails/generators"
        require "generators/poetry/editor/editor_generator"
        Dir.mktmpdir("bench-shell-hook") do |dir|
          bench = Poetry::Eval::Benchmark.new(results_root: File.join(dir, "results"),
                                              hosts_root: File.join(dir, "hosts"))
          with_env(SHELL.merge("POETRY_BENCH_INSTALLED" => "1")) do
            bench.build_hosts!
            host = bench.host_root("poetry")

            assert_predicate host.join("bin/poetry-check-hook"), :executable?
            assert_path_exists host.join(".claude/settings.json")
            assert_includes host.join("bin/poetry").read, "Poetry::Core::CLI.run(ARGV)"
            assert_predicate host.join("bin/rails"), :executable?
            refute_path_exists host.join(".mcp.json")
          end
        end
      end

      # The fixture's bin/poetry is the command line itself, reading the host.
      def test_the_shell_hosts_launcher_checks_a_page_of_the_host
        shell_host("poetry") do |host|
          host.join("app/views/eval/pricing.html.erb").write(%(<%= poetry_button(variant: :nope) { "Pay" } %>\n))
          out, err, status = Bundler.with_unbundled_env do
            Open3.capture3("bin/poetry", "check", "app/views/eval/pricing.html.erb", chdir: host.to_s)
          end

          assert_equal 1, status.exitstatus, err
          assert_includes out, "app/views/eval/pricing.html.erb:1: variant: \"nope\" is not a poetry_button variant",
                          err
        end
      end

      def test_the_earlier_wording_is_put_back_in_the_three_texts
        shell_host("rails") do |host|
          texts = [host.join("AGENTS.md"), host.join(".claude/skills/poetry/SKILL.md"), host.join("llms.txt"),
                   host.join("llms-full.txt")].map(&:read)

          texts.each { |one| refute_includes one, "bin/poetry check <the files you wrote>" }
          assert_includes texts[0], "- Check comes LAST: `bin/rails poetry:check` as the FINAL action, after"
          assert_includes texts[0], "`POETRY_CHECK_JSON=1` for JSON"
          assert_includes texts[1], "- Check comes LAST: run `bin/rails poetry:check` (or the poetry MCP"
          assert_includes texts[2],
                          "run `bin/rails poetry:check` as the final action after the last edit - it validates"
          assert_includes texts[3],
                          "run `bin/rails poetry:check` as the final action after the last edit - it validates"
        end
        shell_host("poetry") do |host|
          [host.join("AGENTS.md"), host.join(".claude/skills/poetry/SKILL.md"), host.join("llms.txt")].each do |file|
            assert_includes file.read, "bin/poetry check <the files you wrote>"
          end
        end
      end

      # --- the layout run (eval/layout.md) ---

      def test_the_skills_layout_is_the_one_written_today_unless_the_run_names_the_earlier_one
        with_env("POETRY_BENCH_SKILL_LAYOUT" => nil) { assert_equal "files", Poetry::Eval::Benchmark.skill_layout }
        with_env("POETRY_BENCH_SKILL_LAYOUT" => "families") do
          assert_equal "families", Poetry::Eval::Benchmark.skill_layout
        end
        with_env("POETRY_BENCH_SKILL_LAYOUT" => "folders") do
          error = assert_raises(ArgumentError) { Poetry::Eval::Benchmark.skill_layout }

          assert_equal "unknown POETRY_BENCH_SKILL_LAYOUT \"folders\" (files | families)", error.message
        end
      end

      # One host, built under each layout in turn: the earlier layout is a
      # file a family and nothing in a folder, the layout written today is
      # every file the gem writes, and neither build leaves the other's files.
      def test_the_host_holds_the_usage_skill_in_the_layout_the_run_names_and_none_of_the_others_files
        require "rails/generators"
        Dir.mktmpdir("bench-layout") do |dir|
          bench = Poetry::Eval::Benchmark.new(results_root: File.join(dir, "results"),
                                              hosts_root: File.join(dir, "hosts"))
          skill = bench.host_root("poetry").join(".claude/skills/poetry")
          held = -> { Dir.glob("**/*.md", base: skill.to_s).sort }

          with_env(SHELL.merge("POETRY_BENCH_SKILL_LAYOUT" => "files")) { bench.build_hosts! }

          assert_equal Poetry::Ui.skill_files.keys.sort, held.call
          assert_equal Poetry::Ui.skill_files.fetch("references/forms.md"), skill.join("references/forms.md").read
          with_env(SHELL.merge("POETRY_BENCH_SKILL_LAYOUT" => "families")) { bench.build_hosts! }

          assert_equal Poetry::Eval::Layout.families(Poetry::Ui.skill_files).keys.sort, held.call
          assert_empty held.call.grep(%r{\Areferences/[^/]+/})
          assert_includes skill.join("references/forms.md").read, "## button (`poetry_button`)"
          assert_includes skill.join("SKILL.md").read, "Load the reference for the family you are composing in"
          assert_predicate bench.host_root("poetry").join(".claude/skills/poetry-design/SKILL.md"), :file?
          with_env(SHELL.merge("POETRY_BENCH_SKILL_LAYOUT" => nil)) { bench.build_hosts! }

          assert_equal Poetry::Ui.skill_files.keys.sort, held.call
          assert_includes skill.join("SKILL.md").read, "Every component has a file of its own"
        end
      end

      def test_a_wording_that_is_neither_stops_the_run_and_so_does_a_shipped_text_that_moved_on
        with_env("POETRY_BENCH_CHECK_WORDING" => "python") do
          assert_raises(ArgumentError) { Poetry::Eval::Benchmark.check_wording }
        end
        with_env("POETRY_BENCH_CHECK_WORDING" => "rails") do
          error = assert_raises(Poetry::Eval::Benchmark::Error) do
            Poetry::Eval::Benchmark.reword("a section that says something else", "AGENTS.md")
          end
          assert_includes error.message, "bring Benchmark::WORDINGS up to date"
        end
        with_env("POETRY_BENCH_CHECK_WORDING" => nil) do
          assert_equal "anything", Poetry::Eval::Benchmark.reword("anything", "AGENTS.md")
        end
      end

      def test_the_trace_is_the_calls_in_order_with_the_command_or_the_file
        call = lambda do |name, input|
          JSON.generate("type" => "assistant",
                        "message" => { "content" => [{ "type" => "tool_use", "name" => name, "input" => input }] })
        end
        stream = [call.call("Read", { "file_path" => "AGENTS.md" }),
                  call.call("Bash", { "command" => "bin/poetry start a pricing page" }),
                  "not json", "[1, 2]", JSON.generate("type" => "system", "message" => "a line of plain text"),
                  JSON.generate("type" => "user", "message" => { "content" => "a turn of plain text" }),
                  JSON.generate("type" => "result", "total_cost_usd" => 0.5),
                  call.call("Write", { "file_path" => "app/views/eval/pricing.html.erb", "content" => "x" }),
                  call.call("Bash", { "command" => "bin/poetry check app/views/eval/pricing.html.erb" }),
                  call.call("Skill", {})].join("\n")

        assert_equal ["Read: AGENTS.md", "Bash: bin/poetry start a pricing page",
                      "Write: app/views/eval/pricing.html.erb",
                      "Bash: bin/poetry check app/views/eval/pricing.html.erb", "Skill"],
                     Poetry::Eval::Benchmark.generation_trace(stream)
        refusal = "#{"word " * 12}Claude requested permissions to write to /hosts/units/pricing/a/app/views/eval/x.erb"
        held = [call.call("Read", { "file_path" => "/hosts/units/pricing/a/AGENTS.md" }),
                call.call("Bash", { "command" => "ls /hosts/units/pricing/a" }),
                JSON.generate("type" => "assistant", "message" => { "content" => [
                                { "type" => "tool_use", "id" => "w", "name" => "Edit",
                                  "input" => { "file_path" => "/hosts/units/pricing/a/app/views/eval/x.erb" } }
                              ] }),
                JSON.generate("type" => "user", "message" => { "content" => [
                                { "type" => "tool_result", "tool_use_id" => "w", "is_error" => true,
                                  "content" => refusal }
                              ] })].join("\n")
        read = Poetry::Eval::Benchmark.generation_trace(held, host: "/hosts/units/pricing/a")

        saved = "#{Dir.home}/.claude/projects/-hosts-units-pricing-a/1b2c/tool-results/x.txt"
        outside = Poetry::Eval::Benchmark.generation_trace(call.call("Read", { "file_path" => saved }),
                                                           host: "/hosts/units/pricing/a")

        assert_equal ["Read: ~/.claude/projects/-/1b2c/tool-results/x.txt"], outside, "nor a path of the machine"
        assert_equal ["Read: AGENTS.md", "Bash: ls ."], read.first(2), "a file is named from the unit's host"
        assert_operator read.last, :start_with?, "Edit: app/views/eval/x.erb [error: word word"
        refute_includes read.join, "/hosts/units", "also where what came back is cut short"
      end

      # A call that came back as an error says so: the belt's refusal is
      # not a check, and a failing verdict is one.
      def test_a_traced_call_says_how_it_ended
        require_relative "../../../eval/wording"
        used = lambda do |id, command|
          JSON.generate("type" => "assistant", "message" => { "content" => [
                          { "type" => "tool_use", "id" => id, "name" => "Bash", "input" => { "command" => command } }
                        ] })
        end
        came_back = lambda do |id, text, error|
          JSON.generate("type" => "user", "message" => { "content" => [
                          { "type" => "tool_result", "tool_use_id" => id, "is_error" => error,
                            "content" => [{ "type" => "text", "text" => text }] }
                        ] })
        end
        stream = [used.call("a", "bin/rails poetry:check"),
                  came_back.call("a", "Claude requested permissions to use Bash, but you haven't granted it yet.",
                                 true),
                  used.call("b", "bin/poetry check app/views/eval/a.html.erb"),
                  came_back.call("b", "Exit code 1\nFAIL - 1 error(s), 0 warning(s)", true),
                  used.call("c", "bin/poetry check app/views/eval/a.html.erb"),
                  came_back.call("c", "PASS - 0 error(s), 0 warning(s)", false)].join("\n")
        refused, failed, passed = Poetry::Eval::Benchmark.generation_trace(stream)

        assert_equal "Bash: bin/rails poetry:check [error: Claude requested permissions to use Bash, " \
                     "but you haven't granted it yet.]", refused
        assert_equal "Bash: bin/poetry check app/views/eval/a.html.erb " \
                     "[error: Exit code 1 FAIL - 1 error(s), 0 warning(s)]", failed
        assert_equal "Bash: bin/poetry check app/views/eval/a.html.erb", passed
        assert_equal([nil, "poetry", "poetry"], [refused, failed, passed].map do |line|
          Poetry::Eval::Wording.check(line)
        end)
      end

      def test_a_run_is_read_for_who_checked_last_and_what_was_left
        require_relative "../../../eval/wording"
        wording = Poetry::Eval::Wording
        last = { "trace" => ["Read: AGENTS.md", "Write: a.html.erb", "Bash: bin/poetry check a.html.erb"],
                 "num_turns" => 9, "cost_usd" => 0.5, "duration_s" => 60.0, "artifact" => true }
        early = last.merge("trace" => ["Bash: bin/rails \"poetry:check[a.html.erb]\"", "Write: a.html.erb"],
                           "duration_s" => 90.0)
        never = last.merge("trace" => ["Write: a.html.erb", "Bash: bin/poetry start a page"], "duration_s" => 80.0)
        failed = { "error" => "max turns", "artifact" => false }

        assert_equal [true, true, ["poetry"]], wording.unit(last).values_at("checked", "checked_last", "commands")
        assert_equal [true, false, ["rails"]], wording.unit(early).values_at("checked", "checked_last", "commands")
        assert_equal [false, false, []], wording.unit(never).values_at("checked", "checked_last", "commands")
        refused = "Write: a.html.erb [error: Claude requested permissions to write]"
        rewrite = last.merge("trace" => last["trace"] + [refused])

        assert wording.unit(rewrite)["checked_last"], "a write the belt refused changed nothing after the check"
        result = wording.result("rails" => [wording.unit(early, errors: 2), wording.unit(never, errors: 0),
                                            wording.unit(failed)],
                                "poetry" => [wording.unit(last, errors: 0), wording.unit(last, errors: 1)])
        rails, poetry = result.fetch("wordings").values_at("rails", "poetry")

        assert_equal [3, 1, 1, 0, 1, 85.0], rails.values_at("units", "errored", "checked", "checked_last",
                                                            "pages_with_errors", "median_duration_s")
        assert_equal [2, 2, 2, 1, 60.0, { "poetry" => 2 }],
                     poetry.values_at("units", "checked", "checked_last", "pages_with_errors", "median_duration_s",
                                      "by_command")
        assert_equal({ "p1_checks_last_no_less_often" => true, "p2_no_more_pages_with_errors" => true,
                       "p3_a_unit_takes_less_time" => true }, result.fetch("predictions"))
        assert_nil wording.result({}).dig("predictions", "p3_a_unit_takes_less_time")
      end

      def test_the_installed_host_carries_the_hook_an_install_writes_and_the_standing_host_does_not
        require "rails/generators"
        require "generators/poetry/editor/editor_generator"
        Dir.mktmpdir("bench-installed") do |dir|
          bench = Poetry::Eval::Benchmark.new(results_root: File.join(dir, "results"),
                                              hosts_root: File.join(dir, "hosts"))
          with_env("POETRY_BENCH_INSTALLED" => nil) { bench.build_hosts! }
          host = bench.host_root("poetry")

          refute_path_exists host.join("bin/poetry-check-hook")
          refute_path_exists host.join(".claude/settings.json")

          with_env("POETRY_BENCH_INSTALLED" => "1") { bench.build_hosts! }

          assert_equal Poetry::Ui.root.join("lib/generators/poetry/editor/templates/poetry-check-hook").read,
                       host.join("bin/poetry-check-hook").read
          assert_predicate host.join("bin/poetry-check-hook"), :executable?
          assert_equal({ "hooks" => Poetry::EditorGenerator::CLAUDE_HOOKS.transform_values { |entry| [entry] } },
                       JSON.parse(host.join(".claude/settings.json").read))
          assert_predicate host.join("bin/poetry"), :executable?
          assert_includes host.join("bin/poetry").read, %(File.join(host, "app/**/*.html.erb")),
                          "the fixture answers the hook's call at a stop as well as after an edit"
          assert_predicate Open3.capture3("ruby", "-c", host.join("bin/poetry").to_s).last, :success?
          refute_path_exists bench.host_root("raw_tailwind").join(".claude/settings.json")

          with_env("POETRY_BENCH_INSTALLED" => nil) { bench.build_hosts! }

          Poetry::Eval::Benchmark::INSTALL_FILES.each do |relative|
            refute_path_exists host.join(relative), "a run without the treatment starts without #{relative}"
          end
        end
      end

      def test_the_raw_belt_is_never_touched_and_the_manifest_records_the_treatment
        with_env("POETRY_BENCH_BUILD_PAGE" => "1", "POETRY_BENCH_GUIDED" => "1") do
          resolved = Poetry::Eval::Benchmark.resolved_toolbelts

          assert_includes resolved["poetry"], "build_page"
          assert_equal Poetry::Eval::Benchmark::TOOLBELTS.fetch("raw_tailwind"), resolved["raw_tailwind"]
        end
      end

      def test_parse_generation_stream_extracts_the_tool_trace_and_envelope
        stream = [
          { "type" => "system", "subtype" => "init" },
          { "type" => "assistant", "message" => { "content" => [
            { "type" => "text", "text" => "planning the page" },
            { "type" => "tool_use", "name" => "mcp__poetry__build_page" }
          ] } },
          { "type" => "assistant", "message" => { "content" => [
            { "type" => "tool_use", "name" => "mcp__poetry__compose" }
          ] } },
          { "type" => "result", "subtype" => "success", "total_cost_usd" => 0.5,
            "num_turns" => 7, "is_error" => false }
        ].map { |obj| JSON.generate(obj) }.join("\n")

        envelope, tools = Poetry::Eval::Benchmark.parse_generation_stream(stream)

        assert_equal 7, envelope["num_turns"]
        assert_equal %w[mcp__poetry__build_page mcp__poetry__compose], tools
        # A stream with no result object (a crash) yields a nil envelope, and
        # a garbage line is skipped, never raised.
        nil_env, = Poetry::Eval::Benchmark.parse_generation_stream("not json\n")

        assert_nil nil_env
      end

      # --- the one-prompt rule ---------------------------------------------

      def test_generation_prompt_has_no_arm_parameter_and_never_names_the_house
        prompt = Poetry::Eval::Benchmark.generation_prompt(task: "card", brief: "A plan card")

        refute_match(/poetry/i, prompt)
        assert_includes prompt, "app/views/eval/card.html.erb"
        assert_includes prompt, "The brief: A plan card"
        assert_includes prompt, "reply with exactly: DONE"
        # Truthful toolbelt disclosure (denied Bash flailing burned turns
        # in the wild); "any checking tools AGENTS.md documents" stays
        # arm-neutral - only host A's AGENTS.md documents any (bin/check +
        # the MCP server).
        assert_includes prompt, "Your tools are Read, Glob, Grep, and Write, " \
                                "plus any checking tools AGENTS.md documents."
        # No arm keyword exists, so no arm conditional can creep in.
        assert_equal %i[task brief],
                     Poetry::Eval::Benchmark.method(:generation_prompt).parameters.map(&:last)
      end

      # --- gate buckets ----------------------------------------------------

      def test_gate_buckets_categorize_the_prediction_surface
        assert_equal "slop", Poetry::Eval::Benchmark.gate_bucket(:design_slop)
        assert_equal "slop", Poetry::Eval::Benchmark.gate_bucket(:no_raw_colors)
        assert_equal "a11y", Poetry::Eval::Benchmark.gate_bucket(:labelled_overlay)
        assert_equal "a11y", Poetry::Eval::Benchmark.gate_bucket(:focus_visible_treatment)
        assert_equal "content", Poetry::Eval::Benchmark.gate_bucket(:content_complete)
        assert_equal "structure", Poetry::Eval::Benchmark.gate_bucket(:real_table)
      end

      # --- aggregate math ----------------------------------------------------

      def synthetic_inputs
        gates = lambda do |poetry_passes, raw_passes|
          { "poetry" => { "cross_arm" => { "labelled_overlay" => poetry_passes, "design_slop" => poetry_passes,
                                           "real_table" => true } },
            "raw_tailwind" => { "cross_arm" => { "labelled_overlay" => raw_passes, "design_slop" => raw_passes,
                                                 "real_table" => true } } }
        end
        scorecard = { "tasks" => {
          "alpha" => { "arms" => gates.call(true, false) },
          "beta" => { "arms" => gates.call(true, true) },
          "gamma" => { "arms" => gates.call(true, false) },
          "delta" => { "arms" => { "poetry" => { "cross_arm" => { "real_table" => true } } } } # incomplete
        } }
        tally = ->(p, r) { { "poetry" => p, "raw_tailwind" => r } }
        verdicts = { "tasks" => {
          "alpha" => { "brief" => "a", "verdict" => "poetry", "swap_consistency" => 1.0,
                       "axis_tallies" => Poetry::Eval::Judge::AXES.to_h { |axis| [axis, tally.call(6, 0)] } },
          "beta" => { "brief" => "b", "verdict" => "raw_tailwind", "swap_consistency" => 0.833,
                      "axis_tallies" => { "hierarchy" => tally.call(2, 4), "composition" => tally.call(1, 5),
                                          "clarity" => tally.call(3, 3), "brief_fit" => tally.call(4, 2) } },
          "gamma" => { "brief" => "c", "verdict" => "inconclusive", "swap_consistency" => 0.5,
                       "axis_tallies" => Poetry::Eval::Judge::AXES.to_h { |axis| [axis, tally.call(4, 2)] } },
          "delta" => { "brief" => "d", "verdict" => "poetry", "swap_consistency" => 1.0,
                       "axis_tallies" => {} }
        } }
        manifest = { "units" => {
          "alpha" => { "poetry" => { "cost_usd" => 0.5 }, "raw_tailwind" => { "cost_usd" => 0.4 } }
        } }
        [scorecard, verdicts, manifest]
      end

      def test_aggregate_counts_wins_axes_deltas_and_incomplete
        scorecard, verdicts, manifest = synthetic_inputs
        payload = Poetry::Eval::Benchmark.aggregate(
          scorecard: scorecard, verdicts: verdicts, manifest: manifest, meta: { "note" => "test" }
        )

        assert_equal "results-v1", payload["schema"]
        assert_equal %w[delta], payload["incomplete"] # judged but not fully scored
        assert_equal 3, payload["tasks"].size
        assert_equal({ "poetry" => 1, "raw_tailwind" => 1, "inconclusive" => 1 },
                     payload["summary"]["overall"])

        win = payload["summary"]["win_rate"]

        assert_equal [1, 3], win["poetry_headline"].values_at("n", "of")
        assert_equal [1, 2], win["poetry_decided"].values_at("n", "of")

        axes = payload["summary"]["axes"]

        assert_equal 2, axes["hierarchy"]["poetry"]        # alpha + gamma
        assert_equal 1, axes["hierarchy"]["raw_tailwind"]  # beta
        assert_equal 1, axes["clarity"]["tied"]            # beta's 3-3

        # labelled_overlay and design_slop both go poetry 3/3 vs raw 1/3 ->
        # delta 0.667; the alphabetical tiebreak ranks design_slop first.
        top, second = payload["summary"]["gate_deltas_ranked"].first(2)

        assert_equal %w[design_slop labelled_overlay], [top["gate"], second["gate"]]
        assert_in_delta 0.667, top["delta"], 0.001
        assert_equal %w[slop a11y], [top["bucket"], second["bucket"]]
        assert_equal 3, top["runs"]
      end

      def test_aggregate_checks_the_preregistered_predictions
        scorecard, verdicts, manifest = synthetic_inputs
        predictions = Poetry::Eval::Benchmark.aggregate(
          scorecard: scorecard, verdicts: verdicts, manifest: manifest
        )["predictions"]

        refute predictions["p1_overall"]["held"] # 1/3 headline < 70%
        assert_equal %w[a11y slop],
                     predictions["p2_widest_gaps"]["observed_bucket_deltas"].keys.first(2).sort
        assert predictions["p2_widest_gaps"]["held"]
        assert_equal %w[beta], predictions["p3_blocks_signal"]["tasks_where_raw_won_composition"]
        assert predictions["p3_blocks_signal"]["triggered"]
      end

      def test_axis_winners_handles_ties_and_missing_tallies
        winners = Poetry::Eval::Benchmark.axis_winners(
          { "hierarchy" => { "poetry" => 3, "raw_tailwind" => 3 },
            "composition" => { "poetry" => 5, "raw_tailwind" => 1 } }
        )

        assert_equal "tied", winners["hierarchy"]
        assert_equal "poetry", winners["composition"]
        assert_empty Poetry::Eval::Benchmark.axis_winners(nil)
      end

      # --- the routing run (eval/routing.md) ---

      def test_what_a_unit_read_is_counted_by_where_it_came_from
        use = lambda do |id, name, input|
          JSON.generate("type" => "assistant", "message" => { "content" => [
                          { "type" => "tool_use", "id" => id, "name" => name, "input" => input }
                        ] })
        end
        got = lambda do |id, content|
          JSON.generate("type" => "user", "message" => { "content" => [
                          { "type" => "tool_result", "tool_use_id" => id, "content" => content }
                        ] })
        end
        stream = [use.call("a", "Read", { "file_path" => "/h/.claude/skills/poetry/references/forms.md" }),
                  got.call("a", "f" * 300),
                  use.call("b", "Read", { "file_path" => "/h/.claude/skills/poetry-design/references/audit.md" }),
                  got.call("b", [{ "type" => "text", "text" => "d" * 40 }]),
                  use.call("c", "Bash", { "command" => "./bin/poetry show badge stat" }), got.call("c", "s" * 70),
                  use.call("d", "Bash", { "command" => "ls bin/poetry" }), got.call("d", "l" * 5),
                  use.call("e", "Read", { "file_path" => "/h/AGENTS.md" }), got.call("e", "g" * 11),
                  "not json", JSON.generate("type" => "system", "message" => "plain text")].join("\n")

        assert_equal({ "family" => 300, "skills" => 40, "command_line" => 70, "all" => 426 },
                     Poetry::Eval::Benchmark.generation_reading(stream))
      end

      def test_the_routing_report_reads_a_unit_and_pools_a_route
        require_relative "../../../eval/routing"
        entry = { "cost_usd" => 0.5, "num_turns" => 12, "duration_s" => 80.0, "artifact" => true,
                  "reading" => { "family" => 1000, "command_line" => 200, "all" => 1500 },
                  "trace" => ["Read: .claude/skills/poetry/references/data.md",
                              "Read: .claude/skills/poetry/references/data.md",
                              "Bash: bin/poetry show badge stat", "Bash: ./bin/poetry search modal",
                              "Bash: bin/poetry show zzz [error: This command requires approval]",
                              "Write: app/views/eval/x.html.erb", "Bash: bin/poetry check app/views/eval/x.html.erb"] }
        unit = Poetry::Eval::Routing.unit(entry, findings: { "errors" => 1, "warnings" => 2, "design" => 0 })

        assert_equal ["data"], unit["family_files"]
        assert_equal({ "show" => 1, "search" => 1, "start" => 0, "check" => 1 }, unit["commands"])
        assert_equal [1000, 200], unit.values_at("read_family", "read_command_line")
        assert_equal [1, 2], unit.values_at("errors_left", "warnings_left")

        failed = Poetry::Eval::Routing.unit({ "error" => "boom" })
        pooled = Poetry::Eval::Routing.pool([unit, unit.merge("cost_usd" => 0.7), failed])

        assert_equal [3, 1, 1.2, 0.6], pooled.values_at("units", "errored", "cost_usd", "mean_cost_usd")
        assert_equal [2, 2, 4, 1000], pooled.values_at("opened_a_family_file", "pages_with_errors", "warnings_left",
                                                       "mean_read_family")
        assert_equal({ "show" => 2, "search" => 2, "start" => 0, "check" => 2 }, pooled["ran"])
      end

      def test_the_routing_predictions_are_the_protocols_four
        require_relative "../../../eval/routing"
        one = lambda do |cost, family, errors, warnings|
          { "cost_usd" => cost, "turns" => 10, "duration_s" => 60.0, "read_family" => family, "read_command_line" => 0,
            "read_all" => family, "family_files" => [], "commands" => {}, "errors_left" => errors,
            "warnings_left" => warnings, "design_left" => 0, "artifact" => true }
        end
        held = Poetry::Eval::Routing.result("family" => [one.call(1.0, 100_000, 0, 1)],
                                            "show" => [one.call(0.8, 50_000, 0, 3)])
        failed = Poetry::Eval::Routing.result("family" => [one.call(1.0, 100_000, 0, 0)],
                                              "show" => Array.new(3) { one.call(0.81, 50_001, 1, 1) })

        assert_equal [true, true, true, true], held.fetch("predictions").values
        assert_equal [false, false, false, false], failed.fetch("predictions").values
        assert_equal %w[r1_a_unit_costs_a_fifth_less r2_half_the_family_files_read r3_no_more_pages_with_errors
                        r4_no_more_warnings_left], held.fetch("predictions").keys
        assert_nil Poetry::Eval::Routing.result({}).dig("predictions", "r1_a_unit_costs_a_fifth_less")
      end

      # --- the runner's swappable corpus ------------------------------------

      def test_runner_scores_an_alternate_arms_root_and_records_render_errors
        Dir.mktmpdir("bench-arms") do |dir|
          FileUtils.mkdir_p(File.join(dir, "card"))
          File.write(File.join(dir, "card/poetry.html.erb"), "<% raise 'boom' %>")
          File.write(File.join(dir, "card/raw_tailwind.html.erb"),
                     %(<div><h3>Team plan</h3><a href="/x">Learn more</a><span>beta</span></div>))

          card = Poetry::Eval::Runner.new(arms_root: dir).scorecard(fold_judged: false)

          refute card.key?("judged")
          arms = card.dig("tasks", "card", "arms")

          assert_match(/boom/, arms["poetry"]["render_error"])
          assert_predicate arms["poetry"]["cross_arm"].values, :none?
          assert arms["raw_tailwind"]["cross_arm"][:real_link] # symbol keys pre-JSON
          assert_empty card.dig("tasks", "dialog", "arms") # absent tasks stay empty, not errors
        end
      end
    end
  end
end
