# frozen_string_literal: true

require "fileutils"
require "io/wait"
require "json"
require "securerandom"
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
    # The plugin can be open in several files at once (one Figma tab each),
    # each polling with the library its file is marked with. A command that
    # names a file (`"file": "vega·dark"`) waits for that file's plugin, so
    # Figma never has to come to the front to change tabs. A command that
    # names none goes to whichever plugin polls first, and is refused while
    # the plugin is open in more than one file.
    #
    # Plain HTTP on the standard library, one thread per connection, bound
    # to the loopback addresses and nothing else.
    #
    # Routes:
    #   GET  /health          the bridge is up, when a plugin last polled, and the files the plugin is open in
    #   GET  /poll            (plugin) ?file=<library>&plugin=<id>: the next command, 204 after a wait,
    #                         or {wait: seconds} while another file has work
    #   POST /result/:id      (plugin) a command's result
    #   POST /command         (caller) {op, payload, file?}; answers with the result
    #   GET  /files/:name     a file from the bridge's directory (a large plan)
    #   GET  /plans           (plugin) the library and screen plans in the directory, for the panel's
    #                         Sync library and Import screen
    #   POST /review          (plugin) a designer's review, saved in the bridge's directory
    #                         as figma-review-<time>.json for `poetry-figma review`
    #
    # @example
    #   Poetry::Figma::Bridge.new(port: 4141, dir: "tmp").run
    class Bridge
      # The port the plugin's manifest allows (plugin/manifest.json, networkAccess): Figma fixes a plugin's
      # addresses when it is built, so the plugin reaches http://localhost:4141 and nothing else, and the bridge
      # listens on no other port.
      PORT = 4141
      # The variable the gem's own tests point the bridge and its callers at a free port with, to run bridges of
      # their own. Not a setting: a bridge anywhere else is one the plugin never reaches.
      TEST_PORT = "POETRY_FIGMA_TEST_PORT"
      # How long a poll waits for a command before answering 204.
      POLL_WAIT = 15
      # How long a command waits for the plugin's result.
      COMMAND_WAIT = 600
      # How recently a plugin must have polled to count as open (it polls
      # again at once after each answer, so a gap this long means it closed).
      OPEN = 30
      # How long a plugin no longer polling stays in /health's list.
      LISTED = 600
      # Figma holds six connections to the bridge at most (Chromium's limit for
      # one host), shared by the plugin in every file, and a waiting poll holds
      # one: with nineteen files open, a command and its result queued behind
      # the others' polls for minutes. So while a file has work (a command in
      # the last ACTIVE seconds), every other file's poll is answered at once
      # with a wait of BACK_OFF seconds before the next.
      ACTIVE = 30
      BACK_OFF = 10
      # Response headers every answer carries: the plugin's iframe has a
      # null origin, so the bridge answers any origin on the loopback.
      CORS = { "Access-Control-Allow-Origin" => "*", "Access-Control-Allow-Methods" => "GET, POST, OPTIONS",
               "Access-Control-Allow-Headers" => "Content-Type" }.freeze

      # The port the bridge listens on and its callers reach it on: PORT, or under the gem's tests the one
      # TEST_PORT names.
      #
      # @return [Integer]
      def self.port
        Integer(ENV.fetch(TEST_PORT, PORT))
      end

      # @param port [Integer]
      # @param dir [String] the directory /files serves
      # @param log [IO, nil]
      # @param poll_wait [Numeric] how long a poll waits for a command
      def initialize(port: PORT, dir: Dir.pwd, log: $stdout, poll_wait: POLL_WAIT)
        @port = port
        @dir = File.expand_path(dir)
        @log = log
        @poll_wait = poll_wait
        # One queue a file ("" for a file with no library), and the nil queue
        # for commands that name none.
        @queues = {}
        # Every plugin seen: its id => the file it polls for, when it last
        # polled, and the command it is working on.
        @plugins = {}
        # Each file named by a command => when it last had one or answered one.
        @active = {}
        @results = {}
        # Commands whose caller stopped waiting (answered 504): never handed to
        # a plugin later, and a late result is dropped.
        @abandoned = {}
        @lock = Mutex.new
        @arrived = ConditionVariable.new
        # Ids count up from a random base, a new one each run: a plugin still
        # working on a command when the bridge restarted posts its result to
        # the new run, and an id that run also gave out would be answered with
        # it. Under a billion, the ids stay whole numbers that JavaScript (exact
        # up to 2^53) reads without loss, should a plugin ever read one as a number.
        @sequence = SecureRandom.random_number(1_000_000_000)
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
        uri = URI(path)
        route = uri.path
        return [204, {}, ""] if method == "OPTIONS"
        return health if method == "GET" && route == "/health"
        return poll(URI.decode_www_form(uri.query.to_s).to_h) if method == "GET" && route == "/poll"
        return result(route.delete_prefix("/result/"), body) if method == "POST" && route.start_with?("/result/")
        return command(body) if method == "POST" && route == "/command"
        return file(route.delete_prefix("/files/")) if method == "GET" && route.start_with?("/files/")
        return plans if method == "GET" && route == "/plans"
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
        { 200 => "OK", 204 => "No Content", 404 => "Not Found", 409 => "Conflict", 500 => "Internal Server Error",
          504 => "Gateway Timeout" }.fetch(status, "OK")
      end

      def health
        listed = @lock.synchronize do
          # One opened again is kept until its last poll has surely ended.
          @plugins.delete_if do |_, plugin|
            !plugin["busy"] && Time.now - plugin["polled"] > (plugin["superseded"] ? @poll_wait + OPEN : LISTED)
          end
          @plugins.values.reject { it["superseded"] }.map do |plugin|
            { "file" => plugin["file"], "polled" => plugin["polled"].utc.iso8601, "open" => open?(plugin),
              "busy" => !plugin["busy"].nil?, "visible" => plugin["visible"] }
          end
        end
        json(200, "ok" => true, "plugin" => @last_poll&.utc&.iso8601, "files" => listed.sort_by { it["file"] })
      end

      # A plugin polls with the library its file is marked with ("" for a
      # file with none) and an id of its own; one without an id is the same
      # plugin each time.
      def poll(params = {})
        file = params["file"].to_s
        id = params["plugin"].to_s
        seen(id, file, visible: params["visible"] == "1")
        deadline = Time.now + @poll_wait
        loop do
          # Its file's plugin was opened again: this poll belongs to the closed
          # one, and whatever it took would be lost.
          return [204, {}, ""] if @lock.synchronize { @plugins.dig(id, "superseded") }

          command = take(file)
          if command
            @lock.synchronize { @plugins[id]["busy"] = command["id"] if @plugins[id] }
            say "handed #{command["id"]} to #{file.empty? ? "the file with no library" : file}"
            return json(200, command)
          end
          return json(200, "wait" => BACK_OFF) if elsewhere?(file)
          return [204, {}, ""] if Time.now > deadline

          sleep 0.1
        end
      end

      def seen(id, file, visible: false)
        idle = @last_poll ? (Time.now - @last_poll).round : nil
        say(idle ? "poll after #{idle}s idle" : "first poll") if idle.nil? || idle > OPEN
        @lock.synchronize do
          @last_poll = Time.now
          unless @plugins.key?(id) || file.empty?
            say "plugin open in #{file}"
            @plugins.each_value { |plugin| plugin["superseded"] = true if plugin["file"] == file }
          end
          plugin = (@plugins[id] ||= { "busy" => nil })
          plugin.merge!("file" => file, "polled" => Time.now, "superseded" => false, "visible" => visible)
        end
      end

      # The next command for a file, then the next that names none.
      def take(file)
        [file, nil].each do |name|
          queue = @lock.synchronize { @queues[name] ||= Queue.new }
          until queue.empty?
            command = begin
              queue.pop(true)
            rescue ThreadError
              break
            end
            # Queued while no plugin was polling and given up on since: the next
            # plugin to open would run it in whatever file that is (setup slices
            # of a host app's apply landed in another file that way).
            return command unless @lock.synchronize { @abandoned.delete(command["id"]) }

            say "dropped #{command["id"]}: its caller stopped waiting"
          end
        end
        nil
      end

      # Whether another file has work and this one has none: its poll gives
      # up its connection.
      def elsewhere?(file)
        @lock.synchronize do
          busy = @active.select { |_, last| Time.now - last < ACTIVE }.keys
          !busy.empty? && !busy.include?(file)
        end
      end

      # Whether a plugin is still there: not opened again since, and working
      # on a command or polled lately.
      def open?(plugin)
        !plugin["superseded"] && (!plugin["busy"].nil? || Time.now - plugin["polled"] < OPEN)
      end

      def command(body)
        request = JSON.parse(body)
        # "file": "" is the file with no library (a new one); no "file" at all is any.
        file = request.key?("file") ? request["file"].to_s : nil
        if file.nil?
          files = @lock.synchronize { @plugins.values.select { open?(it) }.map { it["file"] }.uniq }
          if files.length > 1
            names = files.map { it.empty? ? "a file with no library" : it }.sort.join(", ")
            return json(409, "error" => "the plugin is open in #{files.length} files (#{names}): name one " \
                                        "(poetry-figma send --file NAME)")
          end
        end
        id = @lock.synchronize { @sequence += 1 }.to_s
        say "command #{id}: #{request["op"]}#{" for #{file.empty? ? "the file with no library" : file}" if file}"
        queue = @lock.synchronize do
          @active[file] = Time.now if file
          @queues[file] ||= Queue.new
        end
        queue << { "id" => id, "op" => request.fetch("op"), "payload" => request["payload"] }
        deadline = Time.now + (request["wait"] || COMMAND_WAIT).to_f
        @lock.synchronize do
          until @results.key?(id)
            remaining = deadline - Time.now
            if remaining <= 0
              @abandoned[id] = true
              # A plugin closed while working on it is not still busy.
              @plugins.each_value { |plugin| plugin["busy"] = nil if plugin["busy"] == id }
              return json(504, "error" => "the plugin did not answer #{request["op"]} in time (is it running?)")
            end

            @arrived.wait(@lock, remaining)
          end
          [200, { "Content-Type" => "application/json" }, @results.delete(id)]
        end
      end

      def result(id, body)
        @lock.synchronize do
          @plugins.each_value do |plugin|
            next unless plugin["busy"] == id

            plugin["busy"] = nil
            @active[plugin["file"]] = Time.now if @active.key?(plugin["file"])
          end
          # A result its caller stopped waiting for has no one to read it. Its
          # mark stays: the result may be another command's of the same id (one
          # a plugin took from another run of the bridge whose ids happened to
          # meet this run's) while this one is still queued, and take must still
          # drop it. Only take clears a mark; the others are a few bytes for the run.
          @results[id] = body unless @abandoned.key?(id)
          @arrived.broadcast
        end
        say "result #{id}: #{body.bytesize} bytes#{" #{body}" if body.bytesize < 2000}"
        json(200, "ok" => true)
      end

      # The plans a designer's panel can take from here (2026-12-12): each library
      # an app pushed (`bin/poetry figma push` leaves <library>.plan.json, with `bin/poetry figma bridge` serving
      # its tmp/poetry-figma/) and each screen it captured (screens/<name>/plan.json).
      def plans
        libraries = Dir[File.join(@dir, "*.plan.json")].map { |path| File.basename(path) }.sort
        screens = Dir[File.join(@dir, "screens", "*", "plan.json")].map { |path| path.delete_prefix("#{@dir}/") }.sort
        json(200, "ok" => true, "plans" => libraries, "screens" => screens)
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
