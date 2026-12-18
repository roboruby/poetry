# frozen_string_literal: true

require "rails/generators"
require "json"
require "yaml"
require "time"
require "open3"
require_relative "../editor_choice"
require_relative "../skills_section"
require_relative "../launcher"
require_relative "../check_hook"

module Poetry
  # `rails g poetry:editor` - wire the poetry agent surface into the editors a
  # Rails team actually uses. poetry has no bespoke extension (a possible
  # future direction); what it DOES have is a standard MCP stdio server and a
  # source-generated component registry, so this generator emits:
  #
  #   .mcp.json            Claude Code   (mcpServers)
  #   .cursor/mcp.json     Cursor        (mcpServers)
  #   .vscode/mcp.json     VS Code       (servers + type: stdio)
  #   .vscode/poetry.code-snippets   one snippet per poetry_* helper, with the
  #                                   real variant/size enums as tab-stop choices
  #   .codex/config.toml   Codex         ([mcp_servers.poetry])
  #   .gemini/settings.json   Gemini CLI (mcpServers)
  #   GEMINI.md            Gemini CLI    one line importing AGENTS.md, which
  #                        Gemini does not read by itself
  #   opencode.json        OpenCode      (mcp.servers, type: local)
  #   bin/poetry           the command line's launcher, which the paste
  #                        blocks name by its full path (seeded, never rewritten)
  #   .agents/skills/      the skills, where Codex and Gemini CLI read them
  #   .herb.yml            Herb (linter / formatter / language server), unless
  #                        the app already has one
  #   .stimulus-lsp/config.json   poetry's controller identifiers for Stimulus LSP
  #                               (upsert: an existing ignore list keeps its entries)
  #
  # Only the editors in use are wired: `--editor claude cursor` names them,
  # and without it the ones wired before, then the ones found (the agent
  # running the generator, an editor's own files in the repository) are; see
  # Generators::EditorChoice. Run on purpose with nothing to go by, it wires
  # every one.
  #
  # The MCP writes are upserts: an existing config keeps its other servers and
  # gains a `poetry` entry; a config that already has one is left untouched; a
  # JSONC file poetry can't parse is reported, never clobbered. Tools whose
  # MCP config is kept for the whole user or by the IDE (Claude Desktop, Zed,
  # Devin Desktop and Windsurf, RubyMine) get a copy-paste block printed
  # instead, in the shape each tool's own documentation gives.
  #
  # @example
  #   bin/rails g poetry:editor
  class EditorGenerator < Rails::Generators::Base
    source_root File.expand_path("templates", __dir__)

    include Generators::EditorChoice
    include Generators::SkillsSection
    include Generators::Launcher

    class_option :editor, type: :array, default: nil,
                          desc: "The editors to wire: claude, cursor, vscode, codex, gemini, opencode, all or none. " \
                                "Without it: the ones wired before, else the ones found, else all"
    class_option :stop_gate, type: :boolean, default: true,
                             desc: "Also run the check when an agent is about to finish, and send it back once " \
                                   "when a template it changed has errors. --no-stop-gate leaves that out"

    # Codex keeps a project's MCP servers in a TOML file of its own.
    CODEX_CONFIG = ".codex/config.toml"
    # The poetry server as Codex reads it.
    CODEX_SERVER = <<~TOML
      [mcp_servers.poetry]
      command = "bundle"
      args = ["exec", "poetry-agent"]
    TOML
    # Gemini CLI's context file, which it reads where other agents read AGENTS.md.
    GEMINI_CONTEXT = "GEMINI.md"
    # The line that makes AGENTS.md part of that file.
    GEMINI_IMPORT = "@./AGENTS.md"

    # OpenCode's project config.
    OPENCODE_CONFIG = "opencode.json"
    # The address of that config's schema, which a new file names.
    OPENCODE_SCHEMA = "https://opencode.ai/config.json"
    # The poetry server as OpenCode reads it: a local server whose command is a list.
    OPENCODE_SERVER = { "type" => "local", "command" => %w[bundle exec poetry-agent] }.freeze

    # The tools whose MCP config is kept for the whole user or by the IDE, so
    # poetry prints a block to paste instead of writing a file. Each is the
    # shape the tool's own documentation gives. A tool that keeps its config
    # for the whole user starts a server in a folder of its own choosing, so
    # those blocks name the app's launcher by its full path (%<launcher>s),
    # which finds the app's bundle from where it is.
    MANUAL_EDITORS = <<~TEXT
      Claude Desktop   claude_desktop_config.json (Settings -> Developer -> Edit Config), then quit and restart ->
                       { "mcpServers": { "poetry": { "command": "%<launcher>s", "args": ["mcp"] } } }
      Zed              settings.json (zed: open settings file) ->
                       "context_servers": { "poetry": { "command": "%<launcher>s", "args": ["mcp"], "env": {} } }
      Devin Desktop    .devin/mcp_config.json in the project (or ~/.config/devin/mcp_config.json for every project) ->
      (and Windsurf)   { "mcpServers": { "poetry": { "command": "%<launcher>s", "args": ["mcp"] } } }
                       An older Windsurf reads ~/.codeium/windsurf/mcp_config.json, in the same shape.
      RubyMine         Settings -> Tools -> AI Assistant -> Model Context Protocol (MCP) ->
                       add a stdio server: command `%<launcher>s mcp` (or import .mcp.json). RubyMine 2025.2+.
    TEXT

    # The Herb toolchain (HTML+ERB parser, linter, formatter, language server)
    # reads one file. Poetry templates are gated to parse AND compile under
    # Herb (Rails core's ERB engine since 8.2), so a Poetry app can run the
    # whole toolchain with every rule on. The version pin keeps a linter
    # upgrade from enabling rules silently: bump it and re-lint in one change.
    HERB_CONFIG = <<~YML
      # Herb toolchain configuration (linter / formatter / language server).
      # https://herb-tools.dev/configuration - written by `rails g poetry:editor`.
      version: 0.11.2

      framework: actionview

      linter:
        enabled: true

      formatter:
        enabled: false
    YML

    # Where the Herb language server comes from, per editor.
    HERB_EDITORS = <<~TEXT
      VS Code    install the "Herb LSP" extension (marcoroth.herb-lsp); Stimulus LSP (marcoroth.stimulus-lsp)
                 understands the same HTML+ERB
      Zed        ships inside the official Ruby extension - nothing to add
      Neovim     npm install -g @herb-tools/language-server, then lspconfig's herb_ls
      CI         npx --yes @herb-tools/linter app   (or bundle exec herb lint)
      Stimulus   .stimulus-lsp/config.json lists poetry's controllers for Stimulus LSP - it checks YOUR
                 controllers; bin/rails poetry:check validates poetry's (data: keywords included)
    TEXT

    # Stimulus LSP resolves identifiers from the app's controller directories
    # and node_modules; controllers a gem serves through importmap are
    # invisible to it, so every hand-written `poetry--...` descriptor reads
    # as an invalid controller with a quick-fix that scaffolds a bogus file.
    # The LSP's one lever is an ignore list of exact identifiers, so poetry
    # lists every controller its installed gems ship. Those descriptors are
    # poetry:check's to validate (kwargs included); the LSP keeps yours.
    STIMULUS_LSP_VERSION = "1.1.2" # the schema's writer version; the LSP rewrites it on its own saves

    # The check hook: stdlib Ruby that runs `poetry check` on the app
    # templates an agent just edited and feeds the findings back (errors as
    # a blocking report, warnings as context), and again when the agent is
    # about to finish, where errors send it back once. Registered for
    # Claude Code, Cursor, Codex and Gemini CLI; the script filters to app
    # templates itself, since no hook's matcher can see a file path. Each
    # registration names its editor, so the script knows whose file made
    # the call: Cursor runs Claude Code's hooks as well as its own.
    HOOK_SCRIPT = Generators::CheckHook::SCRIPT
    # Where the hook is registered, by editor: the file, and the two
    # events (after an edit, at a stop). `bin/poetry doctor` reads the
    # same names back (Generators::CheckHook).
    HOOK_HOMES = Generators::CheckHook::HOMES
    # Claude Code's entries, one for each event: PostToolUse on the
    # file-editing tools, and Stop.
    CLAUDE_HOOKS = {
      "PostToolUse" => { "matcher" => "Edit|Write|MultiEdit",
                         "hooks" => [{ "type" => "command", "command" => "#{HOOK_SCRIPT} claude",
                                       "timeout" => 120 }] },
      "Stop" => { "hooks" => [{ "type" => "command", "command" => "#{HOOK_SCRIPT} claude stop", "timeout" => 120 }] }
    }.freeze
    # The events that are the editor's "about to finish", by editor: what
    # --no-stop-gate leaves out, and takes out of a file that has it.
    STOP_EVENTS = Generators::CheckHook::STOP_EVENTS

    desc "Wire poetry's MCP server + component snippets + Herb and Stimulus LSP config + the check hook into " \
         "your editors (.mcp.json / .cursor/mcp.json / .vscode/mcp.json / .codex/config.toml / " \
         ".gemini/settings.json / opencode.json + .vscode/poetry.code-snippets + .herb.yml + " \
         ".stimulus-lsp/config.json + " \
         "bin/poetry-check-hook wired into .claude/settings.json, .cursor/hooks.json, .codex/hooks.json and " \
         ".gemini/settings.json + " \
         "GEMINI.md importing AGENTS.md + the skills in .agents/skills for Codex and Gemini CLI)"

    # Step: upserts the poetry server into .mcp.json.
    # @api private
    def write_claude_code_config
      return unless wire?("claude")

      upsert_mcp ".mcp.json", "mcpServers", stdio: false
    end

    # Step: upserts the poetry server into .cursor/mcp.json.
    # @api private
    def write_cursor_config
      return unless wire?("cursor")

      upsert_mcp ".cursor/mcp.json", "mcpServers", stdio: false
    end

    # Step: upserts the poetry server into .vscode/mcp.json.
    # @api private
    def write_vscode_config
      return unless wire?("vscode")

      upsert_mcp ".vscode/mcp.json", "servers", stdio: true
    end

    # Step: writes one VS Code snippet per poetry_* helper.
    # @api private
    def write_snippets
      return unless wire?("vscode")

      create_file ".vscode/poetry.code-snippets", "#{JSON.pretty_generate(snippets)}\n", force: true
    end

    # Step: adds the poetry server to .codex/config.toml.
    # @api private
    def write_codex_config
      return unless wire?("codex")

      upsert_codex_server
    end

    # Step: upserts the poetry server into .gemini/settings.json.
    # @api private
    def write_gemini_config
      return unless wire?("gemini")

      upsert_mcp ".gemini/settings.json", "mcpServers", stdio: false
    end

    # Step: adds the poetry server to opencode.json.
    # @api private
    def write_opencode_config
      return unless wire?("opencode")

      upsert_opencode_server
    end

    # Step: seeds bin/poetry, the launcher the paste blocks name
    # (Generators::Launcher). An app installed before the command line
    # existed gets it here.
    # @api private
    def write_launcher
      seed_launcher
    end

    # Step: gives Gemini CLI the guidance in AGENTS.md (one import line).
    # @api private
    def write_gemini_context
      return unless wire?("gemini")

      import_agents_into_gemini
    end

    # Step: writes the skills where Codex and Gemini CLI read them.
    # @api private
    def write_agents_skills
      return unless wire?("codex") || wire?("gemini")

      write_skills_to(Generators::SkillsSection::AGENTS_SKILLS_DIR)
    end

    # Step: writes .herb.yml for the Herb toolchain, unless the app has one.
    # @api private
    def write_herb_config
      if File.exist?(File.join(destination_root, ".herb.yml"))
        say_status :skip, ".herb.yml exists - keeping yours (poetry's rule notes: /editors on the docs site)",
                   :yellow
      else
        create_file ".herb.yml", HERB_CONFIG
      end
    end

    # Step: lists poetry's controller identifiers for Stimulus LSP (upsert).
    # @api private
    def write_stimulus_lsp_config
      upsert_stimulus_lsp ".stimulus-lsp/config.json"
    end

    # Step: writes the check hook script. A script an earlier version
    # wrote, not edited since (Generators::CheckHook::EARLIER), is still
    # Poetry's: it is replaced with no question and no --force, and the
    # run says `force`. One that is no version's was edited in the app and
    # is the app's: asked about like any file, and kept under --skip.
    # @api private
    def write_check_hook
      return unless HOOK_HOMES.keys.any? { |editor| wire?(editor) }

      earlier = Generators::CheckHook.state(File.join(destination_root, HOOK_SCRIPT)) == :earlier
      copy_file "poetry-check-hook", HOOK_SCRIPT, **(earlier && !options[:skip] ? { force: true } : {})
      chmod HOOK_SCRIPT, 0o755
    end

    # Step: registers the hook for Claude Code (upsert into .claude/settings.json).
    # @api private
    def write_claude_code_hook
      return unless wire?("claude")

      upsert_hooks "claude", claude_hooks
    end

    # Step: registers the hook for Cursor (upsert into .cursor/hooks.json).
    # @api private
    def write_cursor_hook
      return unless wire?("cursor")

      upsert_hooks "cursor", cursor_hooks, seed: { "version" => 1 }
    end

    # Step: registers the hook for Codex (upsert into .codex/hooks.json).
    # @api private
    def write_codex_hook
      return unless wire?("codex")

      upsert_hooks "codex", codex_hooks
    end

    # Step: registers the hook for Gemini CLI (upsert into .gemini/settings.json).
    # @api private
    def write_gemini_hook
      return unless wire?("gemini")

      upsert_hooks "gemini", gemini_hooks
    end

    # Step: explains the check hook and when each editor picks it up.
    # @api private
    def announce_check_hook
      wired = HOOK_HOMES.select { |editor, _home| wire?(editor) }
      return if wired.empty?

      homes = wired.values.map do |file, edit, stop|
        "#{file} (#{edit}#{" and #{stop}" if options[:stop_gate]})"
      end
      say "\npoetry:editor - the check hook:", :green
      say "bin/poetry-check-hook runs poetry check on every app template an agent edits and feeds the " \
          "findings back, the errors and the warnings that edit brought in: registered in #{homes.join(" and ")}."
      if options[:stop_gate]
        say "It runs again when the agent is about to finish: errors in a template changed since the last " \
            "commit send it back to work, once. `--no-stop-gate` leaves that out."
      end
      if wire?("claude")
        say "Claude Code reads hooks at session start - start a new session (or check /hooks) before " \
            "expecting feedback."
      end
      return unless wire?("codex")

      say "Codex reads a project's .codex folder once you trust the project, and runs a hook only after " \
          "you have reviewed it - open /hooks in Codex."
    end

    # Step: prints the paste-blocks for IDE-managed MCP configs.
    # @api private
    def announce_manual_editors
      say "\npoetry:editor - tools that keep their MCP config for the whole user or in the IDE (paste-blocks):", :green
      say format(MANUAL_EDITORS, launcher: File.join(destination_root, Generators::Launcher::LAUNCHER_PATH))
      say "\npoetry:editor - Herb (HTML+ERB linter + language server), configured by .herb.yml:", :green
      say HERB_EDITORS
      say "Full setup + a per-editor matrix: /editors on the docs site.\n"
    end

    private

    # Whether an editor is among the ones this run wires.
    def wire?(editor)
      editor_choice(otherwise: Generators::EditorChoice::EDITORS).include?(editor)
    end

    # The stdio server every host launches the same way. Zero config beyond the
    # bundle exec line; the agent auto-locates the gem and reads the committed
    # registry (boot-free).
    def server_entry(stdio:)
      entry = { "command" => "bundle", "args" => %w[exec poetry-agent] }
      stdio ? { "type" => "stdio" }.merge(entry) : entry
    end

    # Writes the MCP server entry into a JSON config, creating or merging.
    def upsert_mcp(relative, key, stdio:)
      path = File.join(destination_root, relative)
      unless File.exist?(path)
        create_file relative, "#{JSON.pretty_generate(key => { "poetry" => server_entry(stdio: stdio) })}\n"
        return
      end

      data = parse_json(File.read(path))
      return say_status(:skip, "#{relative} isn't plain JSON (JSONC?) - add the poetry server by hand", :yellow) \
        if data.nil?

      servers = (data[key] ||= {})
      return say_status(:identical, relative, :blue) if servers["poetry"]

      servers["poetry"] = server_entry(stdio: stdio)
      write_merged path, data
      say_status :update, "#{relative} (added the poetry server)", :green
    end

    # Adds the poetry server to OpenCode's project config, under
    # mcp.servers. A config written the earlier way (servers directly under
    # mcp), and one kept as JSONC, are reported and left for a person.
    def upsert_opencode_server
      path = File.join(destination_root, OPENCODE_CONFIG)
      fresh = { "$schema" => OPENCODE_SCHEMA, "mcp" => { "servers" => { "poetry" => OPENCODE_SERVER } } }
      unless File.exist?(path)
        if File.exist?(File.join(destination_root, "opencode.jsonc"))
          return say_status(:skip, "opencode.jsonc is JSONC - add the poetry server under mcp.servers by hand", :yellow)
        end

        return create_file(OPENCODE_CONFIG, "#{JSON.pretty_generate(fresh)}\n")
      end

      data = parse_json(File.read(path))
      if data.nil?
        return say_status(:skip, "#{OPENCODE_CONFIG} isn't plain JSON - add the poetry server by hand",
                          :yellow)
      end

      mcp = (data["mcp"] ||= {})
      if mcp.except("servers").any? { |_name, entry| entry.is_a?(Hash) && entry.key?("type") }
        return say_status(:skip, "#{OPENCODE_CONFIG} lists its MCP servers directly under mcp - add poetry there " \
                                 "by hand, or move them under mcp.servers", :yellow)
      end

      servers = (mcp["servers"] ||= {})
      return say_status(:identical, OPENCODE_CONFIG, :blue) if servers["poetry"]

      servers["poetry"] = OPENCODE_SERVER.dup
      write_merged path, data
      say_status :update, "#{OPENCODE_CONFIG} (added the poetry server)", :green
    end

    # Adds the poetry table to Codex's TOML config. Poetry carries no TOML
    # parser, so it writes only what cannot be wrong: a new file, or a
    # table of its own at the end of a file that names no poetry server. A
    # config that declares its servers another way is reported and left
    # for a person.
    def upsert_codex_server
      path = File.join(destination_root, CODEX_CONFIG)
      return create_file(CODEX_CONFIG, CODEX_SERVER) unless File.exist?(path)

      text = File.read(path)
      return say_status(:identical, CODEX_CONFIG, :blue) if text.match?(/^\s*\[mcp_servers\.poetry\]/)
      if text.match?(/^\s*mcp_servers\s*=/) || text.match?(/^\s*(?:mcp_servers\.)?poetry\s*[.=]/)
        return say_status(:skip, "#{CODEX_CONFIG} declares its MCP servers a way poetry will not edit - add " \
                                 "[mcp_servers.poetry] by hand", :yellow)
      end

      append_to_file CODEX_CONFIG, "#{"\n" unless text.end_with?("\n")}\n#{CODEX_SERVER}", verbose: false
      say_status :update, "#{CODEX_CONFIG} (added the poetry server)", :green
    end

    # Gemini CLI reads GEMINI.md where other agents read AGENTS.md. One
    # import line gives it the guidance poetry:install wrote there, with
    # nothing kept twice. A GEMINI.md of the app's own gains the line at
    # its end; a settings file that already names AGENTS.md as a context
    # file needs nothing; with no AGENTS.md there is nothing to import.
    def import_agents_into_gemini
      unless File.exist?(File.join(destination_root, "AGENTS.md"))
        return say_status(:skip, "#{GEMINI_CONTEXT} - no AGENTS.md to import yet (bin/rails g poetry:agents " \
                                 "writes it; then run this again)", :yellow)
      end
      if gemini_reads_agents?
        return say_status(:identical, "#{GEMINI_CONTEXT} (.gemini/settings.json already reads AGENTS.md)", :blue)
      end

      path = File.join(destination_root, GEMINI_CONTEXT)
      return create_file(GEMINI_CONTEXT, "#{GEMINI_IMPORT}\n") unless File.exist?(path)

      text = File.read(path)
      return say_status(:identical, GEMINI_CONTEXT, :blue) if text.match?(%r{^@(?:\./)?AGENTS\.md\s*$})

      append_to_file GEMINI_CONTEXT, "#{"\n" unless text.end_with?("\n")}\n#{GEMINI_IMPORT}\n", verbose: false
      say_status :update, "#{GEMINI_CONTEXT} (imports AGENTS.md)", :green
    end

    # Whether Gemini CLI is already set to read AGENTS.md as a context file.
    def gemini_reads_agents?
      path = File.join(destination_root, ".gemini/settings.json")
      data = File.exist?(path) ? parse_json(File.read(path)) : nil
      context = data.is_a?(Hash) ? data["context"] : nil
      context.is_a?(Hash) && Array(context["fileName"]).include?("AGENTS.md")
    end

    # Claude Code's entries (a copy the upsert may write into).
    def claude_hooks
      JSON.parse(JSON.generate(CLAUDE_HOOKS))
    end

    # Cursor's entries: Write is its file-edit tool type (the payload is
    # read leniently, and the hook stays silent when it finds no path);
    # stop answers with a message Cursor continues the turn with.
    def cursor_hooks
      { "postToolUse" => { "command" => "#{HOOK_SCRIPT} cursor", "matcher" => "Write", "timeout" => 120 },
        "stop" => { "command" => "#{HOOK_SCRIPT} cursor stop", "timeout" => 120 } }
    end

    # Codex's entries: PostToolUse on apply_patch, the tool Codex edits
    # files with, and Stop.
    def codex_hooks
      command = codex_hook_command
      status = { "timeout" => 120, "statusMessage" => "poetry check" }
      { "PostToolUse" => { "matcher" => "apply_patch",
                           "hooks" => [{ "type" => "command", "command" => "#{command} codex", **status }] },
        "Stop" => { "hooks" => [{ "type" => "command", "command" => "#{command} codex stop", **status }] } }
    end

    # Gemini CLI's entries: AfterTool on its two file-writing tools, and
    # AfterAgent, which fires once a turn after the final response. Its
    # timeouts are in milliseconds, and it runs a hook with the project's
    # folder in GEMINI_PROJECT_DIR.
    def gemini_hooks
      command = %("$GEMINI_PROJECT_DIR"/#{HOOK_SCRIPT})
      edit = { "name" => "poetry-check", "type" => "command", "command" => "#{command} gemini",
               "timeout" => 120_000 }
      stop = { "name" => "poetry-check-stop", "type" => "command", "command" => "#{command} gemini stop",
               "timeout" => 120_000 }
      { "AfterTool" => { "matcher" => "write_file|replace", "hooks" => [edit] }, "AfterAgent" => { "hooks" => [stop] } }
    end

    # Codex runs a hook from wherever its session was started, so the
    # command finds the script from the repository root, as Codex's own
    # guide does; the app's place inside the repository is written in.
    # With no repository the path is the plain one.
    def codex_hook_command
      prefix, status = Open3.capture2("git", "-C", destination_root.to_s, "rev-parse", "--show-prefix",
                                      err: File::NULL)
      return HOOK_SCRIPT unless status.success?

      %("$(git rev-parse --show-toplevel)/#{prefix.strip}#{HOOK_SCRIPT}")
    rescue SystemCallError
      HOOK_SCRIPT
    end

    # Upserts an editor's hook entries, one under each hooks.<event>. An
    # earlier poetry entry is replaced where it stood (an install from
    # before the hook took its editor's name, or one with other
    # arguments), other hooks and keys are kept, a file that already says
    # all of it is identical, and a JSONC file is reported and never
    # clobbered. Without the stop gate, the entry for the editor's stop
    # event is left out, and taken out of a file that has it.
    def upsert_hooks(editor, entries, seed: {})
      relative = HOOK_HOMES.fetch(editor).first
      retired = options[:stop_gate] ? [] : [STOP_EVENTS.fetch(editor)]
      entries = entries.except(*retired)
      path = File.join(destination_root, relative)
      unless File.exist?(path)
        created = seed.merge("hooks" => entries.transform_values { |entry| [entry] })
        return create_file(relative, "#{JSON.pretty_generate(created)}\n")
      end

      data = parse_json(File.read(path))
      if data.nil?
        return say_status(:skip, "#{relative} isn't plain JSON (JSONC?) - add the poetry hook by hand",
                          :yellow)
      end

      hooks = (data["hooks"] ||= {})
      events = entries.keys + retired
      unless hooks.is_a?(Hash) && events.all? { |event| hooks[event].nil? || hooks[event].is_a?(Array) }
        return say_status(:skip, "#{relative} has an unexpected hooks shape - add the poetry hook by hand", :yellow)
      end

      before = JSON.generate(data)
      entries.each { |event, entry| hooks[event] = with_poetry_hook(hooks[event] || [], entry) }
      retired.each do |event|
        hooks[event] = without_poetry_hook(hooks[event]) if hooks[event]
        hooks.delete(event) if hooks[event] == []
      end
      return say_status(:identical, relative, :blue) if JSON.generate(data) == before

      write_merged path, data
      say_status :update, "#{relative} (the poetry check hook)", :green
    end

    # A hooks list with poetry's entry in it once: where an earlier one
    # stood, or at the end.
    def with_poetry_hook(list, entry)
      place = list.index { |existing| JSON.generate(existing).include?(HOOK_SCRIPT) } || list.size
      kept = without_poetry_hook(list)
      kept.insert([place, kept.size].min, entry)
    end

    # A hooks list without poetry's entries. A group that held another
    # hook beside poetry's keeps that hook; a group left empty goes.
    def without_poetry_hook(list)
      list.filter_map do |existing|
        next existing unless existing.is_a?(Hash)
        next (existing unless existing["command"].to_s.include?(HOOK_SCRIPT)) unless existing["hooks"].is_a?(Array)

        handlers = existing["hooks"].reject { |handler| JSON.generate(handler).include?(HOOK_SCRIPT) }
        existing.merge("hooks" => handlers) unless handlers.empty?
      end
    end

    # Writes a file this run merged into. Thor's actions hold back on a
    # pretend run by themselves; a plain write has to do the same.
    def write_merged(path, data)
      File.write(path, "#{JSON.pretty_generate(data)}\n") unless options[:pretend]
    end

    # Every poetry-owned identifier the installed gems ship (core + any
    # registered manifest), sorted for a stable file.
    def poetry_identifiers
      Poetry::Core::Stimulus::Manifest.catalog.keys.sort
    end

    # Writes the Stimulus LSP config, creating or merging the ignored identifiers.
    def upsert_stimulus_lsp(relative)
      path = File.join(destination_root, relative)
      identifiers = poetry_identifiers
      unless File.exist?(path)
        create_file relative, "#{JSON.pretty_generate(stimulus_lsp_config(identifiers))}\n"
        return
      end

      data = parse_json(File.read(path))
      return say_status(:skip, "#{relative} isn't plain JSON - add poetry's identifiers by hand", :yellow) if data.nil?

      options = (data["options"] ||= {})
      ignored = Array(options["ignoredControllerIdentifiers"])
      missing = identifiers - ignored
      return say_status(:identical, relative, :blue) if missing.empty?

      options["ignoredControllerIdentifiers"] = (ignored + missing).uniq.sort
      options["ignoredAttributes"] = Array(options["ignoredAttributes"])
      data["updatedAt"] = Time.now.utc.iso8601
      write_merged path, data
      say_status :update, "#{relative} (+#{missing.size} poetry controller identifiers)", :green
    end

    # A fresh Stimulus LSP config ignoring the identifiers.
    def stimulus_lsp_config(identifiers)
      now = Time.now.utc.iso8601
      { "version" => STIMULUS_LSP_VERSION, "createdAt" => now, "updatedAt" => now,
        "options" => { "ignoredControllerIdentifiers" => identifiers, "ignoredAttributes" => [] } }
    end

    # nil for anything we can't safely round-trip. JSONC comments are detected
    # BEFORE parsing: some json versions silently accept `//`/`/* */` and would
    # then drop the comments on re-serialize - poetry never clobbers a config it
    # can't preserve. Plain JSON has no slash outside its strings, so a slash
    # left once they are taken out is a comment's, wherever it stands; a glob
    # or an address inside a string is none.
    def parse_json(text)
      return nil if text.gsub(/"(?:[^"\\]|\\.)*"/, "").include?("/")

      JSON.parse(text)
    rescue JSON::ParserError
      nil
    end

    # One snippet per main component helper (poetry_<name>), driven by the
    # committed registry so it never drifts from the shipped catalog. A block
    # form for components that compose via slots; inline for atoms. The primary
    # enum (variant, else the first declared one) becomes a choice tab-stop, so
    # the completion only offers values that actually exist.
    def snippets
      registry = YAML.safe_load_file(Poetry::Ui.root.join("config/component_registry.yml"))
      registry.fetch("components").keys.sort.to_h do |path|
        name = path.delete_prefix("poetry/ui/").tr("/", "_")
        component = registry.fetch("components").fetch(path)
        [
          "poetry #{name.tr("_", " ")}",
          { "prefix" => "poetry_#{name}", "scope" => "erb",
            "body" => snippet_body(name, component), "description" => "poetry #{humanize(name)} component" }
        ]
      end
    end

    # One snippet's body: a block form when the component has slots.
    def snippet_body(name, component)
      call = "poetry_#{name}#{enum_argument(component)}"
      if Array(component["slots"]).any?
        ["<%= #{call} do |c| %>", "\t$0", "<% end %>"]
      else
        "<%= #{call} %>$0"
      end
    end

    # `(variant: :${1|a,b,c|})` for the primary enum, or "" when the component
    # declares none. Enums come from BOTH the styles DSL (variant/size) and
    # options (tag/orientation/...); a declared `variant` wins.
    def enum_argument(component)
      enums = (Array(component["styles"]) + Array(component["options"])).select { |o| o["variants"] }
      chosen = enums.find { |o| o["name"] == "variant" } || enums.first
      return "" unless chosen

      "(#{chosen["name"]}: :${1|#{Array(chosen["variants"]).join(",")}|})"
    end

    # A snake_case name as capitalized words.
    def humanize(name)
      name.split("_").map(&:capitalize).join(" ")
    end
  end
end
