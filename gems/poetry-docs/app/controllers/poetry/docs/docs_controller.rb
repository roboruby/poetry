module Poetry
  module Docs
    class DocsController < ApplicationController
      include MarkdownMirror
      include Pagy::Method

      # Guide pages that ride the shared docs/page template: their mirrors are
      # the generic gallery projection (header + example sources).
      EXAMPLE_GUIDES = %w[typography deferred pagination forms optimistic_forms].freeze

      def index
      end

      # The root llms.txt: the whole site indexed for agents, served at the
      # conventional root address.
      def llms
        render plain: DocsMarkdown.site_index, content_type: "text/markdown"
      end

      def installation
      end

      def editors
      end

      def community_items
      end

      def community_updates
      end

      def community_publishing
      end

      def testing
      end

      def i18n
      end

      def stimulus
      end

      def where_state_lives
      end

      def troubleshooting
      end

      def accessibility
      end

      def caching
      end

      def uploads
      end

      def engines
      end

      def herb
      end

      def stable_ids
      end

      def data_table
      end

      # The Command Line page is made from the command line's own manifest:
      # its tables are the commands, the jobs still done through Rails and
      # the error codes, as bin/poetry itself lists them.
      def cli
        require "poetry/core/cli"
        @manifest = Poetry::Core::CLI.manifest
      end

      def mcp
      end

      def figma
      end

      # The WebMCP guide carries a live GET tool: search_docs (a declarative
      # form an agent may autosubmit) answers with catalog matches.
      def webmcp
        query = params[:q].to_s.strip.downcase
        @query = query
        @results = query.empty? ? [] : DocsCatalog.all.select { |entry|
          entry.title.downcase.include?(query) || entry.description.to_s.downcase.include?(query)
        }.first(8)
      end

      def agui
      end

      def a2ui
      end

      # The host's endpoint for an app's own requests: the MCP App demo's
      # frame and the relay's. Same-origin, with the CSRF token the host
      # controller sends.
      def mcp_app_rpc
        body = JSON.parse(request.raw_post)
        host = McpAppShowcase.host(request.base_url)
        render json: { result: host.rpc(body["server"].to_s, body["method"].to_s, body["params"] || {}) }
      rescue JSON::ParserError
        render json: { error: { code: -32_700, message: "a JSON object with server, method and params" } }, status: :bad_request
      rescue Poetry::Agent::Apps::Host::Refused => e
        render json: { error: { code: e.code, message: e.message } }, status: :forbidden
      end

      # The sandbox proxy page, served on the apps origin when the site has
      # one; the host's own origin names the page's only framer.
      def mcp_app_sandbox
        host = McpAppShowcase.host(ENV.fetch("POETRY_DOCS_ORIGIN", request.base_url))
        status, headers, body = host.sandbox_app.call(request.env.merge("PATH_INFO" => "/#{params[:token]}"))
        headers.each { |name, value| response.headers[name] = value }
        response.headers.delete("X-Frame-Options")
        render html: body.join.html_safe, status: status, layout: false # rubocop:disable Rails/OutputSafety
      end

      def mcp_apps
      end

      # The per-gem library pages (/libraries/:slug) - templates live under
      # docs/libraries/, named by the underscored slug.
      def library
        @entry = library_entry
        render template: "poetry/docs/docs/libraries/#{@entry.slug.tr("-", "_")}"
      end

      # The icon-set pages (/icons/:slug).
      def icon_set
        @entry = icon_entry
        render template: "poetry/docs/docs/icons/#{@entry.slug.tr("-", "_")}"
      end


      def recipes
        @recipes = Poetry::Ui.recipe_items.summaries
      end

      # The judged runs, from the committed ledger.
      def evals
        @ledger = EvalLedger.read
      end

      # The human half of the skills surface: cards projected from the same
      # SkillCatalog the discovery index serves, with install commands built
      # on the live origin. A skill's files are listed by folder: the usage
      # skill has a file for each component and block.
      def agent_skills
        @skills = SkillCatalog.sets.map do |name, files|
          { name: name, description: SkillCatalog.description(files),
            files: SkillCatalog.listing(files), single: SkillCatalog.single_file?(files),
            payload_path: SkillCatalog.payload_path(name, files) }
        end
      end

      def agent
      end

      def theming
      end

      # Rides the shared docs/page template: the recipes are ordinary example
      # partials under examples/docs/typography, so Preview/Code tabs, Rouge,
      # and the gallery gates all apply unchanged.
      def typography
        @entry = DocsCatalog.docs.find { |entry| entry.slug == "typography" }
        @examples = helpers.docs_examples_for("docs", "typography")
        render template: "poetry/docs/docs/page"
      end

      def deferred
        @entry = DocsCatalog.docs.find { |entry| entry.slug == "deferred" }
        @examples = helpers.docs_examples_for("docs", "deferred")
        render template: "poetry/docs/docs/page"
      end

      # One fragment serves every demo frame: Turbo sends the requesting frame
      # id and the response echoes it. The pause makes the Skeleton visible.
      def deferred_fragment
        sleep 0.5 unless Rails.env.test?
        render layout: false
      end

      def pagination
        @entry = DocsCatalog.docs.find { |entry| entry.slug == "pagination" }
        @examples = helpers.docs_examples_for("docs", "pagination")

        # One shared collection drives all three live navs: every gem reads the
        # same ?page= param, so clicking any nav pages them together. All three
        # adapters here are real poetry:pagination output (committed app code).
        page = params.fetch(:page, 3).to_i.clamp(1, 12)
        items = (1..120).to_a
        @kaminari_items = Kaminari.paginate_array(items).page(page).per(10)
        @pagy, _pagy_items = pagy(:offset, items, page: page, limit: 10)
        @will_paginate_items = WillPaginate::Collection.create(page, 10, items.size) do |pager|
          pager.replace(items[pager.offset, pager.per_page])
        end

        render template: "poetry/docs/docs/page"
      end

      def forms
        @entry = DocsCatalog.docs.find { |entry| entry.slug == "forms" }
        @examples = helpers.docs_examples_for("docs", "forms")
        render template: "poetry/docs/docs/page"
      end

      def optimistic_forms
        @entry = DocsCatalog.docs.find { |entry| entry.slug == "optimistic-forms" }
        @examples = helpers.docs_examples_for("docs", "optimistic-forms")
        render template: "poetry/docs/docs/page"
      end

      # The optimistic-form live demo endpoints. The server contract on display:
      # success answers 204 - never a redirect (a redirect under morph
      # refreshes is a full reload and defeats the optimism); rejection
      # answers 422 so the client reconciles via morph refresh. Favorite
      # state rides the session - the morph after a rejection renders truth.
      def optimistic_favorite
        session[:docs_favorite] = params[:favorite] == "true"
        head :no_content
      end

      def optimistic_rejected
        flash[:alert] = "The server rejected this one on purpose - watch the morph put truth back."
        head :unprocessable_entity
      end

      private

      # One dispatch for every guide page's mirror. `installation` serves the
      # curated agent instructions - the SAME file the static /installation.md
      # fast-path serves (public/), so the suffix and the Accept header agree.
      def markdown_mirror
        case action_name
        when "index" then DocsMarkdown.site_index
        when "installation" then DocsMarkdown.installation
        when "theming" then DocsMarkdown.theming(guide_entry("theming"))
        when "editors" then DocsMarkdown.editors(guide_entry("editors"))
        when "testing" then DocsMarkdown.testing(guide_entry("testing"))
        when "i18n" then DocsMarkdown.i18n(guide_entry("i18n"))
        when "stimulus" then DocsMarkdown.stimulus(guide_entry("stimulus"))
        when "where_state_lives" then DocsMarkdown.where_state_lives(guide_entry("where-state-lives"))
        when "troubleshooting" then TroubleshootingGuide.markdown(guide_entry("troubleshooting"))
        when "accessibility" then DocsMarkdown.accessibility(guide_entry("accessibility"))
        when "caching" then DocsMarkdown.caching(guide_entry("caching"))
        when "uploads" then DocsMarkdown.uploads(guide_entry("uploads"))
        when "engines" then DocsMarkdown.engines(guide_entry("engines"))
        when "herb" then DocsMarkdown.herb(guide_entry("herb"))
        when "stable_ids" then DocsMarkdown.stable_ids(guide_entry("stable-ids"))
        when "data_table" then DocsMarkdown.data_table(guide_entry("data-table"))
        when "cli" then DocsMarkdown.cli(guide_entry("cli"))
        when "figma" then DocsMarkdown.figma(guide_entry("figma"))
        when "mcp" then DocsMarkdown.mcp(guide_entry("mcp-server"))
        when "webmcp" then DocsMarkdown.webmcp(guide_entry("webmcp"))
        when "agui" then DocsMarkdown.agui(guide_entry("ag-ui"))
        when "a2ui" then DocsMarkdown.a2ui(guide_entry("a2ui"))
        when "mcp_apps" then DocsMarkdown.mcp_apps(guide_entry("mcp-apps"))
        when "library" then DocsMarkdown.public_send("library_#{library_entry.slug.tr('-', '_')}", library_entry)
        when "icon_set" then DocsMarkdown.public_send("icons_#{icon_entry.slug.tr('-', '_')}", icon_entry)
        when "recipes" then DocsMarkdown.recipes(guide_entry("recipes"))
        when "evals" then DocsMarkdown.evals(guide_entry("evals"))
        when "community_items" then DocsMarkdown.community_items(guide_entry("community-items"))
        when "community_updates" then DocsMarkdown.community_updates(guide_entry("community-updates"))
        when "community_publishing" then DocsMarkdown.community_publishing(guide_entry("community-publishing"))
        when "agent" then DocsMarkdown.agent(guide_entry("page-agent"))
        when "agent_skills" then DocsMarkdown.agent_skills(guide_entry("agent-skills"), base_url: request.base_url)
        when *EXAMPLE_GUIDES then DocsMarkdown.example_page(guide_entry(action_name.tr("_", "-")))
        end
      end

      # Entry lookups shared by the actions and the markdown-mirror
      # before_action (which runs before the action sets @entry); unknown
      # slugs 404 through the concern's RoutingError contract.
      def library_entry
        DocsCatalog.libraries.find { |e| e.slug == params[:slug] } ||
          raise(ActionController::RoutingError, "unknown library")
      end

      def icon_entry
        DocsCatalog.icons.find { |e| e.slug == params[:slug] } ||
          raise(ActionController::RoutingError, "unknown icon set")
      end

      def guide_entry(slug)
        (DocsCatalog.docs + DocsCatalog.unlisted).find { |entry| entry.slug == slug }
      end
    end
  end
end
