# frozen_string_literal: true

Poetry::Docs::Engine.routes.draw do
  # Define your application routes per the DSL in https://guides.rubyonrails.org/routing.html

  # Reveal health status on /up that returns 200 if the app boots with no exceptions, otherwise 500.
  # Can be used by load balancers and uptime monitors to verify that the app is live.

  # Render dynamic PWA files from app/views/pwa/* (remember to link manifest in application.html.erb)
  # get "manifest" => "rails/pwa#manifest", as: :pwa_manifest
  # get "service-worker" => "rails/pwa#service_worker", as: :pwa_service_worker

  post "subscriptions" => "subscriptions#create", as: :subscriptions

  # Development-only: see the landing code sample rendered for real.
  get "dev/card-sample" => "dev_samples#card" if Rails.env.development?

  get "docs" => "docs#index", as: :introduction
  get "installation" => "docs#installation", as: :installation
  get "theming" => "docs#theming", as: :theming
  get "typography" => "docs#typography", as: :typography
  get "deferred" => "docs#deferred", as: :deferred
  get "deferred/fragment" => "docs#deferred_fragment", as: :deferred_fragment
  get "optimistic-forms" => "docs#optimistic_forms", as: :optimistic_forms
  get "forms" => "docs#forms", as: :forms
  get "uploads" => "docs#uploads", as: :uploads
  get "pagination" => "docs#pagination", as: :pagination
  post "optimistic-forms/favorite" => "docs#optimistic_favorite", as: :optimistic_favorite
  post "optimistic-forms/rejected" => "docs#optimistic_rejected", as: :optimistic_rejected
  get "editors" => "docs#editors", as: :editors
  get "testing" => "docs#testing", as: :testing
  get "i18n" => "docs#i18n", as: :i18n
  get "stimulus" => "docs#stimulus", as: :stimulus
  get "where-state-lives" => "docs#where_state_lives", as: :where_state_lives
  get "troubleshooting" => "docs#troubleshooting", as: :troubleshooting
  # The theme builder: the query string is the theme. Its DESIGN.md
  # downloads under the file name the import reads.
  get "themes/DESIGN.md" => "themes#design", as: :theme_design, format: false
  get "themes" => "themes#show", as: :themes
  get "accessibility" => "docs#accessibility", as: :accessibility
  get "caching" => "docs#caching", as: :caching
  get "engines" => "docs#engines", as: :engines_guide
  get "herb" => "docs#herb", as: :herb_guide
  get "stable-ids" => "docs#stable_ids", as: :stable_ids
  get "data-table" => "docs#data_table", as: :data_table_guide
  get "cli" => "docs#cli", as: :cli
  get "figma" => "docs#figma", as: :figma
  get "mcp-server" => "docs#mcp", as: :mcp
  get "webmcp" => "docs#webmcp", as: :webmcp
  get "ag-ui" => "docs#agui", as: :agui
  get "a2ui" => "docs#a2ui", as: :a2ui
  get "mcp-apps" => "docs#mcp_apps", as: :mcp_apps
  post "mcp-apps/rpc" => "docs#mcp_app_rpc", as: :mcp_app_rpc, format: false
  get "mcp-apps/sandbox/*token" => "docs#mcp_app_sandbox", as: :mcp_app_sandbox, format: false
  # The site's own MCP server over HTTP at the conventional same-origin
  # path - what in-page WebMCP bridges (site MCP server packs)
  # proxy, read-only by construction - with the MCP App demo served
  # beside the roster (the plans document and its two tools).
  mount Poetry::Agent::MCP::HTTP.new(-> { Poetry::Docs::McpAppShowcase.server(app_root: Poetry::Docs.root.to_s) }) => "/mcp"
  get "libraries/:slug" => "docs#library", as: :library, constraints: { slug: /[a-z-]+/ }
  get "icons/:slug" => "docs#icon_set", as: :icon_set, constraints: { slug: /[a-z-]+/ }
  get "recipes" => "docs#recipes", as: :recipes
  get "evals" => "docs#evals", as: :evals
  get "community-items" => "docs#community_items", as: :community_items
  get "community-updates" => "docs#community_updates", as: :community_updates
  get "community-publishing" => "docs#community_publishing", as: :community_publishing
  # The Community section: the index is a catalog page, and a component's
  # page exists where the host serves a community registry that lists it.
  # A host with a section of its own (a browser, a libraries directory)
  # draws those routes ahead of the mount; here the browser's address
  # leads to the index, which lists every item.
  get "community" => "community#index", as: :community
  get "community/components" => redirect("/community")
  get "community/components/:name" => "community#show", as: :community_item, constraints: { name: /[a-z0-9]+(-[a-z0-9]+)*/ }
  get "page-agent" => "docs#agent", as: :agent
  get "operator-register.json" => "machine#operator_register", format: false

  # The official registry - shadcn-schema items served live from the gem
  # registries; literal routes before the catch.
  get "r/registry.json" => "registry#index", as: :registry_index
  get "r/registries.json" => "registry#directory", as: :registry_directory
  get "r/community/screenshots/:file" => "registry#screenshot", as: :registry_community_screenshot, format: false,
                                         constraints: { file: /[a-z0-9]+(-[a-z0-9]+)*\.webp/ }
  get "r/:name" => "registry#show", as: :registry_item, format: false,
                   constraints: { name: /[a-z0-9.-]+\.json/ }

  # Web-installable Agent Skills: poetry's own inventory (index +
  # per-file) at /.well-known/skills, the settled discovery convention at
  # /.well-known/agent-skills - the agent-skills discovery RFC
  # (schemas.agentskills.io/discovery/0.2.0) with a payload url and sha256
  # digest per skill - and the payloads + human catalog page under
  # /agent-skills, one prefix so `npx skills add <site-url>/agent-skills`
  # finds every entry when it scopes by path. All of it serves from the
  # same generators the installed skills use.
  get "/.well-known/skills/index.json" => "skills#index", as: :skills_index, format: false
  get "/.well-known/skills/:skill/*file" => "skills#show", as: :skill_file, format: false,
      constraints: { skill: /[a-z-]+/ }
  get "/.well-known/agent-skills/index.json" => "skills#discovery", as: :skills_discovery, format: false
  get "/.well-known/agent-skills/:skill/*file" => "skills#show", format: false,
      constraints: { skill: /[a-z-]+/ }
  get "agent-skills" => "docs#agent_skills", as: :agent_skills
  # Path-scoped discovery: handed <origin>/agent-skills, the installer
  # looks for the index UNDER that prefix (both spellings) and refuses to
  # fall back to the root index, so the same document answers here.
  get "agent-skills/.well-known/agent-skills/index.json" => "skills#discovery", format: false
  get "agent-skills/.well-known/skills/index.json" => "skills#discovery", format: false
  get "agent-skills/:skill" => "skills#archive", as: :skill_archive, format: false,
      constraints: { skill: /[a-z-]+\.tar\.gz/ }
  get "agent-skills/:skill/*file" => "skills#show", format: false,
      constraints: { skill: /[a-z-]+/ }

  # The agent-legibility discovery surfaces: the root llms.txt site index,
  # the OpenAPI description of the machine endpoints, and the RFC 9727
  # catalog pointing at it.
  get "llms.txt" => "docs#llms", as: :llms, format: false
  get "sitemap.xml" => "machine#sitemap", as: :sitemap, format: false
  get "robots.txt" => "machine#robots", format: false
  get "/.well-known/railsguild-verify.txt" => "machine#railsguild", format: false
  get "llms-full.txt" => redirect("/poetry/llms-full.txt", status: 302), format: false
  get "openapi.json" => "machine#openapi", as: :openapi, format: false
  get "/.well-known/api-catalog" => "machine#api_catalog", as: :api_catalog, format: false

  get "examples/:section/:slug/:name" => "examples#show", as: :standalone_example, format: false,
      constraints: { section: /components|charts|motion|demos|docs/, slug: /[a-z0-9-]+/, name: /[a-z0-9_]+/ }
  get "examples/blocks/:slug" => "examples#block", as: :standalone_block, format: false,
      constraints: { slug: /[a-z0-9-]+/ }

  # The API reference: framework-surface pages generated from the gems'
  # YARD exports (data/api/*.json via docs:api_reference).
  get "api" => "api#index", as: :api_index
  get "api/:slug" => "api#show", as: :api_page, constraints: { slug: /[a-z_-]+/ }

  # Every release of the gems, its markdown twin (.md) and its Atom feed.
  get "changelog.xml" => "changelog#feed", as: :changelog_feed, format: false
  get "changelog" => "changelog#show", as: :changelog
  # The gallery indexes: a card for every component, chart, effect and block.
  Poetry::Docs::Gallery::SECTIONS.each do |section|
    get section => "gallery#index", as: :"#{section}_index", defaults: { section: section }
  end
  # The ⌘K palette's Reference group, loaded after the page (SearchController).
  get "search/reference" => "search#reference", as: :search_reference, format: false
  get "components/:slug" => "components#show", as: :component
  get "charts/:slug" => "charts#show", as: :chart
  get "motion/:slug" => "motion#show", as: :motion_effect
  get "blocks/:slug" => "blocks#show", as: :block
  # The Composer page's live examples: a message, the scripted reply's
  # stream, Stop, and the people a server-fed menu asks about
  # (ComposerDemoController).
  get "components/composer/people" => "composer_demo#people", as: :composer_demo_people, format: false
  post "components/composer/messages" => "composer_demo#create", as: :composer_demo_messages, format: false
  post "components/composer/stop" => "composer_demo#stop", as: :composer_demo_stop, format: false
  get "components/composer/reply" => "composer_demo#stream", as: :composer_demo_reply, format: false
  # The Reorderable List page's live examples: a row moved in one of its two
  # lists, answered with a Turbo Stream that replaces that list
  # (ReorderableListDemoController).
  patch "components/reorderable-list/:list/items/:id" => "reorderable_list_demo#update",
        as: :reorderable_list_demo_item, format: false, constraints: { list: /checklist|tasks/, id: /[a-z]+/ }
  # The Tree page's live example of rows a person moves: one row moved,
  # answered with a Turbo Stream that morphs the tree (TreeDemoController).
  patch "components/tree/items/:id" => "tree_demo#update", as: :tree_demo_item, format: false,
        constraints: { id: /[a-z]+/ }
  # The Animated List page's live example: an event added to the list and
  # one taken out of it, each answered with a Turbo Stream
  # (AnimatedListDemoController).
  post "motion/animated-list/events" => "animated_list_demo#create", as: :animated_list_demo_events, format: false
  delete "motion/animated-list/events/:id" => "animated_list_demo#destroy", as: :animated_list_demo_event,
         format: false, constraints: { id: /event-[a-z0-9]+/ }
  # The Shared Element page's live example: the detail page its card
  # opens, a Turbo visit away (SharedElementDemoController).
  get "motion/shared-element/detail" => "shared_element_demo#show", as: :shared_element_demo, format: false
  get "demos/chat-replay/stream" => "chat_replay#stream", as: :chat_replay_stream, format: false
  get "demos/agui-relay/stream" => "agui_relay#stream", as: :agui_relay_stream, format: false
  post "demos/agui-relay/continue" => "agui_relay#continue", as: :agui_relay_continue, format: false
  post "demos/agui-relay/surface" => "agui_relay#surface", as: :agui_relay_surface, format: false
  get "a2ui/catalog.json" => "a2ui#catalog", as: :a2ui_catalog, format: false
  get "a2ui/v1_0/catalog.json" => "a2ui#catalog", as: :a2ui_catalog_v1_0, format: false, defaults: { version: "1.0" }
  get "a2ui/v0_9/catalog.json" => "a2ui#catalog", as: :a2ui_catalog_v0_9, format: false, defaults: { version: "v0.9" }
  get "demos/a2ui-surface/stream" => "a2ui_surface#stream", as: :a2ui_surface_stream, format: false
  post "demos/a2ui-surface/action" => "a2ui_surface#action", as: :a2ui_surface_action, format: false
  get "demos/:slug" => "demos#show", as: :demo

  # A guessed address: the docs index lives at /docs and the guides at the
  # root, so /docs/<page> is the natural miss (nothing the site publishes
  # links there). A path the catalog knows answers with a permanent
  # redirect to its canonical address - a guide, a component, a block -
  # and anything else stays a 404, so the glob swallows nothing.
  get "docs/*rest" => redirect { |params, _request| "/#{params[:rest]}" }, format: false,
      constraints: ->(request) { Poetry::Docs::DocsCatalog.all.any? { |entry| entry.path == "/#{request.path_parameters[:rest]}" } }

  # The marketing landing page owns the root; the docs shell starts at /docs.
  root "landing#show"
end
