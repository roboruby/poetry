# frozen_string_literal: true

require "yaml"

module Poetry
  # Namespace for poetry's Rails generators and their shared step
  # modules.
  module Generators
    # The host-facing AGENTS.md section: a short, registry-derived
    # pointer layer for coding agents working in the host app - llms.txt
    # stays the catalog, this is the front door to it. Marker-bounded so a
    # re-run refreshes poetry's section without touching anything the host
    # wrote around it.
    #
    # Shared by poetry:install and the standalone poetry:agents (which
    # exists so hosts that must NOT re-run install - e.g. a docs app with a
    # hand-scoped style registry - can still refresh the pointer). NOTE:
    # Thor only registers methods added directly on the generator class as
    # steps, so each generator declares its own public step and calls
    # apply_agents_section.
    #
    # @api private
    module AgentsSection
      BEGIN_MARKER = "<!-- poetry:agents:begin -->"
      END_MARKER = "<!-- poetry:agents:end -->"

      # Writes or refreshes the marker-bounded poetry section in the
      # host's AGENTS.md.
      def apply_agents_section
        path = File.join(destination_root, "AGENTS.md")
        return create_file("AGENTS.md", agents_section) unless File.exist?(path)

        text = File.read(path)
        return append_to_file("AGENTS.md", "\n#{agents_section}") unless text.include?(BEGIN_MARKER)

        # A begin marker needs its end, after it: anything else is a file
        # to fix by hand, never a silent rewrite of nothing.
        first = text.index(BEGIN_MARKER)
        last = text.index(END_MARKER, first)
        if last.nil?
          raise Thor::Error, "AGENTS.md has #{BEGIN_MARKER} without #{END_MARKER} after it - restore the markers, " \
                             "or delete the poetry section and re-run"
        end

        # The first section only (non-greedy), in the file's own line
        # endings; byte-identical is reported as such and left alone.
        newline = text.include?("\r\n") ? "\r\n" : "\n"
        section = agents_section.chomp.gsub("\n", newline)
        pattern = /#{Regexp.escape(BEGIN_MARKER)}.*?#{Regexp.escape(END_MARKER)}/mo
        if text[pattern] == section
          say_status :identical, "AGENTS.md", :blue
        else
          gsub_file "AGENTS.md", pattern, section
        end
      end

      # The marker-bounded section text, registry-derived.
      def agents_section
        <<~MD
          #{BEGIN_MARKER}
          ## Building UI with Poetry (#{agents_component_counts})

          - FIRST MOVE on any UI brief: call the poetry MCP `compose` tool with the
            task text, before writing any ERB. It routes to the matching vetted
            block (source included, adapt in place - the winning path for screens)
            or to the right components. No MCP? `bin/poetry start <the task>` gives
            the same answer from a shell, and `bin/poetry` lists what else it has
            (both come with the poetry-agent gem; with no `bin/poetry` in the app
            yet, or no poetry-agent in its bundle: `bin/rails g poetry:block --list`,
            and start from the closest block). Composing a screen from scratch when a
            block matched is the known losing path.
          - Compose with the `poetry_*` helpers (and the app's own components through
            the helpers they declare with `helper :name`); never hand-write `cn-*`
            classes, raw hex/oklch colors, or off-scale arbitrary values - tokens and
            variants carry the design.
          - An app component written on the DSL declares `helper :name`; that makes it
            first-class on check, llms.txt and the skill. `bin/rails poetry:registry`
            (commit the file) exposes it to the MCP server too; `poetry:verify` fails
            when that file is stale. The app's own Stimulus controllers join the same
            way: `bin/rails poetry:stimulus:manifest` (commit the file) makes them
            validate like Poetry's - `use_stimulus` by Symbol, template wiring in
            check, their API in the registry; generate the manifest BEFORE declaring
            a controller by Symbol (a Symbol not in the manifest fails at class load).
            A controller the reader cannot describe is named in the task output; an
            entry written by hand in the same file is kept across regenerations.
          - Machine catalog: `/poetry/llms.txt` (index + blocks) and `/poetry/llms-full.txt`
            (full contracts + Stimulus wiring: targets / values / actions / events)
            for every component counted above: the charts, motion and island
            components follow poetry-ui's when those gems are bundled.
          - Check comes LAST: `bin/poetry check <the files you wrote>` as the FINAL
            action, after the last edit (unknown components/slots/variants/wiring,
            icon names, enum values, typed-slot props, helper + setter arity,
            yield-less blocks, setter keywords, required content blocks,
            required slots, component templates Herb will not compile,
            did-you-mean, `--json` for JSON; it does not boot the app. No
            `bin/poetry` in the app yet, or no poetry-agent in its bundle:
            `bin/rails poetry:check`.
            `poetry:install` adds the `herb` gem it parses with, unless Rails
            brings it). An edit
            made after your last check is unverified markup - re-run it. Mailer
            templates (`*_mailer/`, the mailer layout) keep their inline colors:
            email has no tokens, so the raw-color rule is quiet there. Values that
            arrive from data meet a runtime tier: an off-list variant or a missing
            required option raises at construction in development and test.
          - Faster: the `poetry` MCP server (`.mcp.json`: command `bundle`, args
            `["exec", "poetry-agent"]`, the poetry-agent gem) serves thirteen tools from the live registry
            with no app boot - `compose`, `build_page`, `list_components`,
            `describe_component`, `check`, `list_blocks`, `describe_block`,
            `list_recipes`, `find_icon` (which icon means this), `get_skill`, `guidance`,
            `report_feedback` (a link that reports what got in the way or could be better; nothing is
            sent), and
            `screenshot` (a picture of a page of the running app: look before you call a screen done);
            with poetry-figma bundled it adds six `figma_*` tools, nineteen in all.
            Prefer `compose` (or `build_page` for a
            whole screen) to start, and its `check` tool when iterating (pass `path:`
            for a file you wrote: one short call however long the page). Wire it
            into the editors in use with `bin/rails g poetry:editor` (MCP
            configs for VS Code / Cursor / Claude Code / Codex / Gemini CLI /
            OpenCode, a paste-block for Claude Desktop / Zed / Devin Desktop /
            RubyMine, plus registry-driven snippets).
          - Browser agents (WebMCP): opt a rendered component into the user's own
            agent with `webmcp: "name"` on the helper call - Combobox, Composer,
            Dialog, Sheet, Drawer, and Tabs declare tools (`describe_component` at `full` lists them);
            declare a form as a tool with `poetry_webmcp_form(tool: { name:,
            description: })` (autosubmit is GET-only). Needs the poetry-agent gem and
            `registerPoetryAgent(application)`; `poetry:check` gates the opt-ins.
          - One visual theme per app (chosen at install with `--theme`); components
            read tokens, never restate them.
          - Component identity: pass `key:` (a record, or a literal string) on any
            Poetry component inside a collection loop, a fragment-cache block, or
            a broadcast partial - keyed ids follow the record across Turbo morph
            reorders and stay stable inside cached fragments, where random ids
            force replacement. `key: record` derives via dom_id (a host `to_key`
            override propagates); explicit `id:` wins outright; repeated NEW
            records need explicit keys. `poetry:check` warns on unkeyed
            components in cache blocks and loops. Full story: the Stable IDs guide on the Poetry docs site.
          - Upgrading Poetry gems: after a `bundle update` that names every
            Poetry gem in the Gemfile (they pin each other to one version),
            re-run `bin/rails g poetry:install` - the vendored token/theme/safelist
            files refresh (the installed theme sticks; `--theme` switches;
            never `--force`: the files it seeds for the app to own - base.css,
            typeset.css, the initializer, `bin/poetry`, the check test, the
            components manifest - are left alone, but for the manifest's
            `editors:` and `ci:` keys),
            new wiring appends, this section and the skills regenerate. Then
            rebuild CSS and run the suite. `bin/rails g poetry:diff` reports
            where copied-in components drift from the installed gems.
          - `bin/rails g poetry:scaffold_templates` retargets the STANDARD
            `rails g scaffold` to emit Poetry-composed views (DataTable index
            with URL state, forms on the Poetry form builder - one `f.input`
            per attribute) plus a matching controller - prefer scaffolding
            over hand-writing CRUD views.
          - Claude Code skills: `poetry` (component contracts by family),
            `poetry-design` (theme / compose / audit / study / figma / paper -
            the taste layer), and `poetry-component` (anatomy / documentation /
            audit - the authoring layer) live under `.claude/skills/` - load
            `poetry` whenever writing ERB, `poetry-design` whenever composing a
            page or screen, BEFORE building (any page task is a design task,
            not only ones that mention design), and `poetry-component` whenever
            authoring or reviewing an app-owned component. Install/refresh:
            `bin/rails g poetry:skill`.
          - Design interop: `bin/rails poetry:design:export` writes this app's
            DESIGN.md (tokens + treatment) for external design skills.
          - Overriding the theme: token-level restyling goes through
            `poetry:design:import` (design-overrides.css) - which also ingests a
            Figma variables export (`bin/rails "poetry:figma:import[export.json]"`)
            or a Paper "Copy theme" (`bin/rails "poetry:paper:import[theme.css]"`),
            dropping any swatch that fails WCAG AA. Host CSS that targets
            theme-owned `cn-*` classes is allowed ONLY as a declared
            override - a dated, reasoned entry under `overrides:` in
            config/poetry_components.yml (`bin/rails poetry:design:overrides`
            reports drift and prints the paste-ready declaration). Declare
            only after the user confirms intent; never declare to skip a fix. A
            kit's own `cn-*` classes are the app's, not overrides - prefix them
            (`cn-acme-*`) and never declare them.
          #{END_MARKER}
        MD
      end

      # The human count line (components + charts + blocks) for the
      # section heading.
      def agents_component_counts
        # Every published registry in the boot (no gem named; a stubbed gem
        # without a registry file simply contributes nothing), the app's
        # own committed registry counted apart.
        # With no app booted (the MCP server sends this text before any
        # boot) the roots are the bundle's, and the app is where the caller
        # says it is.
        booted = defined?(Rails.root) && Rails.root
        app_root = (booted ? Rails.root : agents_app_root).to_s
        roots = booted ? Poetry::Core::Registry.roots : Poetry::Core::Registry.gem_roots(app_root: app_root)
        gem_roots, app_roots = roots.partition { |root| root.to_s != app_root }
        parts = ["#{gem_roots.sum { |root| agents_registry_size(root).to_i }} components"]
        app = app_roots.sum { |root| agents_registry_size(root).to_i }
        # Poetry's own counts are never one; an app's can be.
        parts << "#{app} app component#{"s" unless app == 1}" if app.positive?
        blocks = agents_registry_size(Poetry::Ui.root, section: "blocks")
        parts << "#{blocks} blocks" if blocks&.positive?
        parts.join(" + ")
      end

      # The app's directory when no app is booted; a caller that knows
      # better (the MCP server) defines its own.
      def agents_app_root = Dir.pwd

      # One section's entry count from a gem's committed registry (nil
      # when the gem ships none).
      def agents_registry_size(root, section: "components")
        path = root.join("config/component_registry.yml")
        return nil unless File.exist?(path)

        (YAML.safe_load_file(path)[section] || {}).size
      end
    end
  end
end
