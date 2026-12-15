# frozen_string_literal: true

require "test_helper"
require "rack/test"
require "poetry/ui"

module Poetry
  module Agent
    # The HTTP transport (the gem's, stateless and JSON-answering) over the
    # same server the exe serves: POST JSON-RPC in, JSON out, same-origin
    # only, and hosted: the catalog tools, never the ones that reach past
    # the app's committed files.
    class MCPHTTPTest < Minitest::Test
      include Rack::Test::Methods

      INITIALIZE = { "protocolVersion" => MCP::PROTOCOL_VERSION, "capabilities" => {},
                     "clientInfo" => { "name" => "test", "version" => "0" } }.freeze

      def app
        @app ||= MCP::HTTP.new(-> { MCP::Bundled.server(app_root: Dir.pwd) })
      end

      def rpc(method, params = {}, id: 1)
        post "/", JSON.generate({ "jsonrpc" => "2.0", "id" => id, "method" => method, "params" => params }),
             "CONTENT_TYPE" => "application/json", "HTTP_ACCEPT" => "application/json"
        JSON.parse(last_response.body)
      end

      # Rails prints a mounted app's inspect on its routing-error page; with
      # the server built that was the whole catalog, more than the page's
      # sanitizer takes.
      def test_the_mount_prints_short_even_with_its_server_built
        rpc("initialize", INITIALIZE)

        assert_equal "#<Poetry::Agent::MCP::HTTP>", app.inspect
      end

      def test_a_mount_built_without_a_server_of_its_own_tells_a_remote_client_the_first_move
        mount = MCP::HTTP.new
        request = Rack::MockRequest.new(mount)
        body = JSON.generate({ "jsonrpc" => "2.0", "id" => 1, "method" => "initialize", "params" => INITIALIZE })
        reply = JSON.parse(request.post("/", input: body, "CONTENT_TYPE" => "application/json",
                                             "HTTP_ACCEPT" => "application/json").body)

        assert_includes reply.dig("result", "instructions"), "FIRST MOVE on any UI brief"
      end

      def test_initialize_and_tools_list_over_http
        reply = rpc("initialize", INITIALIZE)

        assert_predicate last_response, :ok?
        assert_equal "application/json", last_response.content_type
        assert_equal "poetry-agent", reply.dig("result", "serverInfo", "name")

        names = rpc("tools/list").dig("result", "tools").map { |tool| tool["name"] }

        assert_includes names, "describe_component"
        assert_includes names, "check"
      end

      # Poetry's tools a client on another machine is served: all but screenshot.
      CATALOG_TOOLS = (MCP::TOOLS.map { |tool| tool["name"] } - ["screenshot"]).freeze

      # A tool another gem adds, as poetry-figma adds its own.
      ECHO_BACK = { "name" => "echo_back", "description" => "Says the word back.",
                    "inputSchema" => { "type" => "object", "properties" => { "word" => { "type" => "string" } } },
                    "annotations" => MCP::READS }.freeze

      def tool_names
        rpc("tools/list").dig("result", "tools").map { |tool| tool["name"] }
      end

      # screenshot drives the browser on the server's machine, and a tool
      # another gem adds may write the app's files (poetry-figma's do): the
      # local server an editor starts serves them, the mount never. A call
      # to one answers as an unknown tool, and nothing runs.
      def test_the_mount_serves_the_catalog_tools_and_answers_the_others_as_unknown
        said = []
        MCP.add_tool(ECHO_BACK) { |arguments| said << arguments["word"] }

        assert_equal CATALOG_TOOLS, tool_names
        { "screenshot" => { "path" => "/" }, "echo_back" => { "word" => "hi" } }.each do |name, arguments|
          error = rpc("tools/call", { "name" => name, "arguments" => arguments })["error"]

          assert_equal [-32_602, "Tool not found: #{name}"], [error["code"], error["data"]]
        end
        assert_empty said
      ensure
        MCP.added_tools.delete("echo_back")
      end

      def test_a_mount_built_without_a_server_of_its_own_serves_the_catalog_tools
        MCP.add_tool(ECHO_BACK) { |arguments| arguments["word"] }
        @app = MCP::HTTP.new

        assert_equal CATALOG_TOOLS, tool_names
      ensure
        MCP.added_tools.delete("echo_back")
      end

      # The MCP Apps pattern: the host defines its tools on the server's
      # gem server, then mounts it. Those stay; Poetry's local ones go.
      def test_a_server_passed_in_keeps_the_tools_its_host_defined
        MCP.add_tool(ECHO_BACK) { |arguments| arguments["word"] }
        server = MCP::Bundled.server(app_root: Dir.pwd)
        server.mcp.define_tool(name: "show_plans", description: "Shows the plans.") do |**|
          ::MCP::Tool::Response.new([{ type: "text", text: "three plans" }])
        end
        @app = MCP::HTTP.new(server)

        assert_equal CATALOG_TOOLS + ["show_plans"], tool_names
        assert_equal "three plans", rpc("tools/call", { "name" => "show_plans", "arguments" => {} })
          .dig("result", "content", 0, "text")
      ensure
        MCP.added_tools.delete("echo_back")
      end

      def test_tools_call_reaches_the_registry
        arguments = { "name" => "tabs", "detail" => "full" }
        text = rpc("tools/call", { "name" => "describe_component", "arguments" => arguments })
               .dig("result", "content", 0, "text")

        assert_includes text, "poetry_tabs"
        assert_includes text, "- tool set_value", "the operate surface reaches HTTP clients too"
      end

      def test_notifications_are_accepted_and_batches_refused
        post "/", JSON.generate({ "jsonrpc" => "2.0", "method" => "notifications/initialized" }),
             "CONTENT_TYPE" => "application/json", "HTTP_ACCEPT" => "application/json"

        assert_equal 202, last_response.status

        post "/", JSON.generate([
                                  { "jsonrpc" => "2.0", "id" => 1, "method" => "initialize", "params" => INITIALIZE },
                                  { "jsonrpc" => "2.0", "method" => "notifications/initialized" }
                                ]), "CONTENT_TYPE" => "application/json", "HTTP_ACCEPT" => "application/json"

        assert_equal 400, last_response.status, "the protocol dropped batches in 2025-06-18"
        assert_equal(-32_600, JSON.parse(last_response.body).dig("error", "code"))
      end

      def test_only_post_and_only_same_origin
        get "/", {}, "HTTP_ACCEPT" => "text/event-stream"

        assert_equal 405, last_response.status, "stateless: no stream to open"

        post "/", JSON.generate({ "jsonrpc" => "2.0", "id" => 1, "method" => "initialize", "params" => INITIALIZE }),
             "CONTENT_TYPE" => "application/json", "HTTP_ACCEPT" => "application/json",
             "HTTP_ORIGIN" => "https://evil.example"

        assert_equal 403, last_response.status

        post "/", JSON.generate({ "jsonrpc" => "2.0", "id" => 1, "method" => "initialize", "params" => INITIALIZE }),
             "CONTENT_TYPE" => "application/json", "HTTP_ACCEPT" => "application/json",
             "HTTP_ORIGIN" => "http://example.org"

        assert_predicate last_response, :ok?, "Rack::Test's own host passes as same-origin"

        post "/", JSON.generate({ "jsonrpc" => "2.0", "id" => 1, "method" => "initialize", "params" => INITIALIZE }),
             "CONTENT_TYPE" => "application/json", "HTTP_ORIGIN" => "https://docs.example"

        assert_equal 403, last_response.status

        allowed = MCP::HTTP.new(-> { MCP::Bundled.server(app_root: Dir.pwd) }, allowed_origins: ["https://docs.example"])
        body = JSON.generate({ "jsonrpc" => "2.0", "id" => 1, "method" => "initialize", "params" => INITIALIZE })
        env = Rack::MockRequest.env_for("/", method: "POST", input: body, "CONTENT_TYPE" => "application/json",
                                             "HTTP_ACCEPT" => "application/json",
                                             "HTTP_ORIGIN" => "https://docs.example")
        status, = allowed.call(env)

        assert_equal 200, status, "an allow-listed origin passes"
      end

      def test_malformed_json_is_a_parse_error_not_a_crash
        post "/", "{not json", "CONTENT_TYPE" => "application/json", "HTTP_ACCEPT" => "application/json"

        assert_equal 400, last_response.status
        assert_equal(-32_700, JSON.parse(last_response.body).dig("error", "code"))
      end
    end
  end
end
