# frozen_string_literal: true

require "test_helper"

module Poetry
  module Agent
    # poetry-agent: the MCP server. #handle is a pure JSON-RPC
    # request->response function, so the whole protocol surface is tested
    # without stdio. Entries are inline (self-contained); check rides the
    # real controllers manifest via the shared catalog.
    class MCPServerTest < Minitest::Test
      ENTRIES = {
        "poetry/ui/tabs" => {
          "class_name" => "Poetry::Ui::Tabs::Component", "bem_block" => "poetry-ui-tabs",
          "styles" => [], "options" => [], "slots" => [],
          "controllers" => [{ "identifier" => "poetry--core--tabs", "targets" => [], "values" => [],
                              "actions" => %w[activate setValue] }],
          "tools" => [{ "name" => "set_value", "description" => "Activate the tab whose value matches.",
                        "inputSchema" => { "type" => "object", "properties" => { "value" => { "type" => "string" } },
                                           "required" => ["value"] },
                        "annotations" => { "readOnlyHint" => false, "untrustedContentHint" => false,
                                           "consequentialHint" => false, "debugging" => false },
                        "executes" => "poetry--core--tabs#setValue" }]
        },
        "poetry/ui/button" => {
          "class_name" => "Poetry::Ui::Button::Component", "bem_block" => "poetry-ui-button",
          "styles" => [{ "name" => "variant", "type" => "symbol", "variants" => %w[default destructive ghost] }],
          "options" => [{ "name" => "loading", "type" => "boolean" }],
          "slots" => [],
          "parts" => [
            { "name" => "button", "description" => "The control itself",
              "states" => [{ "attr" => "data-loading", "condition" => "loading: is set" }] }
          ],
          "agent_rules" => ["Use poetry_button - never a raw <button>."]
        },
        "poetry/ui/command/dialog" => {
          "class_name" => "Poetry::Ui::Command::DialogComponent", "bem_block" => "poetry-ui-command-dialog",
          "styles" => [], "options" => [{ "name" => "hotkey", "type" => "string" }], "slots" => [],
          "controllers" => [{ "identifier" => "poetry--core--dialog", "targets" => ["dialog"],
                              "values" => %w[hotkey], "actions" => %w[open close toggle] }]
        },
        "poetry/ui/icon" => {
          "class_name" => "Poetry::Ui::Icon::Component", "bem_block" => "poetry-ui-icon",
          "styles" => [],
          "options" => [{ "name" => "name", "type" => "symbol", "required" => true, "format" => "icon-name" }],
          "slots" => []
        },
        "poetry/ui/empty_state" => {
          "class_name" => "Poetry::Ui::EmptyState::Component", "bem_block" => "poetry-ui-empty-state",
          "styles" => [], "options" => [{ "name" => "title", "type" => "string" }],
          "slots" => [{ "name" => "media", "many" => false, "types" => %w[icon image],
                        "setter_args" => { "icon" => 0, "image" => 0 } },
                      { "name" => "action", "many" => true, "component" => "poetry/ui/button" }],
          "requires_content" => "the message",
          "required_slots" => { "action" => "the way out" },
          "requires_any" => [{ "content" => true, "slots" => ["media"], "options" => ["title"],
                               "hint" => "something visible" }]
        },
        "poetry/ui/alert" => {
          "class_name" => "Poetry::Ui::Alert::Component", "bem_block" => "poetry-ui-alert",
          "styles" => [], "options" => [],
          "slots" => [{ "name" => "icon", "many" => false, "component" => "poetry/ui/icon" },
                      { "name" => "title", "many" => false }]
        }
      }.freeze

      HELPER_ENTRIES = {
        "poetry_input_group_addon" => {
          "options" => [{ "name" => "align", "type" => "symbol",
                          "variants" => %w[inline-start inline-end block-start block-end] }]
        }
      }.freeze

      def server
        catalog = Poetry::Core::Check::Catalog.new(ENTRIES, helper_entries: HELPER_ENTRIES,
                                                            icon_names: %w[circle-alert triangle-alert])
        MCP::Server.new(entries: ENTRIES, catalog: catalog)
      end

      BLOCKS = {
        "data-index" => { "title" => "Data index", "description" => "A records screen.",
                          "components" => %w[badge button table],
                          "keywords" => %w[records invoices listing],
                          "template" => "blocks/data_index.html.erb" }
      }.freeze

      BLOCK_TEMPLATE = <<~ERB
        <%# poetry:block title="Data index" description="A records screen." %>
        <section><%= poetry_badge { "Fulfilled" } %></section>
      ERB

      def with_blocks_server
        require "tmpdir"
        Dir.mktmpdir("agent-blocks") do |dir|
          Pathname(dir).join("blocks").mkpath
          Pathname(dir).join("blocks/data_index.html.erb").write(BLOCK_TEMPLATE)
          catalog = Poetry::Core::Check::Catalog.new(ENTRIES, helper_entries: HELPER_ENTRIES)
          yield MCP::Server.new(entries: ENTRIES, catalog: catalog, blocks: BLOCKS, root: dir)
        end
      end

      def call(name, arguments = {})
        call_on(server, name, arguments)
      end

      def call_on(target, name, arguments = {})
        tool_result(target, name, arguments).dig("content", 0, "text")
      end

      # The result of one tools/call, as the gem answers it.
      def tool_result(target, name, arguments = {})
        target.handle("jsonrpc" => "2.0", "id" => 1, "method" => "tools/call",
                      "params" => { "name" => name, "arguments" => arguments })["result"]
      end

      # --- protocol ---

      def test_describe_component_full_surfaces_the_declared_tools
        reply = call("describe_component", "name" => "tabs", "detail" => "full")
        text = reply.is_a?(String) ? reply : reply.dig("result", "content", 0, "text")

        assert_includes text, "- tool set_value (mutating; params: value (string, required))"
        assert_includes text, "dispatches poetry--core--tabs#setValue"
        assert_includes text, "opt in with webmcp:"
      end

      def test_initialize_advertises_protocol_and_server_info
        params = { "protocolVersion" => MCP::PROTOCOL_VERSION, "capabilities" => {},
                   "clientInfo" => { "name" => "test", "version" => "0" } }
        result = server.handle("jsonrpc" => "2.0", "id" => 1, "method" => "initialize", "params" => params)["result"]

        assert_equal MCP::PROTOCOL_VERSION, result["protocolVersion"]
        assert_equal "poetry-agent", result.dig("serverInfo", "name")
        assert result.dig("capabilities", "tools")
      end

      ICON_TAGS = { "trash" => %w[garbage delete remove], "circle-alert" => %w[warning error],
                    "x" => %w[cancel close delete] }.freeze

      def icon_server
        finder = Poetry::Core::Icons::Finder.new(names: %w[circle-alert trash triangle-alert x],
                                                 aliases: { "alert-circle" => "circle-alert" }, tags: ICON_TAGS)
        catalog = Poetry::Core::Check::Catalog.new(ENTRIES, helper_entries: HELPER_ENTRIES)
        MCP::Server.new(entries: ENTRIES, catalog: catalog, icons: finder)
      end

      def test_find_icon_answers_a_meaning_with_names_best_first
        text = call_on(icon_server, "find_icon", "query" => "delete")

        assert_equal <<~TEXT.chomp, text
          2 icons for "delete", best first:
          - trash (filed under: delete, garbage, remove)
          - x (filed under: delete, cancel, close)
          Render one with poetry_icon(name: :trash). A name with a hyphen is a quoted symbol, as in poetry_icon(name: :"circle-alert").
        TEXT
      end

      def test_find_icon_writes_a_hyphenated_name_as_a_quoted_symbol_and_keeps_the_limit
        text = call_on(icon_server, "find_icon", "query" => "alert", "limit" => 1)

        assert_includes text, %(1 icon for "alert", best first:)
        assert_includes text, "- circle-alert (filed under: warning, error)"
        assert_includes text, %(poetry_icon(name: :"circle-alert"))
        refute_includes text, "triangle-alert"
      end

      def test_find_icon_says_so_when_nothing_answers_or_no_set_is_bundled
        nothing = call_on(icon_server, "find_icon", "query" => "zeppelin")

        assert_includes nothing, %(No icon answers "zeppelin".)
        assert_includes nothing, "one or two plain words"
        assert_includes call("find_icon", "query" => "delete"), "this bundle has no icon set to search"
      end

      def test_the_server_and_its_finder_print_short
        assert_equal "#<Poetry::Agent::MCP::Server 13 tools, #{ENTRIES.size} components>", icon_server.inspect
        assert_equal "#<Poetry::Core::Icons::Finder 4 icons>", icon_server.instance_variable_get(:@icons).inspect
      end

      def test_report_feedback_answers_with_a_link_and_sends_nothing
        text = call("report_feedback", "summary" => "Badge has no warning variant", "kind" => "variant",
                                       "component" => "badge", "wanted" => "An amber badge for a late order.",
                                       "workaround" => "Used the outline badge with a class.")
        link = text.lines[1].chomp
        query = URI.decode_www_form(URI(link).query).to_h

        assert_equal "Nothing was sent. To report this, open the link and press Submit:", text.lines.first.chomp
        assert_equal "https://github.com/roboruby/poetry/issues/new", link.split("?").first
        assert_equal "Feedback: Badge has no warning variant", query["title"]
        assert_equal "feedback.yml", query["template"]
        assert_equal %w[variant badge], query.values_at("kind", "component")
        assert_equal "Used the outline badge with a class.", query["workaround"]
        assert_equal "poetry-agent #{Poetry::Agent::VERSION}", query["source"]
        refute query.key?("labels"), "the form labels the issue; a label in the link shuts outsiders out"
        assert_includes text, "**What was done instead:** Used the outline badge with a class."
      end

      def test_report_feedback_requires_a_summary_and_reads_no_kind_as_other
        missing = tool_result(server, "report_feedback", "summary" => "")

        assert missing["isError"]
        assert_includes call("report_feedback", "summary" => "No timeline component"), "**Kind:** other"
      end

      # The tool's kinds are the report's own, and the three that a word
      # does not explain are explained in the schema, once.
      def test_report_feedback_takes_the_reports_kinds_and_explains_the_three_that_need_it
        tool = MCP::TOOLS.find { |entry| entry["name"] == "report_feedback" }
        kind = tool.dig("inputSchema", "properties", "kind")

        assert_equal Poetry::Agent::FeedbackReport::KINDS, kind["enum"]
        %w[bug: check: tool:].each { |word| assert_includes kind["description"], word }
        assert_includes call("report_feedback", "summary" => "A wrong finding", "kind" => "check"), "**Kind:** check"
        refute MCP::TOOLS.any? { |entry| entry["name"] == "report_gap" }, "one tool reports, under one name"
      end

      def test_every_request_is_an_event_naming_the_tool_and_leaving_its_arguments_out
        events = []
        subscriber = ActiveSupport::Notifications.subscribe("request.poetry_agent") { |event| events << event.payload }
        call("describe_component", "name" => "button")
        call("check", "source" => %(<%= poetry_button { "Save" } %>))
        server.handle("jsonrpc" => "2.0", "id" => 9, "method" => "tools/list")

        assert_equal(%w[describe_component check], events.filter_map { |payload| payload[:tool] })
        assert_equal(%w[tools/call tools/call tools/list], events.map { |payload| payload[:method] })
        assert(events.none? { |payload| payload.key?(:tool_arguments) || payload.to_s.include?("poetry_button") })
      ensure
        ActiveSupport::Notifications.unsubscribe(subscriber)
      end

      def test_a_deprecated_option_is_marked_in_a_components_contract
        entries = ENTRIES.merge("poetry/ui/button" => ENTRIES.fetch("poetry/ui/button").merge(
          "options" => [{ "name" => "kind", "type" => "symbol",
                          "deprecated" => { "use" => "variant", "since" => "0.2.0" } }]
        ))
        target = MCP::Server.new(entries: entries, catalog: Poetry::Core::Check::Catalog.new(entries))

        assert_includes call_on(target, "describe_component", "name" => "button"),
                        "- kind: symbol (DEPRECATED since 0.2.0 - use variant:)"
      end

      # An option declared with the any-value type has no type name in the
      # registry. Its line says any, where it once left the type blank.
      def test_an_untyped_option_reads_any_in_a_components_contract
        entries = ENTRIES.merge("poetry/ui/button" => ENTRIES.fetch("poetry/ui/button").merge(
          "options" => [{ "name" => "config", "type" => nil, "required" => true,
                          "description" => "The series config." },
                        { "name" => "label", "type" => "string", "description" => "The text." }]
        ))
        target = MCP::Server.new(entries: entries, catalog: Poetry::Core::Check::Catalog.new(entries))
        lines = call_on(target, "describe_component", "name" => "button").lines(chomp: true)

        assert_includes lines, "- config: any (required) - The series config."
        assert_includes lines, "- label: string - The text."
      end

      def test_find_icon_and_check_say_where_brand_marks_are
        finder = Poetry::Core::Icons::Finder.new(names: %w[plug trash], tags: { "plug" => %w[integration connect] },
                                                 hint: "This set draws no brand marks")
        catalog = Poetry::Core::Check::Catalog.new(ENTRIES, helper_entries: HELPER_ENTRIES, icon_names: %w[plug trash],
                                                            icon_finder: finder)
        target = MCP::Server.new(entries: ENTRIES, catalog: catalog, icons: finder)

        assert_equal %(No icon answers "github". #{MCP::Server::ICON_HINT} This set draws no brand marks),
                     call_on(target, "find_icon", "query" => "github")
        assert_includes call_on(target, "find_icon", "query" => "integration"), "This set draws no brand marks"
        refute_includes call_on(target, "find_icon", "query" => "plug"), "brand marks"
        assert_includes call_on(target, "check", "source" => %(<%= poetry_icon(name: :github) %>)),
                        %(name: "github" is not in the icon set - This set draws no brand marks)
      end

      def test_the_bundled_server_sends_the_agents_section_as_its_instructions
        text = MCP::Bundled.server(app_root: Dir.mktmpdir).instructions

        assert_includes text, "FIRST MOVE on any UI brief: call the poetry MCP `compose` tool"
        assert_match(/\A## Building UI with Poetry \(\d+ components/, text,
                     "the same heading an install writes, counts and all")
        refute_includes text, "poetry:agents:", "the markers are a file's, not a message's"
      end

      def test_an_app_that_already_holds_the_section_is_pointed_at_it_and_a_hosted_server_sends_it_whole
        Dir.mktmpdir do |app|
          File.write(File.join(app, "AGENTS.md"),
                     "# Mine\n\n<!-- poetry:agents:begin -->\n...\n<!-- poetry:agents:end -->\n")

          assert_equal MCP::Instructions::POINTER, MCP::Bundled.server(app_root: app).instructions
          hosted = MCP::Bundled.server(app_root: app, local: false).instructions

          assert_equal "#{MCP::Bundled.server(app_root: Dir.mktmpdir).instructions}\n\n#{MCP::Instructions::HOSTED}",
                       hosted, "the whole section, then the tools it leaves out"
        end
      end

      def test_a_local_server_says_nothing_of_the_tools_a_hosted_one_leaves_out
        refute_includes MCP::Bundled.server(app_root: Dir.mktmpdir).instructions, MCP::Instructions::HOSTED
      end

      def test_screenshot_refuses_an_address_elsewhere_and_says_what_to_do_when_the_app_is_not_running
        elsewhere = server.send(:dispatch, "screenshot", "path" => "https://example.com/")
        closed = TCPServer.open("127.0.0.1", 0) { |listener| listener.addr[1] }
        stopped = server.send(:dispatch, "screenshot", "path" => "http://127.0.0.1:#{closed}/orders")

        [elsewhere, stopped].each { |answer| assert_predicate answer, :error? }
        assert_includes elsewhere.to_h[:content].first[:text], "only a page of the app on this machine"
        assert_includes stopped.to_h[:content].first[:text], "start the app (bin/dev)"
        assert_includes MCP::TOOLS.map { |tool| tool["name"] }, "screenshot"
      end

      def test_the_bundled_server_points_a_brand_at_the_brand_set
        target = MCP::Bundled.server(app_root: Dir.mktmpdir)

        assert_includes call_on(target, "find_icon", "query" => "github"), "Lucide draws no brand marks"
        assert_includes call_on(target, "check", "source" => %(<%= poetry_icon(name: :github) %>)),
                        "library: :simple_icons"
      end

      def app_server(root)
        catalog = Poetry::Core::Check::Catalog.new(ENTRIES, helper_entries: HELPER_ENTRIES,
                                                            icon_names: %w[circle-alert triangle-alert])
        MCP::Server.new(entries: ENTRIES, catalog: catalog, app_root: root)
      end

      def test_check_reads_a_template_by_its_path_and_reports_under_file_and_line
        Dir.mktmpdir do |root|
          FileUtils.mkdir_p(File.join(root, "app/views/orders"))
          File.write(File.join(root, "app/views/orders/index.html.erb"),
                     %(<h1>Orders</h1>\n<%= poetry_buton { "Save" } %>\n))
          File.write(File.join(root, "app/views/orders/show.html.erb"), %(<%= poetry_button { "Save" } %>\n))
          target = app_server(root)

          one = call_on(target, "check", "path" => "app/views/orders/index.html.erb")
          both = call_on(target, "check", "paths" => %w[app/views/orders/index.html.erb app/views/orders/show.html.erb])

          assert_match(%r{\AFAIL - 1 error\(s\), 0 warning\(s\)\n- \[error\] app/views/orders/index\.html\.erb:2: },
                       one)
          assert_equal one, both, "a clean file adds nothing"
          assert_equal "PASS - 0 error(s), 0 warning(s)",
                       call_on(target, "check", "path" => "app/views/orders/show.html.erb")
        end
      end

      def test_check_reads_nothing_outside_the_app_and_says_what_it_needs
        Dir.mktmpdir do |root|
          target = app_server(root)

          assert_includes call_on(target, "check", "path" => "../../etc/passwd"), "is outside the app"
          assert_includes call_on(target, "check", "path" => "/etc/passwd"), "is outside the app"
          assert_includes call_on(target, "check", "path" => "app/views/none.html.erb"), "no such file in the app"
          assert_includes call_on(target, "check"), "missing required argument source, path or paths"
          assert tool_result(target, "check", "path" => " ")["isError"]
          assert_includes call("check", "path" => "app/views/x.html.erb"), "this server has no app to read files from"
          assert_match(/\AFAIL - 1 error/, call_on(target, "check", "source" => %(<%= poetry_buton { "x" } %>)))
        end
      end

      def test_find_icon_requires_a_query
        result = tool_result(icon_server, "find_icon", "query" => " ")

        assert result["isError"]
        assert_includes result.dig("content", 0, "text"), "find_icon: missing required argument query"
      end

      def test_the_bundled_server_searches_lucide_by_meaning
        text = call_on(MCP::Bundled.server(app_root: Dir.mktmpdir), "find_icon", "query" => "delete", "limit" => 6)

        assert_includes text, "- trash (filed under: delete"
        assert_includes text, "- delete"
      end

      # Lucide renames icons and keeps the old names as aliases: an agent
      # that asks by a name it learned before is answered with the icon
      # that name renders now (arrow-down-az is arrow-down-a-z).
      def test_the_bundled_server_finds_a_lucide_icon_by_the_name_it_had_before
        server = MCP::Bundled.server(app_root: Dir.mktmpdir)

        assert_match(/^- arrow-down-a-z\b/, call_on(server, "find_icon", "query" => "arrow-down-az", "limit" => 1))
      end

      # A gem the bundle holds adds tools of its own (poetry-figma's Figma tools): listed after the server's own,
      # answered through its block, and an error it raises answered as a tool error.
      def test_a_tool_another_gem_adds_is_listed_and_answers
        definition = { "name" => "echo_back", "description" => "Says the word back.",
                       "inputSchema" => { "type" => "object", "properties" => { "word" => { "type" => "string" } },
                                          "required" => ["word"] },
                       "annotations" => MCP::READS }
        MCP.add_tool(definition) { |arguments| arguments["word"] == "fail" ? raise("no such word") : arguments["word"] }
        tools = server.handle("jsonrpc" => "2.0", "id" => 2, "method" => "tools/list").dig("result", "tools")

        assert_equal "echo_back", tools.last["name"]
        assert_equal "hello", call("echo_back", "word" => "hello")
        failed = tool_result(server, "echo_back", "word" => "fail")

        assert failed["isError"]
        assert_equal "echo_back: no such word", failed.dig("content", 0, "text")
        assert_match(/missing required argument word/, call("echo_back", "word" => " "))
      ensure
        MCP.added_tools.delete("echo_back")
      end

      def names_served_by(target)
        target.handle("jsonrpc" => "2.0", "id" => 2, "method" => "tools/list").dig("result", "tools")
              .map { |tool| tool["name"] }
      end

      # The stdio server an editor starts serves every tool; a hosted one
      # leaves out screenshot and the tools other gems add, whether its
      # gem server was built before it was made hosted or after.
      def test_the_stdio_server_serves_every_tool_and_a_hosted_one_the_catalog_tools
        MCP.add_tool({ "name" => "echo_back", "description" => "Says the word back.",
                       "inputSchema" => { "type" => "object" }, "annotations" => MCP::READS }) { "said" }
        output = StringIO.new
        request = JSON.generate({ "jsonrpc" => "2.0", "id" => 1, "method" => "tools/list" })
        MCP::Bundled.server(app_root: Dir.mktmpdir).serve(input: StringIO.new("#{request}\n"), output: output)
        every = MCP::TOOLS.map { |tool| tool["name"] } + ["echo_back"]
        catalog = every - %w[screenshot echo_back]

        assert_equal(every, JSON.parse(output.string).dig("result", "tools").map { |tool| tool["name"] })
        assert_equal catalog, names_served_by(MCP::Bundled.server(app_root: Dir.mktmpdir, local: false))
        built = server.tap(&:mcp)

        assert_equal every, names_served_by(built)
        assert_equal catalog, names_served_by(built.hosted)
        assert_equal catalog, names_served_by(server.hosted)
        assert_equal "said", call("echo_back"), "a server not made hosted still serves it"
      ensure
        MCP.added_tools.delete("echo_back")
      end

      def test_tools_list_advertises_the_read_only_tools_compose_first
        tools = server.handle("jsonrpc" => "2.0", "id" => 2, "method" => "tools/list").dig("result", "tools")
        names = tools.map { |tool| tool["name"] }

        assert_equal %w[compose build_page list_components describe_component check list_blocks
                        describe_block list_recipes find_icon get_skill guidance report_feedback screenshot], names
        writers = tools.reject { |tool| tool.dig("annotations", "readOnlyHint") }.map { |tool| tool["name"] }

        assert_equal ["screenshot"], writers, "every tool reads but the one that saves a picture"
        compose = tools.first

        assert_includes compose["description"], "CALL THIS FIRST"
        assert_includes compose["description"], "known losing path"
      end

      # --- compose (the unconditional first move) ---

      def test_compose_routes_a_page_brief_into_the_matching_block_with_source
        with_blocks_server do |blocks_server|
          text = call_on(blocks_server, "compose",
                         "brief" => "An invoices table listing records with totals")

          assert_includes text, "STRONG BLOCK MATCH"
          assert_includes text, "start from `data-index` and adapt it in place"
          assert_includes text, %(<%= poetry_badge { "Fulfilled" } %>), "the source is inline"
          refute_includes text, "poetry:block title=", "the metadata header is stripped"
          assert_includes text, "check tool as the LAST action"
        end
      end

      def test_compose_routes_a_component_brief_to_components_with_the_catalog_visible
        with_blocks_server do |blocks_server|
          text = call_on(blocks_server, "compose", "brief" => "A destructive delete button with an icon")

          assert_includes text, "No block covers this brief"
          assert_includes text, "button (`poetry_button`)"
          assert_includes text, "icon (`poetry_icon`)"
          assert_includes text, "- data-index: Data index", "the catalog stays visible for scale changes"
          assert_includes text, "check tool as the LAST action"
        end
      end

      def test_compose_without_a_brief_asks_for_one_and_lists_the_blocks
        with_blocks_server do |blocks_server|
          text = call_on(blocks_server, "compose")

          assert_includes text, "compose needs the brief text"
          assert_includes text, "data-index"
        end
      end

      def test_compose_scoring_is_stem_deduplicated
        with_blocks_server do |blocks_server|
          # "records record" is ONE stem: 2 points, under the threshold -
          # repetition and plural variants are not signal.
          text = call_on(blocks_server, "compose", "brief" => "records record")

          assert_includes text, "No block covers this brief"
        end
      end

      def test_describe_component_carries_the_block_back_reference
        with_blocks_server do |blocks_server|
          text = call_on(blocks_server, "describe_component", "name" => "button")

          assert_includes text, "in blocks: data-index"
          assert_includes text, "start there (describe_block), not from scratch"
        end
        refute_includes call("describe_component", "name" => "button"), "in blocks:",
                        "a blockless registry adds no back-reference"
      end

      # --- the blocks surface ---

      def test_list_blocks_teaches_the_catalog_and_empty_registries_say_so
        with_blocks_server do |blocks_server|
          text = call_on(blocks_server, "list_blocks")

          assert_includes text, "- data-index: Data index - A records screen. [composes: badge, button, table]"
        end
        assert_includes call("list_blocks"), "no blocks in this registry"
      end

      def test_list_recipes_teaches_the_channel_and_empty_registries_say_so
        recipes = [{ "name" => "skill-poetry", "title" => "poetry skill bundle",
                     "description" => "The component-usage skill.",
                     "files" => [{ "path" => "SKILL.md", "target" => ".claude/skills/poetry/SKILL.md" }] }]
        catalog = Poetry::Core::Check::Catalog.new(ENTRIES, helper_entries: HELPER_ENTRIES)
        server = MCP::Server.new(entries: ENTRIES, catalog: catalog, recipes: recipes)
        text = call_on(server, "list_recipes")

        assert_includes text, "- skill-poetry: poetry skill bundle - The component-usage skill."
        assert_includes text, "[installs: .claude/skills/poetry/SKILL.md]"

        assert_includes call("list_recipes"), "no recipes in this registry"
      end

      # Past a dozen files a recipe's line counts them and names the folder
      # they share.
      def test_list_recipes_counts_the_files_of_a_recipe_with_more_than_a_dozen
        installs = lambda do |targets|
          recipes = [{ "name" => "skill-poetry", "title" => "poetry skill bundle", "description" => "The skill.",
                       "files" => targets.map { |target| { "path" => target, "target" => target } } }]
          catalog = Poetry::Core::Check::Catalog.new(ENTRIES, helper_entries: HELPER_ENTRIES)
          line = call_on(MCP::Server.new(entries: ENTRIES, catalog: catalog, recipes: recipes), "list_recipes")
          line.delete_prefix("- skill-poetry: poetry skill bundle - The skill. ")
        end
        dozen = Array.new(12) { |at| ".claude/skills/poetry/references/forms/#{at}.md" }

        assert_equal "[installs: #{dozen.join(", ")}]", installs.call(dozen)
        assert_equal "[installs: 13 files under .claude/skills/poetry/references/forms/]",
                     installs.call(dozen + [".claude/skills/poetry/references/forms/12.md"])
        assert_equal "[installs: 13 files under .claude/skills/poetry/]",
                     installs.call(dozen + [".claude/skills/poetry/SKILL.md"])
        assert_equal "[installs: 13 files under .claude/skills/]",
                     installs.call(dozen + [".claude/skills/poetry-design/SKILL.md"])
        assert_equal "[installs: 13 files under .claude/skills/]",
                     installs.call([".claude/skills/poetry-design/SKILL.md"] + dozen)
        assert_equal "[installs: 13 files]", installs.call(dozen + ["docs/skills/poetry.md"])
        assert_equal "[installs: 13 files]", installs.call(dozen.first(6) + ["docs/skills/poetry.md"] + dozen.last(6))
        assert_equal "[installs: 13 files under .claude/skills/poetry/references/]",
                     installs.call(dozen.first(6) + [".claude/skills/poetry/references/data/0.md"] + dozen.last(6))
        assert_equal "[installs: 13 files]", installs.call(dozen + ["README.md"])
      end

      # The usage skill is a file for each component and block: its
      # recipe's line counts them, and stays a line.
      def test_the_usage_skills_recipe_is_one_line_that_counts_its_files
        listed = call_on(MCP::Bundled.server(app_root: Dir.mktmpdir), "list_recipes")
        line = listed.lines.grep(/\A- skill-poetry: /).first.chomp

        assert_operator line[%r{\[installs: (\d+) files under \.claude/skills/poetry/\]\z}, 1].to_i, :>, 100
        assert_operator line.size, :<, 400
      end

      # The bundled assembly hands the recipes over as a callable: reading
      # them costs a server that is never asked for them nothing.
      def test_recipes_handed_over_as_a_callable_are_read_once_and_only_when_asked_for
        asked = 0
        recipes = lambda do
          asked += 1
          [{ "name" => "skill-poetry", "title" => "poetry skill bundle", "description" => "The usage skill.",
             "files" => [{ "path" => "SKILL.md", "target" => ".claude/skills/poetry/SKILL.md" }] }]
        end
        catalog = Poetry::Core::Check::Catalog.new(ENTRIES, helper_entries: HELPER_ENTRIES)
        server = MCP::Server.new(entries: ENTRIES, catalog: catalog, recipes: recipes)
        call_on(server, "list_components")

        assert_equal 0, asked, "a tool that does not need the recipes read them"
        assert_includes call_on(server, "list_recipes"), "- skill-poetry: poetry skill bundle - The usage skill."
        call_on(server, "list_recipes")

        assert_equal 1, asked
      end

      # One catalog for the check tool and for `bin/poetry check`: the
      # assembly hands the server the catalog `Bundled.catalog` builds, and
      # it knows every icon set in the bundle by key.
      def test_the_assembled_server_checks_against_the_catalog_the_command_line_reads
        app = Dir.mktmpdir
        server = MCP::Bundled.assemble(app_root: app, instructions: false)
        catalog = MCP::Bundled.catalog(app_root: app)
        held = server.instance_variable_get(:@catalog)

        assert_equal catalog.helper_names.sort, held.helper_names.sort
        assert_equal catalog.icon_libraries.keys, held.icon_libraries.keys
        assert_includes held.icon_libraries.keys, "lucide"
        assert_equal catalog.internals, held.internals
        refute_empty held.internals
      end

      # A call that names a set is checked against that set. It was once
      # checked against the active one, which refused every name of another.
      def test_check_reads_a_call_that_names_its_icon_set_against_that_set
        server = MCP::Bundled.assemble(app_root: Dir.mktmpdir, instructions: false)
        named = call_on(server, "check", "source" => %(<%= poetry_icon(name: :trash, library: :lucide) %>))
        unknown = call_on(server, "check", "source" => %(<%= poetry_icon(name: :github, library: :simple_icons) %>))

        assert_match(/\APASS/, named)
        assert_includes unknown, "library: :simple_icons is not a registered icon set"
      end

      # The app's own choice of set answers find_icon and check: read from
      # its configuration source, never assumed.
      def test_the_active_icon_set_is_the_one_the_apps_configuration_names
        app = Dir.mktmpdir
        FileUtils.mkdir_p(File.join(app, "config/initializers"))
        # Read first: asking is what loads the bundle's icon gems, and this
        # test may be the first to ask.
        active = MCP::Bundled.icon_set(app)

        assert_equal Poetry::Core::Icons.set(:lucide), active
        assert_equal Poetry::Core::Icons.set(:lucide).names, MCP::Bundled.icon_names
        File.write(File.join(app, "config/initializers/poetry.rb"),
                   "Poetry::Core::Config.current.icon_library = :house_icons\n")

        assert_nil MCP::Bundled.icon_set(app), "a set no bundled gem provides: its names are the app's"
        assert_nil MCP::Bundled.icon_names(app)
        assert_nil MCP::Bundled.icon_tags(app)
        server = MCP::Bundled.assemble(app_root: app, instructions: false)

        assert_match(/\APASS/, call_on(server, "check", "source" => %(<%= poetry_icon(name: :"any-name") %>)),
                     "an icon of a set that cannot be read is checked for shape alone")
        assert_includes call_on(server, "check", "source" => %(<%= poetry_icon(name: :bad_shape) %>)),
                        "is not an icon name"
      end

      # The check over files is the library's sweep: a component's template
      # is compiled as the app's own task compiles it.
      def test_check_over_files_makes_the_run_the_apps_own_task_makes
        app = Dir.mktmpdir
        FileUtils.mkdir_p(File.join(app, "app/components"))
        File.write(File.join(app, "app/components/tile_component.html.erb"), "<div <%= attrs %>></div>\n")
        server = MCP::Bundled.assemble(app_root: app, instructions: false)
        text = call_on(server, "check", "path" => "app/components/tile_component.html.erb")
        sweep = MCP::Bundled.sweep(app_root: app)
        found = sweep.run(files: [File.join(app, "app/components/tile_component.html.erb")], app: false).findings

        assert_includes text, "does not compile under Herb"
        assert_equal(found.map(&:message), text.lines.drop(1).map { |line| line.split(": ", 2).last.chomp })
      end

      def test_an_assembly_for_a_caller_that_never_shakes_hands_composes_no_instructions
        app = Dir.mktmpdir

        assert_nil MCP::Bundled.assemble(app_root: app, instructions: false).instructions
        assert_includes MCP::Bundled.assemble(app_root: app).instructions, "FIRST MOVE on any UI brief"
        assert_equal call_on(MCP::Bundled.assemble(app_root: app), "list_recipes"),
                     call_on(MCP::Bundled.assemble(app_root: app, instructions: false), "list_recipes")
      end

      def test_describe_block_inlines_the_source_without_the_metadata_header
        with_blocks_server do |blocks_server|
          text = call_on(blocks_server, "describe_block", "name" => "data_index")

          assert_includes text, "# Data index (`data-index`)", "underscored names normalize"
          assert_includes text, "bin/rails g poetry:block data-index"
          assert_includes text, %(<%= poetry_badge { "Fulfilled" } %>)
          refute_includes text, "poetry:block title=", "the metadata header is stripped"
        end
      end

      def test_describe_block_unknown_name_points_at_list_blocks
        with_blocks_server do |blocks_server|
          assert_equal %(no such block: "nope" - call list_blocks),
                       call_on(blocks_server, "describe_block", "name" => "nope")
        end
      end

      # The usage skill's writer and these two tools ask Poetry::Core::LlmsText
      # for a block's text, so the file an agent opens and the tool it calls
      # cannot say different things.
      def test_a_blocks_file_in_the_usage_skill_is_what_describe_block_answers
        target = MCP::Bundled.server(app_root: Dir.mktmpdir)
        listed = call_on(target, "list_blocks")
        names = listed.lines.map { |line| line[/\A- ([a-z0-9-]+): /, 1] }

        assert_operator names.compact.size, :>, 5
        assert_equal names.compact, names, "every line of list_blocks names a block"
        names.each do |name|
          assert_equal "#{call_on(target, "describe_block", "name" => name)}\n",
                       call_on(target, "get_skill", "file" => "references/blocks/#{name}.md")
        end
        assert call_on(target, "get_skill", "file" => "references/blocks.md").end_with?("\n\n#{listed}\n"),
               "the blocks' index ends with the lines list_blocks answers"
      end

      # --- build_page (the guided page workflow) ---

      # A server with BOTH a blocks registry (for the snippets step) and a
      # host app_root (for probe/direct): a fake config, an importmap, a
      # Tailwind entry, and a theme-scoped CSS header.
      def with_build_server
        require "tmpdir"
        Dir.mktmpdir("agent-build") do |dir|
          root = Pathname(dir).join("registry")
          app = Pathname(dir).join("app")
          root.join("blocks").mkpath
          root.join("blocks/data_index.html.erb").write(BLOCK_TEMPLATE)
          app.join("config").mkpath
          app.join("config/poetry_components.yml").write(<<~YML)
            components:
              button: {}
              table: {}
            overrides:
              cn-card: { reason: "brand" }
          YML
          app.join("config/importmap.rb").write("pin \"application\"\n")
          app.join("app/assets/stylesheets").mkpath
          app.join("app/assets/stylesheets/poetry.css").write("/* poetry theme: vega */\n.style-vega {}\n")
          app.join("app/assets/tailwind").mkpath
          app.join("app/assets/tailwind/application.css").write("@import \"tailwindcss\";\n")
          catalog = Poetry::Core::Check::Catalog.new(ENTRIES, helper_entries: HELPER_ENTRIES,
                                                              icon_names: %w[circle-alert triangle-alert])
          yield MCP::Server.new(entries: ENTRIES, catalog: catalog, blocks: BLOCKS,
                                root: root.to_s, app_root: app.to_s)
        end
      end

      def test_build_page_needs_an_intent
        assert_includes call("build_page", "step" => "plan"), "build_page needs the intent"
      end

      def test_build_page_entry_routes_a_build_verb_into_the_probe_step
        # No app_root on the plain server: probe degrades, the sequence still starts.
        text = call("build_page", "intent" => "build a records index for invoices")

        assert_includes text, "mode: implement"
        assert_includes text, "STEP 1/5 - PROBE"
        assert_includes text, "Host app not visible", "probe degrades without a host"
        assert_includes text, %(step: "plan"), "it routes to the next step"
      end

      def test_build_page_probe_reads_the_host_when_present
        with_build_server do |target|
          text = call_on(target, "build_page", "intent" => "build a dashboard", "step" => "probe")

          assert_includes text, "2 component(s) configured, 1 declared cn-* override"
          assert_includes text, "theme: vega"
          assert_includes text, "Tailwind entry found"
          assert_includes text, "importmap"
          assert_includes text, %(step: "plan")
        end
      end

      def test_build_page_plan_matches_an_archetype_with_states_and_edge_cases
        text = call("build_page", "intent" => "a dashboard overview for the admin workspace",
                                  "step" => "plan")

        assert_includes text, "MATCH: Admin dashboard"
        assert_includes text, "`admin-dashboard`"
        assert_includes text, "Start from block `app-shell`"
        assert_includes text, "Section order:"
        assert_includes text, "States a real screen handles"
        assert_includes text, "Draw them: the sample data holds at least one item in EACH state"
        assert_includes text, "Edge cases that bite:"
        assert_includes text, %(step: "direct")
      end

      def test_build_page_plan_falls_back_to_the_seed_note_when_nothing_matches
        text = call("build_page", "intent" => "xyzzy plugh frobnicate", "step" => "plan")

        assert_includes text, "No archetype strongly matched"
        assert_includes text, "SEED"
        assert_includes text, "compose"
      end

      def test_build_page_direct_is_theme_derived_and_delegates_the_vocabulary
        with_build_server do |target|
          text = call_on(target, "build_page", "intent" => "a settings page", "step" => "direct")

          assert_includes text, "THEME-DERIVED"
          assert_includes text, "Installed theme: `vega`"
          assert_includes text, "references/theme.md"
          assert_includes text, "No DESIGN.md here"
          assert_includes text, %(step: "snippets")
        end
      end

      def test_build_page_snippets_routes_source_like_compose
        with_build_server do |target|
          text = call_on(target, "build_page",
                         "intent" => "An invoices table listing records with totals", "step" => "snippets")

          assert_includes text, "STRONG BLOCK MATCH", "snippets reuses the compose router"
          assert_includes text, %(<%= poetry_badge { "Fulfilled" } %>), "the block source is inline"
          assert_includes text, %(step: "verify")
        end
      end

      def test_build_page_verify_is_the_executable_gate
        pass = call("build_page", "intent" => "x", "step" => "verify",
                                  "source" => %(<%= poetry_button(variant: :ghost) { "x" } %>))
        fail_ = call("build_page", "intent" => "x", "step" => "verify",
                                   "source" => %(<%= poetry_button(variant: :nope) { "x" } %>))
        no_source = call("build_page", "intent" => "x", "step" => "verify")

        assert_includes pass, "PASS - the guided build is DONE"
        assert_includes fail_, "FAIL - not done"
        assert_includes fail_, "not a poetry_button variant"
        assert_includes no_source, "Pass your built ERB as `source`"
      end

      def test_build_page_review_and_harden_verbs_stay_read_only
        review = call("build_page", "intent" => "review this dashboard for issues")
        harden = call("build_page", "intent" => "harden the a11y of this settings page")

        assert_includes review, "REQUEST MODE: review"
        assert_includes review, "an audit does not become an edit"
        refute_includes review, "STEP 1/5", "a review never enters the build sequence"
        assert_includes harden, "REQUEST MODE: harden"
        assert_includes harden, "read-only recon"
      end

      def test_build_page_shape_verb_plans_without_probing
        text = call("build_page", "intent" => "plan the architecture of a pricing page")

        assert_includes text, "mode: shape"
        assert_includes text, "STEP 2/5 - PLAN"
        assert_includes text, "pricing"
        refute_includes text, "STEP 1/5 - PROBE", "shape skips probe"
      end

      def test_build_page_rejects_an_unknown_step
        assert_includes call("build_page", "intent" => "x", "step" => "frobnicate"), "not one of"
      end

      def test_apps_join_the_roster_as_resources_with_the_extension_declared
        renderer = Object.new.tap { |fake| fake.define_singleton_method(:render) { |**| "<html>" } }
        document = Apps::Document.new(uri: "ui://poetry/plans", name: "plans", template: "apps/plans",
                                      origin: "https://docs.example", renderer: renderer)
        target = server.apps(document)
        target.mcp.define_tool(name: "show_plans", meta: document.tool_meta) do |**|
          Apps.result(text: "Plans", fragments: [Apps.fragment("plans", "<p>Pro</p>")]).to_response
        end
        params = { "protocolVersion" => MCP::PROTOCOL_VERSION, "capabilities" => {},
                   "clientInfo" => { "name" => "test", "version" => "0" } }
        capabilities = target.handle("jsonrpc" => "2.0", "id" => 1, "method" => "initialize", "params" => params)
                             .dig("result", "capabilities")

        assert capabilities.key?("resources")
        assert_equal({ "mimeTypes" => [Apps::Document::MIME_TYPE] },
                     capabilities.dig("extensions", "io.modelcontextprotocol/ui"))
        resources = target.handle("jsonrpc" => "2.0", "id" => 2, "method" => "resources/list").dig("result",
                                                                                                   "resources")

        assert_equal(["ui://poetry/plans"], resources.map { |resource| resource["uri"] })
        read = target.handle("jsonrpc" => "2.0", "id" => 3, "method" => "resources/read",
                             "params" => { "uri" => "ui://poetry/plans" }).dig("result", "contents", 0)

        assert_equal "<html>", read["text"]
        assert_equal ["https://docs.example"], read.dig("_meta", "ui", "csp", "resourceDomains")
        result = tool_result(target, "show_plans", {})

        assert_equal "<p>Pro</p>", result.dig("_meta", "poetry", "fragments", 0, "html")
        assert_includes target.handle("jsonrpc" => "2.0", "id" => 4, "method" => "tools/list").dig("result", "tools")
                              .map { |tool| tool["name"] }, "show_plans"
        assert_raises(ArgumentError) { target.apps(document) }
        refute server.handle("jsonrpc" => "2.0", "id" => 1, "method" => "initialize", "params" => params)
                     .dig("result", "capabilities").key?("resources"), "a server without apps declares tools alone"
      end

      def test_a_notification_gets_no_reply
        assert_nil server.handle("jsonrpc" => "2.0", "method" => "notifications/initialized")
      end

      def test_an_unknown_method_is_a_json_rpc_error
        response = server.handle("jsonrpc" => "2.0", "id" => 9, "method" => "nonsense")

        assert_equal(-32_601, response.dig("error", "code"))
      end

      # --- list_components ---

      def test_list_components_names_helpers_and_flags_interactive
        text = call("list_components")

        assert_includes text, "button (`poetry_button`)"
        # command/dialog is addressed by full path and flagged interactive.
        assert_includes text, "command_dialog (`poetry_command_dialog`) [interactive]"
        refute_includes text, "button (`poetry_button`) [interactive]"
      end

      # --- describe_component (progressive disclosure) ---

      def test_describe_brief_is_just_the_summary
        text = call("describe_component", "name" => "button", "detail" => "brief")

        assert_includes text, "# button (`poetry_button`)"
        assert_includes text, "default|destructive|ghost"
        refute_includes text, "loading" # options only appear at detailed+
      end

      def test_describe_detailed_adds_options_and_variants
        text = call("describe_component", "name" => "button", "detail" => "detailed")

        assert_includes text, "loading: boolean"
        refute_includes text, "RULE:" # rules only at full
      end

      # The contract lines at detailed: the required content, slots and
      # any-of groups phrased as check phrases them, and a polymorphic
      # slot's types with the keyword convention.
      def test_describe_detailed_states_the_requirements_and_slot_facets
        text = call("describe_component", "name" => "empty_state", "detail" => "detailed")

        assert_includes text, "- content block REQUIRED (the message)"
        assert_includes text, "- slot REQUIRED: with_action (the way out) - a call without it raises"
        assert_includes text, "- REQUIRED - one of a content block / with_media / title: (something visible)"
        assert_includes text, "media (types icon|image - options as keywords)"
        assert_includes text, "action (takes poetry_button props, not a block)"
      end

      def test_describe_full_adds_wiring_and_rules
        text = call("describe_component", "name" => "command_dialog", "detail" => "full")

        assert_includes text, "wiring poetry--core--dialog: actions open (Opens"
        assert_includes text, "close (Closes"
        assert_includes text, "toggle ("
      end

      # The styling contract at full detail: parts with their state
      # attributes, phrased as the selector agents actually target.
      def test_describe_full_adds_the_part_contract
        text = call("describe_component", "name" => "button", "detail" => "full")

        assert_includes text,
                        "part [data-slot=button] - The control itself | states: data-loading (loading: is set)"
      end

      def test_describe_full_carries_agent_rules
        assert_includes call("describe_component", "name" => "button", "detail" => "full"), "RULE: Use poetry_button"
      end

      # A known problem is a TROUBLE line in the full contract, after the
      # rules, and only there.
      def test_describe_full_carries_known_problems_and_detailed_does_not
        trouble = { "symptom" => "The click does nothing.", "fix" => "Give it `type: :submit` inside a form." }
        entries = ENTRIES.merge("poetry/ui/button" => ENTRIES.fetch("poetry/ui/button")
                                                             .merge("troubleshooting" => [trouble]))
        troubled = MCP::Server.new(entries: entries, catalog: Poetry::Core::Check::Catalog.new(entries))
        full = call_on(troubled, "describe_component", "name" => "button", "detail" => "full")
        line = "- TROUBLE: The click does nothing. FIX: Give it `type: :submit` inside a form."

        assert_includes full, line
        assert_operator full.index("RULE: Use poetry_button"), :<, full.index(line)
        refute_includes call_on(troubled, "describe_component", "name" => "button", "detail" => "detailed"), "TROUBLE:"
      end

      def test_describe_an_unknown_component_guides_to_the_list
        assert_equal %(no such component: "zzzqq" - call list_components),
                     call("describe_component", "name" => "zzzqq")
      end

      # A slip of the hand and an everyday word are answered with the
      # names they may mean, ahead of the whole list.
      def test_describe_an_unknown_component_offers_the_names_it_may_mean
        assert_equal %(no such component: "buton" - it may be button (list_components has every name)),
                     call("describe_component", "name" => "buton")
        assert_equal %(no such component: "banner" - it may be alert (list_components has every name)),
                     call("describe_component", "name" => "banner")
      end

      # Asked for a component by a block's name, the answer says it is a block.
      def test_a_name_of_the_other_kind_is_named_as_what_it_is
        with_blocks_server do |blocks_server|
          block = BLOCKS.keys.first
          answer = call_on(blocks_server, "describe_component", "name" => block)

          assert_equal "no such component: #{block.inspect} - it may be the block #{block} " \
                       "(list_components has every name)", answer
        end
      end

      # What a client is told of each tool is what is true of it. The
      # protocol's defaults say a tool is destructive, not safe to repeat
      # and open to the world; none of that holds for a tool that reads
      # the app's own committed files.
      def test_each_tool_is_served_with_the_hints_that_are_true_of_it
        tools = server.handle("jsonrpc" => "2.0", "id" => 2, "method" => "tools/list").dig("result", "tools")
        hints = tools.to_h { |tool| [tool["name"], tool["annotations"]] }
        reads = { "readOnlyHint" => true, "destructiveHint" => false, "idempotentHint" => true,
                  "openWorldHint" => false }

        assert_equal reads.merge("readOnlyHint" => false), hints.delete("screenshot")
        hints.each { |name, served| assert_equal reads, served, name }
      end

      # --- check (verdict-returning) ---

      def test_check_passes_clean_source
        assert_includes call("check", "source" => %(<%= poetry_button(variant: :ghost) { "x" } %>)), "PASS"
      end

      # The app's own components declare their helpers in source; the
      # boot-free scan of app_root adds those names, so the check tool
      # agrees with `bin/rails poetry:check` that the helper exists.
      def test_compose_names_an_app_component_s_declared_helper_and_never_invents_one
        require "tmpdir"
        Dir.mktmpdir("host-app") do |app_root|
          FileUtils.mkdir_p(File.join(app_root, "config"))
          File.write(File.join(app_root, "config/component_registry.yml"), <<~YAML)
            components:
              demo/badge:
                class_name: Demo::Badge::Component
                helper: demo_badge
                description: A demo badge label.
                styles: []
                options: []
                slots: []
              demo/pill:
                class_name: Demo::Pill::Component
                description: A pill.
                styles: []
                options: []
                slots: []
          YAML
          target = MCP::Server.from_registries([Poetry::Core.root, app_root], app_root: app_root)
          text = call_on(target, "compose", "brief" => "A demo badge and a demo pill")

          assert_includes text, "demo_badge (`demo_badge`)"
          assert_includes text, "demo_pill (render Demo::Pill::Component)"
          refute_includes text, "poetry_demo"
          listing = call_on(target, "list_components", {})

          assert_includes listing, "- demo_pill (render Demo::Pill::Component)"
        end
      end

      # The app's own poetry_* helper methods (the pagination adapter
      # poetry:pagination copies in) are valid names for the check tool,
      # committed registry or not; their block and options are their own.
      def test_check_knows_the_app_s_own_prefixed_helper_methods
        require "tmpdir"
        Dir.mktmpdir("host-app") do |app_root|
          FileUtils.mkdir_p(File.join(app_root, "app/helpers"))
          File.write(File.join(app_root, "app/helpers/poetry_pagy_helper.rb"), <<~RUBY)
            module PoetryPagyHelper
              def poetry_pagy_nav(pagy, **options) = "nav"
            end
          RUBY
          source = %(<%= poetry_pagy_nav(@pagy, edges: :icons) %>)

          assert_includes call("check", "source" => source), "FAIL", "unknown without the app root"
          target = MCP::Server.from_registries([Poetry::Core.root], app_root: app_root)

          assert_includes call_on(target, "check", "source" => source), "PASS"
        end
      end

      def test_an_invalid_committed_app_registry_is_not_a_root_and_does_not_crash_the_server
        require "tmpdir"
        Dir.mktmpdir("host-app") do |app_root|
          FileUtils.mkdir_p(File.join(app_root, "config"))
          File.write(File.join(app_root, "config/component_registry.yml"), "components: [\n")
          roots = Poetry::Core::Registry.gem_roots(app_root: app_root)

          refute_includes roots.map(&:to_s), app_root
          target = MCP::Server.from_registries([Poetry::Core.root], app_root: app_root)

          assert_includes call_on(target, "list_components", {}), "- "
        end
      end

      def test_a_tool_called_without_a_required_argument_errors_instead_of_passing
        with_blocks_server do |server|
          result = tool_result(server, "check", "erb" => "<%= poetry_nope %>")

          assert result["isError"], "a wrong key is not an empty source that passes"
          assert_match(/missing required argument/i, result["content"].first["text"])
          assert_includes result["content"].first["text"], "source"
          blank = tool_result(server, "describe_component", "name" => "  ")

          assert blank["isError"]
          assert_includes blank["content"].first["text"], "missing required argument name"
          assert_includes call_on(server, "check", "source" => "<%= poetry_nope %>"), "FAIL"
        end
      end

      def test_check_knows_the_app_s_declared_helpers_from_source
        require "tmpdir"
        Dir.mktmpdir("host-app") do |app_root|
          dir = File.join(app_root, "app/components/demo/badge")
          FileUtils.mkdir_p(dir)
          File.write(File.join(dir, "component.rb"), <<~COMPONENT)
            module Demo::Badge
              class Component < Poetry::Core::Component
                helper :demo_badge
              end
            end
          COMPONENT
          target = MCP::Server.from_registry(Poetry::Core.root, app_root: app_root)
          text = call_on(target, "check", "source" => %(<%= demo_badge(tone: :loud) { "x" } %>))

          assert_includes text, "PASS"
          refute_includes text, "no poetry component demo_badge"
        end
      end

      # The app's committed registry (bin/rails poetry:registry) joins the
      # gems' as one more root: its components describe and check with
      # their full contracts, under their declared helpers.
      def test_from_registries_serves_the_app_s_committed_registry_with_contracts
        require "tmpdir"
        Dir.mktmpdir("host-app") do |app_root|
          FileUtils.mkdir_p(File.join(app_root, "config"))
          File.write(File.join(app_root, "config/component_registry.yml"), <<~YAML)
            components:
              demo/badge:
                class_name: Demo::Badge::Component
                identifier: demo--badge
                bem_block: demo-badge
                helper: demo_badge
                styles:
                - name: tone
                  variants: [neutral, loud]
                options: []
                slots: []
                agent_rules:
                - Demo badges are read-only labels.
            helper_args:
              demo_badge: 0
          YAML
          target = MCP::Server.from_registries([Poetry::Core.root.to_s, app_root], app_root: app_root)

          assert_includes call_on(target, "check", "source" => %(<%= demo_badge(tone: :loud) { "x" } %>)), "PASS"
          failing = call_on(target, "check", "source" => %(<%= demo_badge(tone: :nope) { "x" } %>))

          assert_includes failing, "FAIL"
          assert_includes failing, "not a demo_badge tone"
          described = call_on(target, "describe_component", "name" => "demo_badge", "detail" => "full")

          assert_includes described, "demo_badge"
          assert_includes described, "Demo badges are read-only labels."
        end
      end

      def test_check_fails_and_reports_findings
        text = call("check", "source" => %(<%= poetry_button(variant: :nope) { "x" } %>))

        assert_includes text, "FAIL"
        assert_includes text, "not a poetry_button variant"
      end

      def test_describe_marks_typed_slots_and_value_contracts
        icon = call("describe_component", "name" => "icon", "detail" => "detailed")
        alert = call("describe_component", "name" => "alert", "detail" => "detailed")

        assert_includes icon, "name: symbol (required; format: icon-name)"
        assert_includes alert, "icon (takes poetry_icon props, not a block)"
        assert_includes alert, "title"
      end

      def test_check_catches_the_value_contract_crash_classes
        block_slot = call("check", "source" => <<~ERB)
          <%= poetry_alert do |alert| %>
            <% alert.with_icon do %><%= poetry_icon(name: :triangle_alert) %><% end %>
          <% end %>
        ERB
        bad_align = call("check", "source" => %(<%= poetry_input_group_addon(align: :leading) { "@" } %>))

        assert_includes block_slot, "FAIL"
        assert_includes block_slot, "not a block"
        assert_includes block_slot, %(name: "triangle_alert" is not an icon name)
        assert_includes bad_align, "FAIL"
        assert_includes bad_align, "inline-start, inline-end, block-start, block-end"
      end

      # --- get_skill (runtime skill delivery) ---

      SKILL_FIXTURE = {
        "SKILL.md" => "# poetry - component usage\nGuardrails here.",
        "references/forms.md" => "# forms contracts",
        "references/deciding.md" => "# deciding"
      }.freeze

      def skills_server
        loads = 0
        counter = -> { loads }
        skills = { "poetry" => lambda {
          loads += 1
          SKILL_FIXTURE
        } }
        catalog = Poetry::Core::Check::Catalog.new(ENTRIES, helper_entries: HELPER_ENTRIES)
        [MCP::Server.new(entries: ENTRIES, catalog: catalog, skills: skills), counter]
      end

      def test_get_skill_serves_skill_md_with_the_file_index
        target, = skills_server
        text = call_on(target, "get_skill")

        assert_includes text, "# poetry - component usage"
        assert_includes text, "references/forms.md"
        assert_includes text, "get_skill(name: \"poetry\", file:"
      end

      def test_get_skill_fetches_one_reference_and_memoizes_generation
        target, loads = skills_server
        first = call_on(target, "get_skill", "name" => "poetry", "file" => "references/forms.md")
        call_on(target, "get_skill", "file" => "references/deciding.md")

        assert_equal "# forms contracts", first
        assert_equal 1, loads.call, "the file map is generated once, then served from memory"
      end

      def test_get_skill_names_what_is_missing
        target, = skills_server
        no_skill = call_on(target, "get_skill", "name" => "poetry-design")
        no_file = call_on(target, "get_skill", "file" => "references/vibes.md")
        bare = call("get_skill")

        assert_includes no_skill, 'no skill "poetry-design"'
        assert_includes no_skill, "available here: poetry"
        assert_includes no_file, 'no file "references/vibes.md"'
        assert_includes no_file, "references/forms.md"
        assert_includes bare, "this host serves none"
        assert_includes bare, "bin/rails g poetry:skill"
      end

      # A skill cut by file: an index for a family beside the folder of
      # the files it names, a file with no folder, and a folder with no
      # index.
      CUT_SKILL = {
        "SKILL.md" => "# poetry - component usage",
        "references/forms.md" => "# forms\n- button\n- input",
        "references/forms/input.md" => "# input",
        "references/forms/button.md" => "# button",
        "references/app.md" => "# app\n- pill",
        "references/app/pill.md" => "# pill",
        "references/deciding.md" => "# deciding",
        "references/ours/guide.md" => "# a folder with no index"
      }.freeze

      def cut_skill_server
        catalog = Poetry::Core::Check::Catalog.new(ENTRIES, helper_entries: HELPER_ENTRIES)
        MCP::Server.new(entries: ENTRIES, catalog: catalog, skills: { "poetry" => -> { CUT_SKILL } })
      end

      def test_the_menu_lists_an_index_once_and_counts_the_files_it_names
        assert_equal <<~MENU.chomp, call_on(cut_skill_server, "get_skill")
          # poetry - component usage
          ---
          Files in this skill - fetch one with get_skill(name: "poetry", file: "..."):
          - references/app.md (an index: it names the 1 file under references/app/)
          - references/deciding.md
          - references/forms.md (an index: it names the 2 files under references/forms/)
          - references/ours/guide.md
          A file an index names is fetched the same way, by its path (references/forms/button.md).
        MENU
        assert_equal "# button", call_on(cut_skill_server, "get_skill", "file" => "references/forms/button.md")
      end

      def test_a_skill_with_no_index_has_no_line_about_one
        target, = skills_server

        assert_equal "# poetry - component usage\nGuardrails here.\n---\nFiles in this skill - fetch one with " \
                     "get_skill(name: \"poetry\", file: \"...\"):\n- references/deciding.md\n- references/forms.md",
                     call_on(target, "get_skill")
      end

      # A path that misses is answered with where to look: the file of that
      # name where the family was guessed, the files beside it where the
      # name was, and the menu's files anywhere else.
      def test_a_file_a_skill_does_not_have_is_answered_with_where_to_look
        missing = lambda do |file|
          call_on(cut_skill_server, "get_skill", "file" => file)
            .delete_prefix("no file #{file.inspect} in the poetry skill - ")
        end
        menu = "files: SKILL.md, references/app.md, references/deciding.md, references/forms.md, " \
               "references/ours/guide.md"

        assert_equal "a file of that name: references/forms/button.md", missing.call("references/button.md")
        assert_equal "a file of that name: references/forms/button.md", missing.call("references/app/button.md")
        assert_equal "files in references/forms/: references/forms/button.md, references/forms/input.md",
                     missing.call("references/forms/buton.md")
        assert_equal menu, missing.call("references/vibes.md")
        assert_equal menu, missing.call("references/ours/vibes.md")
      end

      # The bundle's own usage skill: every index is in the menu with the
      # count of its folder, and no file of a folder is listed beside it.
      def test_the_bundles_usage_skill_lists_its_indexes_and_not_their_files
        target = MCP::Bundled.server(app_root: Dir.mktmpdir)
        menu = call_on(target, "get_skill").split("\n---\nFiles in this skill", 2).last.lines.map(&:chomp)
        indexes = menu.filter_map { |line| line[%r{\A- (references/[a-z]+)\.md \(an index: it names the \d+ files}, 1] }

        assert_operator indexes.size, :>=, 9, "the eight families and the blocks"
        assert_includes indexes, "references/forms"
        assert_includes indexes, "references/blocks"
        assert_includes menu, "- references/deciding.md"
        assert_empty menu.grep(%r{\A- references/[^/ ]+/})
        assert_match(%r{\Aby its path \(references/[a-z]+/[a-z_]+\.md\)\.\z},
                     menu.last.delete_prefix("A file an index names is fetched the same way, "))
        indexes.each do |index|
          count = menu.grep(/\A- #{index}\.md /).first[/names the (\d+) files/, 1].to_i
          lines = call_on(target, "get_skill", "file" => "#{index}.md").lines.grep(/\A- /)

          assert_equal lines.size, count, "#{index}.md has a line for each file the menu counts"
        end
      end

      def test_guidance_serves_the_deciding_tree_and_names_unknown_topics
        deciding = call("guidance", "topic" => "deciding")
        unknown = call("guidance", "topic" => "vibes")

        assert_includes deciding, "INTERACTION MODEL"
        assert_includes deciding, "never a menu"
        assert_includes unknown, "no such topic"
        assert_includes unknown, "deciding"
      end

      # --- stdio framing ---

      def test_serve_reads_ndjson_and_writes_replies
        input = StringIO.new(%({"jsonrpc":"2.0","id":1,"method":"tools/list"}\n\n))
        output = StringIO.new
        server.serve(input: input, output: output)

        assert_includes output.string, %("name":"list_components")
      end

      def test_serve_survives_a_malformed_line
        input = StringIO.new(%(not json\n{"jsonrpc":"2.0","id":1,"method":"tools/list"}\n))
        output = StringIO.new
        server.serve(input: input, output: output)

        assert_includes output.string, "Parse error" # the bad line
        assert_includes output.string, "list_components" # the loop kept going
      end
    end
  end
end
