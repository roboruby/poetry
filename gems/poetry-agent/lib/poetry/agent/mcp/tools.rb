# frozen_string_literal: true

# The MCP tool roster, in a file of its own: it requires the kinds of a feedback
# report and nothing else, so the server (mcp/server) and the command line
# (poetry/agent/cli) read one list of tools and cannot disagree.

require_relative "../version"
require_relative "../feedback_report"

module Poetry
  module Agent
    module MCP
      # The hints of a tool that reads and changes nothing. The protocol's
      # defaults for the other three say the opposite of what is true here
      # (destructive, not idempotent, open world), so each is stated: such
      # a tool is safe to call again, and all it touches is the app's own
      # committed files.
      READS = { "readOnlyHint" => true, "destructiveHint" => false, "idempotentHint" => true,
                "openWorldHint" => false }.freeze
      # The hints of the one tool that writes. screenshot saves a picture
      # to the system's temporary folder, the same file for the same page:
      # it adds a file of its own, and photographs this machine's own app.
      SAVES = READS.merge("readOnlyHint" => false).freeze
      # Poetry's tools a hosted server leaves out ({Server#hosted}):
      # screenshot drives the browser on the machine the server runs on,
      # against any page of it, and saves a picture there. The local
      # server an editor starts serves them.
      LOCAL = %w[screenshot].freeze

      # The tool roster the server advertises (tools/list): MCP Tool-shaped
      # definitions. Every tool reads ({READS}) but screenshot ({SAVES}),
      # and none edits the app.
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
          "annotations" => READS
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
          "annotations" => READS
        },
        {
          "name" => "list_components",
          "description" => "List every poetry component (name, helper, one-line surface). Start here " \
                           "AFTER compose has routed the brief; then describe_component for the full " \
                           "contract.",
          "inputSchema" => { "type" => "object", "properties" => {} },
          "annotations" => READS
        },
        {
          "name" => "describe_component",
          "description" => "The contract for one component. detail: brief (summary), detailed " \
                           "(+ options/variants/slots), full (+ Stimulus wiring + agent rules + known problems " \
                           "and their fixes).",
          "inputSchema" => {
            "type" => "object",
            "properties" => {
              "name" => { "type" => "string", "description" => "component name, e.g. button or command_dialog" },
              "detail" => { "type" => "string", "enum" => %w[brief detailed full], "default" => "detailed" }
            },
            "required" => ["name"]
          },
          "annotations" => READS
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
          "annotations" => READS
        },
        {
          "name" => "list_blocks",
          "description" => "List the vetted composed-screen blocks (name, title, composed components). " \
                           "compose(brief) routes to the right one automatically; browse here when " \
                           "you want the full catalog, then describe_block for source.",
          "inputSchema" => { "type" => "object", "properties" => {} },
          "annotations" => READS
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
          "annotations" => READS
        },
        {
          "name" => "list_recipes",
          "description" => "List the installable recipes - multi-file payloads beyond components " \
                           "(skill bundles, scaffold template sets, screen slices) served by the " \
                           "poetry registry. Install one with `bin/rails g poetry:add <name>` or " \
                           "any shadcn-compatible client.",
          "inputSchema" => { "type" => "object", "properties" => {} },
          "annotations" => READS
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
          "annotations" => READS
        },
        {
          "name" => "get_skill",
          "description" => "A poetry Claude Code skill served at runtime - for hosts where " \
                           "the installed .claude/skills files are absent (hosted agents, sessions " \
                           "that never ran the generator). name: poetry (component usage, generated " \
                           "from this registry), poetry-design (page-composition taste), or " \
                           "poetry-component (authoring app-owned components). Returns " \
                           "SKILL.md plus the list of its files; pass file: to fetch one. In the " \
                           "usage skill a component's contract is a file of its own (e.g. " \
                           "references/forms/button.md), a block's source is another " \
                           "(references/blocks/pricing.md), and a family's file " \
                           "(references/forms.md) is an index that names its components' files. " \
                           "The installed skills are the same text - " \
                           "when .claude/skills/poetry exists, read it there instead.",
          "inputSchema" => {
            "type" => "object",
            "properties" => {
              "name" => { "type" => "string", "enum" => %w[poetry poetry-design poetry-component],
                          "default" => "poetry" },
              "file" => { "type" => "string",
                          "description" => "one skill file, e.g. references/forms/button.md " \
                                           "(omit for SKILL.md + the list of files)" }
            }
          },
          "annotations" => READS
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
          "annotations" => READS
        },
        {
          "name" => "report_feedback",
          "description" => "Something about Poetry got in the way of this task, or could be better: " \
                           "something it lacks, wrong documentation, a bug, a wrong check finding, an answer " \
                           "that was wrong or hard to use, or an idea. Describe it and get back a link that " \
                           "opens a prefilled issue. Nothing is sent from here: show the link to the person " \
                           "you are working for, who decides whether to file it. Call it once the task is " \
                           "done or worked around, never instead of finishing the task.",
          "inputSchema" => {
            "type" => "object",
            "properties" => {
              "summary" => { "type" => "string",
                             "description" => "the feedback in one line, e.g. Badge has no warning variant" },
              "kind" => { "type" => "string", "enum" => Poetry::Agent::FeedbackReport::KINDS, "default" => "other",
                          "description" => "the first four are things the library lacks; bug: a component " \
                                           "misbehaves; check: a finding is wrong, or one is missing; tool: " \
                                           "an answer from a tool or a command is wrong or hard to use" },
              "component" => { "type" => "string",
                               "description" => "the component, block, tool or command it concerns, if any" },
              "wanted" => { "type" => "string",
                            "description" => "what the task needed, or what you expected, in a sentence or two" },
              "workaround" => { "type" => "string", "description" => "what you did instead" }
            },
            "required" => ["summary"]
          },
          "annotations" => READS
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
          "annotations" => SAVES
        }
      ].freeze

      # Tools another gem adds when the bundle holds it, each from a file of its own (poetry-figma's Figma
      # tools). A gem the bundle does not hold is passed over; a fault inside a gem's file is not.
      EXTENSIONS = %w[poetry/figma/mcp].freeze

      @added = {}
      @loaded = false

      class << self
        # Adds a tool: its definition, shaped as each of {TOOLS}, and what it answers. The block takes the
        # arguments by name and returns the answer's text; an error it raises is answered as a tool error,
        # with its message.
        #
        # @param definition [Hash]
        # @yieldparam arguments [Hash{String => Object}]
        # @yieldreturn [String]
        # @return [void]
        def add_tool(definition, &answer)
          @added[definition.fetch("name")] = { "definition" => definition, "answer" => answer }
        end

        # The tools other gems added, by name, each gem's file required once.
        #
        # @return [Hash{String => Hash}]
        def added_tools
          unless @loaded
            @loaded = true
            EXTENSIONS.each do |file|
              require file
            rescue LoadError => e
              raise unless e.path == file
            end
          end
          @added
        end
      end
    end
  end
end
