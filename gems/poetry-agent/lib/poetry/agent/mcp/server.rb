# frozen_string_literal: true

require "json"
require "mcp"
require "active_support/notifications"

module Poetry
  module Agent
    # The MCP server projecting the component contract
    # over Model Context Protocol so an agent in Claude Code / Cursor queries
    # the LIVE registry and runs the linter as a tool. Thin - it projects the
    # surfaces already built (Registry + LlmsText + Check), never a second
    # source. Read-only, progressive-disclosure (brief|detailed|full), and
    # verdict-returning (check returns per-finding pass/fail).
    #
    # Two transports, one server, on the official `mcp` gem: the gem speaks
    # JSON-RPC 2.0, negotiates the protocol version, validates a call's
    # arguments against the tool's schema and serves Streamable HTTP; this
    # class owns the roster and the tools. Newline-delimited JSON-RPC over
    # stdio is the `poetry-agent` exe ({Server#serve}); POST JSON-RPC over
    # HTTP is {HTTP}, for the same-origin `/mcp` mount in-page bridges read.
    # {Server#handle} is a pure request->response function (testable without
    # either transport); {Bundled} is the one assembly both transports share;
    # {Server#mcp} is the gem's server, open to a host's own tools.
    #
    # v1 is the read/verify surface. The heavier roadmap - verify_screen
    # running the eval gate array, component:// artifact resources, tag
    # browsing, SSE streaming - is maturity-gated and NOT in this cut.
    module MCP
      # The latest MCP protocol revision this server negotiates (the gem's); a
      # client asking for an older supported revision is answered in that one.
      PROTOCOL_VERSION = ::MCP::Configuration::LATEST_HANDSHAKE_PROTOCOL_VERSION
      # The serverInfo payload returned by the initialize handshake.
      SERVER_INFO = { "name" => "poetry-agent", "version" => Poetry::Agent::VERSION }.freeze

      # Tools that answer a blank brief with guidance of their own (the
      # block catalog, what to send) rather than a pass; their schemas
      # mark nothing required, so the gem lets the blank call through.
      TOLERATES_BLANK = %w[compose build_page].freeze

      # The tool roster the server advertises (tools/list): MCP Tool-shaped
      # definitions, read-only by construction.
      TOOLS = [
        {
          "name" => "compose",
          "description" => "CALL THIS FIRST for every brief, before writing any ERB. Give it the task " \
                           "text; it routes to the right starting point: a matching vetted block " \
                           "(returns the full source to adapt in place - the known winning path for " \
                           "pages) or the matching components for single-component work. Composing a " \
                           "page from scratch when a block matched is the known losing path.",
          "inputSchema" => {
            "type" => "object",
            "properties" => {
              "brief" => { "type" => "string",
                           "description" => "the task text, verbatim (a sentence is enough)" }
            }
          },
          "annotations" => { "readOnlyHint" => true }
        },
        {
          "name" => "build_page",
          "description" => "The GUIDED build for a whole SCREEN/page/dashboard - use this over " \
                           "compose when the job is a full page. Give the intent verbatim; it runs a " \
                           "five-step workflow and each call returns ONE step plus the exact next call: " \
                           "probe (host setup) -> plan (page architecture: section order, states, edge " \
                           "cases) -> direct (theme-derived creative direction) -> snippets (the block/" \
                           "components to start from) -> verify (the executable check gate). The workflow " \
                           "is DONE only on a PASS from check - a real verdict, not a claim. Omit step to " \
                           "start; the entry routes by your verb (review/harden stay read-only). " \
                           "Out-of-order steps are answered, never refused.",
          "inputSchema" => {
            "type" => "object",
            "properties" => {
              "intent" => { "type" => "string",
                            "description" => "the page you are building, verbatim (a sentence is enough)" },
              "step" => { "type" => "string", "enum" => %w[probe plan direct snippets verify],
                          "description" => "the workflow step to run; omit to start at the routed entry" },
              "source" => { "type" => "string",
                            "description" => "verify step only: the ERB you built, to run through check" }
            }
          },
          "annotations" => { "readOnlyHint" => true }
        },
        {
          "name" => "list_components",
          "description" => "List every poetry component (name, helper, one-line surface). Start here " \
                           "AFTER compose has routed the brief; then describe_component for the full " \
                           "contract.",
          "inputSchema" => { "type" => "object", "properties" => {} },
          "annotations" => { "readOnlyHint" => true }
        },
        {
          "name" => "describe_component",
          "description" => "The contract for one component. detail: brief (summary), detailed " \
                           "(+ options/variants/slots), full (+ Stimulus wiring + agent rules).",
          "inputSchema" => {
            "type" => "object",
            "properties" => {
              "name" => { "type" => "string", "description" => "component name, e.g. button or command_dialog" },
              "detail" => { "type" => "string", "enum" => %w[brief detailed full], "default" => "detailed" }
            },
            "required" => ["name"]
          },
          "annotations" => { "readOnlyHint" => true }
        },
        {
          "name" => "check",
          "description" => "Lint ERB source against the poetry contracts WITHOUT rendering - unknown " \
                           "components/options/variants/wiring, raw and arbitrary colors (inline styles too), the " \
                           "! modifier, fake buttons (an inert element with onclick or role=button), icon names, " \
                           "enum values, " \
                           "typed-slot props, helper/setter arity, yield-less blocks, setter keywords, " \
                           "required content blocks, required slots a call never set, and any-of " \
                           "contracts (Button's visible content, Command's accessible name). Returns a " \
                           "verdict and findings. Run this as the LAST action after the final edit - " \
                           "an edit after your last check is unverified. Pass path: (or paths:) for a " \
                           "file you have written - one short call however long the page - or source: " \
                           "for markup that is not in a file yet.",
          "inputSchema" => {
            "type" => "object",
            "properties" => {
              "path" => { "type" => "string",
                          "description" => "a template in the app, from its root " \
                                           "(app/views/orders/index.html.erb)" },
              "paths" => { "type" => "array", "items" => { "type" => "string" },
                           "description" => "several templates, each from the app's root" },
              "source" => { "type" => "string", "description" => "ERB template source, when there is no file" }
            }
          },
          "annotations" => { "readOnlyHint" => true }
        },
        {
          "name" => "list_blocks",
          "description" => "List the vetted composed-screen blocks (name, title, composed components). " \
                           "compose(brief) routes to the right one automatically; browse here when " \
                           "you want the full catalog, then describe_block for source.",
          "inputSchema" => { "type" => "object", "properties" => {} },
          "annotations" => { "readOnlyHint" => true }
        },
        {
          "name" => "describe_block",
          "description" => "One block's contract AND its full ERB source, ready to adapt - the " \
                           "boot-free equivalent of `bin/rails g poetry:block <name>`.",
          "inputSchema" => {
            "type" => "object",
            "properties" => {
              "name" => { "type" => "string", "description" => "block name, e.g. data-index or app-shell" }
            },
            "required" => ["name"]
          },
          "annotations" => { "readOnlyHint" => true }
        },
        {
          "name" => "list_recipes",
          "description" => "List the installable recipes - multi-file payloads beyond components " \
                           "(skill bundles, scaffold template sets, screen slices) served by the " \
                           "poetry registry. Install one with `bin/rails g poetry:add <name>` or " \
                           "any shadcn-compatible client.",
          "inputSchema" => { "type" => "object", "properties" => {} },
          "annotations" => { "readOnlyHint" => true }
        },
        {
          "name" => "find_icon",
          "description" => "Which icon means this? Give what the icon should stand for (\"delete\", " \
                           "\"warning\", \"send message\") or part of a name, and get the names in the " \
                           "active icon set that answer it, best first, each with the words it is filed " \
                           "under. Call it before writing poetry_icon(name:) for a name you have not " \
                           "seen in this catalog: check rejects a name the set does not have.",
          "inputSchema" => {
            "type" => "object",
            "properties" => {
              "query" => { "type" => "string",
                           "description" => "what the icon should mean, in a word or two, or part of its name" },
              "limit" => { "type" => "integer", "minimum" => 1, "maximum" => 50, "default" => 8,
                           "description" => "the most names to return" }
            },
            "required" => ["query"]
          },
          "annotations" => { "readOnlyHint" => true }
        },
        {
          "name" => "get_skill",
          "description" => "A poetry Claude Code skill served at runtime - for hosts where " \
                           "the installed .claude/skills files are absent (hosted agents, sessions " \
                           "that never ran the generator). name: poetry (component usage, generated " \
                           "from this registry), poetry-design (page-composition taste), or " \
                           "poetry-component (authoring app-owned components). Returns " \
                           "SKILL.md plus the file index; pass file: to fetch one reference " \
                           "(e.g. references/forms.md). The installed skills are the same text - " \
                           "when .claude/skills/poetry exists, read it there instead.",
          "inputSchema" => {
            "type" => "object",
            "properties" => {
              "name" => { "type" => "string", "enum" => %w[poetry poetry-design poetry-component],
                          "default" => "poetry" },
              "file" => { "type" => "string",
                          "description" => "one skill file, e.g. references/deciding.md " \
                                           "(omit for SKILL.md + the file index)" }
            }
          },
          "annotations" => { "readOnlyHint" => true }
        },
        {
          "name" => "guidance",
          "description" => "Curated composition guidance, per topic: 'deciding' = the " \
                           "which-component decision tree (interaction model first). The same " \
                           "text the installed usage skill carries - reach it here when the " \
                           "skill is not installed.",
          "inputSchema" => {
            "type" => "object",
            "properties" => {
              "topic" => { "type" => "string", "description" => "guidance topic; currently: deciding" }
            },
            "required" => ["topic"]
          },
          "annotations" => { "readOnlyHint" => true }
        },
        {
          "name" => "report_gap",
          "description" => "The library lacked something this task needed: a component, a variant, an option " \
                           "or a block, or its documentation was wrong. Describe it and get back a link that " \
                           "opens a prefilled issue. Nothing is sent from here: show the link to the person " \
                           "you are working for, who decides whether to file it. Call it after you have " \
                           "worked around the gap, never instead of finishing the task.",
          "inputSchema" => {
            "type" => "object",
            "properties" => {
              "summary" => { "type" => "string",
                             "description" => "the gap in one line, e.g. Badge has no warning variant" },
              "kind" => { "type" => "string", "enum" => Poetry::Agent::GapReport::KINDS, "default" => "other" },
              "component" => { "type" => "string", "description" => "the component or block it concerns, if any" },
              "wanted" => { "type" => "string", "description" => "what the task needed, in a sentence or two" },
              "workaround" => { "type" => "string", "description" => "what you did instead" }
            },
            "required" => ["summary"]
          },
          "annotations" => { "readOnlyHint" => true }
        },
        {
          "name" => "screenshot",
          "description" => "A picture of a page of the running app, to look at what you built: pass the page's " \
                           "path (/orders). The app has to be running (bin/dev), and only this machine's own app " \
                           "is photographed. The picture is the window: pass a taller height to see further " \
                           "down. check proves a screen renders; a picture shows how it reads, so look before " \
                           "you call a screen done.",
          "inputSchema" => {
            "type" => "object",
            "properties" => {
              "path" => { "type" => "string",
                          "description" => "the page's path on the app (/orders), or its whole address " \
                                           "on this machine" },
              "width" => { "type" => "integer", "description" => "the window's width in pixels (default 1024)" },
              "height" => { "type" => "integer", "description" => "the window's height in pixels (default 768)" }
            },
            "required" => ["path"]
          },
          "annotations" => { "readOnlyHint" => true }
        }
      ].freeze

      # The server: constructed with the registry root (and the host's helper
      # names, so check knows the group/provider helpers - though the
      # registry's own "helpers" section now carries those boot-free).
      # icon_names: the active icon set's names, so the check tool validates
      # icon values by membership, not just shape. Everything read is the
      # live committed registry.
      #
      # @example Serve the committed registry over stdio
      #   Poetry::Agent::MCP::Server.from_registry("registry").serve
      class Server
        # skills: skill name => a zero-arg callable returning the skill's
        # {relative path => content} file map (the get_skill tool).
        # Lazy because the usage skill is generated from the registry on
        # first fetch - server boot stays instant.
        #
        # @param root [String, Pathname] the registry root
        # @param helpers [Array<String>, nil] the full set of valid poetry_* helper names;
        #   nil derives it from the registries
        # @param icon_names [Array<String>, nil] the active icon set's names, for icon-value checks
        # @param icon_aliases [Hash{String => String}, nil] the active set's old names => current
        #   names, so check warns on a renamed icon instead of rejecting it
        # @param icon_tags [Hash{String => Array<String>}, nil] the active set's names => the
        #   words each icon is filed under, which find_icon searches by meaning
        # @param icon_hint [String, nil] what the active set says it does not draw (brand marks)
        # @param skills [Hash{String => #call}] skill name => a zero-arg callable returning
        #   the skill's file map (see above)
        # @param app_root [String, nil] the host app directory (Dir.pwd for the exe)
        # @param recipes [Array<Hash>] registry-item summaries from the owning gem
        # rubocop:disable Metrics/ParameterLists
        def self.from_registry(root, helpers: nil, icon_names: nil, skills: {}, app_root: nil, recipes: [],
                               icon_aliases: nil, icon_tags: nil, icon_hint: nil)
          # rubocop:enable Metrics/ParameterLists
          from_registries([root], helpers: helpers, icon_names: icon_names, skills: skills, app_root: app_root,
                                  recipes: recipes, icon_aliases: icon_aliases, icon_tags: icon_tags,
                                  icon_hint: icon_hint)
        end

        # Several registry roots as one catalog (Registry.merged: later
        # roots win a path collision, block templates resolve to absolute
        # paths): the gems' published registries and, when the app
        # committed its own with `bin/rails poetry:registry`, the app's -
        # its components then describe, check and compose like a gem's.
        #
        # @param roots [Array<String, Pathname>] the registry roots, later ones winning a path collision
        # @param helpers [Array<String>, nil] the full set of valid poetry_* helper names;
        #   nil derives it from the registries
        # @param icon_names [Array<String>, nil] the active icon set's names, for icon-value checks
        # @param icon_aliases [Hash{String => String}, nil] the active set's old names => current
        #   names, so check warns on a renamed icon instead of rejecting it
        # @param icon_tags [Hash{String => Array<String>}, nil] the active set's names => the
        #   words each icon is filed under, which find_icon searches by meaning
        # @param icon_hint [String, nil] what the active set says it does not draw (brand marks)
        # @param skills [Hash{String => #call}] skill name => a zero-arg callable returning
        #   the skill's file map (see above)
        # @param app_root [String, nil] the host app directory (Dir.pwd for the exe)
        # @param recipes [Array<Hash>] registry-item summaries from the owning gem
        # rubocop:disable Metrics/ParameterLists
        def self.from_registries(roots, helpers: nil, icon_names: nil, skills: {}, app_root: nil, recipes: [],
                                 icon_aliases: nil, icon_tags: nil, icon_hint: nil)
          # rubocop:enable Metrics/ParameterLists
          given = { helpers: helpers, icon_names: icon_names, skills: skills, app_root: app_root, recipes: recipes,
                    icon_aliases: icon_aliases, icon_tags: icon_tags, icon_hint: icon_hint }
          committed = Poetry::Core::Registry.merged(roots, source_root: roots.first)
          # The app's own components declare their helpers in source
          # (`helper :name`); a boot-free scan of app_root's component files
          # adds those names to the valid set, so the check tool agrees with
          # `bin/rails poetry:check` that the helper exists (their option
          # contracts are only known to the booted check).
          helper_entries = (committed.helpers || {}).dup
          # Only for an app that never committed its registry: once the
          # file exists it is the truth (helpers, contracts), not the scan.
          if app_root && !Poetry::Core::Registry.published_at?(app_root)
            Poetry::Core::HostComponents.declared_helpers(root: app_root).each { |name| helper_entries[name] ||= {} }
          end
          helpers = (helpers + mapped_helpers(committed.entries)).uniq if helpers
          # The app's own poetry_* helper methods (app/helpers, boot-free):
          # valid names with contracts of their own, whether or not the
          # registry is committed - no registry lists a helper method.
          host_helpers = app_root ? Poetry::Core::HostComponents.helper_methods(root: app_root) : nil
          icons = icon_names && Poetry::Core::Icons::Finder.new(names: icon_names, aliases: icon_aliases || {},
                                                                tags: icon_tags || {}, hint: icon_hint)
          catalog = Poetry::Core::Check::Catalog.new(committed.entries, helpers: helpers,
                                                                        helper_entries: helper_entries,
                                                                        icon_names: icon_names,
                                                                        icon_aliases: icon_aliases,
                                                                        helper_args: committed.helper_args,
                                                                        host_helpers: host_helpers,
                                                                        icon_finder: icons)
          # The server re-reads these roots when one of their files changes
          # (see #refreshed_by): the same call again, with what it was given.
          new(entries: committed.entries, catalog: catalog, blocks: committed.blocks || {},
              root: committed.source_root.to_s, skills: skills, app_root: app_root, recipes: recipes, icons: icons)
            .refreshed_by(Sources.new(roots: roots, app_root: app_root)) { from_registries(roots, **given) }
        end

        # The helper each entry names, so an explicit helper list never
        # hides another root's components (an entry without one has no
        # helper to map).
        #
        # @param entries [Hash{String => Hash}] registry entries by path
        def self.mapped_helpers(entries)
          entries.filter_map { |path, entry| Poetry::Core::Registry.helper_for(path, entry) }
        end

        # app_root: the HOST app directory (where `bundle exec poetry-agent`
        # runs, i.e. Dir.pwd), so build_page's probe/direct steps can read
        # the app's config/theme. nil => the host is not inspected and those
        # steps degrade gracefully; the registry read (root) is unaffected.
        # recipes: registry-item SUMMARIES (content-free) from the owning
        # gem's RecipeItems projection - the exe passes them so this class
        # stays poetry-ui-free.
        #
        # @param entries [Hash{String => Hash}] registry entries by path
        # @param catalog [Poetry::Core::Check::Catalog] the check catalog over those entries
        # @param blocks [Hash] the block recipes keyed by name, as the registry's blocks section lists them
        # @param root [String, nil] the registry root, for boot-free source reads
        # @param skills [Hash{String => #call}] skill name => a zero-arg callable returning the skill's file map
        # @param app_root [String, nil] the host app directory (see above)
        # @param recipes [Array<Hash>] registry-item summaries (see above)
        # @param icons [Poetry::Core::Icons::Finder, nil] the active icon set's finder, or nil
        #   for a bundle with no icon set (find_icon then says so)
        def initialize(entries:, catalog:, blocks: {}, root: nil, skills: {}, app_root: nil, recipes: [], icons: nil) # rubocop:disable Metrics/ParameterLists
          @icons = icons
          @entries = entries
          @catalog = catalog
          @blocks = blocks
          @root = root
          @skills = skills
          @skill_files = {}
          @app_root = app_root
          @recipes = recipes
          @documents = []
        end

        # The three things check can be handed; it needs one.
        CHECK_INPUTS = %w[source path paths].freeze
        # What follows the list of states in a plan. A page was drawn with
        # every step of a checklist "Not started" under a brief that asked
        # for completion states, and lost every vote on it: a state that is
        # named and not drawn is undesigned, and nobody can see it work.
        SHOW_STATES = "Draw them: the sample data holds at least one item in EACH state the brief or this list " \
                      "names (a checklist with a step done and a step not, an inbox with a row unread). A screen " \
                      "drawn all in one state leaves the others undesigned."

        # What find_icon answers in a bundle with no icon set.
        NO_ICON_SET = "find_icon: this bundle has no icon set to search. Add one (gem \"poetry-lucide\" is " \
                      "the default set) and restart the server."
        # What find_icon suggests when nothing answered.
        ICON_HINT = "Say what it draws or what it is used for in one or two plain words (\"trash\", " \
                    "\"delete\", \"arrow left\"); a set files its icons under everyday words."

        # compose routing: the strong-match threshold, and the words
        # too generic to signal a block - connectives, task verbs, and
        # component-anatomy words (title/description/action) every brief
        # uses regardless of scale.
        STRONG_MATCH = 4
        # build_page: the guided workflow's five steps, the themes
        # its probe/direct steps sniff for, and the plan step's match floor
        # (one curated archetype keyword = 2, so 2 is the weakest real hit).
        STEPS = %w[probe plan direct snippets verify].freeze
        # The theme roster build_page's direct step reads.
        THEMES = %w[default vega nova mira rhea maia luma lyra sera].freeze
        # The brief-word -> page-architecture routing table.
        ARCHETYPE_MATCH = 2
        # Tokens compose ignores when scoring a brief.
        STOPWORDS = %w[
          the a an and or with for of to in on at from into by over under this that it its as is are
          be has have should must can will each per when where build create make add show include
          using use page screen view ui app real realistic data
          title titles description descriptions action actions
        ].to_set.freeze

        # The gem's configuration for this server: every request runs inside {#notify}.
        def configuration
          ::MCP::Configuration.new(around_request: method(:notify))
        end

        # The event every request to the server is reported as, for a host
        # that wants to know how its agents use the library.
        EVENT = "request.poetry_agent"

        # Runs one request inside an ActiveSupport::Notifications event.
        # The payload says what was asked and by whom: method ("tools/call"),
        # tool (the tool's name, for a call), client (what the agent named
        # itself in the handshake, when it did) and error (the gem's error
        # kind, when the request failed). A tool's arguments are left out:
        # they can be a whole template.
        #
        # @param data [Hash] what the gem knows of the request, filled in as it runs
        # @return [Object] the request's own result
        # @example Count tool calls by agent
        #   ActiveSupport::Notifications.subscribe("request.poetry_agent") do |event|
        #     StatsD.increment("poetry.tool", tags: ["tool:#{event.payload[:tool]}"]) if event.payload[:tool]
        #   end
        def notify(data, &)
          ActiveSupport::Notifications.instrument(EVENT) do |payload|
            yield
          ensure
            payload.merge!({ method: data[:method], tool: data[:tool_name], client: data[:client],
                             error: data[:error] }.compact)
          end
        end

        # A short name: the default would print every registry entry, every
        # block and every icon the server holds.
        #
        # @return [String]
        def inspect
          "#<#{self.class.name} #{TOOLS.size} tools, #{@entries.size} components>"
        end

        # The gem's server over the roster: JSON-RPC, the protocol
        # negotiation, the argument validation and the transports are its;
        # every tool dispatches here. Public so a host can define its own
        # tools beside Poetry's (an MCP App's among them, see {#apps}).
        #
        # @return [::MCP::Server] the server the transports mount
        def mcp
          @mcp ||= ::MCP::Server.new(name: SERVER_INFO["name"], version: SERVER_INFO["version"],
                                     instructions: @instructions,
                                     capabilities: capabilities, tools: tool_classes,
                                     resources: @documents.map(&:resource),
                                     configuration: configuration).tap do |server|
            server.resources_read_handler(&Apps.reader(@documents)) if @documents.any?
          end
        end

        # Sets what the server tells a client about itself on initialize
        # (see {Instructions}).
        #
        # @param text [String, nil] the instructions, or nil for none
        # @return [self]
        def instructed(text)
          @instructions = text
          @mcp = nil
          self
        end

        # What the server tells a client about itself on initialize.
        #
        # @return [String, nil]
        attr_reader :instructions

        # What a refresh takes from the server assembled anew: everything
        # read from the registries and the app's sources. The instructions,
        # the Apps documents and the gem's own server object stay.
        REFRESHED = %i[@entries @catalog @blocks @root @skills @recipes @icons].freeze

        # Keeps the server current with the files it was assembled from. A
        # server lives as long as an agent's session; before each tool call
        # it asks whether a registry, a controllers manifest or one of the
        # app's component or helper sources changed, and when one did it
        # takes the components, the check's catalog, the blocks, the
        # recipes, the icons and the skills from a server assembled anew.
        # A registry caught half-written, or one that no longer parses,
        # leaves the server answering from its last read, with a line on
        # stderr.
        #
        # @param sources [Sources] the files to watch
        # @yieldreturn [Server] the server assembled anew from those files
        # @return [self]
        def refreshed_by(sources, &assembly)
          @sources = sources
          @assembly = assembly
          @refreshing = Mutex.new
          self
        end

        # Serves MCP Apps beside the roster: each document becomes a
        # `ui://` resource, the server declares the extension, and the
        # host defines the documents' tools on {#mcp}. Call it before the
        # server first serves.
        #
        # @param documents [Array<Apps::Document>] the documents to serve
        # @return [self]
        # @raise [ArgumentError] once the server has served (its capabilities are declared)
        def apps(*documents)
          raise ArgumentError, "add apps before the server first serves" if @mcp

          @documents.concat(documents.flatten)
          self
        end

        # A JSON-RPC 2.0 request hash -> a response hash (or nil for a
        # notification, which gets no reply).
        #
        # @param request [Hash] one parsed JSON-RPC 2.0 request
        # @return [Hash, nil] the response hash, or nil for a notification
        def handle(request)
          response = mcp.handle_json(JSON.generate(request))
          response && JSON.parse(response)
        end

        # The thin stdio loop: newline-delimited JSON-RPC in, replies out.
        # A malformed line yields a parse error, never a crashed server.
        #
        # @param input [IO] where requests arrive, one JSON-RPC message per line
        # @param output [IO] where replies go
        def serve(input: $stdin, output: $stdout)
          input.each_line do |line|
            line = line.strip
            next if line.empty?

            response = mcp.handle_json(line)
            next unless response

            output.puts(response)
            output.flush
          end
        end

        private

        # Tools alone, or tools, resources and the Apps extension once a document is served.
        def capabilities
          @documents.any? ? Apps.capabilities : ::MCP::Server::Capabilities.new.tap(&:support_tools)
        end

        # The roster as the gem's tool classes, each one calling back here
        # with the arguments the gem validated against its schema.
        def tool_classes
          poetry = self
          TOOLS.map do |tool|
            name = tool["name"]
            schema = JSON.parse(JSON.generate(tool["inputSchema"]), symbolize_names: true)
            annotations = { read_only_hint: tool.dig("annotations", "readOnlyHint") }
            ::MCP::Tool.define(name: name, description: tool["description"], input_schema: schema,
                               annotations: annotations) do |**arguments|
              poetry.send(:dispatch, name, arguments.transform_keys(&:to_s))
            end
          end
        end

        # Re-reads the files the server was assembled from when one of them
        # changed since the last tool call (see {#refreshed_by}).
        def refresh
          return unless @sources

          @refreshing.synchronize do
            next unless @sources.changed?

            fresh = @assembly.call
            REFRESHED.each { |name| instance_variable_set(name, fresh.instance_variable_get(name)) }
            @skill_files = {}
          end
        rescue StandardError => e
          warn "poetry-agent: the registries changed and could not be read again (#{e.class}: #{e.message}) - " \
               "still answering from the last read"
        end

        # Runs one tool; a blank required argument answers as a tool error
        # (the gem already refused an absent one or a value off the schema).
        def dispatch(name, arguments)
          refresh
          if !TOLERATES_BLANK.include?(name) && (missing = missing_arguments(name, arguments)).any?
            return tool_content("#{name}: missing required argument#{"s" if missing.size > 1} " \
                                "#{missing.join(", ")} (see tools/list for the schema)", error: true)
          end
          # check reads one of three things, so its schema can require none
          # of them: nothing at all is refused here, as a missing argument is.
          if name == "check" && CHECK_INPUTS.all? { |key| Array(arguments[key]).join.strip.empty? }
            return tool_content("check: missing required argument source, path or paths (see tools/list for " \
                                "the schema)", error: true)
          end
          return screenshot(arguments) if name == "screenshot"

          text =
            case name
            when "compose" then compose(arguments)
            when "build_page" then build_page(arguments)
            when "list_components" then list_components
            when "describe_component" then describe_component(arguments)
            when "check" then check(arguments)
            when "list_blocks" then list_blocks
            when "describe_block" then describe_block(arguments)
            when "list_recipes" then list_recipes
            when "find_icon" then find_icon(arguments)
            when "report_gap" then report_gap(arguments)
            when "get_skill" then get_skill(arguments)
            when "guidance" then guidance(arguments)
            end
          tool_content(text)
        end

        # The tool's declared required arguments that are absent or blank -
        # a wrong key never reaches a tool as an empty value it would pass.
        def missing_arguments(name, arguments)
          tool = TOOLS.find { |candidate| candidate["name"] == name }
          return [] unless tool

          Array(tool.dig("inputSchema", "required")).select { |key| arguments[key].to_s.strip.empty? }
        end

        # --- the tools (project the built surfaces) ---

        def list_components
          @entries.map do |path, entry|
            interactive = entry["controllers"]&.any? ? " [interactive]" : ""
            "- #{title(path)} (#{helper_label(path)})#{interactive}: #{summary(entry)}"
          end.join("\n")
        end

        # The describe_component tool: a component's contract at the requested detail.
        def describe_component(arguments)
          path = resolve(arguments["name"])
          return "no such component: #{arguments["name"].inspect} - call list_components" unless path

          entry = @entries.fetch(path)
          detail = arguments.fetch("detail", "detailed")
          lines = ["# #{title(path)} (#{helper_label(path)})", summary(entry)]
          lines.concat(surface_lines(entry)) if %w[detailed full].include?(detail)
          lines.concat(full_lines(entry)) if detail == "full"
          # The block back-reference: a screen containing this
          # component should start from the vetted composition.
          blocks = @blocks.select { |_name, block| block["components"].include?(title(path)) }.keys
          if blocks.any?
            lines << "- in blocks: #{blocks.join(", ")} - for a screen, start there (describe_block), " \
                     "not from scratch"
          end
          lines.join("\n")
        end

        # The check tool: the lint findings for an ERB source with a PASS or FAIL verdict.
        def check(arguments)
          paths = [arguments["path"], *Array(arguments["paths"])].map(&:to_s).reject(&:empty?)
          return check_files(paths) if paths.any?

          verdict(Poetry::Core::Check.lint(arguments["source"].to_s, catalog: @catalog)) { |finding| "line #{finding.line}" }
        end

        # The check over files of the app: the same run `bin/rails
        # poetry:check` makes, each finding under its file and line. A path
        # is read from the app's root and nowhere else.
        def check_files(paths)
          return "check: this server has no app to read files from - send the template as source:" unless @app_root

          root = Pathname(@app_root).expand_path
          files = paths.map { |path| root.join(path).expand_path }
          named = ->(list) { list.map { |file| file.relative_path_from(root) }.join(", ") }
          outside = files.reject { |file| file.to_s.start_with?("#{root}/") }
          return "check: #{named.call(outside)} is outside the app" if outside.any?

          missing = files.reject(&:file?)
          return "check: no such file in the app: #{named.call(missing)}" if missing.any?

          findings = Poetry::Core::Check::Runner.new(@catalog).run(files.map(&:to_s), root: root.to_s)
          verdict(findings) { |finding| "#{Pathname(finding.file).relative_path_from(root)}:#{finding.line}" }
        end

        # PASS or FAIL with the counts, then each finding at the place the block names.
        def verdict(findings)
          errors = findings.count { |finding| finding.severity == :error }
          report = findings.map do |finding|
            hint = finding.suggestion ? " (did you mean #{finding.suggestion}?)" : ""
            "- [#{finding.severity}] #{yield(finding)}: #{finding.message}#{hint}"
          end
          headline = "#{errors.zero? ? "PASS" : "FAIL"} - #{errors} error(s), #{findings.length - errors} warning(s)"
          ([headline] + report).join("\n")
        end

        # The compose router: the unconditional first move. Measured runs
        # proved advisory prose does not move behavior - the design skill
        # fired in 24/31 arms and composition did not move, while the
        # blocks surface (the one measured composition win, 21-9) sat
        # untouched in 28/31. compose makes blocks the DEFAULT path: one
        # call routes any brief either into a vetted block (source inline,
        # nothing left to decide) or to the matching components. Scoring
        # is deterministic lexical overlap - curated block keywords count
        # double, title/description tokens count once, all over distinct
        # stems (calibrated against the benchmark brief set: page-scale
        # briefs route to their block, single-component briefs stay on the
        # component path).
        def compose(arguments)
          brief = arguments["brief"].to_s.strip
          return "compose needs the brief text - pass the task description verbatim.\n#{list_blocks}" if brief.empty?

          tokens = brief_tokens(brief)
          scored = @blocks.map { |name, entry| [name, entry, block_score(entry, tokens)] }
                          .sort_by { |name, _entry, score| [-score, name] }
          components = matched_components(tokens)
          best = scored.first
          if best && best[2] >= STRONG_MATCH
            block_route(scored, components)
          else
            component_route(scored, components)
          end
        end

        # Distinct stems (crude: trailing-s stripped), so "settings" and
        # "setting" are ONE hit, not a double-counted pair.
        def brief_tokens(brief)
          stems = brief.downcase.scan(/[a-z0-9][a-z0-9_-]+/).map { |token| token.delete_suffix("s") }
          stems.uniq.reject { |stem| stem.length < 3 || STOPWORDS.include?(stem) }.to_set
        end

        # Curated keywords count double; title/description tokens count
        # once. Component names stay OUT of the corpus - a lone-button
        # brief must not route to a block that happens to compose buttons.
        # Distinct stem hits only - repetition is not signal.
        def block_score(entry, tokens)
          keywords = (entry["keywords"] || []).to_set { |word| word.delete_suffix("s") }
          corpus = "#{entry["title"]} #{entry["description"]}"
          corpus_tokens = corpus.downcase.scan(/[a-z0-9][a-z0-9_-]+/)
                                .to_set { |token| token.delete_suffix("s") }
          tokens.sum do |token|
            if keywords.include?(token) then 2
            elsif corpus_tokens.include?(token) then 1
            else 0
            end
          end
        end

        # Component titles fully present in the brief (every underscore part
        # matched: date_picker needs both "date" and "picker").
        def matched_components(tokens)
          @entries.keys.map { |path| title(path) }.select do |name|
            name.split("_").all? { |part| tokens.include?(part.delete_suffix("s")) }
          end.sort.first(8)
        end

        # The compose answer when a block matches strongly: its source and the runners-up.
        def block_route(scored, components)
          name, entry, score = scored.first
          runners = scored.drop(1).select { |_n, _e, s| s.positive? }.first(2)
          lines = ["STRONG BLOCK MATCH (score #{score}): start from `#{name}` and adapt it in place.", "",
                   "# #{entry["title"]} (`#{name}`)", entry["description"],
                   "Composes: #{entry["components"].join(", ")}.",
                   "In an app: `bin/rails g poetry:block #{name}` copies it into app/views/blocks/.",
                   "", "Source (adapt in place - replace the sample content, keep the structure):", "",
                   block_source(entry)]
          if runners.any?
            described = runners.map { |n, e, s| "`#{n}` (#{e["title"]}, score #{s})" }.join(", ")
            lines << ""
            lines << "Runners-up: #{described} - describe_block returns their source."
          end
          matched = components.any? ? " - matched here: #{components.join(", ")}" : ""
          lines << "Fill the gaps with components (describe_component)#{matched}."
          lines << "Finish with the check tool as the LAST action after your final edit."
          lines.join("\n")
        end

        # The compose answer when no block covers the brief: the matched components.
        def component_route(scored, components)
          lines = ["No block covers this brief - component-scale work."]
          lines << if components.any?
                     "Matched components: #{components.map do |name|
                       "#{name} (#{helper_label(path_for(name))})"
                     end.join(", ")} - " \
                       "describe_component for the contracts."
                   else
                     "No component name matched either - list_components for the catalog."
                   end
          if scored.any?
            lines << ""
            lines << "If this grows into a SCREEN, start from a block (describe_block for source):"
            scored.each { |name, entry, _score| lines << "- #{name}: #{entry["title"]} - #{entry["description"]}" }
          end
          lines << "Finish with the check tool as the LAST action after your final edit."
          lines.join("\n")
        end

        # A block's template source without its header comment, or a note when unreadable.
        def block_source(entry)
          Pathname.new(@root).join(entry.fetch("template")).read
                  .sub(/\A<%#\s*poetry:block[^%]*%>\n?/, "").rstrip
        rescue StandardError => e
          "block source unavailable: #{e.message} - use `bin/rails g poetry:block` instead"
        end

        # --- build_page: the guided page workflow ---
        #
        # A stateless state machine: the STEP is carried in the arguments,
        # so #handle stays a pure function and the server stays boot-free -
        # no session storage. Each step response ends with the exact next
        # call. With no step, the entry routes on the intent's VERB:
        # review/harden stay read-only so an audit never becomes an edit;
        # shape plans without probing; implement runs the full sequence.
        def build_page(arguments)
          intent = arguments["intent"].to_s.strip
          return "build_page needs the intent - the page you are building, in a sentence." if intent.empty?

          step = arguments["step"].to_s.strip
          return route_entry(intent) if step.empty?

          run_step(step, intent, arguments)
        end

        # The request-mode router: resolve the mode from the verb BEFORE
        # acting. Only a clear review/harden/shape
        # verb diverts; a page description with no verb is an implement.
        def request_mode(intent)
          text = intent.downcase
          return :review if text.match?(/\b(review|audit|assess|evaluate|inspect|critique)\b/)
          return :harden if text.match?(/\b(harden|a11y|accessib\w*|tighten|secure|polish)\b/)
          if text.match?(/\b(plan|shape|architect|outline|sketch|wireframe)\b/) &&
             !text.match?(/\b(build|create|make|implement|generate|scaffold|add)\b/)
            return :shape
          end

          :implement
        end

        # The build_page entry by request mode: review, harden, shape or implement.
        def route_entry(intent)
          case request_mode(intent)
          when :review then review_route(intent)
          when :harden then harden_route
          when :shape then shape_entry(intent)
          else implement_entry(intent)
          end
        end

        # The implement banner followed by the probe step.
        def implement_entry(intent)
          banner = ["GUIDED BUILD - mode: implement.",
                    "Steps: probe -> plan -> direct -> snippets -> verify; each ends with the next call.",
                    "DONE means a PASS from the check tool (an executable verdict), never a claim.", "", ""]
          banner.join("\n") + run_step("probe", intent, {})
        end

        # The shape banner followed by the plan step.
        def shape_entry(intent)
          banner = ["GUIDED BUILD - mode: shape (planning only, no host changes).",
                    "You asked to shape, not build - here is the architecture; call step: \"snippets\" " \
                    "when you want source.", "", ""]
          banner.join("\n") + run_step("plan", intent, {})
        end

        # The read-only answer for a review request.
        def review_route(intent)
          ["REQUEST MODE: review - staying read-only (an audit does not become an edit).",
           "I will not enter the build sequence to review. To assess existing markup:",
           "- run the `check` tool with the ERB source (verdict + findings), or `bin/rails poetry:check`;",
           "- the visual/a11y critique: get_skill(name: \"poetry-design\", file: \"references/audit.md\");",
           "- wrong-component calls: guidance(topic: \"deciding\").", "",
           %(To BUILD instead, re-call with a build verb, e.g. "build #{intent}".)].join("\n")
        end

        # The read-only answer for a harden request.
        def harden_route
          ["REQUEST MODE: harden - read-only recon, no edits from here.",
           "Hardening runs the same executable gate, not a rewrite:",
           "- `check` the current ERB for contract violations (verdict + findings);",
           "- get_skill(name: \"poetry-design\", file: \"references/audit.md\") for the a11y + slop pass;",
           "- fix through tokens/variants/DESIGN.md, never per-instance CSS; re-run check as the LAST action.",
           "", "To build a NEW page instead, re-call with a build verb."].join("\n")
        end

        # One build_page step by name (the gem refuses a name off the
        # schema's enum before the call reaches here).
        def run_step(step, intent, arguments)
          case step
          when "probe" then framed(1, "PROBE (host setup)", probe_body, "plan")
          when "plan" then framed(2, "PLAN (page architecture)", plan_body(intent), "direct")
          when "direct" then framed(3, "DIRECT (creative direction)", direct_body, "snippets")
          when "snippets" then framed(4, "SNIPPETS (start-from source)", snippets_body(intent), "verify")
          when "verify" then verify_body(arguments)
          end
        end

        # A step's body framed with its number, label and the next call.
        def framed(number, label, body, nxt)
          ["STEP #{number}/5 - #{label}", "", body, "",
           %(NEXT -> call build_page again with step: "#{nxt}" (same intent).)].join("\n")
        end

        # Step 1: host doctor. Reads what it can from @app_root and degrades
        # gracefully (the plan step never depends on it). Also the JS-channel
        # fail-fast: a bundler present without the controllers channel
        # leaves interactive components inert.
        def probe_body
          root = @app_root
          return probe_no_host unless root && File.directory?(root)

          lines = [host_config_line(root), theme_line(detect_theme(root)), css_mode_line(root)]
          lines.concat(js_pipeline_lines(root))
          lines.join("\n")
        end

        # The probe answer when no host app is visible.
        def probe_no_host
          ["Host app not visible (run `bundle exec poetry-agent` from the app dir for setup checks).",
           "Probe would read: installed components + declared overrides (config/poetry_components.yml),",
           "the installed theme, css_mode, icon set, and importmap-vs-bundler. Assume a standard",
           "poetry install and continue - the plan step does not depend on this."].join("\n")
        end

        # The probe line for the host's poetry config.
        def host_config_line(root)
          cfg = read_host_yaml(File.join(root, "config", "poetry_components.yml"))
          return "poetry config: config/poetry_components.yml not found - run `bin/rails g poetry:install`." unless cfg

          installed = (cfg["components"] || {}).size
          overrides = (cfg["overrides"] || {}).size
          "poetry config: #{installed} component(s) configured, #{overrides} declared cn-* override(s)."
        end

        # The probe line for the detected theme.
        def theme_line(theme)
          return "theme: not detected - the direct step covers picking one of the nine." unless theme

          "theme: #{theme} (its tokens ARE your creative direction - step 3)."
        end

        # The probe line for the host's CSS mode.
        def css_mode_line(root)
          entry = ["app/assets/tailwind/application.css", "tailwind.config.js", "config/tailwind.config.js",
                   "app/assets/stylesheets/application.tailwind.css"].any? { |rel| host_exist?(root, rel) }
          if entry
            "css_mode: Tailwind entry found - poetry emits Tailwind classes."
          else
            "css_mode: no Tailwind entry detected - poetry can emit raw BEM when css_mode is set."
          end
        end

        # The probe lines for the host's JS pipeline: importmap, bundler, or neither.
        def js_pipeline_lines(root)
          importmap = host_exist?(root, "config/importmap.rb")
          bundler = %w[vite.config.js vite.config.ts config/vite.json package.json].any? do |rel|
            host_exist?(root, rel)
          end
          if importmap && !bundler
            ["js: importmap - pin poetry's Stimulus controllers so interactive components wire up."]
          elsif bundler
            ["js: a JS bundler is present - poetry's controllers need the @poetry/controllers npm channel",
             "wired, or the interactive components stay inert. Verify the import."]
          else
            ["js: no importmap or bundler detected - poetry's interactive components need one wired."]
          end
        end

        # Step 2: the intent-matched page architecture (the new IP). Same
        # stem tokenization + weighting as the block router, so plan and
        # compose rank an intent the same way.
        def plan_body(intent)
          tokens = brief_tokens(intent)
          scored = Poetry::Core::PageArchitectures.scored(tokens)
          best, best_score = scored.first
          return no_archetype(scored) if best.nil? || best_score < ARCHETYPE_MATCH

          [render_archetype(best, best_score), runners_note(scored)].reject(&:empty?).join("\n")
        end

        # An archetype match as text: its start-from note, sections, states and components.
        def render_archetype(entry, score)
          lines = ["MATCH: #{entry["title"]} (`#{entry["name"]}`) - score #{score}.", entry["purpose"], "",
                   start_from(entry), "", "Section order:"]
          entry["sections"].each { |section| lines << "- #{section}" }
          lines << ""
          lines << "States a real screen handles (not just the happy path):"
          entry["states"].each { |state| lines << "- #{state}" }
          lines << SHOW_STATES
          lines << ""
          lines << "Edge cases that bite:"
          entry["edge_cases"].each { |edge| lines << "- #{edge}" }
          lines << ""
          lines << "Components: #{entry["components"].join(", ")} (describe_component for the contracts)."
          lines.join("\n")
        end

        # The start-from note for an archetype: its block, or composition from components.
        def start_from(entry)
          if entry["block"]
            "Start from block `#{entry["block"]}` - describe_block returns its source; adapt in place " \
              "(the known winning path). Fill gaps with the components below."
          else
            "No single vetted block covers this yet - compose from the components below, applying the " \
              "section order and the five mechanics (get_skill poetry-design references/compose.md)."
          end
        end

        # The nearby archetypes note, or an empty string.
        def runners_note(scored)
          runners = scored.drop(1).select { |_entry, score| score.positive? }.first(2)
          return "" if runners.empty?

          described = runners.map { |entry, score| "`#{entry["name"]}` (#{entry["title"]}, score #{score})" }
          "\nNearby archetypes: #{described.join(", ")}."
        end

        # The answer when no archetype matches strongly.
        def no_archetype(scored)
          near = scored.first(3).map { |entry, _score| entry["name"] }.join(", ")
          ["No archetype strongly matched this intent. The catalog is a SEED " \
           "(#{Poetry::Core::PageArchitectures.all.size} archetypes; it grows toward the ~50 target).",
           "Fall back to `compose` for block/component routing, and the five composition mechanics " \
           "(get_skill poetry-design references/compose.md).",
           "Nearest archetypes if one fits: #{near}."].join("\n")
        end

        # Step 3: theme-derived creative direction. poetry's direction is
        # design-system-constrained by construction - it delegates
        # to the authored per-theme vocabulary rather than restating it.
        def direct_body
          theme = @app_root && detect_theme(@app_root)
          lines = ["poetry's creative direction is THEME-DERIVED, not a freeform trend pick: the installed",
                   "theme's typography, radius, motion, and color vocabulary IS the direction. Coherence is",
                   "the product; range comes from the nine themes + a brand DESIGN.md, not per-page CSS.", ""]
          lines << if theme
                     "Installed theme: `#{theme}`. Build inside its vocabulary - its tokens carry the look."
                   else
                     "No theme detected here. Pick one of the nine at install (`--theme`); each is distinct."
                   end
          lines << "Per-theme vocabulary: get_skill(name: \"poetry-design\", file: \"references/theme.md\")."
          lines << if @app_root && design_md_present?(@app_root)
                     "A DESIGN.md is present - it is the brand-override door on top of the theme; honor it."
                   else
                     "No DESIGN.md here - study a brand into one (poetry-design `study`) to override the theme."
                   end
          lines << "Do NOT add gradients, shadows, or arbitrary colors for 'personality' - that is drift."
          lines.join("\n")
        end

        # Step 4: the concrete source, routed exactly as the compose tool
        # (block match inline, or the matching components). compose already
        # closes with "check as the LAST action", which dovetails into verify.
        def snippets_body(intent)
          ["The source to start from (routed like the compose tool):", "", compose("brief" => intent)].join("\n")
        end

        # Step 5: the executable gate. DONE requires a PASS from the same
        # check tool - not an attestation. This is the structural edge over
        # a workflow whose completion is an LLM's word.
        def verify_body(arguments)
          source = arguments["source"].to_s
          if source.strip.empty?
            return ["STEP 5/5 - VERIFY (the executable gate)", "",
                    "Pass your built ERB as `source` to run check here, or run `bin/rails poetry:check`.",
                    "The workflow is DONE only on a PASS - an edit after your last check is unverified.",
                    %(When ready: build_page(intent: "...", step: "verify", source: "<your ERB>").)].join("\n")
          end

          report = check("source" => source)
          header = if report.start_with?("PASS")
                     "STEP 5/5 - VERIFY: PASS - the guided build is DONE."
                   else
                     "STEP 5/5 - VERIFY: FAIL - not done. Fix the findings and re-run verify."
                   end
          [header, "", report].join("\n")
        end

        # --- host-file probes (best-effort, always graceful) ---

        def read_host_yaml(path)
          return nil unless File.file?(path)

          require "yaml"
          YAML.safe_load_file(path, permitted_classes: [Symbol], aliases: true)
        rescue StandardError
          nil
        end

        # Header sniff for the installed theme: the `.style-<name>` scope the
        # docs switcher uses, or a `poetry theme: <name>` marker. First 4KB
        # is enough; any read error just means "not detected".
        def detect_theme(root)
          %w[app/assets/stylesheets/poetry.css app/assets/stylesheets/application.css
             app/assets/tailwind/application.css app/assets/builds/poetry.css].each do |rel|
            path = File.join(root, rel)
            next unless File.file?(path)

            head = File.read(path, 4096).to_s
            match = head.match(/\bstyle-(#{THEMES.join("|")})\b/) || head.match(/poetry theme:\s*(\w+)/i)
            return match[1] if match
          rescue StandardError
            next
          end
          nil
        end

        # Whether the host has a DESIGN.md in one of its known places.
        def design_md_present?(root)
          %w[DESIGN.md config/DESIGN.md app/assets/DESIGN.md].any? { |rel| host_exist?(root, rel) }
        end

        # Whether a relative path exists under the host root.
        def host_exist?(root, rel)
          File.exist?(File.join(root, rel))
        end

        # The list_blocks tool: one line per block.
        def list_blocks
          return "no blocks in this registry" if @blocks.empty?

          @blocks.map do |name, entry|
            "- #{name}: #{entry["title"]} - #{entry["description"]} " \
              "[composes: #{entry["components"].join(", ")}]"
          end.join("\n")
        end

        # The list_recipes tool: one line per recipe.
        def list_recipes
          return "no recipes in this registry" if @recipes.empty?

          @recipes.map do |recipe|
            targets = recipe["files"].map { |file| file["target"] }.join(", ")
            "- #{recipe["name"]}: #{recipe["title"]} - #{recipe["description"]} [installs: #{targets}]"
          end.join("\n")
        end

        # The report_gap tool: what the task lacked, as a link that opens a
        # prefilled issue. Nothing leaves the server.
        def report_gap(arguments)
          Poetry::Agent::GapReport.new(
            summary: arguments["summary"], kind: arguments.fetch("kind", "other"), component: arguments["component"],
            wanted: arguments["wanted"], workaround: arguments["workaround"]
          ).to_s
        end

        # The find_icon tool: the icon names that answer a description,
        # best first, each with the words it is filed under (the ones that
        # matched ahead of the rest).
        def find_icon(arguments)
          return NO_ICON_SET unless @icons

          query = arguments["query"].to_s.strip
          matches = @icons.find(query, limit: arguments.fetch("limit", Poetry::Core::Icons::Finder::LIMIT))
          return ["No icon answers #{query.inspect}. #{ICON_HINT}", @icons.hint].compact.join(" ") if matches.empty?

          lines = matches.map { |match| icon_line(match) }
          asked = query.downcase.scan(/[a-z0-9]+/)
          named = matches.any? { |match| match[:name].split("-").intersect?(asked) }
          lines << @icons.hint if @icons.hint && !named
          example = matches.first[:name]
          ["#{matches.size} icon#{"s" if matches.size > 1} for #{query.inspect}, best first:", *lines,
           "Render one with poetry_icon(name: #{icon_symbol(example)}). A name with a hyphen is a quoted " \
           "symbol, as in poetry_icon(name: :\"circle-alert\")."].join("\n")
        end

        # One answer: the name, then up to six of its tags (the finder
        # lists the ones that answered first).
        def icon_line(match)
          filed = match[:tags].first(6)
          filed.empty? ? "- #{match[:name]}" : "- #{match[:name]} (filed under: #{filed.join(", ")})"
        end

        # An icon name as the Ruby symbol a template writes.
        def icon_symbol(name) = name.include?("-") ? ":\"#{name}\"" : ":#{name}"

        # Runtime skill delivery: the SAME
        # files `rails g poetry:skill` installs, served over MCP for hosts
        # that cannot write files. SKILL.md alone first - the skill's own
        # progressive-disclosure design; references load one at a time.
        def get_skill(arguments)
          name = arguments["name"] || "poetry"
          loader = @skills[name]
          unless loader
            available = @skills.keys.sort.join(", ")
            listing = available.empty? ? "this host serves none" : "available here: #{available}"
            return "no skill #{name.inspect} - #{listing}. In an app, " \
                   "`bin/rails g poetry:skill` installs them as files instead."
          end

          files = (@skill_files[name] ||= loader.call)
          file = arguments["file"]
          return skill_menu(name, files) unless file

          files.fetch(file) do
            "no file #{file.inspect} in the #{name} skill - files: #{files.keys.sort.join(", ")}"
          end
        end

        # A skill's SKILL.md followed by the menu of its reference files.
        def skill_menu(name, files)
          references = files.keys.reject { |path| path == "SKILL.md" }.sort
          menu = ["", "---", "Files in this skill - fetch one with get_skill(name: #{name.inspect}, " \
                             "file: \"...\"):"]
          references.each { |path| menu << "- #{path}" }
          files.fetch("SKILL.md") + menu.join("\n")
        end

        # Curated guidance topics: the same text the installed
        # usage skill carries, reachable when only the MCP is connected.
        def guidance(arguments)
          topic = arguments["topic"].to_s
          topics = { "deciding" => -> { Poetry::Core::SkillText.deciding_reference } }
          entry = topics[topic]

          return entry.call if entry

          "no such topic: #{topic.inspect} - topics: #{topics.keys.join(", ")}"
        end

        # The describe_block tool: a block's description and source.
        def describe_block(arguments)
          name = arguments["name"].to_s.tr("_", "-")
          entry = @blocks[name]
          return "no such block: #{arguments["name"].inspect} - call list_blocks" unless entry

          source = Pathname.new(@root).join(entry.fetch("template")).read
                           .sub(/\A<%#\s*poetry:block[^%]*%>\n?/, "").rstrip
          ["# #{entry["title"]} (`#{name}`)", entry["description"],
           "Composes: #{entry["components"].join(", ")}.",
           "In an app: `bin/rails g poetry:block #{name}` copies this into app/views/blocks/.",
           "", "Source (adapt freely - the sample content is meant to be replaced):", "", source].join("\n")
        rescue StandardError => e
          "block source unavailable: #{e.message}"
        end

        # --- shared projections ---

        def surface_lines(entry)
          lines = requirement_lines(entry) + property_lines(entry)
          slots = (entry["slots"] || []).map { |slot| slot_summary(slot) }
          lines << "- slots: #{slots.join(", ")}" if slots.any?
          lines
        end

        # The contract lines: the required content, the required slots and the any-of groups.
        def requirement_lines(entry)
          lines = []
          lines << "- content block REQUIRED (#{entry["requires_content"]})" if entry["requires_content"]
          (entry["required_slots"] || {}).each do |setter, hint|
            lines << "- slot REQUIRED: with_#{setter} (#{hint}) - a call without it raises"
          end
          (entry["requires_any"] || []).each do |group|
            lines << "- REQUIRED - #{Poetry::Core::RequiresAny.phrase(group)}"
          end
          lines
        end

        # One line per style and option: its type, variants, requirement, format and description.
        def property_lines(entry)
          (entry["styles"] + entry["options"]).map do |prop|
            facets = []
            facets << prop["variants"].join("|") if prop["variants"]
            facets << "required" if prop["required"] && !prop.key?("default")
            facets << "format: #{prop["format"]}" if prop["format"]
            facets << Poetry::Core::Check::Renames.notice(prop["deprecated"]) if prop["deprecated"]
            suffix = facets.any? ? " (#{facets.join("; ")})" : ""
            description = prop["description"] ? " - #{prop["description"]}" : ""
            "- #{prop["name"]}: #{prop["type"]}#{suffix}#{description}"
          end
        end

        # A slot's name with its facets in parentheses, when it has any.
        def slot_summary(slot)
          facets = slot_facets(slot)
          "#{slot["name"]}#{" (#{facets.join("; ")})" if facets.any?}"
        end

        # A slot's facets: its doc, its types and their keyword convention,
        # the component it renders, and the render-crash seams stated where
        # agents read them - the yieldless setters, the keyword-only setters,
        # the required content and the builders' required slots.
        def slot_facets(slot)
          facets = []
          facets << slot["description"] if slot["description"]
          if slot["types"]
            args = slot["setter_args"]
            convention = args && slot["types"].all? { |type| args[type]&.zero? } ? " - options as keywords" : ""
            facets << "types #{slot["types"].join("|")}#{convention}"
          end
          facets << "takes #{helper_text(slot["component"])} props, not a block" if slot["component"]
          if (yieldless = slot["yieldless"])
            setters = yieldless.map { |name| "with_#{name}" }.join("/")
            facets << "#{setters} #{yieldless.size == 1 ? "yields" : "yield"} NOTHING to the block - no |param|"
          end
          (slot["setter_kwargs"] || {}).each do |setter, keywords|
            facets << "with_#{setter} keywords: #{keywords.map { |keyword| "#{keyword}:" }.join(", ")} ONLY"
          end
          (slot["required_content"] || {}).each do |setter, hint|
            facets << "with_#{setter} REQUIRES a content block (#{hint})"
          end
          (slot["builders"] || {}).each do |setter, surface|
            (surface["required_slots"] || {}).each do |required, hint|
              facets << "each with_#{setter} REQUIRES with_#{required} inside its block (#{hint})"
            end
          end
          facets
        end

        # The full-detail lines of a component: its wiring, parts and tools.
        def full_lines(entry)
          lines = (entry["controllers"] || []).map { |controller| wiring_line(controller) }
          # The styling contract: every data-slot part with its
          # state attributes and var seams, DOM-verified by the
          # part-contract tier - restyle via [data-slot=...], never by
          # guessing at internal markup.
          (entry["parts"] || []).each { |part| lines << part_line(part) }
          # The operate surface: the tools an in-page agent may invoke on a
          # rendered instance once the call opts in (webmcp: "name").
          lines.concat(Poetry::Core::LlmsText.behavior_lines(entry))
          (entry["tools"] || []).each { |tool| lines << tool_line(tool) }
          (entry["agent_rules"] || []).each { |rule| lines << "- RULE: #{rule}" }
          lines
        end

        # One line for a wired controller: its actions, each with the summary
        # the manifest carries beside the code, so an agent writing a
        # data-action knows what it will do.
        def wiring_line(controller)
          docs = Poetry::Core::Stimulus::Manifest.catalog.dig(controller["identifier"], "method_docs") || {}
          actions = (controller["actions"] || []).map do |action|
            docs[action] ? "#{action} (#{docs[action]})" : action
          end
          "- wiring #{controller["identifier"]}: actions #{actions.join(", ")}"
        end

        # The words for a tool's hints: read-only or mutating, then the hints set.
        def tool_hints(tool)
          annotations = tool["annotations"] || {}
          words = [annotations["readOnlyHint"] ? "read-only" : "mutating"]
          words << "untrusted content" if annotations["untrustedContentHint"]
          words << "consequential" if annotations["consequentialHint"]
          words << "debugging" if annotations["debugging"]
          words
        end

        # One line for a component's WebMCP tool: its name, description and parameters.
        def tool_line(tool)
          schema = tool["inputSchema"] || {}
          required = schema["required"] || []
          params = (schema["properties"] || {}).map do |name, spec|
            facets = [spec["type"]]
            facets << "required" if required.include?(name)
            facets << "one of #{spec["enum"].join("|")}" if spec["enum"]
            "#{name} (#{facets.join(", ")})"
          end
          facets = [tool_hints(tool).join(", ")]
          facets << "params: #{params.join(", ")}" if params.any?
          "- tool #{tool["name"]} (#{facets.join("; ")}) - #{tool["description"]} " \
            "[opt in with webmcp: \"name\" on the call; dispatches #{tool["executes"]}]"
        end

        # One line for a component part: its states and vars.
        def part_line(part)
          facets = []
          states = (part["states"] || []).map do |state|
            values = state["values"] ? "=#{state["values"].join("|")}" : ""
            "#{state["attr"]}#{values} (#{state["condition"]})"
          end
          facets << "states: #{states.join("; ")}" if states.any?
          vars = (part["vars"] || []).map { |var| "#{var["name"]} (#{var["description"]})" }
          facets << "vars: #{vars.join("; ")}" if vars.any?
          "- part [data-slot=#{part["name"]}] - #{part["description"]}" \
            "#{" | #{facets.join(" | ")}" if facets.any?}"
        end

        # An entry's description, or its style axes when it has none.
        def summary(entry)
          return entry["description"] if entry["description"]

          styles = entry["styles"].map { |style| style["variants"] ? style["variants"].join("|") : style["name"] }
          styles.empty? ? "no style attributes" : styles.join("; ")
        end

        # name may be the title (button, command_dialog) or the full path.
        # A registry path, a title, or a helper name (the poetry_ convention
        # or an app component's declared helper).
        def resolve(name)
          return name if @entries.key?(name)

          @entries.keys.find { |path| title(path) == name || helper(path) == name }
        end

        # A gem path drops its poetry/<gem>/ prefix; an app path is its own.
        def title(path) = (path.start_with?("poetry/") ? path.split("/").drop(2) : path.split("/")).join("_")
        # The helper the registry names for the entry, nil for an app
        # component that declared none (it renders by class).
        def helper(path) = Poetry::Core::Registry.helper_for(path, @entries[path] || {})
        # The helper to render the entry by, or the class when it has none.
        def helper_text(path) = helper(path) || "render #{@entries.dig(path, "class_name") || path}"
        # The same, the helper in backticks.
        def helper_label(path) = (name = helper(path)) ? "`#{name}`" : helper_text(path)
        # The registry path whose title matches a name, or nil.
        def path_for(name) = @entries.keys.find { |path| title(path) == name }

        # The screenshot tool: the page as an image the client can show the
        # model, and the file it was written to for a client that cannot.
        def screenshot(arguments)
          size = { width: arguments["width"], height: arguments["height"] }.compact
          shot = Poetry::Core::Screenshot.new.take(arguments["path"], **size)
          image = [File.binread(shot.path)].pack("m0")
          ::MCP::Tool::Response.new(
            [{ type: "image", data: image, mimeType: "image/png" },
             { type: "text", text: "#{shot.url} at #{shot.width}x#{shot.height}, saved to #{shot.path}" }]
          )
        rescue Poetry::Core::Screenshot::Error => e
          tool_content(e.message, error: true)
        end

        # A tool result with one text content block, flagged when it is an error.
        def tool_content(text, error: false)
          ::MCP::Tool::Response.new([{ type: "text", text: text }], error: error)
        end
      end
    end
  end
end
