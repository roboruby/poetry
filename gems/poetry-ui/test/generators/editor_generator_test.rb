# frozen_string_literal: true

require "test_helper"
require "rails/generators"
require "timeout"
require "yaml"
require "open3"
require "fileutils"
require "generators/poetry/editor/editor_generator"

module Poetry
  # poetry:editor - wire the MCP server + registry-driven snippets into the
  # editors a Rails team uses. MCP writes are upserts; snippets are generated
  # from the committed registry so they can't drift from the shipped catalog.
  class EditorGeneratorTest < Rails::Generators::TestCase
    tests Poetry::EditorGenerator
    destination File.expand_path("../tmp/editor-dest", __dir__)
    setup :prepare_destination
    # The generator reads the shell for the agent that runs it; a test run
    # has to see the same nothing wherever it is run from.
    setup { Poetry::Generators::EditorChoice.environment = {} }
    teardown { Poetry::Generators::EditorChoice.environment = nil }

    def manifest
      YAML.safe_load_file(File.join(destination_root, "config/poetry_components.yml"))
    end

    def test_named_editors_are_the_only_ones_wired_and_are_remembered
      output = run_generator %w[--editor cursor]

      assert_file ".cursor/mcp.json"
      assert_file ".cursor/hooks.json"
      assert_file "bin/poetry-check-hook"
      assert_no_file ".mcp.json"
      assert_no_file ".claude/settings.json"
      assert_no_file ".vscode/mcp.json"
      assert_no_file ".vscode/poetry.code-snippets"
      assert_no_file ".codex/config.toml"
      assert_no_file ".codex/hooks.json"
      assert_no_file ".gemini/settings.json"
      assert_no_file ".agents/skills/poetry/SKILL.md"
      assert_no_file "opencode.json"
      assert_file ".herb.yml"
      assert_includes output, "cursor (--editor)"
      refute_includes output, "GEMINI.md"
      assert_equal %w[cursor], manifest["editors"]
    end

    def test_a_later_run_wires_what_was_remembered_and_nothing_else
      run_generator %w[--editor vscode]
      output = run_generator

      assert_includes output, "vscode (remembered in config/poetry_components.yml)"
      assert_file ".vscode/mcp.json"
      assert_no_file ".mcp.json"
      assert_no_file "bin/poetry-check-hook"
    end

    def test_the_agent_running_the_generator_and_an_editors_own_files_are_found
      Poetry::Generators::EditorChoice.environment = { "CLAUDECODE" => "1" }
      FileUtils.mkdir_p(File.join(destination_root, ".vscode"))
      FileUtils.mkdir_p(File.join(destination_root, ".claude/skills/poetry"))
      output = run_generator

      assert_includes output, "claude, vscode (found: claude by CLAUDECODE, vscode by .vscode)"
      assert_file ".mcp.json"
      assert_file ".claude/settings.json"
      assert_file ".vscode/mcp.json"
      assert_no_file ".cursor/mcp.json"
      assert_equal %w[claude vscode], manifest["editors"]
    end

    def test_poetrys_own_skills_folder_is_not_a_sign_of_claude_code
      FileUtils.mkdir_p(File.join(destination_root, ".claude/skills/poetry"))
      FileUtils.mkdir_p(File.join(destination_root, ".cursor"))
      output = run_generator

      assert_includes output, "cursor (found: cursor by .cursor)"
      assert_no_file ".mcp.json"
    end

    def test_none_is_remembered_when_it_is_said_and_not_when_it_is_only_the_fallback
      run_generator %w[--editor none]

      assert_equal [], YAML.safe_load_file(File.join(destination_root, "config/poetry_components.yml"))["editors"]
      assert_includes run_generator, "none (remembered in config/poetry_components.yml)"

      prepare_destination
      output = run_generator

      assert_includes output, "nothing said which, so all of them"
      refute_path_exists File.join(destination_root, "config/poetry_components.yml"),
                         "nothing was chosen, nothing is kept"
    end

    def test_none_wires_no_editor_and_an_unknown_name_is_refused_with_the_names
      output = run_generator %w[--editor none]

      assert_includes output, "none (--editor)"
      assert_no_file ".mcp.json"
      assert_no_file ".cursor/mcp.json"
      assert_no_file ".vscode/mcp.json"
      assert_no_file "bin/poetry-check-hook"
      assert_equal [], manifest["editors"]
      assert_includes capture(:stderr) {
        run_generator %w[--editor emacs]
      }.to_s + run_generator(%w[--editor emacs]).to_s,
                      "no editor called emacs - choose from claude, cursor, vscode, codex, gemini, opencode, " \
                      "all or none"
    end

    def test_the_choice_joins_a_manifest_that_already_holds_components
      FileUtils.mkdir_p(File.join(destination_root, "config"))
      File.write(File.join(destination_root, "config/poetry_components.yml"),
                 "components:\n  button:\n    version: 1\n")
      run_generator %w[--editor claude,cursor]

      assert_equal({ "components" => { "button" => { "version" => 1 } }, "editors" => %w[claude cursor] }, manifest)
    end

    def test_names_are_read_in_any_case_and_with_spaces_after_the_commas
      output = run_generator ["--editor", "Claude, Cursor"]

      assert_includes output, "claude, cursor (--editor)"
    end

    def test_all_wires_every_editor_and_is_remembered_as_their_names
      output = run_generator %w[--editor all]

      assert_includes output, "claude, cursor, vscode, codex, gemini, opencode (--editor)"
      assert_equal Poetry::Generators::EditorChoice::EDITORS, manifest["editors"]
    end

    def test_vscode_is_found_by_the_terminal_it_runs
      Poetry::Generators::EditorChoice.environment = { "TERM_PROGRAM" => "vscode" }
      output = run_generator

      assert_includes output, "vscode (found: vscode by TERM_PROGRAM)"
    end

    # Where no test names an environment, the generator reads its own shell.
    def test_the_shell_is_read_where_no_test_names_another
      Poetry::Generators::EditorChoice.environment = nil
      held = ENV.fetch("GEMINI_CLI", nil)
      ENV["GEMINI_CLI"] = "1"
      output = run_generator

      assert_includes output, "gemini by GEMINI_CLI"
    ensure
      ENV["GEMINI_CLI"] = held
    end

    def test_a_new_choice_is_written_over_the_last_without_asking
      run_generator %w[--editor cursor]
      output = Timeout.timeout(30) { run_generator %w[--editor codex] }

      assert_match(%r{force\s+config/poetry_components\.yml}, output)
      refute_match(/conflict/, output)
      assert_equal %w[codex], manifest["editors"]
    end

    # $stdin and $stdout as a terminal's, for the block.
    def as_if_at_a_terminal
      ios = [$stdin, $stdout]
      ios.each { |io| io.define_singleton_method(:tty?) { true } }
      yield
    ensure
      ios&.each { |io| io.singleton_class.send(:remove_method, :tty?) }
    end

    # $stdin and $stdout as a terminal's or not, each as named, for the block.
    def with_terminals(stdin:, stdout:)
      ios = { $stdin => stdin, $stdout => stdout }
      ios.each { |io, tty| io.define_singleton_method(:tty?) { tty } }
      yield
    ensure
      ios&.each_key { |io| io.singleton_class.send(:remove_method, :tty?) }
    end

    def read_json(relative)
      JSON.parse(File.read(File.join(destination_root, relative)))
    end

    def write_file(relative, content)
      path = File.join(destination_root, relative)
      FileUtils.mkdir_p(File.dirname(path))
      File.write(path, content)
    end

    # --- Codex and Gemini CLI ---

    CODEX_TABLE = "[mcp_servers.poetry]\ncommand = \"bundle\"\nargs = [\"exec\", \"poetry-agent\"]\n"

    def test_codex_and_gemini_are_found_by_their_shell_and_by_their_own_files
      Poetry::Generators::EditorChoice.environment = { "CODEX_THREAD_ID" => "t1" }
      write_file "GEMINI.md", "# Mine\n"
      output = run_generator

      assert_includes output, "codex, gemini (found: codex by CODEX_THREAD_ID, gemini by GEMINI.md)"
      assert_equal %w[codex gemini], manifest["editors"]
      assert_no_file ".mcp.json"
      assert_no_file ".cursor/mcp.json"
    end

    def test_codex_gets_its_server_its_hook_and_the_skills_where_it_reads_them
      output = run_generator %w[--editor codex]

      assert_includes output, "codex (--editor)"
      assert_equal CODEX_TABLE, File.read(File.join(destination_root, ".codex/config.toml"))
      entry = read_json(".codex/hooks.json").dig("hooks", "PostToolUse", 0)

      assert_equal "apply_patch", entry["matcher"]
      assert_equal "command", entry.dig("hooks", 0, "type")
      assert_equal 120, entry.dig("hooks", 0, "timeout")
      assert File.executable?(File.join(destination_root, "bin/poetry-check-hook"))
      %w[poetry poetry-design poetry-component].each { |skill| assert_file ".agents/skills/#{skill}/SKILL.md" }
      assert_includes output, "open /hooks in Codex"
      assert_no_file ".mcp.json"
      assert_no_file ".claude/settings.json"
      assert_no_file "GEMINI.md"
      assert_no_file ".gemini/settings.json"
      assert_no_file ".cursor/hooks.json"
      assert_no_file "opencode.json"
    end

    # Codex runs a hook from wherever its session started, so inside a
    # repository the command names the script from the repository root.
    def test_the_codex_hook_finds_its_script_from_the_repository_root
      run_generator %w[--editor codex]
      command = read_json(".codex/hooks.json").dig("hooks", "PostToolUse", 0, "hooks", 0, "command")
      prefix, status = Open3.capture2("git", "-C", destination_root, "rev-parse", "--show-prefix", err: File::NULL)

      stop = read_json(".codex/hooks.json").dig("hooks", "Stop", 0, "hooks", 0, "command")

      if status.success?
        script = %("$(git rev-parse --show-toplevel)/#{prefix.strip}bin/poetry-check-hook")

        assert_equal "#{script} codex", command
        assert_equal "#{script} codex stop", stop
        resolved, = Open3.capture2("sh", "-c", "printf %s #{script}", chdir: File.join(destination_root, "bin"))

        assert_equal File.realpath(File.join(destination_root, "bin/poetry-check-hook")), File.realpath(resolved)
      else
        assert_equal "bin/poetry-check-hook codex", command
        assert_equal "bin/poetry-check-hook codex stop", stop
      end
    end

    def test_a_codex_config_of_the_apps_own_keeps_its_content_and_gains_the_table_once
      mine = "model = \"gpt-5\"\n\n[mcp_servers.docs]\nurl = \"https://example.test/mcp\""
      write_file ".codex/config.toml", mine
      output = run_generator %w[--editor codex]

      assert_includes output, ".codex/config.toml (added the poetry server)"
      assert_equal "#{mine}\n\n#{CODEX_TABLE}", File.read(File.join(destination_root, ".codex/config.toml"))

      assert_match(%r{identical\s+\.codex/config\.toml}, run_generator(%w[--editor codex]))
      assert_equal "#{mine}\n\n#{CODEX_TABLE}", File.read(File.join(destination_root, ".codex/config.toml"))
      assert_equal 1, read_json(".codex/hooks.json").dig("hooks", "PostToolUse").size
    end

    # Inline tables and dotted keys are a TOML poetry does not write into.
    def test_a_codex_config_that_declares_servers_inline_is_reported_and_left_alone
      ["mcp_servers = { docs = { url = \"https://example.test/mcp\" } }\n",
       "mcp_servers.poetry.command = \"bin/poetry\"\n",
       "[mcp_servers]\npoetry = { command = \"bin/poetry\" }\n"].each do |inline|
        write_file ".codex/config.toml", inline
        output = run_generator %w[--editor codex]

        assert_includes output, "add [mcp_servers.poetry] by hand"
        assert_equal inline, File.read(File.join(destination_root, ".codex/config.toml"))
      end
    end

    def test_gemini_gets_its_server_the_skills_and_one_line_importing_agents_md
      write_file "AGENTS.md", "# Agents\n"
      output = run_generator %w[--editor gemini]

      assert_includes output, "gemini (--editor)"
      assert_equal "@./AGENTS.md\n", File.read(File.join(destination_root, "GEMINI.md"))
      assert_equal({ "command" => "bundle", "args" => %w[exec poetry-agent] },
                   read_json(".gemini/settings.json").dig("mcpServers", "poetry"))
      assert_file ".agents/skills/poetry/SKILL.md"
      assert_file "bin/poetry-check-hook"
      assert_no_file ".codex/config.toml"
      assert_no_file ".claude/settings.json"

      assert_match(/identical\s+GEMINI\.md/, run_generator(%w[--editor gemini]))
      assert_equal "@./AGENTS.md\n", File.read(File.join(destination_root, "GEMINI.md"))
    end

    def test_a_gemini_md_of_the_apps_own_keeps_its_words_and_gains_the_import
      write_file "AGENTS.md", "# Agents\n"
      write_file "GEMINI.md", "# House rules\n\nTabs, never spaces."
      output = run_generator %w[--editor gemini]

      assert_includes output, "GEMINI.md (imports AGENTS.md)"
      assert_equal "# House rules\n\nTabs, never spaces.\n\n@./AGENTS.md\n",
                   File.read(File.join(destination_root, "GEMINI.md"))
    end

    def test_gemini_is_given_no_import_when_there_is_nothing_to_import_or_it_reads_agents_md_already
      output = run_generator %w[--editor gemini]

      assert_includes output, "no AGENTS.md to import yet"
      assert_no_file "GEMINI.md"

      write_file "AGENTS.md", "# Agents\n"
      write_file ".gemini/settings.json", JSON.generate("context" => { "fileName" => %w[AGENTS.md GEMINI.md] })
      output = run_generator %w[--editor gemini]

      assert_includes output, ".gemini/settings.json already reads AGENTS.md"
      assert_no_file "GEMINI.md"
      assert_equal %w[AGENTS.md GEMINI.md], read_json(".gemini/settings.json").dig("context", "fileName")
      assert read_json(".gemini/settings.json").dig("mcpServers", "poetry"), "the settings file gained the server"
    end

    def test_creates_per_editor_mcp_configs_with_the_right_shapes
      run_generator

      poetry = { "command" => "bundle", "args" => %w[exec poetry-agent] }

      assert_equal poetry, read_json(".mcp.json").dig("mcpServers", "poetry")        # Claude Code
      assert_equal poetry, read_json(".cursor/mcp.json").dig("mcpServers", "poetry") # Cursor

      vscode = read_json(".vscode/mcp.json").dig("servers", "poetry")                # VS Code

      assert_equal "stdio", vscode["type"]
      assert_equal "bundle", vscode["command"]
    end

    # A hooks file whose hooks are no object, or whose events (the stop a
    # run takes out among them) are not lists of entries, is reported and
    # left as it is.
    def test_a_hooks_file_of_another_shape_is_reported_and_left_alone
      [[{ "hooks" => { "PostToolUse" => "not a list" } }, []],
       [{ "hooks" => [] }, []],
       [{ "hooks" => { "Stop" => "not a list" } }, %w[--no-stop-gate]]].each do |data, flags|
        settings = JSON.pretty_generate(data)
        write_file ".claude/settings.json", settings
        output = run_generator(["--editor", "claude", *flags])

        assert_match(/unexpected hooks shape/, output)
        assert_equal settings, File.read(File.join(destination_root, ".claude/settings.json"))
      end
    end

    # Where git cannot run at all, the Codex hook is the plain path.
    def test_the_codex_hook_is_the_plain_path_where_git_cannot_run
      path = ENV.fetch("PATH")
      ENV["PATH"] = File.join(destination_root, "no-tools")
      run_generator %w[--editor codex]

      assert_equal "bin/poetry-check-hook codex",
                   read_json(".codex/hooks.json").dig("hooks", "PostToolUse", 0, "hooks", 0, "command")
    ensure
      ENV["PATH"] = path
    end

    # Nothing named, remembered or found: a person at a terminal is asked
    # once, and the answer is wired and remembered.
    def test_a_person_at_a_terminal_is_asked_and_the_answer_is_remembered
      generator = Poetry::EditorGenerator.new([], {}, destination_root: destination_root)
      asked = []
      generator.define_singleton_method(:ask) do |question, **|
        asked << question
        "Cursor, claude"
      end

      output = capture(:stdout) { as_if_at_a_terminal { generator.invoke_all } }

      assert_equal 1, asked.size
      assert_includes output, "cursor, claude (your answer)"
      assert_equal %w[cursor claude], manifest["editors"]
    end

    # Only a person is asked: input and output both a terminal's, and a run
    # not told to be quiet.
    def test_nobody_is_asked_without_a_terminal_both_ways_or_in_a_quiet_run
      [[true, false, {}], [false, true, {}], [true, true, { quiet: true }]].each do |stdin, stdout, options|
        prepare_destination
        generator = Poetry::EditorGenerator.new([], options, destination_root: destination_root)
        asked = []
        generator.define_singleton_method(:ask) do |question, **|
          asked << question
          "cursor"
        end
        capture(:stdout) { with_terminals(stdin: stdin, stdout: stdout) { generator.invoke_all } }

        assert_empty asked, "asked with stdin #{stdin}, stdout #{stdout} and #{options}"
      end
    end

    def test_writes_a_herb_config_unless_the_app_has_one
      run_generator
      config = YAML.safe_load_file(File.join(destination_root, ".herb.yml"))

      assert_equal "actionview", config["framework"]
      assert_match(/\A\d+\.\d+\.\d+\z/, config["version"].to_s, "the linter version is pinned")
      assert_equal({ "enabled" => true }, config["linter"], "every rule is on: the pin alone decides the set")

      File.write(File.join(destination_root, ".herb.yml"), "version: 0.9.0\n")
      output = run_generator

      assert_equal "version: 0.9.0\n", File.read(File.join(destination_root, ".herb.yml")),
                   "an existing config is never clobbered"
      assert_match(/skip\s+\.herb\.yml exists/, output)
    end

    def test_lists_poetrys_controllers_for_stimulus_lsp_and_keeps_an_existing_ignore_list
      run_generator
      config = read_json(".stimulus-lsp/config.json")
      identifiers = config.dig("options", "ignoredControllerIdentifiers")

      assert_equal Poetry::Core::Stimulus::Manifest.catalog.keys.sort, identifiers
      assert_includes identifiers, "poetry--core--dialog"
      assert_equal [], config.dig("options", "ignoredAttributes")
      assert_match(/\A\d+\.\d+\.\d+\z/, config["version"])

      existing = { "version" => "1.0.0", "createdAt" => "2026-01-01T00:00:00.000Z",
                   "updatedAt" => "2026-01-01T00:00:00.000Z",
                   "options" => { "ignoredControllerIdentifiers" => ["legacy"],
                                  "ignoredAttributes" => ["data-turbo"] } }
      File.write(File.join(destination_root, ".stimulus-lsp/config.json"), JSON.pretty_generate(existing))
      output = run_generator
      merged = read_json(".stimulus-lsp/config.json")

      assert_includes merged.dig("options", "ignoredControllerIdentifiers"), "legacy"
      assert_includes merged.dig("options", "ignoredControllerIdentifiers"), "poetry--core--dialog"
      assert_equal ["data-turbo"], merged.dig("options", "ignoredAttributes")
      assert_equal "1.0.0", merged["version"], "the LSP owns the version field"
      assert_match(%r{update\s+\.stimulus-lsp/config\.json}, output)
      assert_match(%r{identical\s+\.stimulus-lsp/config\.json}, run_generator, "a complete list is left alone")
    end

    def test_generates_snippets_from_the_committed_registry
      run_generator
      snippets = read_json(".vscode/poetry.code-snippets")

      button = snippets.fetch("poetry button")

      assert_equal "poetry_button", button["prefix"]
      assert_includes button["body"].join, "variant: :${1|", "the primary enum becomes a choice tab-stop"
      assert_includes button["body"].join, "secondary", "only real variant values are offered"

      # a slotted component composes via a `do |c|` block; an atom is inline
      assert_kind_of Array, snippets.dig("poetry dialog", "body")
      assert_kind_of String, snippets.dig("poetry separator", "body")
      assert_includes snippets.dig("poetry separator", "body"), "orientation: :${1|horizontal,vertical|}"
    end

    def test_upserts_into_an_existing_config_preserving_other_servers
      File.write(File.join(destination_root, ".mcp.json"),
                 JSON.generate("mcpServers" => { "other" => { "command" => "x" } }))

      run_generator

      servers = read_json(".mcp.json").fetch("mcpServers")

      assert servers.key?("other"), "existing servers are preserved"
      assert servers.key?("poetry"), "the poetry server is added alongside"
    end

    def test_leaves_an_already_configured_poetry_server_untouched
      File.write(File.join(destination_root, ".mcp.json"),
                 JSON.generate("mcpServers" => { "poetry" => { "command" => "custom" } }))

      output = run_generator

      assert_equal "custom", read_json(".mcp.json").dig("mcpServers", "poetry", "command")
      assert_match(/identical/, output)
    end

    def test_reports_but_never_clobbers_a_jsonc_config_it_cannot_parse
      FileUtils.mkdir_p(File.join(destination_root, ".vscode"))
      jsonc = "{\n  // VS Code allows comments\n  \"servers\": {}\n}\n"
      File.write(File.join(destination_root, ".vscode/mcp.json"), jsonc)

      output = run_generator

      assert_equal jsonc, File.read(File.join(destination_root, ".vscode/mcp.json")), "left byte-for-byte intact"
      assert_match(/isn't plain JSON/, output)
    end

    def test_a_pretend_run_leaves_the_files_it_would_merge_into_as_they_are
      FileUtils.mkdir_p(File.join(destination_root, ".claude"))
      FileUtils.mkdir_p(File.join(destination_root, ".stimulus-lsp"))
      existing = {
        ".mcp.json" => { "mcpServers" => { "other" => { "command" => "other" } } },
        ".claude/settings.json" => { "hooks" => { "Stop" => [] } },
        ".stimulus-lsp/config.json" => { "options" => { "ignoredControllerIdentifiers" => ["legacy"] } }
      }.transform_values { |data| JSON.pretty_generate(data) }
      existing.each { |relative, text| File.write(File.join(destination_root, relative), text) }

      output = run_generator %w[--editor claude --pretend]

      assert_includes output, ".mcp.json (added the poetry server)", "the run still says what it would write"
      existing.each do |relative, text|
        assert_equal text, File.read(File.join(destination_root, relative)), "#{relative} was written by a pretend run"
      end
      assert_no_file "bin/poetry-check-hook"
      assert_no_file "config/poetry_components.yml"
    end

    # A tool that keeps its config for the whole user starts a server in a
    # folder of its own, so its block names the app's launcher by its full
    # path; each block is the shape that tool's documentation gives.
    def test_prints_paste_blocks_that_name_the_apps_launcher_by_its_full_path
      output = run_generator
      launcher = File.join(destination_root, "bin/poetry")

      assert_includes output, %(Claude Desktop   claude_desktop_config.json)
      assert_includes output, %({ "mcpServers": { "poetry": { "command": "#{launcher}", "args": ["mcp"] } } })
      assert_includes output,
                      %("context_servers": { "poetry": { "command": "#{launcher}", "args": ["mcp"], "env": {} } })
      refute_includes output, %("command": { "path")
      assert_includes output, ".devin/mcp_config.json"
      assert_match(/Windsurf/, output)
      assert_includes output, "command `#{launcher} mcp`"
    end

    def test_seeds_the_launcher_the_paste_blocks_name_and_never_rewrites_it
      run_generator %w[--editor none]

      assert_file "bin/poetry", /load Gem\.bin_path\("poetry-core", "poetry"\)/
      assert File.executable?(File.join(destination_root, "bin/poetry")), "the launcher runs as written"

      write_file "bin/poetry", "#!/usr/bin/env ruby\n# mine now\n"
      run_generator %w[--editor none]

      assert_file "bin/poetry", "#!/usr/bin/env ruby\n# mine now\n"
    end

    # --- OpenCode ---

    def test_opencode_gets_its_server_under_mcp_servers_as_a_local_command
      output = run_generator %w[--editor opencode]

      assert_includes output, "opencode (--editor)"
      assert_equal({ "$schema" => "https://opencode.ai/config.json",
                     "mcp" => { "servers" => { "poetry" => { "type" => "local",
                                                             "command" => %w[bundle exec poetry-agent] } } } },
                   read_json("opencode.json"))
      assert_no_file ".mcp.json"
      assert_match(/identical\s+opencode\.json/, run_generator(%w[--editor opencode]))
    end

    def test_an_opencode_config_of_the_apps_own_keeps_its_content_and_gains_the_server
      write_file "opencode.json",
                 JSON.generate("theme" => "system", "mcp" => { "servers" => { "docs" => { "type" => "remote" } } })
      run_generator %w[--editor opencode]
      config = read_json("opencode.json")

      assert_equal "system", config["theme"]
      assert_equal %w[docs poetry], config.dig("mcp", "servers").keys
    end

    def test_opencode_is_found_by_its_own_file_in_the_repository
      write_file "opencode.json", "{}"

      assert_includes run_generator, "opencode by opencode.json"
      assert_equal %w[bundle exec poetry-agent], read_json("opencode.json").dig("mcp", "servers", "poetry", "command")
    end

    def test_an_opencode_config_poetry_cannot_place_a_server_in_is_reported_and_left_alone
      earlier = JSON.generate("mcp" => { "docs" => { "type" => "local", "command" => ["docs-mcp"] } })
      write_file "opencode.json", earlier

      assert_match(/skip\s+opencode\.json lists its MCP servers directly under mcp/,
                   run_generator(%w[--editor opencode]))
      assert_equal earlier, File.read(File.join(destination_root, "opencode.json"))

      FileUtils.rm(File.join(destination_root, "opencode.json"))
      write_file "opencode.jsonc", "{ // a comment\n}\n"

      assert_match(/skip\s+opencode\.jsonc is JSONC/, run_generator(%w[--editor opencode]))
      assert_no_file "opencode.json"

      FileUtils.rm(File.join(destination_root, "opencode.jsonc"))
      write_file "opencode.json", "{ // a comment\n}\n"

      assert_match(/skip\s+opencode\.json isn't plain JSON/, run_generator(%w[--editor opencode]))
    end

    # --- the check hook, over the script an app already holds ---

    EARLIER_HOOKS = Dir.glob(File.expand_path("../fixtures/check_hooks/*.txt", __dir__)).freeze
    RELEASED_HOOK = File.expand_path("../fixtures/check_hooks/0.2.0.txt", __dir__)
    THIS_HOOK = File.binread(Poetry::Generators::CheckHook::TEMPLATE).freeze
    EDITED_HOOK = "#!/usr/bin/env ruby\n# ours: checks nothing on Fridays\n"

    def held_hook = File.binread(File.join(destination_root, "bin/poetry-check-hook"))

    def hold_hook(text)
      FileUtils.mkdir_p(File.join(destination_root, "bin"))
      File.binwrite(File.join(destination_root, "bin/poetry-check-hook"), text)
    end

    # The answers a run reads when it asks: none where it must not ask.
    # Thor asks through Readline where a Ruby has it, which reads the
    # terminal and never $stdin, so it asks plainly here.
    def answering(text)
      original = $stdin
      readline = Thor::LineEditor::Readline
      available = readline.method(:available?)
      readline.define_singleton_method(:available?) { false }
      $stdin = StringIO.new(text)
      yield
    ensure
      $stdin = original
      readline.define_singleton_method(:available?, available)
    end

    # The script of an earlier version, as that version wrote it, is
    # still Poetry's: every one of them is replaced with no question.
    def test_an_earlier_versions_script_is_replaced_without_a_question_and_the_run_says_so
      assert_equal 4, EARLIER_HOOKS.size
      EARLIER_HOOKS.each do |earlier|
        prepare_destination
        hold_hook(File.binread(earlier))
        output = answering("") { run_generator %w[--editor claude] }

        assert_match(%r{^ +force  bin/poetry-check-hook$}, output, earlier)
        refute_match(/conflict|Overwrite/, output, earlier)
        assert_equal THIS_HOOK, held_hook, earlier
        assert File.executable?(File.join(destination_root, "bin/poetry-check-hook"))
      end
    end

    def test_a_pretend_run_names_the_replacement_and_keeps_the_earlier_script
      hold_hook(File.binread(RELEASED_HOOK))
      output = answering("") { run_generator %w[--editor claude --pretend] }

      assert_match(%r{^ +force  bin/poetry-check-hook$}, output)
      refute_match(/conflict|Overwrite/, output)
      assert_equal File.binread(RELEASED_HOOK), held_hook
    end

    # A script that is no version's was edited in the app: it is the
    # app's, asked about like any file, and kept on a no.
    def test_a_script_the_app_edited_is_asked_about_and_kept_on_a_no
      hold_hook(EDITED_HOOK)
      output = answering("n\n") { run_generator %w[--editor claude] }

      assert_match(%r{^ +conflict  bin/poetry-check-hook$}, output)
      assert_match(%r{Overwrite .*bin/poetry-check-hook\?}, output)
      refute_match(%r{force  bin/poetry-check-hook}, output)
      assert_equal EDITED_HOOK, held_hook
    end

    def test_force_replaces_a_script_the_app_edited_and_skip_keeps_even_an_earlier_one
      hold_hook(EDITED_HOOK)
      forced = answering("") { run_generator %w[--editor claude --force] }

      assert_match(%r{^ +force  bin/poetry-check-hook$}, forced)
      assert_equal THIS_HOOK, held_hook

      hold_hook(File.binread(RELEASED_HOOK))
      skipped = answering("") { run_generator %w[--editor claude --skip] }

      assert_match(%r{^ +skip  bin/poetry-check-hook$}, skipped)
      refute_match(%r{force  bin/poetry-check-hook|Overwrite}, skipped)
      assert_equal File.binread(RELEASED_HOOK), held_hook
    end

    def test_this_versions_script_is_found_identical_and_no_script_is_created
      first = run_generator %w[--editor claude]
      second = answering("") { run_generator %w[--editor claude] }

      assert_match(%r{^ +create  bin/poetry-check-hook$}, first)
      assert_match(%r{^ +identical  bin/poetry-check-hook$}, second)
      assert_equal THIS_HOOK, held_hook
    end

    # --- the check hook ---

    def test_writes_the_check_hook_and_registers_it_for_claude_code_and_cursor
      run_generator
      script = File.join(destination_root, "bin/poetry-check-hook")

      assert File.executable?(script), "bin/poetry-check-hook is executable"
      assert_match(%r{\A#!/usr/bin/env ruby}, File.read(script))
      entry = read_json(".claude/settings.json").dig("hooks", "PostToolUse", 0)

      assert_equal "Edit|Write|MultiEdit", entry["matcher"]
      assert_equal "bin/poetry-check-hook claude", entry.dig("hooks", 0, "command")
      assert_equal "bin/poetry-check-hook claude stop",
                   read_json(".claude/settings.json").dig("hooks", "Stop", 0, "hooks", 0, "command")
      cursor = read_json(".cursor/hooks.json")

      assert_equal 1, cursor["version"]
      assert_equal "bin/poetry-check-hook cursor", cursor.dig("hooks", "postToolUse", 0, "command")
      assert_equal "Write", cursor.dig("hooks", "postToolUse", 0, "matcher")
      assert_equal "bin/poetry-check-hook cursor stop", cursor.dig("hooks", "stop", 0, "command")
    end

    # Gemini CLI: a group with a matcher on its two file-writing tools, a
    # named handler, the project's folder from its own variable and a
    # timeout in milliseconds; AfterAgent is its "about to finish".
    def test_registers_the_hook_for_gemini_cli_beside_its_server
      run_generator %w[--editor gemini]
      settings = read_json(".gemini/settings.json")
      edit = settings.dig("hooks", "AfterTool", 0)

      assert settings.dig("mcpServers", "poetry"), "the server written to the same file is kept"
      assert_equal "write_file|replace", edit["matcher"]
      assert_equal({ "name" => "poetry-check", "type" => "command",
                     "command" => %("$GEMINI_PROJECT_DIR"/bin/poetry-check-hook gemini), "timeout" => 120_000 },
                   edit.dig("hooks", 0))
      assert_equal %("$GEMINI_PROJECT_DIR"/bin/poetry-check-hook gemini stop),
                   settings.dig("hooks", "AfterAgent", 0, "hooks", 0, "command")
      assert File.executable?(File.join(destination_root, "bin/poetry-check-hook"))
    end

    def test_no_stop_gate_leaves_the_stop_out_and_takes_it_out_of_a_file_that_has_it
      run_generator %w[--editor claude cursor codex gemini]

      assert read_json(".claude/settings.json").dig("hooks", "Stop")
      output = run_generator %w[--editor claude cursor codex gemini --no-stop-gate]

      refute_includes output, "about to finish"
      assert_nil read_json(".claude/settings.json").dig("hooks", "Stop")
      assert_nil read_json(".cursor/hooks.json").dig("hooks", "stop")
      assert_nil read_json(".codex/hooks.json").dig("hooks", "Stop")
      assert_nil read_json(".gemini/settings.json").dig("hooks", "AfterAgent")
      assert_equal "bin/poetry-check-hook claude",
                   read_json(".claude/settings.json").dig("hooks", "PostToolUse", 0, "hooks", 0, "command")
    end

    # An install from before the hook took its editor's name: the entry is
    # replaced where it stood, a hook of the app's own in the same group
    # is kept, and a stop hook of the app's own stays beside poetry's.
    def test_an_earlier_install_is_replaced_where_it_stood_and_the_apps_own_hooks_are_kept
      FileUtils.mkdir_p(File.join(destination_root, ".claude"))
      existing = { "hooks" => {
        "PostToolUse" => [
          { "matcher" => "Edit|Write|MultiEdit",
            "hooks" => [{ "type" => "command", "command" => "bin/poetry-check-hook", "timeout" => 120 },
                        { "type" => "command", "command" => "bin/format" }] },
          { "matcher" => "Bash", "hooks" => [{ "type" => "command", "command" => "echo done" }] }
        ],
        "Stop" => [{ "hooks" => [{ "type" => "command", "command" => "say ok" }] }]
      } }
      File.write(File.join(destination_root, ".claude/settings.json"), JSON.pretty_generate(existing))
      run_generator %w[--editor claude]
      hooks = read_json(".claude/settings.json")["hooks"]
      commands = hooks["PostToolUse"].map { |group| group["hooks"].map { |handler| handler["command"] } }

      assert_equal [["bin/poetry-check-hook claude"], ["bin/format"], ["echo done"]], commands
      assert_equal(["say ok", "bin/poetry-check-hook claude stop"],
                   hooks["Stop"].flat_map { |group| group["hooks"].map { |handler| handler["command"] } })
      assert_match(%r{identical\s+\.claude/settings\.json}, run_generator(%w[--editor claude]))
    end

    def test_an_earlier_cursor_install_is_replaced_and_gains_the_stop
      FileUtils.mkdir_p(File.join(destination_root, ".cursor"))
      existing = { "version" => 1, "hooks" => { "postToolUse" => [
        { "command" => "bin/lint", "matcher" => "Write" },
        { "command" => "bin/poetry-check-hook", "matcher" => "Write", "timeout" => 120 }
      ] } }
      File.write(File.join(destination_root, ".cursor/hooks.json"), JSON.pretty_generate(existing))
      run_generator %w[--editor cursor]
      hooks = read_json(".cursor/hooks.json")["hooks"]

      assert_equal(["bin/lint", "bin/poetry-check-hook cursor"], hooks["postToolUse"].map { |hook| hook["command"] })
      assert_equal(["bin/poetry-check-hook cursor stop"], hooks["stop"].map { |hook| hook["command"] })
    end

    def test_hook_upsert_keeps_existing_hooks_and_settings_and_is_idempotent
      FileUtils.mkdir_p(File.join(destination_root, ".claude"))
      existing = { "permissions" => { "allow" => ["Bash(bin/rails test:*)"] },
                   "hooks" => { "PostToolUse" => [{ "matcher" => "Bash",
                                                    "hooks" => [{ "type" => "command", "command" => "echo done" }] }],
                                "Stop" => [{ "hooks" => [{ "type" => "command", "command" => "say ok" }] }] } }
      File.write(File.join(destination_root, ".claude/settings.json"), JSON.pretty_generate(existing))
      run_generator
      merged = read_json(".claude/settings.json")

      assert_equal ["Bash(bin/rails test:*)"], merged.dig("permissions", "allow")
      assert_equal(["Bash", "Edit|Write|MultiEdit"], merged.dig("hooks", "PostToolUse").map { |hook| hook["matcher"] })
      assert_equal "say ok", merged.dig("hooks", "Stop", 0, "hooks", 0, "command")
      assert_equal "bin/poetry-check-hook claude stop", merged.dig("hooks", "Stop", 1, "hooks", 0, "command")
      assert_match(%r{identical\s+\.claude/settings\.json}, run_generator)
      assert_equal 2, read_json(".claude/settings.json").dig("hooks", "PostToolUse").size
      assert_equal 2, read_json(".claude/settings.json").dig("hooks", "Stop").size
    end

    def test_hook_upsert_never_clobbers_a_jsonc_settings_file
      FileUtils.mkdir_p(File.join(destination_root, ".claude"))
      jsonc = "{\n  // my hooks\n  \"hooks\": {}\n}\n"
      File.write(File.join(destination_root, ".claude/settings.json"), jsonc)
      output = run_generator

      assert_match(%r{skip\s+\.claude/settings\.json}, output)
      assert_equal jsonc, File.read(File.join(destination_root, ".claude/settings.json"))
    end

    # --- what the run says ---

    # The check hook's report names each wired editor's file and events,
    # and says what only that editor asks of a person.
    def test_the_check_hook_report_names_where_it_was_registered_and_what_each_editor_asks
      output = run_generator %w[--editor cursor]

      assert_includes output, "poetry:editor - the check hook:"
      assert_includes output, "bin/poetry-check-hook runs poetry check on every app template an agent edits and " \
                              "feeds the findings back, the errors and the warnings that edit brought in: registered " \
                              "in .cursor/hooks.json (Cursor, postToolUse on Write and stop)."
      assert_includes output, "It runs again when the agent is about to finish"
      refute_includes output, "Claude Code reads hooks"
      refute_includes output, "open /hooks in Codex"

      output = run_generator %w[--editor claude codex --no-stop-gate]

      assert_includes output, "registered in .claude/settings.json (Claude Code, PostToolUse on Edit/Write) and " \
                              ".codex/hooks.json (Codex, PostToolUse on apply_patch)."
      assert_includes output, "Claude Code reads hooks at session start"
      assert_includes output, "open /hooks in Codex"
    end

    def test_a_run_that_wires_no_hook_says_nothing_of_one
      refute_includes run_generator(%w[--editor vscode opencode]), "check hook"
    end

    def test_names_where_the_paste_blocks_and_herb_come_from
      output = run_generator %w[--editor none]

      assert_includes output, "poetry:editor - tools that keep their MCP config for the whole user or in the IDE " \
                              "(paste-blocks):"
      assert_includes output, "poetry:editor - Herb (HTML+ERB linter + language server), configured by .herb.yml:"
      assert_includes output, %(install the "Herb LSP" extension (marcoroth.herb-lsp))
      assert_includes output, "Full setup + a per-editor matrix: /editors on the docs site."
    end

    # --- the snippets ---

    # The snippets are poetry's own file, written again from the registry
    # on every run: a person is never asked about it.
    def test_the_snippets_are_written_again_without_asking
      write_file ".vscode/poetry.code-snippets", "{}\n"
      output = Timeout.timeout(30) { run_generator %w[--editor vscode] }

      assert_match(%r{force\s+\.vscode/poetry\.code-snippets}, output)
      refute_match(/conflict/, output)
      assert_equal "poetry_button", read_json(".vscode/poetry.code-snippets").dig("poetry button", "prefix")
    end

    # Without a variant, the first enum a component declares is the
    # choice; the description names the component in words.
    def test_a_snippet_offers_the_first_declared_enum_and_names_the_component
      run_generator %w[--editor vscode]
      snippets = read_json(".vscode/poetry.code-snippets")

      assert_equal "<%= poetry_tooltip(align: :${1|start,center,end|}) do |c| %>",
                   snippets.dig("poetry tooltip", "body", 0)
      assert_equal "poetry Dropdown Menu component", snippets.dig("poetry dropdown menu", "description")
    end

    # --- OpenCode, Codex and Gemini CLI, in files of the app's own ---

    # Under mcp only an entry with a type is a server: anything else stays
    # beside the servers poetry joins.
    def test_an_opencode_mcp_that_holds_more_than_servers_gains_the_server_beside_it
      write_file "opencode.json", JSON.generate("mcp" => { "timeout" => 5000, "defaults" => { "enabled" => true } })
      output = run_generator %w[--editor opencode]

      assert_includes output, "opencode.json (added the poetry server)"
      assert_equal({ "timeout" => 5000, "defaults" => { "enabled" => true },
                     "servers" => { "poetry" => { "type" => "local", "command" => %w[bundle exec poetry-agent] } } },
                   read_json("opencode.json")["mcp"])
    end

    def test_a_codex_config_that_ends_its_last_line_gains_one_blank_line_and_the_table
      write_file ".codex/config.toml", "model = \"gpt-5\"\n"
      output = run_generator %w[--editor codex]

      assert_equal "model = \"gpt-5\"\n\n#{CODEX_TABLE}", File.read(File.join(destination_root, ".codex/config.toml"))
      refute_match(%r{append\s+\.codex/config\.toml}, output)
    end

    def test_a_gemini_md_that_ends_its_last_line_gains_one_blank_line_and_the_import
      write_file "AGENTS.md", "# Agents\n"
      write_file "GEMINI.md", "# House rules\n"
      output = run_generator %w[--editor gemini]

      assert_equal "# House rules\n\n@./AGENTS.md\n", File.read(File.join(destination_root, "GEMINI.md"))
      refute_match(/append\s+GEMINI\.md/, output)
    end

    # Settings that name another context file, or that poetry cannot read,
    # do not read AGENTS.md: GEMINI.md gains the import.
    def test_gemini_md_gains_the_import_where_the_settings_do_not_read_agents_md
      write_file "AGENTS.md", "# Agents\n"
      write_file ".gemini/settings.json", JSON.generate("context" => { "fileName" => "CONTEXT.md" })
      run_generator %w[--editor gemini]

      assert_equal "@./AGENTS.md\n", File.read(File.join(destination_root, "GEMINI.md"))

      FileUtils.rm(File.join(destination_root, "GEMINI.md"))
      jsonc = "{\n  // mine\n  \"theme\": \"dark\"\n}\n"
      write_file ".gemini/settings.json", jsonc
      output = run_generator %w[--editor gemini]

      assert_match(%r{skip\s+\.gemini/settings\.json isn't plain JSON}, output)
      assert_equal jsonc, File.read(File.join(destination_root, ".gemini/settings.json"))
      assert_equal "@./AGENTS.md\n", File.read(File.join(destination_root, "GEMINI.md"))
    end

    # A pretend run writes no settings file, so it has none to read.
    def test_a_pretend_run_for_gemini_says_what_it_would_write_and_writes_nothing
      write_file "AGENTS.md", "# Agents\n"
      output = run_generator %w[--editor gemini --pretend]

      assert_match(/create\s+GEMINI\.md/, output)
      assert_no_file "GEMINI.md"
      assert_no_file ".gemini/settings.json"
    end

    # Where the app is in no repository, the Codex hook is the plain path.
    def test_the_codex_hook_is_the_plain_path_outside_a_repository
      ceiling = ENV.fetch("GIT_CEILING_DIRECTORIES", nil)
      ENV["GIT_CEILING_DIRECTORIES"] = File.dirname(destination_root)
      run_generator %w[--editor codex]

      assert_equal "bin/poetry-check-hook codex",
                   read_json(".codex/hooks.json").dig("hooks", "PostToolUse", 0, "hooks", 0, "command")
    ensure
      ENV["GIT_CEILING_DIRECTORIES"] = ceiling
    end

    # --- the hook registrations ---

    def test_a_first_run_without_the_stop_gate_registers_no_stop_and_a_second_finds_nothing_to_do
      editors = %w[--editor claude cursor codex gemini --no-stop-gate]
      run_generator editors

      assert_equal %w[PostToolUse], read_json(".claude/settings.json")["hooks"].keys
      assert_equal %w[postToolUse], read_json(".cursor/hooks.json")["hooks"].keys
      assert_equal %w[PostToolUse], read_json(".codex/hooks.json")["hooks"].keys
      assert_equal %w[AfterTool], read_json(".gemini/settings.json")["hooks"].keys
      identical = run_generator(editors).scan(/identical\s+(\S+)/).flatten

      assert_empty %w[.claude/settings.json .cursor/hooks.json .codex/hooks.json .gemini/settings.json] - identical
    end

    def test_no_stop_gate_takes_out_only_poetrys_stop
      own = [{ "hooks" => [{ "type" => "command", "command" => "say ok" }] }]
      write_file ".claude/settings.json", JSON.pretty_generate("hooks" => { "Stop" => own })
      run_generator %w[--editor claude]
      output = run_generator %w[--editor claude --no-stop-gate]

      assert_equal own, read_json(".claude/settings.json").dig("hooks", "Stop")
      assert_includes output, ".claude/settings.json (the poetry check hook)"
    end

    # An entry of a hooks list that is no object is kept where it stood.
    def test_an_entry_of_a_hooks_list_that_is_no_object_is_kept
      write_file ".claude/settings.json", JSON.generate("hooks" => { "PostToolUse" => [["bin/legacy"]] })
      run_generator %w[--editor claude]
      hooks = read_json(".claude/settings.json").dig("hooks", "PostToolUse")

      assert_equal ["bin/legacy"], hooks.first
      assert_equal "bin/poetry-check-hook claude", hooks.last.dig("hooks", 0, "command")
    end

    # --- the Stimulus LSP config ---

    def test_a_stimulus_lsp_config_poetry_cannot_read_is_reported_and_left_alone
      jsonc = "{\n  // mine\n  \"options\": {}\n}\n"
      write_file ".stimulus-lsp/config.json", jsonc
      output = run_generator %w[--editor none]

      assert_match(%r{skip\s+\.stimulus-lsp/config\.json isn't plain JSON - add poetry's identifiers by hand}, output)
      assert_equal jsonc, File.read(File.join(destination_root, ".stimulus-lsp/config.json"))
    end

    # The Stimulus LSP stamps its file in UTC, and poetry's stamps match
    # on a clock five hours behind it.
    def test_a_stimulus_lsp_config_gains_what_it_lacks_once_and_is_stamped_in_utc
      zone = ENV.fetch("TZ", nil)
      ENV["TZ"] = "EST+5"
      utc = /\A\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ\z/
      run_generator %w[--editor none]

      assert_match utc, read_json(".stimulus-lsp/config.json")["createdAt"]
      write_file ".stimulus-lsp/config.json",
                 JSON.generate("updatedAt" => "2026-01-01T00:00:00.000Z",
                               "options" => { "ignoredControllerIdentifiers" => %w[legacy legacy] })
      run_generator %w[--editor none]
      merged = read_json(".stimulus-lsp/config.json")

      assert_equal 1, merged.dig("options", "ignoredControllerIdentifiers").count("legacy")
      assert_equal [], merged.dig("options", "ignoredAttributes")
      assert_match utc, merged["updatedAt"]
    ensure
      ENV["TZ"] = zone
    end

    # --- what is plain JSON ---

    # JSON.parse as a json that reads comments has it (the 2.x line), for
    # the block.
    def on_a_json_that_reads_comments
      strict = JSON.method(:parse)
      JSON.define_singleton_method(:parse) { |source, **options| strict.call(source, **options, allow_comments: true) }
      yield
    ensure
      JSON.define_singleton_method(:parse, strict)
    end

    # Globs and addresses inside strings are plain JSON: the files gain
    # poetry's hook and server.
    def test_a_config_whose_strings_hold_globs_is_plain_json
      allow = ["Read(app/**/*.rb)", "Edit(app/views/**/*.erb)"]
      write_file ".claude/settings.json", JSON.pretty_generate("permissions" => { "allow" => allow })
      server = { "command" => "files-mcp", "args" => ["/srv/*", "https://example.test/*"] }
      write_file ".mcp.json", JSON.pretty_generate("mcpServers" => { "files" => server })
      output = run_generator %w[--editor claude]

      refute_match(/isn't plain JSON/, output)
      assert_equal allow, read_json(".claude/settings.json").dig("permissions", "allow")
      assert_equal "bin/poetry-check-hook claude",
                   read_json(".claude/settings.json").dig("hooks", "PostToolUse", 0, "hooks", 0, "command")
      assert_equal %w[files poetry], read_json(".mcp.json")["mcpServers"].keys
    end

    # A comment is never dropped, wherever it stands, on a json that would
    # read past it.
    def test_a_commented_config_is_left_alone_on_a_json_that_reads_comments
      commented = { ".mcp.json" => "{\n  \"mcpServers\": {} // mine\n}\n",
                    ".claude/settings.json" => "{\n  \"hooks\": {} /* mine */\n}\n",
                    ".stimulus-lsp/config.json" => "{\n  // mine\n  \"options\": {}\n}\n" }
      commented.each { |relative, text| write_file relative, text }
      output = on_a_json_that_reads_comments { run_generator %w[--editor claude] }

      commented.each do |relative, text|
        assert_equal text, File.read(File.join(destination_root, relative)), "#{relative} was written again"
      end
      assert_equal 3, output.scan("isn't plain JSON").size
    end

    # A config that reads as no JSON at all, as one with a comma after its
    # last entry, is reported and left as it is.
    def test_a_config_that_is_no_json_is_left_alone
      broken = "{\n  \"mcpServers\": {},\n}\n"
      write_file ".mcp.json", broken
      output = run_generator %w[--editor claude]

      assert_match(/skip\s+\.mcp\.json isn't plain JSON/, output)
      assert_equal broken, File.read(File.join(destination_root, ".mcp.json"))
    end
  end
end
