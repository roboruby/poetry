require "test_helper"

# The install-proof smoke, now over the real shell: every page renders
# inside poetry's own Sidebar + palette + nav chrome - if any host seam
# breaks (pins, tokens, safelist, engine load), these pages surface it.
class DocsControllerTest < ActionDispatch::IntegrationTest
  test "the docs home serves the poetry shell" do
    get introduction_url

    assert_response :success
    assert_select "[data-controller~=?]", "poetry--core--sidebar"
    assert_select "[data-slot=sidebar-menu-button]", minimum: 40, text: /./ # the registry-driven nav
    assert_select "[data-controller~=?]", "poetry--core--command"
    assert_select "[data-controller~=?]", "poetry--core--navigation-menu"
    assert_select "[data-action=?]", "click->theme#toggle"
  end

  test "the root serves the landing page behind a full-reload Turbo boundary" do
    get root_url

    assert_response :success
    assert_match(/<html class="style-default dark brand-aurum">/, response.body)
    assert_select "meta[name=turbo-visit-control][content=reload]"
    assert_select "body[data-turbo=false]"
    assert_select "meta[name=robots]", count: 0
  end

  test "the sidebar collapse persists via the sidebar_state cookie" do
    get introduction_url

    assert_select "[data-slot=sidebar][data-state=expanded][data-collapsible=\"\"]", 1

    cookies[:sidebar_state] = "false"
    get "/theming"

    assert_select "[data-slot=sidebar][data-state=collapsed][data-collapsible=icon]", 1

    cookies[:sidebar_state] = "true"
    get "/theming"

    assert_select "[data-slot=sidebar][data-state=expanded]", 1
  end

  test "explicit sidebar disclosure choices persist via the cookie" do
    get "/theming"

    assert_select "[data-slot=collapsible][data-open]", 1 # the current section opens by default

    cookies[:docs_sidebar] = { "Advanced" => true }.to_json
    get introduction_url

    assert_select "[data-slot=collapsible][data-open]", 1 # remembered open on a sectionless page

    cookies[:docs_sidebar] = { "Get Started" => false }.to_json
    get "/theming"

    assert_select "[data-slot=collapsible][data-open]", 0 # an explicit close beats the section default
  end

  test "the landing section links open their sidebar section on arrival" do
    get root_url

    sections = { "/components" => "Components", "/libraries/poetry" => "Libraries",
                 "/mcp-server" => "AI Native" }
    openers = css_select(%([data-controller="sidebar-sections"][data-action="click->sidebar-sections#open"]))
    assert_equal 3, openers.size, "the header menu, the mobile sheet and the footer each carry the opener"
    openers.each { |container| assert_equal sections, JSON.parse(container["data-sidebar-sections-links-value"]) }

    # Every section the map names is a real sidebar section, and the cookie
    # the click writes opens it on the page the link leads to.
    sections.each do |href, title|
      cookies[:docs_sidebar] = { title => false }.to_json
      get href
      assert_select "[data-slot=collapsible][data-open] [data-sidebar-sections-section-param=?]", title, 0

      cookies[:docs_sidebar] = { title => true }.to_json
      get href
      assert_select "[data-slot=collapsible][data-open] [data-sidebar-sections-section-param=?]", title, 1
    end
  end

  test "a component's wiring table carries the manifest's meaning of each value and action" do
    get component_url("dialog")

    assert_response :success
    assert_select "#wiring ~ div li", text: /value dismissible: Set false for AlertDialog-style confirmations/
    assert_select "#wiring ~ div a[href=?]", api_page_path("poetry-controllers", anchor: "poetry-core-dialog"),
                  text: "poetry--core--dialog"
  end

  test "every Wiring link lands on the API page that documents its controller" do
    catalog = Poetry::Docs::DocsCatalog
    identifiers = (catalog.components + catalog.charts + catalog.motion).flat_map do |entry|
      Array(catalog.wiring_for(entry.section, entry.slug)).flat_map { |element| element["controllers"] }
                                                          .map { |controller| controller["identifier"] }
    end.uniq

    assert_operator identifiers.grep(/\Apoetry--(charts|motion)--/).size, :>, 20
    identifiers.each do |identifier|
      page = Poetry::Docs::ApiReference.controller_page(identifier)

      assert page, "no API page documents #{identifier}"
      assert(Poetry::Docs::ApiReference.objects(page).any? { |object| object["path"] == identifier })
    end

    get "/charts/line"

    assert_select "#wiring ~ div a[href=?]", api_page_path("poetry-charts-controllers", anchor: "poetry-charts-tooltip")
    assert_select "#wiring ~ div a[href^='/api/poetry-controllers#']", 0

    get "/motion/globe"

    assert_select "#wiring ~ div a[href=?]", api_page_path("poetry-motion-controllers", anchor: "poetry-motion-globe")
  end

  # The YARD export sees the options and slots a component file declares;
  # what a shared declaration adds (a chart's fit:, an effect's spring:)
  # or a parent class declares (a Sheet's open:) comes from the registry.
  test "a page's API section lists every option and slot the class takes" do
    { "/charts/line" => %w[fit: zoom: live: animate: height: with_line with_brush with_tooltip with_x_axis],
      "/motion/number-ticker" => %w[value: spring: trigger: delay:],
      "/motion/confetti" => %w[trigger: count:],
      "/components/sheet" => %w[side: open: dismissible: with_trigger with_title] }.each do |path, names|
      get path

      rows = css_select("section#api tbody tr").map { |row| row.css("td").first.text.strip }
      names.each { |name| assert_includes rows, name, "#{path} API is missing #{name}" }
      assert_equal rows.uniq, rows, "#{path} lists a row twice"
    end

    get "/charts/line"

    assert_select "section#api tr", text: /zoom:.*Boolean.*defaults to false/m
    get "/motion/number-ticker"

    assert_select "section#api tr", text: /spring:.*one of: gentle, snappy, bouncy; defaults to :gentle/m
  end

  # A param or a return whose docs name no type prints none: a writer with
  # no docs of its own once read "value ()".
  test "an API page prints the types a param or a return documents, and no parentheses for none" do
    setter = { "name" => "tone=", "scope" => "instance", "group" => nil, "signature" => "tone=(value, scale)",
               "docstring" => "", "examples" => [],
               "params" => [ { "name" => "value", "types" => [], "text" => "the tone." },
                             { "name" => "scale", "types" => %w[Symbol nil], "text" => "the scale." } ],
               "return" => { "types" => [], "text" => "what was set." } }
    reader = setter.merge("name" => "tone", "signature" => "tone", "params" => [],
                          "return" => { "types" => %w[Symbol], "text" => "the tone in use." })
    object = { "path" => "Demo::Swatch", "type" => "class", "file" => "lib/demo/swatch.rb", "docstring" => "",
               "examples" => [], "constants" => [], "methods" => [ setter, reader ] }
    reference = Poetry::Docs::ApiReference
    listed = reference.method(:page_objects)
    reference.define_singleton_method(:page_objects) { |_slug| [ object ] }
    begin
      get "/api/poetry-ui"
    ensure
      reference.define_singleton_method(:page_objects, listed)
    end

    assert_response :success
    documented = css_select("#demo-swatch").first.ancestors("section").first

    assert_equal [ "value — the tone.", "scale (Symbol, nil) — the scale." ],
                 documented.css("article li").map { |item| item.text.squish }
    assert_equal [ "Returns — what was set.", "Returns (Symbol) — the tone in use." ],
                 documented.css("article > p").map { |line| line.text.squish }
  end

  # A component refuses an inline handler it is handed; the guide's toggle
  # is the app's own script, so it goes through trusted_attributes:.
  test "the theming guide's toggle snippet renders past the script guard" do
    snippet = Poetry::Docs::ApplicationController.helpers.theming_guide_snippets[:color_scheme_toggle]
    html = Poetry::Docs::ApplicationController.render(inline: snippet)

    assert_includes html, %(onclick="Poetry.colorScheme.toggle()")
  end

  test "the i18n guide serves the catalogue, the override story, and the model chain" do
    get "/i18n"

    assert_response :success
    assert_select "h2#catalogue"
    assert_select "h2#locales"
    assert_match "poetry.es.yml", response.body
    assert_match "human_attribute_name", response.body
  end

  test "the Stimulus guide composes a Poetry behavior into a host controller" do
    get "/stimulus"

    assert_response :success
    assert_select "h2#behaviors"
    assert_select "[data-slot=code-block-code]", text: /behavior :roving_focus, orientation: :vertical/
    assert_select "[data-slot=code-block-code]", text: /useEscape\(this/
    assert_select "[data-slot=code-block-code]", text: /teardown\(this\)/
    assert_select "a[href=?]", where_state_lives_path

    get "/stimulus.md"

    assert_includes response.body, "4b. Compose a Poetry behavior"
    assert_includes response.body, "teardown(this)"
  end

  test "the Where State Lives guide names the tiers and answers the useState question" do
    get "/where-state-lives"

    assert_response :success
    assert_select "h1", "Where State Lives"
    %w[durable addressable preference template transient usestate morph].each do |id|
      assert_select "h2##{id}"
    end
    assert_select "[data-slot=code-block-code]", text: /cookies\[:sidebar_state\]/
    assert_select "a[href=?]", herb_guide_path(anchor: "reactive-templates")
    assert_select "a[href=?]", stimulus_path(anchor: "herb")

    get "/where-state-lives.md"

    assert_includes response.body, "Poetry has no `useState`"
    assert_includes response.body, "data-turbo-permanent"
  end

  test "the Herb guide says what is guaranteed and where reactive templates stop" do
    get "/herb"

    assert_response :success
    assert_select "h1", "Herb and ReActionView"
    %w[rails guarantees your-components reactionview reactive-templates stimulus upstream].each do |id|
      assert_select "h2##{id}"
    end
    assert_select "h3#renderable-reader"
    assert_select "[data-slot=code-block-code]", text: /element_tag\(root_tag, \*\*root_attributes\)/
    assert_select "[data-slot=code-block-code]", text: /herb_into: "messages"/
    assert_select "a[href=?]", optimistic_forms_path
    assert_select "a[href=?]", "https://github.com/marcoroth/herb/issues/2737"
    assert_select "a[href=?]", "https://github.com/marcoroth/reactionview/issues/179"

    get "/herb.md"

    assert_response :success
    assert_match "Rails checks views, Poetry checks components", response.body
    assert_match "poetry_optimistic_form", response.body

    get optimistic_forms_path

    assert_response :success
    assert_select "p#reactive-templates a[href=?]", herb_guide_path(anchor: "reactive-templates")
  end

  test "the uploads guide renders its sections, a live dropzone and its markdown mirror" do
    get uploads_path

    assert_response :success
    %w[modes setup limits attachments hot-cell broadcasts security].each { |id| assert_select "h2##{id}" }
    assert_select "[data-slot=file-input][data-poetry--core--file-drop-max-files-value]"
    assert_select "[data-slot=code-block-code]", text: /upload: :immediate/
    assert_select "[data-slot=code-block-code]", text: /broadcasts_attachment_updates_for/

    get "/uploads.md"

    assert_response :success
    assert_match "poetry_attachment_for", response.body
    assert_match "Hot Cell", response.body
  end

  test "the landing badge links the launch essay" do
    get root_url

    href = "https://rubyai.beehiiv.com/p/one-decision-put-ruby-into-a-downward-spiral-it-s-not-too-late-to-fix-it"
    assert_select "a[data-slot=badge][href=?][target=_blank][rel=noopener]", href,
                    { count: 1, text: /Built for Rails 8 — Read the announcement/ }
  end

  test "the landing nav links Components at the components index" do
    get root_url

    assert_select "nav[aria-label=Site] a[href=?]", "/components", minimum: 1
  end

  test "the parked components flyout still resolves the whole catalog" do
    # The mega-menu partial is not rendered on any page today, but it must
    # stay restorable: the grouping drift-raise and the partial itself are
    # exercised here so a new component cannot silently break the comeback.
    html = Poetry::Docs::ApplicationController.render(template: "poetry/docs/landing/_components_flyout", layout: false)

    (Poetry::Docs::DocsCatalog.components + Poetry::Docs::DocsCatalog.charts + Poetry::Docs::DocsCatalog.blocks).each do |entry|
      assert_includes html, %(href="#{entry.path}")
    end
  end

  test "a component page renders examples with preview and code tabs" do
    get "/components/button"

    assert_response :success
    assert_select "[data-slot=button]", minimum: 6
    assert_select "[data-controller~=?]", "poetry--core--tabs"
    assert_select "[data-slot=code-block]", minimum: 1 # the Rouge code tab
  end

  test "a chart page renders a finished SVG through the kernel pipeline" do
    get "/charts/area"

    assert_response :success
    assert_select "svg[data-slot=chart-svg]", 2
    assert_select "path[data-slot=chart-area]", minimum: 2
    assert_select "script[data-slot=chart-live-payload]", 1 # the legend_toggle example
  end

  test "the gallery is fully populated - every page carries at least one example" do
    # (The docs/page Empty branch covers FUTURE registry additions; today
    # no catalog entry is without examples.)
    # The three GALLERY sections only: docs guides are prose-first pages
    # (theming carries no example partials by design).
    (Poetry::Docs::DocsCatalog.components + Poetry::Docs::DocsCatalog.charts + Poetry::Docs::DocsCatalog.demos).each do |entry|
      dir = Poetry::Docs.root.join("app/views/examples/#{entry.section}/#{entry.slug}")

      assert_predicate dir.glob("_*.html.erb"), :any?, "#{entry.path} has no example partials"
    end
  end

  test "the search index is fresh and the palette serves its deep links" do
    assert_equal Poetry::Docs::SearchIndex.build, JSON.parse(Poetry::Docs::SearchIndex::PATH.read),
                 "stale search index - run bin/rails docs:search_index and commit"

    get introduction_url

    # The Reference tier is not in the page: docs-search loads it from its
    # own address, which carries the index's version.
    url = css_select("[data-controller=docs-search]").sole["data-docs-search-reference-url-value"]

    assert_equal "/search/reference?v=#{Poetry::Docs::SearchIndex.reference_version}", url
    assert_select "[data-slot=command-item][data-value=?]", "/typography#headings", 0

    get url

    assert_response :success
    assert_select "[data-slot=command-group]", 1
    assert_select "[data-slot=command-item][data-value=?]", "/typography#headings"
    assert_select "[data-slot=command-item][data-value=?]", "/theming#the-font-pairing"
    assert_select "[data-slot=command-item]", minimum: 300
    assert_select "[data-slot=command-item]:not([id^=docs-search-reference-])", 0, "its ids are its own"
  end

  test "the palette's Reference address is kept a year at its version, and not at another" do
    version = Poetry::Docs::SearchIndex.reference_version
    get "/search/reference?v=#{version}"

    assert_equal "max-age=31556952, public, immutable", response.headers["Cache-Control"]
    assert_nil response.headers["Set-Cookie"], "a page a cache keeps sets no cookie"
    assert_no_match(/<html/, response.body, "the group alone, no layout")

    get "/search/reference?v=0000000000000000"

    assert_response :success
    assert_equal "no-cache", response.headers["Cache-Control"]
  end

  test "the palette lists every catalog page, blocks and API pages included" do
    get introduction_url

    values = css_select("[data-slot=command-item]").map { |item| item["data-value"] }

    assert_empty Poetry::Docs::DocsCatalog.all.map(&:path) - values
    assert_includes values, "/blocks/chat"
    assert_includes values, "/api/poetry-charts"
  end

  test "the typography guide renders the upstream recipes as examples" do
    get "/typography"

    assert_response :success
    assert_select "h1.scroll-m-20", text: /Taxing Laughter/
    assert_select "h2[id=?]", "headings" # the example anchors feed search
    assert_select "code.font-mono", minimum: 1
    assert_select "[data-controller~=?]", "poetry--core--tabs"
    assert_select "[data-slot=code-block]", minimum: 7 # every recipe ships its source
  end

  # The Command Line page's tables are the command line's own manifest, so
  # the page cannot name a command, a job or an error code the tool lacks.
  test "the Command Line page lists every command, job and error code of bin/poetry" do
    require "poetry/core/cli"
    manifest = Poetry::Core::CLI.manifest

    get "/cli"

    assert_response :success
    assert_select "h1", text: "Command Line"
    %w[launcher commands finding check writing doctor through-rails scripts never mcp].each do |id|
      assert_select "h2[id=?]", id
    end
    assert_operator manifest.fetch("commands").size, :>=, 14, "the reading commands are in the docs' bundle"
    assert_select "td code", text: "search"
    manifest.fetch("commands").each do |command|
      assert_select "td code", text: command.fetch("name")
      assert_select "td", text: command.fetch("summary")
    end
    manifest.fetch("commands").flat_map { |command| command.fetch("tools", []) }.each do |tool|
      assert_select "td code", text: tool
    end
    manifest.fetch("elsewhere").each { |job| assert_select "td code", text: job.fetch("run") }
    manifest.fetch("errorCodes").each { |entry| assert_select "td code", text: entry.fetch("code") }

    get "/cli.md"

    assert_response :success
    assert_includes response.body, "`bin/poetry manifest --json`"
  end

  test "the Figma guide covers the commands, the designer's panel and the MCP tools" do
    get "/figma"

    assert_response :success
    assert_select "h1", text: "Figma"
    %w[what status setup push edits capture panel agents writes limits].each { |id| assert_select "h2[id=?]", id }
    %w[figma_status figma_push figma_diff figma_pull figma_capture figma_sync].each do |tool|
      assert_select "code", text: tool
    end
    assert_select "td code", text: "pull --apply"
    assert_select "td code", text: "sync"

    get "/figma.md"

    assert_response :success
    assert_includes response.body, "`pull --apply` takes them in"
  end

  test "the installation guide documents the upgrade path and the ownership tiers" do
    get "/installation"

    assert_response :success
    assert_select "h1", text: "Installation"
    assert_select "h2[id=?]", "upgrade" # the runbook anchor feeds search
    assert_select "h2[id=?]", "ownership"
    assert_select "[data-slot=code-block]", minimum: 4 # Gemfile/install/upgrade/diff snippets
    assert_select "[data-slot=code-block-code]", text: /poetry:diff/
  end

  test "the installation guide hands an assistant the cold-start prompt and four prompts to try" do
    get "/installation"

    assert_response :success
    assert_select "h2#prompts", 1
    assert_select "[data-slot=code-block-code]", text: /bin\/rails poetry:verify/, count: 1
    assert_select "[data-slot=code-block-code]", text: /bin\/poetry check` on the files you changed as your last step/, count: 4

    get "/installation.md"

    assert_response :success
    assert_includes response.body, "## Hand it to an assistant"
    assert_includes response.body, Poetry::Ui::Prompt.cold_start.rstrip
    Poetry::Docs::Prompts::TO_TRY.each { |entry| assert_includes response.body, entry.text }
  end

  test "a block page renders the real gem template and its exact source" do
    get "/blocks/data-index"

    assert_response :success
    assert_select "[data-slot=table]", 1, "the preview renders the block live"
    assert_select "[data-slot=badge]", minimum: 4
    # Two code blocks: the Installation copy-in command + the Code tab's
    # exact source poetry:block copies in.
    assert_select "[data-slot=code-block]", 2
    assert_select "[data-slot=code-block]", text: /bin\/rails g poetry:block data-index/
    assert_select "h2#installation", 1
    assert_select "h2#styling", 1
  end

  test "a block page names the screen recipes that install it" do
    get "/blocks/chat"

    assert_select "h2#recipes", 1
    assert_select "h2#recipes ~ ul a[href='/recipes#screen-chat']", text: "Chat screen"
    assert_select "h2#recipes ~ ul a[href='/recipes#screen-chat-ruby-llm']"
    assert_select "h2#recipes ~ ul code", text: "bin/rails g poetry:add screen-chat"

    get "/blocks/top-nav"

    assert_select "h2#recipes", 0
  end

  # The chat block's preview is live: its composer posts to the Composer
  # page's scripted reply, whose answers are addressed to the block's own
  # ids, and the Code tab still shows the block's own defaults.
  test "the chat block's preview posts to the scripted reply" do
    get "/blocks/chat"

    assert_response :success
    # Read, not selected: assert_select fills a "?" in a selector with its
    # next argument.
    assert_equal "/components/composer/messages?composer=chat", css_select("form#chat-form").first["action"]
    assert_equal "/components/composer/stop?composer=chat", css_select("form#chat-stop").first["action"]
    assert_select "#chat-thread-messages [data-slot=message-scroller-item]", 4
    assert_select "#chat-action", 1
    assert_select "[data-slot=composer-prompt]", 3

    get "/examples/blocks/chat"

    assert_response :success
    assert_equal "/components/composer/messages?composer=chat", css_select("form#chat-form").first["action"]
  end

  # The block's own "New chat" link, inside the preview's frame: the
  # sample rows are left out and the welcome is what shows.
  test "the chat block's preview opens on its welcome for a new chat" do
    get "/blocks/chat?new"

    assert_response :success
    assert_select "turbo-frame#chat-preview", 1
    assert_select "turbo-frame#chat-preview [data-slot=message-scroller-item]", 0
    assert_select "turbo-frame#chat-preview [data-slot=composer-prompt]", 3
  end

  test "the scripted reply answers the chat block's ids" do
    post "/components/composer/messages?composer=chat", params: { message: "Which orders are late?" }

    assert_response :success
    assert_includes response.body, %(target="chat-thread-messages")
    assert_includes response.body, %(target="chat-action")
    assert_includes response.body, "Which orders are late?"
  end

  test "the blocks gallery covers every registry block" do
    assert_equal %w[action-bar app-shell chat dashboard data-index destructive-panel page-header pricing
                    section-card stepper top-nav],
                 Poetry::Docs::DocsCatalog.blocks.map(&:slug)

    Poetry::Docs::DocsCatalog.blocks.each do |entry|
      get entry.path

      assert_response :success, "#{entry.path} must render"
    end
  end

  test "an unknown slug is a 404, not a blank page" do
    get "/components/sparkles"

    assert_response :not_found

    get "/demos/sparkles"

    assert_response :not_found

    get "/blocks/sparkles"

    assert_response :not_found
  end

  test "the interactive demo is a real form - params re-render the chart server-side" do
    get "/demos/interactive"

    assert_response :success
    assert_select "form[action=?]", "/demos/interactive"
    assert_select "[data-slot=chart-x-axis] text", 6 do |ticks|
      assert_equal "Jan", ticks.first.text
    end

    get "/demos/interactive", params: { period: "3m", dataset: "previous" }

    assert_response :success
    assert_select "option[value=previous][selected]"
    assert_select "[data-slot=chart-x-axis] text", 3 do |ticks|
      assert_equal "Apr", ticks.first.text
    end
  end

  test "the live and window demos ship the payload-script channel" do
    get "/demos/live"

    assert_response :success
    assert_select "script[data-slot=chart-live-payload]", 1

    get "/demos/window"

    assert_response :success
    assert_select "[data-slot=chart-brush]"
  end

  test "the sync demo pairs two charts in one sync group" do
    get "/demos/sync"

    assert_response :success
    assert_select "[data-poetry--charts--tooltip-sync-value=?]", "demo", count: 2
  end

  test "the AG-UI relay guide walks the host recipe" do
    get "/ag-ui"

    assert_response :success
    assert_select "h2#run", "Run an agent"
    assert_select "h2#frontend-tools"
    assert_select "h2#interrupts"
    assert_select "h2#surfaces"
    text = Nokogiri::HTML5(response.body).text

    assert_includes text, "Poetry::Agent::AGUI::Relay.new"
    assert_includes text, "transcript.resolve_client_tool("
    assert_select "a[href='/demos/agui-relay']"
    assert_select "a[href='/a2ui']"

    get "/ag-ui.md"

    assert_response :success
    assert_includes response.body, "tool_descriptor"
  end

  test "the A2UI surfaces guide walks the host recipe" do
    get "/a2ui"

    assert_response :success
    assert_select "h2#catalogs"
    assert_select "h2#actions"
    assert_select "h2#checks"
    assert_select "h2#functions"
    assert_select "h2#state"
    text = Nokogiri::HTML5(response.body).text

    assert_includes text, "Poetry::Agent::A2UI::Streams.new"
    assert_includes text, "session.action("
    assert_select "a[href='/demos/a2ui-surface']"
    assert_select "a[href='/a2ui/v1_0/catalog.json']"
    assert_select "a[href='/a2ui/v0_9/catalog.json']"
    assert_select "h2#versions", "Two versions"
    assert_select "a[href='/ag-ui']"

    get "/a2ui.md"

    assert_response :success
    assert_includes response.body, "Functions.basic"
  end

test "the MCP Apps guide renders with its mirror" do
  get "/mcp-apps"

  assert_response :success
  assert_includes response.body, "Serve a document"
  assert_includes response.body, "Per-user authorization"
  assert_includes response.body, "auth.well_known_path"
  get "/mcp-apps.md"

  assert_response :success
  assert_includes response.body, "Poetry::Agent::Apps"
end

test "the site's MCP server serves the plans app beside the roster" do
  headers = { "CONTENT_TYPE" => "application/json", "ACCEPT" => "application/json" }
  post "/mcp", params: { jsonrpc: "2.0", id: 1, method: "tools/list" }.to_json, headers: headers
  tools = JSON.parse(response.body).dig("result", "tools")

  assert_equal "ui://poetry-docs/plans", tools.find { |t| t["name"] == "show_plans" }.dig("_meta", "ui", "resourceUri")
  assert_equal [ "app" ], tools.find { |t| t["name"] == "choose_plan" }.dig("_meta", "ui", "visibility")
  post "/mcp", params: { jsonrpc: "2.0", id: 2, method: "resources/read", params: { uri: "ui://poetry-docs/plans" } }.to_json,
               headers: headers
  contents = JSON.parse(response.body).dig("result", "contents", 0)

  assert_equal "text/html;profile=mcp-app", contents["mimeType"]
  assert_includes contents["text"], %(data-mcp-region="plans")
  assert_includes contents["text"], %(href="http://www.example.com/assets/poetry_docs)
  assert_includes contents["text"], %("@poetry/agent/mcp_app": "http://www.example.com/assets/poetry/agent/mcp_app)
  assert_includes contents["text"], %(class="style-default")
  assert_equal [ "http://www.example.com" ], contents.dig("_meta", "ui", "csp", "resourceDomains")
  post "/mcp", params: { jsonrpc: "2.0", id: 3, method: "tools/call",
                         params: { name: "show_plans", arguments: { team_size: 8 } } }.to_json, headers: headers
  result = JSON.parse(response.body)["result"]

  assert_includes result.dig("content", 0, "text"), "Recommended for 8: Pro."
  assert_equal "pro", result.dig("structuredContent", "recommended")
  fragment = result.dig("_meta", "poetry", "fragments", 0)

  assert_equal "plans", fragment["target"]
  assert_includes fragment["html"], "Recommended"
  assert_includes fragment["html"], %(data-mcp-tool="choose_plan")
  assert_includes fragment["html"], %(class="cn-table-cell whitespace-normal")
  assert_includes fragment["html"], "up to 10 seats"
  post "/mcp", params: { jsonrpc: "2.0", id: 4, method: "tools/call",
                         params: { name: "choose_plan", arguments: { plan: "pro", billing: "yearly" } } }.to_json,
               headers: headers

  assert_includes JSON.parse(response.body).dig("result", "_meta", "poetry", "fragments", 0, "html"), "Pro chosen"
end

test "the site hosts its own app: the demo renders the frame and the endpoint answers the app's calls" do
  get "/demos/mcp-app?team_size=12"

  assert_response :success
  assert_includes response.body, %(data-controller="poetry--agent--mcp-app-host")
  assert_includes response.body, %(data-poetry--agent--mcp-app-host-rpc-url-value="/mcp-apps/rpc")
  assert_includes response.body, %(data-poetry--agent--mcp-app-host-debug-value="true")
  assert_includes response.body, "Recommended for 12: Team."
  assert_includes response.body, "Inline sandbox mode"
  headers = { "CONTENT_TYPE" => "application/json", "HTTP_SEC_FETCH_SITE" => "same-origin" }
  post "/mcp-apps/rpc", params: { server: "poetry-docs", method: "tools/call", params: { name: "choose_plan", arguments: { plan: "pro", billing: "yearly" } } }.to_json, headers: headers

  assert_response :success
  assert_includes JSON.parse(response.body).dig("result", "_meta", "poetry", "fragments", 0, "html"), "Pro chosen"
  post "/mcp-apps/rpc", params: { server: "poetry-docs", method: "tools/list", params: {} }.to_json, headers: headers

  assert_response :forbidden
  assert_equal(-32_601, JSON.parse(response.body).dig("error", "code"))
  post "/mcp-apps/rpc", params: { server: "poetry-docs", method: "resources/read", params: { uri: "ui://poetry-docs/plans" } }.to_json, headers: headers

  assert_response :success
  assert_includes JSON.parse(response.body).dig("result", "contents", 0, "text"), %(data-mcp-region="plans")
  post "/mcp-apps/rpc", params: "nope", headers: headers

  assert_response :bad_request
end

  test "the site's MCP server answers at /mcp" do
    post "/mcp", params: { jsonrpc: "2.0", id: 1, method: "tools/list" }.to_json,
                 headers: { "CONTENT_TYPE" => "application/json", "ACCEPT" => "application/json" }

    assert_response :success
    assert_includes JSON.parse(response.body).dig("result", "tools").map { |t| t["name"] }, "describe_component"

    get "/mcp"

    assert_response :method_not_allowed
  end

  test "the agent docs ride the mounted engine" do
    get "/poetry/llms.txt"

    assert_response :success
  end

  test "every catalog page renders" do
    # The whole-gallery gate: a broken example partial 500s its page; a
    # page with no examples must still 200 with the Empty state.
    Poetry::Docs::DocsCatalog.all.each do |entry|
      get entry.path

      assert_response :success, "#{entry.path} failed to render"
    end
  end
  test "a guessed /docs/<page> address redirects permanently to the canonical page" do
    get "/docs/installation"

    assert_response :moved_permanently
    assert_redirected_to "/installation"

    get "/docs/components/button"

    assert_redirected_to "/components/button"
  end

  test "an unknown /docs/ path stays a 404" do
    get "/docs/no-such-page"

    assert_response :not_found
  end

  # The dummy requires none of the paginators, as a host that only mounts
  # the engine does not: the engine has to load what the guide uses.
  test "the pagination guide pages one collection through all three paginators" do
    get pagination_path

    assert_response :success
    assert_select "nav[aria-label=pagination]", minimum: 3
  end
end
