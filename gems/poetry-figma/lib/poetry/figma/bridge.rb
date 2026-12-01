# frozen_string_literal: true

require "fileutils"
require "io/wait"
require "json"
require "socket"
require "time"
require "uri"

module Poetry
  module Figma
    # The bridge between an agent and a running Figma plugin, on this
    # machine only. Figma lets a plugin reach a local address, so the
    # Poetry plugin polls the bridge for commands and posts back what they
    # returned; a command line (or an MCP tool) posts a command and waits
    # for its result. Nothing here needs a Figma plan: the plugin does the
    # work through the Plugin API, which every plan has.
    #
    # Plain HTTP on the standard library, one thread per connection, bound
    # to the loopback addresses and nothing else.
    #
    # Routes:
    #   GET  /health          the bridge is up, and when the plugin last polled
    #   GET  /poll            (plugin) the next command, or 204 after a wait
    #   POST /result/:id      (plugin) a command's result
    #   POST /command         (caller) {op, payload}; answers with the result
    #   GET  /files/:name     a file from the bridge's directory (a large plan)
    #   POST /review          (plugin) a designer's review, saved in the bridge's directory
    #                         as figma-review-<time>.json for `poetry-figma review`
    #
    # @example
    #   Poetry::Figma::Bridge.new(port: 4141, dir: "tmp").run
    class Bridge
      # The port the plugin's manifest allows.
      PORT = 4141
      # How long a poll waits for a command before answering 204.
      POLL_WAIT = 15
      # How long a command waits for the plugin's result.
      COMMAND_WAIT = 600
      # Response headers every answer carries: the plugin's iframe has a
      # null origin, so the bridge answers any origin on the loopback.
      CORS = { "Access-Control-Allow-Origin" => "*", "Access-Control-Allow-Methods" => "GET, POST, OPTIONS",
               "Access-Control-Allow-Headers" => "Content-Type" }.freeze

      # @param port [Integer]
      # @param dir [String] the directory /files serves
      # @param log [IO, nil]
      # @param poll_wait [Numeric] how long a poll waits for a command
      def initialize(port: PORT, dir: Dir.pwd, log: $stdout, poll_wait: POLL_WAIT)
        @port = port
        @dir = File.expand_path(dir)
        @log = log
        @poll_wait = poll_wait
        @commands = Queue.new
        @results = {}
        # Commands whose caller stopped waiting (answered 504): never handed to
        # a plugin later, and a late result is dropped.
        @abandoned = {}
        @lock = Mutex.new
        @arrived = ConditionVariable.new
        @last_poll = nil
        @sequence = 0
      end

      # Serves until interrupted.
      def run
        servers = listen
        say "poetry-figma bridge on http://localhost:#{@port} (#{servers.length} loopback sockets)"
        threads = servers.map { |server| Thread.new { accept(server) } }
        threads.each(&:join)
      end

      # Opens the loopback sockets: IPv4 and, where the machine has it, IPv6,
      # since "localhost" may resolve to either.
      #
      # @return [Array<TCPServer>]
      def listen
        [TCPServer.new("127.0.0.1", @port)] + [begin
          TCPServer.new("::1", @port)
        rescue SystemCallError
          nil
        end].compact
      end

      # Answers one parsed request. Public for the tests.
      #
      # @param method [String]
      # @param path [String]
      # @param body [String]
      # @return [Array(Integer, Hash, String)] status, headers, body
      def respond(method, path, body)
        route = URI(path).path
        return [204, {}, ""] if method == "OPTIONS"
        return json(200, "ok" => true, "plugin" => @last_poll&.utc&.iso8601) if method == "GET" && route == "/health"
        return poll if method == "GET" && route == "/poll"
        return result(route.delete_prefix("/result/"), body) if method == "POST" && route.start_with?("/result/")
        return command(body) if method == "POST" && route == "/command"
        return file(route.delete_prefix("/files/")) if method == "GET" && route.start_with?("/files/")
        return review(body) if method == "POST" && route == "/review"

        json(404, "error" => "no route #{method} #{route}")
      end

      private

      def accept(server)
        loop do
          client = server.accept
          Thread.new(client) { |socket| handle(socket) }
        end
      end

      def handle(socket)
        # A connection a browser opened ahead of time and never used is closed
        # after a few seconds, so it never holds a thread.
        return unless socket.wait_readable(15)

        request = socket.gets
        return unless request

        method, path = request.split
        headers = {}
        while (line = socket.gets) && line != "\r\n"
          name, value = line.split(":", 2)
          headers[name.strip.downcase] = value.to_s.strip
        end
        body = headers["content-length"] ? socket.read(headers["content-length"].to_i).to_s : ""
        status, extra, payload = respond(method, path, body)
        write(socket, status, extra, payload)
      rescue StandardError => e
        say "bridge error: #{e.class}: #{e.message}"
        write(socket, 500, { "Content-Type" => "application/json" }, JSON.generate("error" => e.message))
      ensure
        socket&.close
      end

      def write(socket, status, headers, payload)
        bytes = payload.to_s.b
        lines = ["HTTP/1.1 #{status} #{status_text(status)}", "Content-Length: #{bytes.bytesize}", "Connection: close"]
        CORS.merge(headers).each { |name, value| lines << "#{name}: #{value}" }
        socket.write("#{lines.join("\r\n")}\r\n\r\n")
        socket.write(bytes)
      rescue IOError, SystemCallError
        nil
      end

      def status_text(status)
        { 200 => "OK", 204 => "No Content", 404 => "Not Found", 500 => "Internal Server Error",
          504 => "Gateway Timeout" }.fetch(status, "OK")
      end

      def poll
        idle = @last_poll ? (Time.now - @last_poll).round : nil
        say(idle ? "poll after #{idle}s idle" : "first poll") if idle.nil? || idle > 30
        @last_poll = Time.now
        deadline = Time.now + @poll_wait
        loop do
          begin
            command = @commands.pop(true)
            # Queued while no plugin was polling and given up on since: the next
            # plugin to open would run it in whatever file that is (setup slices
            # of a robosite apply landed in another file that way).
            if @lock.synchronize { @abandoned.delete(command["id"]) }
              say "dropped #{command["id"]}: its caller stopped waiting"
              next
            end
            return json(200, command)
          rescue ThreadError
            nil
          end
          return [204, {}, ""] if Time.now > deadline

          sleep 0.1
        end
      end

      def command(body)
        request = JSON.parse(body)
        id = @lock.synchronize { @sequence += 1 }.to_s
        say "command #{id}: #{request["op"]}"
        @commands << { "id" => id, "op" => request.fetch("op"), "payload" => request["payload"] }
        deadline = Time.now + (request["wait"] || COMMAND_WAIT).to_f
        @lock.synchronize do
          until @results.key?(id)
            remaining = deadline - Time.now
            if remaining <= 0
              @abandoned[id] = true
              return json(504, "error" => "the plugin did not answer #{request["op"]} in time (is it running?)")
            end

            @arrived.wait(@lock, remaining)
          end
          [200, { "Content-Type" => "application/json" }, @results.delete(id)]
        end
      end

      def result(id, body)
        @lock.synchronize do
          # A result its caller stopped waiting for has no one to read it.
          @results[id] = body unless @abandoned.delete(id)
          @arrived.broadcast
        end
        say "result #{id}: #{body.bytesize} bytes#{" #{body}" if body.bytesize < 2000}"
        json(200, "ok" => true)
      end

      def file(name)
        path = File.expand_path(name, @dir)
        return json(404, "error" => "no file #{name}") unless path.start_with?("#{@dir}/") && File.file?(path)

        [200, { "Content-Type" => "application/json" }, File.binread(path)]
      end

      # A review the plugin's Review panel sent: kept only when it is one.
      def review(body)
        data = JSON.parse(body)
        return json(422, "ok" => false, "error" => "not a Poetry review") unless data["kind"] == "poetry-figma-review"

        name = "figma-review-#{Time.now.utc.strftime("%Y%m%d-%H%M%S")}.json"
        FileUtils.mkdir_p(@dir)
        File.write(File.join(@dir, name), JSON.pretty_generate(data))
        say "review saved: #{name}"
        json(200, "ok" => true, "path" => File.join(File.basename(@dir), name))
      rescue JSON::ParserError
        json(422, "ok" => false, "error" => "not JSON")
      end

      def json(status, value)
        [status, { "Content-Type" => "application/json" }, JSON.generate(value)]
      end

      def say(line)
        @log&.puts(line)
        @log&.flush
      end
    end
  end
end
