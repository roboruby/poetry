# frozen_string_literal: true

require "test_helper"
require "rails/generators"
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
      assert_file ".herb.yml"
      assert_includes output, "cursor (--editor)"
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

    # $stdin and $stdout as a terminal's, for the block.
    def as_if_at_a_terminal
      ios = [$stdin, $stdout]
      ios.each { |io| io.define_singleton_method(:tty?) { true } }
      yield
    ensure
      ios&.each { |io| io.singleton_class.send(:remove_method, :tty?) }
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

    def test_a_codex_config_that_declares_servers_inline_is_reported_and_left_alone
      inline = "mcp_servers = { docs = { url = \"https://example.test/mcp\" } }\n"
      write_file ".codex/config.toml", inline
      output = run_generator %w[--editor codex]

      assert_includes output, "add [mcp_servers.poetry] by hand"
      assert_equal inline, File.read(File.join(destination_root, ".codex/config.toml"))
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

    # A hooks file whose hooks are not lists of entries is reported and
    # left as it is.
    def test_a_hooks_file_of_another_shape_is_reported_and_left_alone
      FileUtils.mkdir_p(File.join(destination_root, ".claude"))
      settings = JSON.pretty_generate("hooks" => { "PostToolUse" => "not a list" })
      File.write(File.join(destination_root, ".claude/settings.json"), settings)

      output = run_generator %w[--editor claude]

      assert_match(/unexpected hooks shape/, output)
      assert_equal settings, File.read(File.join(destination_root, ".claude/settings.json"))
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

    # --- the hook script, driven the way the editors drive it ---

    HOOK_ERB = "app/views/probe/_probe.html.erb"

    def claude_payload(relative)
      { "session_id" => "s", "hook_event_name" => "PostToolUse", "tool_name" => "Edit", "cwd" => destination_root,
        "tool_input" => { "file_path" => File.join(destination_root, relative) } }
    end

    def cursor_payload(relative)
      { "conversation_id" => "c", "hook_event_name" => "postToolUse", "tool_name" => "Write",
        "workspace_roots" => [destination_root],
        "tool_input" => { "file_path" => File.join(destination_root, relative) } }
    end

    # Runs the generated hook against a stub bin/poetry that prints a
    # canned answer of `bin/poetry check --json`, records each line it was
    # run with, and exits as asked. `check_json` is a list of findings: the
    # stub prints the command's document around it, and a finding that
    # names no file is the edited template's. Anything that is no list is
    # printed as it is (a check that could not run). `arguments` are the
    # ones the editor's registration passes (none: an install from before
    # the hook took them).
    def hook_run(payload, check_json:, check_exit: 0, arguments: [])
      run_generator
      FileUtils.mkdir_p(File.join(destination_root, File.dirname(HOOK_ERB)))
      File.write(File.join(destination_root, HOOK_ERB), "<div></div>\n")
      File.write(File.join(destination_root, "check-stdout.json"), check_answer(check_json))
      FileUtils.rm_f(File.join(destination_root, "check-was-called"))
      stub = File.join(destination_root, "bin/poetry")
      File.write(stub, "#!/bin/sh\necho \"$@\" >> check-was-called\ncat check-stdout.json\nexit #{check_exit}\n")
      File.chmod(0o755, stub)
      Open3.capture3({ "CLAUDE_PROJECT_DIR" => destination_root },
                     File.join(destination_root, "bin/poetry-check-hook"), *arguments,
                     stdin_data: JSON.generate(payload), chdir: destination_root)
    end

    # A list of findings as `bin/poetry check --json` answers with it.
    def check_answer(check_json)
      findings = JSON.parse(check_json)
      return check_json unless findings.is_a?(Array)

      findings = findings.map { |finding| { "file" => HOOK_ERB }.merge(finding) }
      JSON.generate("poetry" => 1, "type" => "check", "data" => { "findings" => findings })
    rescue JSON::ParserError
      check_json
    end

    # The lines the stub was run with, or nil when it never ran.
    def check_called
      path = File.join(destination_root, "check-was-called")
      File.exist?(path) ? File.read(path).lines.map(&:strip) : nil
    end

    def test_hook_feeds_errors_back_to_claude_code_as_a_blocking_report
      findings = [{ "rule" => "unknown-variant", "severity" => "error", "line" => 3, "suggestion" => "default",
                    "message" => "poetry_button has no variant primary" }]
      stdout, stderr, status = hook_run(claude_payload(HOOK_ERB), check_json: JSON.generate(findings), check_exit: 1)

      assert_equal 2, status.exitstatus
      assert_includes stderr, "1 error(s), 0 warning(s) in #{HOOK_ERB}"
      assert_includes stderr, "line 3: poetry_button has no variant primary (did you mean default?)"
      assert_empty stdout
      assert_equal ["check #{HOOK_ERB} --since HEAD --json"], check_called
    end

    def test_hook_hands_warnings_to_claude_code_as_additional_context
      findings = [{ "rule" => "raw-color", "severity" => "warning", "line" => 1,
                    "message" => "raw color class bg-red-500" }]
      stdout, _stderr, status = hook_run(claude_payload(HOOK_ERB), check_json: JSON.generate(findings))

      assert_equal 0, status.exitstatus
      context = JSON.parse(stdout).dig("hookSpecificOutput", "additionalContext")

      assert_includes context, "1 warning(s) in #{HOOK_ERB}"
      assert_includes context, "bg-red-500"
    end

    def test_hook_speaks_cursor_and_stays_silent_when_clean
      findings = [{ "rule" => "raw-color", "severity" => "warning", "line" => 1, "message" => "raw color" }]
      stdout, _stderr, status = hook_run(cursor_payload(HOOK_ERB), check_json: JSON.generate(findings))

      assert_equal 0, status.exitstatus
      assert_includes JSON.parse(stdout)["additional_context"], "1 warning(s)"

      stdout, _stderr, status = hook_run(claude_payload(HOOK_ERB), check_json: "[]")

      assert_equal 0, status.exitstatus
      assert_empty stdout
    end

    def test_hook_ignores_anything_but_app_templates_without_running_the_check
      stdout, _stderr, status = hook_run(claude_payload("app/models/user.rb"), check_json: "[]")

      assert_equal 0, status.exitstatus
      assert_empty stdout
      assert_nil check_called, "the check never ran"
    end

    # Codex hands the hook the patch it applied: every file it touched,
    # named from wherever the session was started.
    def codex_payload(patch, cwd: destination_root)
      { "session_id" => "s", "hook_event_name" => "PostToolUse", "tool_name" => "apply_patch", "cwd" => cwd,
        "turn_id" => "t", "tool_input" => { "command" => patch } }
    end

    def test_hook_reads_every_template_a_codex_patch_touched
      other = "app/views/probe/show.html.erb"
      patch = <<~PATCH
        *** Begin Patch
        *** Update File: #{HOOK_ERB}
        @@
        -<div></div>
        +<div>one</div>
        *** Add File: #{other}
        +<p>two</p>
        *** Update File: app/models/user.rb
        @@
        -a
        +b
        *** End Patch
      PATCH
      findings = [HOOK_ERB, other].map do |file|
        { "rule" => "unknown-variant", "severity" => "error", "line" => 1, "file" => file,
          "message" => "poetry_button has no variant primary" }
      end
      run_generator
      write_file other, "<p>two</p>\n"
      stdout, stderr, status = hook_run(codex_payload(patch), check_json: JSON.generate(findings), check_exit: 1)

      assert_equal 2, status.exitstatus
      assert_includes stderr, "1 error(s), 0 warning(s) in #{HOOK_ERB}"
      assert_includes stderr, "1 error(s), 0 warning(s) in #{other}"
      refute_includes stderr, "user.rb"
      assert_empty stdout
      assert_equal ["check #{HOOK_ERB} #{other} --since HEAD --json"], check_called, "one run for the whole patch"
    end

    # A run answers for the files it was handed and may answer for more: a
    # finding that names another file is not the edited template's.
    def test_hook_lists_under_a_template_only_what_names_it
      findings = [{ "rule" => "token-collision", "severity" => "warning", "line" => 4,
                    "file" => "app/assets/tailwind/application.css", "message" => "--primary is yours" }]
      stdout, stderr, status = hook_run(claude_payload(HOOK_ERB), check_json: JSON.generate(findings),
                                                                  arguments: %w[claude])

      assert_equal 0, status.exitstatus
      assert_empty stdout
      assert_empty stderr
    end

    def test_hook_finds_the_app_when_codex_was_started_in_a_folder_of_it
      patch = "*** Begin Patch\n*** Update File: probe/_probe.html.erb\n@@\n-a\n+b\n*** End Patch\n"
      findings = [{ "rule" => "raw-color", "severity" => "warning", "line" => 1, "message" => "raw color" }]
      stdout, _stderr, status = hook_run(codex_payload(patch, cwd: File.join(destination_root, "app/views")),
                                         check_json: JSON.generate(findings))

      assert_equal 0, status.exitstatus
      assert_includes JSON.parse(stdout).dig("hookSpecificOutput", "additionalContext"), "1 warning(s) in #{HOOK_ERB}"
    end

    def test_hook_is_silent_for_a_codex_patch_that_touches_no_template
      patch = "*** Begin Patch\n*** Delete File: #{HOOK_ERB}\n*** Update File: Gemfile\n@@\n-a\n+b\n*** End Patch\n"
      stdout, _stderr, status = hook_run(codex_payload(patch), check_json: "[]")

      assert_equal 0, status.exitstatus
      assert_empty stdout
      assert_nil check_called, "the check never ran"
    end

    def test_hook_fails_open_when_the_check_cannot_run
      stdout, stderr, status = hook_run(claude_payload(HOOK_ERB), check_json: "boom: herb missing", check_exit: 1)

      assert_equal 1, status.exitstatus
      assert_includes stderr, "did not run"
      assert_empty stdout
    end

    # The command line refuses in a document of its own: the hook passes
    # on what it said.
    def test_hook_passes_on_why_the_command_line_refused
      refusal = JSON.generate("poetry" => 1, "error" => "the herb gem is required to parse templates",
                              "code" => "ERR_COMMAND_FAILED", "suggestions" => [])
      _stdout, stderr, status = hook_run(claude_payload(HOOK_ERB), check_json: refusal, check_exit: 1)

      assert_equal 1, status.exitstatus
      assert_includes stderr, "the herb gem is required to parse templates"
    end

    # An app whose launcher was removed is still checked, through Bundler.
    def test_hook_asks_through_bundler_where_the_launcher_is_gone
      run_generator
      FileUtils.mkdir_p(File.join(destination_root, File.dirname(HOOK_ERB)))
      File.write(File.join(destination_root, HOOK_ERB), "<div></div>\n")
      FileUtils.rm_f(File.join(destination_root, "bin/poetry"))
      shims = File.join(destination_root, "shims")
      FileUtils.mkdir_p(shims)
      File.write(File.join(shims, "bundle"), "#!/bin/sh\necho \"$@\" > bundle-was-called\n" \
                                             "echo '#{check_answer("[]")}'\n")
      File.chmod(0o755, File.join(shims, "bundle"))
      _stdout, _stderr, status = Open3.capture3(
        { "CLAUDE_PROJECT_DIR" => destination_root, "PATH" => "#{shims}:#{ENV.fetch("PATH")}" },
        File.join(destination_root, "bin/poetry-check-hook"), "claude",
        stdin_data: JSON.generate(claude_payload(HOOK_ERB)), chdir: destination_root
      )

      assert_equal 0, status.exitstatus
      assert_equal "exec poetry check #{HOOK_ERB} --since HEAD --json",
                   File.read(File.join(destination_root, "bundle-was-called")).strip
    end

    # --- only what the edit brought in ---

    def test_hook_sets_the_check_against_the_last_commit_and_boots_nothing
      hook_run(claude_payload(HOOK_ERB), check_json: "[]", arguments: %w[claude])

      assert_equal ["check #{HOOK_ERB} --since HEAD --json"], check_called
    end

    def test_hook_lists_the_warnings_an_edit_brought_in_and_counts_the_ones_already_there
      findings = [{ "rule" => "raw-color", "severity" => "warning", "line" => 1, "known" => true,
                    "message" => "raw color class bg-red-500" },
                  { "rule" => "raw-color", "severity" => "warning", "line" => 4,
                    "message" => "raw color class bg-blue-500" }]
      stdout, = hook_run(claude_payload(HOOK_ERB), check_json: JSON.generate(findings), arguments: %w[claude])
      context = JSON.parse(stdout).dig("hookSpecificOutput", "additionalContext")

      assert_includes context, "1 warning(s) in #{HOOK_ERB}"
      assert_includes context, "bg-blue-500"
      refute_includes context, "bg-red-500"
      assert_includes context, "(1 more warning(s) were in this file at the last commit and are not listed)"
    end

    def test_hook_says_nothing_when_every_warning_was_there_already
      findings = [{ "rule" => "raw-color", "severity" => "warning", "line" => 1, "known" => true, "message" => "raw" }]
      stdout, stderr, status = hook_run(claude_payload(HOOK_ERB), check_json: JSON.generate(findings),
                                                                  arguments: %w[claude])

      assert_equal 0, status.exitstatus
      assert_empty stdout
      assert_empty stderr
    end

    # --- whose registration made the call ---

    # Cursor runs the hooks in Claude Code's settings file as well as its
    # own: with both registered, the call Claude Code's file made is left
    # to Cursor's, so the check runs once.
    def test_a_cursor_call_from_claude_codes_registration_is_left_to_cursors_own
      findings = [{ "rule" => "raw-color", "severity" => "warning", "line" => 1, "message" => "raw color" }]
      stdout, _stderr, status = hook_run(cursor_payload(HOOK_ERB), check_json: JSON.generate(findings),
                                                                   arguments: %w[claude])

      assert_equal 0, status.exitstatus
      assert_equal "{}", stdout.strip
      assert_nil check_called, "the check never ran"
      stdout, = hook_run(cursor_payload(HOOK_ERB), check_json: JSON.generate(findings), arguments: %w[cursor])

      assert_includes JSON.parse(stdout)["additional_context"], "1 warning(s)"
    end

    def test_a_cursor_call_from_claude_codes_registration_is_answered_when_cursor_has_none_of_its_own
      findings = [{ "rule" => "raw-color", "severity" => "warning", "line" => 1, "message" => "raw color" }]
      run_generator
      FileUtils.rm_f(File.join(destination_root, ".cursor/hooks.json"))
      stdout, = Dir.chdir(destination_root) do
        File.write("check-stdout.json", check_answer(JSON.generate(findings)))
        File.write("bin/poetry", "#!/bin/sh\ncat check-stdout.json\n")
        File.chmod(0o755, "bin/poetry")
        FileUtils.mkdir_p(File.dirname(HOOK_ERB))
        File.write(HOOK_ERB, "<div></div>\n")
        Open3.capture3({ "CLAUDE_PROJECT_DIR" => destination_root }, "bin/poetry-check-hook", "claude",
                       stdin_data: JSON.generate(cursor_payload(HOOK_ERB)))
      end

      assert_includes JSON.parse(stdout)["additional_context"], "1 warning(s)"
    end

    def gemini_payload(relative)
      { "session_id" => "s", "hook_event_name" => "AfterTool", "tool_name" => "write_file", "cwd" => destination_root,
        "tool_input" => { "file_path" => File.join(destination_root, relative), "content" => "<div></div>" } }
    end

    # Gemini CLI appends context to the tool's result and reads nothing but
    # JSON from the hook, errors included: its stop is what holds a turn.
    def test_hook_speaks_gemini_cli
      findings = [{ "rule" => "unknown-variant", "severity" => "error", "line" => 3,
                    "message" => "poetry_button has no variant primary" }]
      stdout, stderr, status = hook_run(gemini_payload(HOOK_ERB), check_json: JSON.generate(findings), check_exit: 1,
                                                                  arguments: %w[gemini])

      assert_equal 0, status.exitstatus
      assert_empty stderr
      assert_includes JSON.parse(stdout).dig("hookSpecificOutput", "additionalContext"),
                      "1 error(s), 0 warning(s) in #{HOOK_ERB}"
      stdout, = hook_run(gemini_payload(HOOK_ERB), check_json: "[]", arguments: %w[gemini])

      assert_equal "{}", stdout.strip, "a clean template is an empty answer, never silence"
    end

    # --- about to finish ---

    def stop_findings(*severities)
      severities.each_with_index.map do |severity, index|
        { "rule" => "unknown-variant", "severity" => severity, "line" => index + 2,
          "file" => File.join(File.realpath(destination_root), HOOK_ERB),
          "message" => "poetry_button has no variant primary" }
      end
    end

    def test_stop_sends_claude_code_back_once_when_a_changed_template_has_errors
      payload = { "session_id" => "s", "hook_event_name" => "Stop", "stop_hook_active" => false,
                  "cwd" => destination_root }
      stdout, _stderr, status = hook_run(payload, check_json: JSON.generate(stop_findings("error", "warning")),
                                                  check_exit: 1, arguments: %w[claude stop])
      answer = JSON.parse(stdout)

      assert_equal 0, status.exitstatus
      assert_equal "block", answer["decision"]
      assert_includes answer["reason"], "1 error(s) in the templates changed since the last commit"
      assert_includes answer["reason"], "- [error] #{HOOK_ERB} line 2: poetry_button has no variant primary"
      refute_includes answer["reason"], "warning"
      assert_equal ["check --changed --boot --json"], check_called,
                   "what changed since the last commit, checked by the app itself"
      stdout, = hook_run(payload.merge("stop_hook_active" => true), check_json: JSON.generate(stop_findings("error")),
                                                                    check_exit: 1, arguments: %w[claude stop])

      assert_equal "{}", stdout.strip, "a turn the hook already continued is let go"
      assert_nil check_called, "and nothing is checked again"
    end

    def test_stop_lets_a_turn_go_with_warnings_alone_or_with_nothing_changed
      payload = { "hook_event_name" => "Stop", "stop_hook_active" => false, "cwd" => destination_root }
      stdout, = hook_run(payload, check_json: JSON.generate(stop_findings("warning")), arguments: %w[codex stop])

      assert_equal "{}", stdout.strip
      stdout, = hook_run(payload, check_json: "[]", arguments: %w[codex stop])

      assert_equal "{}", stdout.strip
    end

    def test_stop_reads_only_the_apps_own_templates
      elsewhere = [{ "rule" => "parse-error", "severity" => "error", "line" => 1, "message" => "bad",
                     "file" => "/gems/poetry-ui/app/components/poetry/ui/button/component.html.erb" }]
      payload = { "hook_event_name" => "Stop", "stop_hook_active" => false, "cwd" => destination_root }
      stdout, = hook_run(payload, check_json: JSON.generate(elsewhere), check_exit: 1, arguments: %w[claude stop])

      assert_equal "{}", stdout.strip
    end

    def test_stop_gives_cursor_a_follow_up_and_gemini_cli_a_refusal
      cursor = { "conversation_id" => "c", "hook_event_name" => "stop", "status" => "completed", "loop_count" => 0,
                 "workspace_roots" => [destination_root] }
      stdout, = hook_run(cursor, check_json: JSON.generate(stop_findings("error")), check_exit: 1,
                                 arguments: %w[cursor stop])

      assert_includes JSON.parse(stdout)["followup_message"], "1 error(s) in the templates changed"
      [cursor.merge("loop_count" => 1), cursor.merge("status" => "aborted")].each do |let_go|
        stdout, = hook_run(let_go, check_json: JSON.generate(stop_findings("error")), check_exit: 1,
                                   arguments: %w[cursor stop])

        assert_equal "{}", stdout.strip
      end
      gemini = { "hook_event_name" => "AfterAgent", "stop_hook_active" => false, "cwd" => destination_root,
                 "prompt" => "p", "prompt_response" => "r" }
      stdout, = hook_run(gemini, check_json: JSON.generate(stop_findings("error")), check_exit: 1,
                                 arguments: %w[gemini stop])

      assert_equal "block", JSON.parse(stdout)["decision"]
    end

    def test_stop_answers_with_nothing_when_the_check_cannot_run
      payload = { "hook_event_name" => "Stop", "stop_hook_active" => false, "cwd" => destination_root }
      stdout, stderr, status = hook_run(payload, check_json: "boom: herb missing", check_exit: 1,
                                                 arguments: %w[claude stop])

      assert_equal 0, status.exitstatus, "a stop is never held by a check that could not run"
      assert_equal "{}", stdout.strip
      assert_includes stderr, "did not run"
      assert_equal ["check --changed --boot --json", "check --changed --json"], check_called,
                   "the run that boots the app, then the run from the committed files"
    end

    # An app that cannot boot is still checked at a stop: the templates
    # had no part in why, and the run from the committed files reads them.
    def test_stop_is_answered_from_the_committed_files_when_the_app_cannot_boot
      payload = { "hook_event_name" => "Stop", "stop_hook_active" => false, "cwd" => destination_root }
      refusal = JSON.generate("poetry" => 1, "error" => "the app's own check did not run",
                              "code" => "ERR_COMMAND_FAILED", "suggestions" => [])
      run_generator
      stdout, = Dir.chdir(destination_root) do
        FileUtils.mkdir_p(File.dirname(HOOK_ERB))
        File.write(HOOK_ERB, "<div></div>\n")
        File.write("check-stdout.json", check_answer(JSON.generate(stop_findings("error"))))
        File.write("check-refusal.json", refusal)
        File.write("bin/poetry", "#!/bin/sh\necho \"$@\" >> check-was-called\n" \
                                 "case \"$*\" in *--boot*) cat check-refusal.json; exit 1;; esac\n" \
                                 "cat check-stdout.json\nexit 1\n")
        File.chmod(0o755, "bin/poetry")
        Open3.capture3({ "CLAUDE_PROJECT_DIR" => destination_root }, "bin/poetry-check-hook", "claude", "stop",
                       stdin_data: JSON.generate(payload))
      end

      assert_equal "block", JSON.parse(stdout)["decision"]
      assert_equal ["check --changed --boot --json", "check --changed --json"], check_called
    end
  end
end
