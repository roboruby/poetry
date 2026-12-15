# frozen_string_literal: true

require "json"
require "mcp"

module Poetry
  module Agent
    module MCP
      # The MCP server over HTTP: the gem's Streamable HTTP transport, as a
      # Rack app, in its stateless JSON mode (one POST, one JSON reply; no
      # session to keep, no event stream to hold), over the same server the
      # stdio exe serves - one surface, two transports. Mount it at the
      # conventional same-origin `/mcp`, which is where in-page bridges
      # (WebMCP site MCP server packs among them) look for a site's own MCP
      # server; a browser client sends `Accept: application/json`.
      #
      # The server is hosted ({Server#hosted}): a client on another machine
      # is served the catalog tools, which describe or verify, and never
      # screenshot (it drives the browser on the server's machine) or a
      # tool another gem adds (poetry-figma's write the app's files); a
      # call to one answers as an unknown tool. A server passed in is made
      # hosted too, and the tools the host defined on it stay. So the mount
      # is a discovery surface, not a mutation surface. The
      # Origin header is validated against the request's own host, so a
      # cross-site page cannot drive it through a visitor's browser;
      # `allowed_origins:` names the other origins to let in. The Host
      # header is the host application's to validate (Rails does), so the
      # transport's own loopback-only host check stays off.
      #
      # With `auth:` (an {Auth}) the mount is a protected resource: every
      # request needs a bearer token the application's verifier knows, a
      # request without one is challenged with the metadata's address, and
      # the verified token is the request's identity ({Auth.current}).
      #
      # @example config/routes.rb
      #   mount Poetry::Agent::MCP::HTTP.new => "/mcp"
      class HTTP
        # A Rack endpoint over a server, a callable that builds one, or the bundled default.
        # @param server [Server, Proc, nil] the server, a lambda building it
        #   on first request, or nil for the bundled assembly
        # @param allowed_origins [Array<String>, nil] origins accepted beside the request's own
        # @param auth [Auth, nil] per-user authorization; nil leaves the mount open
        def initialize(server = nil, allowed_origins: nil, auth: nil)
          @server = server
          @allowed_origins = allowed_origins
          @auth = auth
        end

        # The Rack entry point.
        #
        # @param env [Hash] the Rack environment
        # @return [Array(Integer, Hash, Array<String>)] status, headers, body
        def call(env)
          request = Rack::Request.new(env)
          return forbidden unless origin_allowed?(request)

          Apps.with_request_origin(request.base_url) { endpoint.call(env) }
        end

        # A short name instead of the default, which would print the whole
        # server once it is built: Rails prints a mounted app's inspect on
        # its routing-error page, and a catalog's worth of text there is
        # more than its sanitizer accepts.
        #
        # @return [String]
        def inspect
          "#<#{self.class.name}>"
        end

        private

        # An absent Origin (same-origin fetch, curl, an MCP client) passes;
        # a present one must match the request's own scheme + host, or be
        # allow-listed.
        def origin_allowed?(request)
          origin = request.get_header("HTTP_ORIGIN")
          return true if origin.nil? || origin.empty?
          return true if Array(@allowed_origins).any? { |allowed| origin.casecmp?(allowed) }

          origin.casecmp?("#{request.scheme}://#{request.host_with_port}")
        end

        # The 403 response for a cross-origin request.
        def forbidden
          error = { "code" => -32_600, "message" => "origin not allowed" }
          [403, { "content-type" => "application/json" },
           [JSON.generate({ "jsonrpc" => "2.0", "id" => nil, "error" => error })]]
        end

        # The MCP server, built on first use.
        def server
          @server = @server.call if @server.respond_to?(:call) && !@server.respond_to?(:handle)
          @server ||= Bundled.server(local: false)
        end

        # The transport, behind the bearer enforcement when the mount has an {Auth}.
        def endpoint
          @endpoint ||= @auth ? @auth.protect(transport) : transport
        end

        # The gem's transport over the server, hosted, built on first use.
        def transport
          @transport ||= ::MCP::Server::Transports::StreamableHTTPTransport.new(
            server.hosted.mcp, stateless: true, enable_json_response: true, dns_rebinding_protection: false
          )
        end
      end
    end
  end
end
