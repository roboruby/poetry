# The single source for what the site documents: both gem registries -
# the same files the gems' CI drift-gates - drive the sidebar, the command
# palette, and the routable slugs. Nothing here is hand-maintained; a new
# component appears in the nav the moment its gem registers it.
#
# @example Every routable docs page
#   DocsCatalog.all.map(&:path)
module Poetry
  module Docs
    class DocsCatalog
      Entry = Struct.new(:slug, :title, :section, :description, :icon, keyword_init: true) do
        # Docs guides are top-level routes (/theming, /typography); the gallery
        # sections nest under their section prefix.
        def path = section == "docs" ? "/#{slug}" : "/#{section}/#{slug}"
      end

      # Chart chrome components documented THROUGH the family pages, not as
      # their own entries.
      CHART_CHROME = %w[container legend_content tooltip_content tooltip_layer].freeze

      # poetry-core's Stimulus controllers, counted from its committed
      # manifest: how many ship and how many dispatch events, the figures the
      # Stimulus guide's and the Core library's descriptions quote.
      def self.core_controller_counts
        @core_controller_counts ||= begin
          manifest = JSON.parse(Poetry::Core.root.join("config/controllers_manifest.json").read)
          { total: manifest.size, dispatching: manifest.count { |_, controller| controller["events"].present? } }
        end
      end

      # Hand-curated guide pages: cross-component content no single registry
      # entry owns. Each has its own controller action; entries here feed the
      # sidebar, the palette, the search index, and the 200-gate.
      DOCS = [
        Entry.new(slug: "installation", title: "Installation", section: "docs", icon: :package,
                  description: "Install and upgrade: what poetry:install wires (idempotent, theme-sticky " \
                               "re-runs), the three ownership tiers, and the poetry:diff copy-in report — " \
                               "the install generator is the upgrade path, not a one-shot."),
        Entry.new(slug: "theming", title: "Theming", section: "docs", icon: :palette,
                  description: "All nine upstream themes: install-time selection with --theme, the " \
                               "docs style switcher mechanism, and the lyra/sera font-pairing story."),
        Entry.new(slug: "typography", title: "Typography", section: "docs", icon: :type,
                  description: "Heading, paragraph, list, table, and inline-text recipes on Poetry " \
                               "tokens — class strings transcribed from upstream at the pin. Fonts " \
                               "ride the theme: the same markup goes mono under lyra, serif under sera."),
        Entry.new(slug: "testing", title: "Testing", section: "docs", icon: :"flask-conical",
                  description: "Test Poetry UIs at the cheapest tier that can catch the bug: wiring " \
                           "asserts on rendered contracts, behavior through the Testing helpers " \
                           "(eleven testers, from poetry_select and poetry_dialog to poetry_composer " \
                           "and poetry_data_table, plus assert_poetry_controllers_registered), " \
                           "and the browser only for what needs a layout engine."),
        Entry.new(slug: "i18n", title: "I18n", section: "docs", icon: :languages,
                  description: "Poetry's interface strings ride I18n keys under poetry.* - override " \
                           "the shipped en.yml per key, add locales with fallbacks, and keep visible " \
                           "copy in your own templates; form labels and errors localize through the " \
                           "model layer."),
        Entry.new(slug: "stimulus", title: "Stimulus", section: "docs", icon: :zap,
                  description: "Compose your own Stimulus controllers with Poetry's: data: keywords merge onto " \
                           "any root or slot, #{core_controller_counts[:dispatching]} of Poetry's " \
                           "#{core_controller_counts[:total]} controllers dispatch namespaced events, your markup " \
                           "drives Poetry's actions, use_stimulus declares wiring in a subclass, a Poetry " \
                           "behavior composes into your own controller, and a re-registered identifier " \
                           "extends a controller in JavaScript - poetry:check and the registration guard " \
                           "cover every rung."),
        Entry.new(slug: "where-state-lives", title: "Where State Lives", section: "docs", icon: :"map-pin",
                  description: "Poetry has no useState: every state a component shows lives where the " \
                           "server, poetry:check, your CSS and the back button can see it. The tiers - " \
                           "the record and the form, the URL, a cookie or localStorage, a reactive " \
                           "template's state, attributes on the element - each with the component that " \
                           "ships it, and what a Turbo morph does to each."),
        Entry.new(slug: "themes", title: "Theme Builder", section: "docs", icon: :palette,
                  description: "Build a theme on the page: a base theme, a neutral palette, a primary color " \
                               "(a preset or your own) and a radius, previewed on real components. The " \
                               "contrast gate the import runs holds every pair at 4.5:1 or says what it moved; " \
                               "copy the CSS, download the DESIGN.md, or hand an agent the prompt that " \
                               "imports it."),
        Entry.new(slug: "troubleshooting", title: "Troubleshooting", section: "docs", icon: :"life-buoy",
                  description: "Problems as you see them, each with its fix and the check that catches it: " \
                               "styles that vanish under the watcher, controllers that never start, a policy " \
                               "that refuses style attributes, a missing reset, a class that loses to a " \
                               "variant, shared token names, and every component's known problems."),
        Entry.new(slug: "forms", title: "Form Builder", section: "docs", icon: :pencil,
                  description: "The model-bound FormBuilder: form_with(builder:) + f.input for one-call " \
                               "fields - label, value, errors, aria, and validation attributes all derived " \
                               "from the object; type inference into Poetry's vocabulary, f.association, " \
                               "and the poetry_form -> simple_form i18n chain."),
        Entry.new(slug: "uploads", title: "Uploads", section: "docs", icon: :upload,
                  description: "File drop with Active Storage: FileInput's dropzone takes files by drop, " \
                               "picker and paste within accept, size and count limits; direct uploads run " \
                               "at submit (Rails' flow) or as files land, with progress, retry and remove; " \
                               "poetry_attachment_for renders an attachment through analysis and variants, " \
                               "with Hot Cell's failures as states, and Turbo broadcasts move the chips."),
        Entry.new(slug: "pagination", title: "Pagination", section: "docs", icon: :"chevrons-left-right",
                  description: "Pagination through the gem you already use: bin/rails g " \
                               "poetry:pagination installs a host-owned adapter for kaminari, pagy " \
                               "(v43+), or will_paginate - existing paginate / poetry_pagy_nav / " \
                               "will_paginate calls render Poetry's nav. This page's examples run " \
                               "live on all three gems."),
        Entry.new(slug: "deferred", title: "Deferred Regions", section: "docs", icon: :timer,
                  description: "poetry_deferred(src:) — Turbo owns the loading physics (lazy fetches " \
                               "on visibility, so hidden Tabs panels and HoverCards defer for free); " \
                               "Poetry owns the states: a Skeleton placeholder and a retryable error card."),
        Entry.new(slug: "optimistic-forms", title: "Optimistic Forms", section: "docs", icon: :zap,
                  description: "poetry_optimistic_form — the predicted result paints on submit as a " \
                               "server-authored Turbo Stream; the server corrects only on rejection " \
                               "(morph refresh). One vocabulary for prediction and truth, plus the " \
                               "204/no-redirect server contract."),
        Entry.new(slug: "recipes", title: "Recipes", section: "docs", icon: :package,
                  description: "Multi-file payloads beyond components: skill bundles, the scaffold " \
                               "template set, and screen slices (controller + view + test, " \
                               "blocks pulled as dependencies) - installable with bin/rails g " \
                               "poetry:add <name> or any shadcn-compatible registry client."),
        Entry.new(slug: "community", title: "Community components", section: "docs", icon: :users,
                  description: "Components, blocks and restyles beyond the gems, each reviewed and installed " \
                               "by name with bin/rails g poetry:add @poetry/<name>: its screenshot, its " \
                               "options, its origin and its license on a page of its own."),
        Entry.new(slug: "community-items", title: "Using community items", section: "docs", icon: :"package-open",
                  description: "What a community item is, what bin/rails g poetry:add @poetry/<name> writes and " \
                               "records, how a component, a block and a restyle are used, how items are named, " \
                               "and what reviewed-not-audited means."),
        Entry.new(slug: "community-updates", title: "Updating community items", section: "docs", icon: :"refresh-cw",
                  description: "See what a registry changed in an item you installed and take it without losing an " \
                               "edit: bin/rails g poetry:diff reports each file against its install record and the " \
                               "registry, and bin/rails g poetry:update replaces what you have not edited."),
        Entry.new(slug: "community-publishing", title: "Publishing components", section: "docs", icon: :upload,
                  description: "Serve your own components from a registry at your own address: the item " \
                               "format, the registries: entry an app adds, private registries, versions, and " \
                               "how items reach the Poetry registry."),
        Entry.new(slug: "page-agent", title: "Page Agent", section: "docs", icon: :bot,
                  description: "Experimental: the operator-register demo. This site embeds page-agent (pinned, " \
                               "opt-in, bring-your-own key) configured with Poetry's operator " \
                               "register - watch a GUI agent operate the components, and see which " \
                               "tasks succeed through ARIA alone."),
        Entry.new(slug: "agent-skills", title: "Agent Skills", section: "docs", icon: :"graduation-cap",
                  description: "The installable skills catalog: what each skill teaches, served live " \
                               "with a discovery index (agentskills.io schema, sha256 digests) so " \
                               "npx skills, a curl one-liner, or bin/rails g poetry:skill drops the " \
                               "same SKILL.md set into any agent's skills directory."),
        Entry.new(slug: "editors", title: "Editors", section: "docs", icon: :code,
                  description: "bin/rails g poetry:editor wires Poetry's MCP server and registry-driven " \
                               "snippets into the editors a Rails team uses (Claude Code, Cursor, VS Code, " \
                               "Codex, Gemini CLI, OpenCode; a paste-block for Claude Desktop, Zed, Devin " \
                               "Desktop and RubyMine): safe MCP-config upserts, a per-editor matrix, a .herb.yml " \
                               "for the Herb toolchain, and the Figma / Paper design-tool token bridges."),
        Entry.new(slug: "api", title: "API Reference", section: "docs", icon: :braces,
                  description: "The Ruby and JS surface, generated from the gems' source " \
                               "documentation: component options, slots, and style axes on each " \
                               "gallery page, plus per-gem pages for the base classes, DSLs, " \
                               "helpers, supporting gems, and the Stimulus controller suite."),
        Entry.new(slug: "data-table", title: "Data Table", section: "docs", icon: :"table-2",
                  description: "The server-driven table: DataTable::State.from_params with a " \
                           "sortable: whitelist, URL-state sorting, filtering and pagination, " \
                           "row selection, and sticky headers - a full controller-to-view recipe."),
        Entry.new(slug: "caching", title: "Caching", section: "docs", icon: :database,
                  description: "Fragment-caching Poetry safely: the version-keyed cache recipe, and " \
                           "why unkeyed fragments go silently stale across component upgrades."),
        Entry.new(slug: "stable-ids", title: "Stable IDs", section: "docs", icon: :hash,
                  description: "Poetry ids are unique per render by default - what that means for " \
                           "fragment caches, Turbo morph and ETags, and the id: token contract " \
                           "that pins them when identity matters."),
        Entry.new(slug: "engines", title: "Rails Engines", section: "docs", icon: :blocks,
                  description: "Reusable engines built on Poetry ship views as Ruby and ERB with zero " \
                           "CSS - the host's theme styles every mounted engine, so one retheme " \
                           "command restyles the whole application, engines included. The recipe: " \
                           "gemspec dependency, host layout, the tailwindcss-rails engines wiring, " \
                           "the subclass pair for engine-owned component styling, and your own " \
                           "components on the DSL: helper :name makes them first-class on " \
                           "poetry:check, llms.txt and the skill."),
        Entry.new(slug: "herb", title: "Herb and ReActionView", section: "docs", icon: :sprout,
                  description: "Rails 8.2 compiles HTML templates through Herb. What Poetry guarantees " \
                           "under it, under ReActionView and with slots, how poetry:check holds your " \
                           "own components to the same bar, and where reactive templates and Poetry " \
                           "components meet today."),
        Entry.new(slug: "accessibility", title: "Accessibility", section: "docs", icon: :accessibility,
                  description: "What Poetry guarantees by construction - required accessible names, " \
                           "Field-chain aria wiring, native form participation, overlay focus - " \
                           "and the keyboard and screen-reader checklist for verifying your app."),
        Entry.new(slug: "cli", title: "Command Line", section: "docs", icon: :terminal,
                  description: "bin/poetry: one front door to what Poetry answers from a terminal - where to " \
                               "begin a page, what a component takes, the linter's verdict - for an agent " \
                               "with a shell and no MCP connection, and for a person. JSON on every " \
                               "command, an exit status of 0 or 1, and error codes that only grow."),
        Entry.new(slug: "mcp-server", title: "MCP Server", section: "docs", icon: :plug,
                  description: "The boot-free MCP server behind agent workflows: what each of its " \
                           "thirteen tools does and when an agent reaches for it, how a client is " \
                           "told to use them, and how it fits with llms.txt and the installable skills."),
        Entry.new(slug: "webmcp", title: "WebMCP", section: "docs", icon: :"mouse-pointer-click",
                  description: "Your components' tools, registered with the user's own browser agent: " \
                           "opt a rendered Combobox, Composer, Dialog, Drawer, Sheet, or Tabs into WebMCP with " \
                           "one keyword, " \
                           "declare a form as a tool with no JavaScript, and try both live on this page."),
        Entry.new(slug: "ag-ui", title: "AG-UI Relay", section: "docs", icon: :activity,
                  description: "Bring an AG-UI agent into your Rails app: run its endpoint, fold the " \
                           "event stream into a transcript, relay every change as a versioned Turbo " \
                           "Stream, let the page's components answer the agent's tool calls, and " \
                           "pause on interrupts - the full host recipe."),
        Entry.new(slug: "a2ui", title: "A2UI Surfaces", section: "docs", icon: :"layout-template",
                  description: "Render agent-generated UI with your own components: fold A2UI " \
                           "messages into surfaces, v0.9 and v1.0 side by side, render them as forms, " \
                           "stream updates that keep their state, turn a submission into the spec's " \
                           "action, run the catalog's functions and checks on the server and in the " \
                           "browser, and call the agent's own functions."),
        Entry.new(slug: "mcp-apps", title: "MCP Apps", section: "docs", icon: :"app-window",
                  description: "Both sides of MCP Apps. Your screens inside Claude's chat: serve " \
                           "Poetry-rendered documents as the ui:// resources of your app's own MCP " \
                           "server, answer tool calls with server-rendered fragments the page applies " \
                           "by region, and let the page call your tools, post to the chat and follow " \
                           "the host's theme. And other servers' apps in your own page, in a " \
                           "sandboxed frame, per user."),
        Entry.new(slug: "figma", title: "Figma", section: "docs", icon: :"pen-tool",
                  description: "Your app's components in Figma as real component sets and variables, " \
                           "and a designer's work back as token edits, overrides and ERB: " \
                           "bin/poetry figma and the MCP tools for the developer, the plugin's panel " \
                           "for the designer.")
      ].freeze

      # The interaction demos are the one hand-curated section: full-page
      # machinery (server round trips, streaming, cross-chart sync) that no
      # single registry component owns.
      # Pages that are served and linked from nowhere: not the sidebar, the
      # palette, the search index, the site index for agents or the sitemap.
      # A page lives here while it waits for a decision to publish it; move
      # its entry into DOCS (and a sidebar group) to list it.
      UNLISTED = [
        Entry.new(slug: "evals", title: "Evals", section: "docs", icon: :"flask-conical",
                  description: "What happens when an agent builds the same screen with Poetry and with plain " \
                               "Tailwind: every judged run stored so far, with the uncertainty its sample size " \
                               "allows, the checks each side passed, and what the numbers can and cannot say.")
      ].freeze

      DEMOS = [
        Entry.new(slug: "chat-replay", title: "Chat Replay", section: "demos",
                  description: "A scripted AI conversation replayed through the REAL streaming " \
                               "pipeline - Poetry::Ui::Chat's deterministic frames arriving as " \
                               "versioned Turbo Stream morphs into MessageScroller: token-paced " \
                               "text, a tool call flipping loading to done, and a human-in-the-loop " \
                               "approval where the pause is a form and the continuation is the " \
                               "stream after your decision. No model, no key, same bytes every run."),
        Entry.new(slug: "agui-relay", title: "AG-UI Relay", section: "demos",
                  description: "A scripted AG-UI agent's event stream - text deltas, reasoning, a " \
                               "backend tool call whose app the page hosts, shared state, a frontend tool call " \
                               "that asks first, an " \
                               "interrupt, a subagent - relayed by poetry-agent as versioned Turbo Streams " \
                               "into MessageScroller. The tabs component on the page executes the agent's " \
                               "tool call through the registrar once you approve it; the interrupt is " \
                               "answered as a URL decision. No model, no key, same bytes every run."),
        Entry.new(slug: "mcp-app", title: "MCP App", section: "demos",
                  description: "A Poetry screen served as an MCP App by this site's own MCP server, " \
                               "hosted by this site's own host: the page calls show_plans through the " \
                               "host, the frame loads the document into the sandbox and fills from the " \
                               "fragment, a Choose button calls the app-only tool from inside the page " \
                               "through the host's endpoint, the frame goes fullscreen or into the corner " \
                               "without reloading, and the bridge's traffic is logged both ways. The same " \
                               "document renders in Claude Desktop."),
        Entry.new(slug: "a2ui-surface", title: "A2UI Surface", section: "demos",
                  description: "A2UI surfaces rendered by poetry-agent: the spec's basic catalog and " \
                               "Poetry's own catalog rendered on the server as forms, a v0.9 surface beside " \
                               "the v1.0 ones, and a fourth streamed " \
                               "progressively - the surface, its components, its data - as versioned Turbo " \
                               "Streams. Submit a surface and read the action message the agent receives, " \
                               "then watch the scripted agent's reply stream into place. No model, no key, " \
                               "same bytes every run."),
        Entry.new(slug: "interactive", title: "Interactive Filter", section: "demos",
                  description: "Upstream's interactive blocks are useState filters. Here the filter " \
                               "is a real form: submitting re-renders the chart on the server and Turbo " \
                               "swaps it in. Switch the traffic dataset and the chart morphs between " \
                               "renders; switch the period and the entrance replays instead."),
        Entry.new(slug: "live", title: "Live Streaming", section: "demos",
                  description: "The server renders the first frame complete; a ticker then streams a " \
                               "sliding window through the payload-script channel and the client kernel " \
                               "redraws — zero further server round trips. Hover while it runs: the " \
                               "tooltip keeps serving fresh values."),
        Entry.new(slug: "sync", title: "Synced Tooltips", section: "demos",
                  description: "Two charts share one sync group. Hover or arrow-key either chart and " \
                               "both tooltips follow the same index, without a client chart library."),
        Entry.new(slug: "window", title: "Brush & Zoom", section: "demos",
                  description: "A year of data behind the window mechanism: drag the brush handles (or " \
                               "the window body) to slice it, drag a range on the plot to zoom in, " \
                               "double-click to reset. A drag is never the only way: the handles and " \
                               "the window answer the arrow keys, a press on the strip brings the " \
                               "window there, and three buttons zoom in, zoom out and show everything. " \
                               "Everything recomputes client-side.")
      ].freeze

      class << self
        # The slug a registry key has in a gallery section, or nil for a key
        # that has no page of its own (the chart chrome). The catalog and the
        # changelog, which reads registries from earlier releases, both
        # derive addresses here.
        #
        # @param section [String] components, charts, motion or blocks
        # @param key [String] the registry key (poetry/ui/alert_dialog), a block's slug for blocks
        # @return [String, nil]
        def slug_for(section, key)
          case section
          when "components" then key.split("/")[2..].join("-").tr("_", "-")
          when "charts"
            name = key.split("/").last
            name.delete_suffix("_chart").tr("_", "-") unless CHART_CHROME.include?(name)
          when "motion" then key.split("/").last.tr("_", "-")
          when "blocks" then key
          else raise ArgumentError, "no gallery section #{section.inspect}"
          end
        end

        def components
          @components ||= registry_components(Poetry::Ui.root).map do |key, entry|
            slug = slug_for("components", key)
            Entry.new(slug: slug, title: titleize(slug), section: "components",
                      description: entry["description"])
          end.sort_by(&:slug)
        end

        def charts
          @charts ||= registry_components(Poetry::Charts.root).filter_map do |key, entry|
            next unless (slug = slug_for("charts", key))

            Entry.new(slug: slug, title: "#{titleize(slug)} Chart", section: "charts",
                      description: entry["description"])
          end.sort_by(&:slug)
        end

        # The poetry-motion effects, one page each at /motion/<slug>.
        def motion
          @motion ||= registry_components(Poetry::Motion.root).map do |key, entry|
            slug = slug_for("motion", key)
            Entry.new(slug: slug, title: titleize(slug), section: "motion", description: entry["description"])
          end.sort_by(&:slug)
        end

        def demos = DEMOS

        def docs = DOCS

        # The pages no surface lists (see UNLISTED).
        def unlisted = UNLISTED

        # The sidebar's guide sections. Order within a section is the display
        # order; Agent stays last in AI Native while it is experimental.
        DOC_SECTIONS = {
          "Get Started" => %w[installation theming themes typography testing i18n stimulus where-state-lives editors api
                              troubleshooting],
          "Community" => %w[community community-items community-updates community-publishing],
          "Advanced" => %w[accessibility forms uploads pagination data-table deferred optimistic-forms caching stable-ids
                           engines
                           herb figma],
          "AI Native" => %w[mcp-server cli webmcp agent-skills recipes ag-ui a2ui mcp-apps page-agent]
        }.freeze

        # DOC_SECTIONS resolved to entries. Raises when the section map and
        # DOCS drift (a new guide page must be placed in a section, or it
        # silently vanishes from the sidebar).
        def doc_sections
          @doc_sections ||= begin
            by_slug = docs.index_by(&:slug)
            sectioned = DOC_SECTIONS.values.flatten
            missing = sectioned - by_slug.keys
            unplaced = by_slug.keys - sectioned
            raise "doc_sections references unknown slugs: #{missing.join(", ")}" if missing.any?
            raise "guide pages missing from DOC_SECTIONS: #{unplaced.join(", ")}" if unplaced.any?

            DOC_SECTIONS.transform_values { |slugs| slugs.map { |slug| by_slug.fetch(slug) } }
          end
        end


        # The component catalog grouped by function - the landing page's
        # Components flyout. Order within a group is the display order.
        COMPONENT_GROUPS = {
          "Forms" => %w[field field-group field-separator fieldset file-input input input-group
                        input-otp label native-select number-field questionnaire search-field
                        sensitive-input textarea],
          "Pickers & selection" => %w[autocomplete calendar checkbox combobox date-field date-picker date-time-field
                                      radio-group select slider switch tag-group time-field toggle
                                      toggle-group],
          "Overlays & menus" => %w[alert-dialog command command-dialog context-menu dialog drawer
                                   dropdown-menu hover-card menubar popover sheet tooltip],
          "Actions & navigation" => %w[breadcrumb button button-group inbox-link link navigation-menu pagination
                                       sidebar tabs toolbar],
          "Layout & structure" => %w[accordion aspect-ratio card carousel collapsible resizable
                                     scroll-area separator],
          "Data display" => %w[avatar badge clipboard-text code-block data-table icon item kbd
                               metadata-list reorderable-list sparkline stat table timeline tree typeset],
          "Feedback & status" => %w[alert deferred empty meter progress skeleton spinner toast
                                    toast-trigger toaster],
          "Chat & streaming" => %w[attachment bubble citation composer markdown marker message message-scroller
                                   sources trace]
        }.freeze

        # COMPONENT_GROUPS resolved to entries. Raises when the group map and
        # COMPONENTS drift (a new component must be placed in a group, or it
        # silently vanishes from the landing flyout).
        def component_groups
          @component_groups ||= begin
            by_slug = components.index_by(&:slug)
            grouped = COMPONENT_GROUPS.values.flatten
            missing = grouped - by_slug.keys
            unplaced = by_slug.keys - grouped
            raise "component_groups references unknown slugs: #{missing.join(", ")}" if missing.any?
            raise "components missing from COMPONENT_GROUPS: #{unplaced.join(", ")}" if unplaced.any?

            COMPONENT_GROUPS.transform_values { |slugs| slugs.map { |slug| by_slug.fetch(slug) } }
          end
        end

        # The /api reference pages: one per gem with a committed YARD export
        # (data/api/*.json - regenerated by docs:api_reference).
        def apis
          @apis ||= ApiReference.slugs.map do |slug|
            Entry.new(slug: slug, title: ApiReference.meta(slug)["title"], section: "api",
                      description: ApiReference.meta(slug)["description"])
          end
        end

        # The blocks gallery: registry-driven like components - the
        # blocks section of poetry-ui's registry is the roster, so a new block
        # appears in the nav, palette, and 200-gate the moment the gem ships it.
        def blocks
          @blocks ||= blocks_meta.map do |slug, entry|
            Entry.new(slug: slug, title: entry["title"], section: "blocks",
                      description: entry["description"])
          end.sort_by(&:slug)
        end

        # The raw registry entry (template path, composed components) for one
        # block - the block page reads the real source through it.
        def block_meta(slug) = blocks_meta[slug]

        def find(section, slug)
          list = { "charts" => charts, "motion" => motion, "demos" => demos, "blocks" => blocks,
                   "api" => apis }.fetch(section, components)
          list.find { |entry| entry.slug == slug }
        end

        # The library pages - one per gem in the family, prose-first guides at
        # /libraries/<slug>. Descriptions are the sidebar/palette cards.
        LIBRARIES = [
          Entry.new(slug: "poetry", title: "Poetry", section: "libraries", icon: :feather,
                    description: "The umbrella gem: one gem \"poetry\" installs the engine, the components and " \
                               "the default icon set together; charts, motion, islands, the other icon " \
                               "sets, the agent surfaces, extraction, the Simple Form bridge and the " \
                               "Jumpstart Pro installer stay opt-in."),
          Entry.new(slug: "core", title: "Core", section: "libraries", icon: :cpu,
                    description: "The engine gem: the component DSL, design tokens, and " \
                               "#{DocsCatalog.core_controller_counts[:total]} Stimulus " \
                               "primitives poetry-ui is built on - the same public surface you use " \
                               "to build your own component library, styled with Tailwind utilities " \
                               "or a stable BEM class contract."),
          Entry.new(slug: "ui", title: "UI", section: "libraries", icon: :"layout-dashboard",
                    description: "The component catalog: #{COMPONENT_GROUPS.values.sum(&:size)} accessible components rendered server-side " \
                               "from Ruby helpers, with nine themes in the gem, copy-in ownership " \
                               "via poetry:add, testing helpers, and a full agent surface."),
          Entry.new(slug: "charts", title: "Charts", section: "libraries", icon: :"chart-line",
                    description: "Nine chart families computed in Ruby and shipped as finished SVG in " \
                               "the initial HTML - valid in print, PDF, email, and without " \
                               "JavaScript, with live streaming, fit-to-frame layout, and a frozen " \
                               "chart-spec for BYO engines."),
          Entry.new(slug: "motion", title: "Motion", section: "libraries", icon: :"wand-sparkles",
                    description: "Animated effects whose finished state the server renders: an engine that " \
                               "loads only when an element asks, one motion policy for reduced motion and " \
                               "the Turbo cache, and ten behaviors to compose into your own controllers."),
          Entry.new(slug: "island", title: "Islands", section: "libraries", icon: :"tree-palm",
                    description: "The declared exception for client-owned state: poetry_island mounts a " \
                               "module from the importmap over a server-rendered shell, handles the Turbo " \
                               "lifecycle once, and hands the state back through a form field. No " \
                               "framework, no bundler."),
          Entry.new(slug: "agent", title: "Agent", section: "libraries", icon: :"radio-tower",
                    description: "The agent-interop gem: the boot-free MCP server and bin/poetry for " \
                               "coding agents, the WebMCP runtime for the person's browser agent, the " \
                               "AG-UI relay and A2UI surfaces for agents inside your app, and MCP Apps " \
                               "in both directions."),
            Entry.new(slug: "simple-form", title: "Simple Form", section: "libraries", icon: :"clipboard-list",
                    description: "The migration bridge from Simple Form: one initializer re-maps " \
                               "f.input onto Poetry fields, so existing forms restyle without a rewrite."),
          Entry.new(slug: "jumpstart-pro", title: "Jumpstart Pro", section: "libraries", icon: :rocket,
                    description: "The Jumpstart Pro installer: one generator re-skins a Jumpstart Pro " \
                               "app's screens with Poetry recreations, installed as app/views overrides."),
          Entry.new(slug: "extract", title: "Extract", section: "libraries", icon: :pipette,
                    description: "Domain-to-theme extraction: point it at a public site and it writes " \
                               "a DESIGN.md plus deterministic Poetry tokens, ready for the " \
                               "AA-gated importer.")
        ].freeze

        def libraries = LIBRARIES

        # The icon-set pages at /icons/<slug> - one per icon library.
        ICONS = [
          Entry.new(slug: "lucide", title: "Lucide", section: "icons",
                    description: "The vendored icon set: 1,890 icons served from the gem, rendered " \
                                 "through poetry_icon with literal-name validation."),
          Entry.new(slug: "tabler", title: "Tabler Icons", section: "icons",
                    description: "poetry-tabler: Tabler's outline and filled icons on Lucide's grid and " \
                                 "stroke, as :tabler and :tabler_filled."),
          Entry.new(slug: "hugeicons", title: "Hugeicons", section: "icons",
                    description: "poetry-hugeicons: Hugeicons' free stroke-rounded set as :hugeicons, " \
                                 "repainted to currentColor."),
          Entry.new(slug: "phosphor", title: "Phosphor", section: "icons",
                    description: "poetry-phosphor: all six Phosphor weights, one library key each."),
          Entry.new(slug: "heroicons", title: "Heroicons", section: "icons",
                    description: "poetry-heroicons: outline, solid, mini and micro, each at its own size."),
          Entry.new(slug: "simple-icons", title: "Simple Icons", section: "icons",
                    description: "poetry-simple_icons: brand logos with their brand names and colours."),
          Entry.new(slug: "solar", title: "Solar", section: "icons",
                    description: "poetry-solar: the Solar Icon Set by 480 Design in six styles, CC BY 4.0 " \
                                 "with the credit inside every svg."),
          Entry.new(slug: "blode", title: "Blode Icons", section: "icons",
                    description: "poetry-blode: outline and filled pairs as :blode and :blode_filled.")
        ].freeze

        def icons = ICONS

        def all = docs + components + charts + motion + blocks + demos + apis + libraries + icons

        # Every listed page by section, in the order the ⌘K palette and the
        # site index for agents (llms.txt) give them: one list, so neither
        # can leave a section out.
        def listing
          { "Guides" => docs, "Libraries" => libraries, "Icons" => icons, "Components" => components,
            "Charts" => charts, "Motion" => motion, "Blocks" => blocks, "Demos" => demos, "API" => apis }
        end

        # The entry served at a path, listed or not, or nil: how a page whose
        # controller sets no entry still finds its own description.
        def find_by_path(path)
          @by_path ||= (all + unlisted).index_by(&:path)
          @by_path[path]
        end

        # The page's <title>: its entry's title, with the kind of page named
        # when another page has the same title (the Pagination guide beside
        # the Pagination component), so no two tabs or search results read
        # alike.
        def page_title(entry)
          return entry.title if all.none? { |other| other.title == entry.title && other.path != entry.path }

          { "docs" => "#{entry.title} guide", "demos" => "#{entry.title} demo" }.fetch(entry.section, entry.title)
        end

        # The component class behind a gallery page - keys the YARD-export
        # lookup for the page's API section.
        def class_name_for(section, slug)
          case section
          when "components" then component_class_names[slug]
          when "charts" then chart_class_names[slug]
          when "motion" then motion_registry_fact(slug, "class_name")
          end
        end

        # The DOM-verified part contract for a gallery page, or nil -
        # feeds the Styling tables on component and chart pages.
        def parts_for(section, slug)
          case section
          when "components" then component_parts[slug]
          when "charts" then chart_parts[slug]
          when "motion" then motion_registry_fact(slug, "parts")
          end
        end

        # The element-level wiring projection (use_stimulus declarations) -
        # rendered as the Wiring table beside the Styling tables.
        def wiring_for(section, slug)
          case section
          when "components" then component_wiring[slug]
          when "charts" then chart_wiring[slug]
          when "motion" then motion_registry_fact(slug, "stimulus")
          end
        end

        # The behaviors a component uses (the registry's behaviors
        # section) - rendered as the Behaviors table beside the Wiring.
        def behaviors_for(section, slug)
          case section
          when "components" then component_behaviors[slug]
          when "charts" then chart_behaviors[slug]
          when "motion" then motion_registry_fact(slug, "behaviors")
          end
        end

        # The problems a host can meet with an entry, each a symptom and its
        # fix (the registry's troubleshooting fact): the page's
        # Troubleshooting section.
        #
        # @param section [String] components, charts or motion
        # @param slug [String]
        # @return [Array<Hash{String => String}>] symptom and fix; empty for none
        def troubleshooting_for(section, slug)
          read = { "components" => :component_entries, "charts" => :chart_entries, "motion" => :motion_entries }[section]
          entry = read && send(read)[slug]
          entry ? Poetry::Core::Troubleshooting.of(entry) : []
        end

        # One controller's manifest entry, or nil for a host identifier.
        def controller_definition(identifier)
          Poetry::Core::Stimulus::Manifest.catalog[identifier]
        end

        # The component's declared agent tools (the registry's tools section) -
        # the operate surface a `webmcp:` instance registers.
        def tools_for(section, slug)
          component_tools[slug] if section == "components"
        end

        # The registry's options and slots for a gallery page, every one the
        # class answers to: those a shared declaration adds (a chart's fit:
        # and with_brush, an effect's spring:) and those a parent class
        # declares (a Sheet's open:) included. The API section fills from
        # them what the YARD export does not carry.
        def registry_api_for(section, slug)
          entries = { "components" => component_entries, "charts" => chart_entries, "motion" => motion_entries }[section]
          entry = entries&.[](slug)
          entry && { "options" => entry["options"] || [], "slots" => entry["slots"] || [] }
        end

        private

        def component_parts
          @component_parts ||= registry_components(Poetry::Ui.root).to_h do |key, entry|
            [ key.split("/")[2..].join("-").tr("_", "-"), entry["parts"] ]
          end
        end

        def component_class_names
          @component_class_names ||= registry_components(Poetry::Ui.root).to_h do |key, entry|
            [ key.split("/")[2..].join("-").tr("_", "-"), entry["class_name"] ]
          end
        end

        def chart_class_names
          @chart_class_names ||= registry_components(Poetry::Charts.root).to_h do |key, entry|
            [ key.split("/").last.delete_suffix("_chart").tr("_", "-"), entry["class_name"] ]
          end
        end

        def component_tools
          @component_tools ||= registry_components(Poetry::Ui.root).to_h do |key, entry|
            [ key.split("/")[2..].join("-").tr("_", "-"), entry["tools"] ]
          end
        end

        def component_wiring
          @component_wiring ||= registry_components(Poetry::Ui.root).to_h do |key, entry|
            [ key.split("/")[2..].join("-").tr("_", "-"), entry["stimulus"] ]
          end
        end

        # One fact of a motion effect's registry entry, by page slug.
        def motion_registry_fact(slug, key)
          motion_entries.dig(slug, key)
        end

        def motion_entries
          @motion_entries ||= registry_components(Poetry::Motion.root).to_h do |path, entry|
            [ path.split("/").last.tr("_", "-"), entry ]
          end
        end

        def component_entries
          @component_entries ||= registry_components(Poetry::Ui.root).to_h do |key, entry|
            [ key.split("/")[2..].join("-").tr("_", "-"), entry ]
          end
        end

        def chart_entries
          @chart_entries ||= registry_components(Poetry::Charts.root).to_h do |key, entry|
            [ key.split("/").last.delete_suffix("_chart").tr("_", "-"), entry ]
          end
        end

        def component_behaviors
          @component_behaviors ||= registry_components(Poetry::Ui.root).to_h do |key, entry|
            [ key.split("/")[2..].join("-").tr("_", "-"), entry["behaviors"] ]
          end
        end

        def chart_behaviors
          @chart_behaviors ||= registry_components(Poetry::Charts.root).to_h do |key, entry|
            [ key.split("/").last.delete_suffix("_chart").tr("_", "-"), entry["behaviors"] ]
          end
        end

        def chart_wiring
          @chart_wiring ||= registry_components(Poetry::Charts.root).to_h do |key, entry|
            [ key.split("/").last.delete_suffix("_chart").tr("_", "-"), entry["stimulus"] ]
          end
        end

        def chart_parts
          @chart_parts ||= registry_components(Poetry::Charts.root).to_h do |key, entry|
            [ key.split("/").last.delete_suffix("_chart").tr("_", "-"), entry["parts"] ]
          end
        end

        def registry_components(root)
          YAML.safe_load_file(root.join("config/component_registry.yml")).fetch("components")
        end

        def blocks_meta
          @blocks_meta ||= YAML.safe_load_file(
            Poetry::Ui.root.join("config/component_registry.yml")
          )["blocks"] || {}
        end

        def titleize(slug)
          slug.split("-").map(&:capitalize).join(" ")
        end
      end
    end
  end
end
