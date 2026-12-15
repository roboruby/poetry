# frozen_string_literal: true

require "fileutils"
require "json"
require "pathname"
require "socket"
require "tmpdir"

# The world `bin/poetry figma` works in, faked for the tests that run its commands in-process
# (Poetry::Figma::CLI.run): an app of its own, whose bin/rails does what a capture or the token importer would,
# and a bridge on an ephemeral port that answers as the plugin would. exe/poetry-figma runs for real against
# that bridge, in the app's bundle (its Gemfile reads the gem's).
module CliFakeFigma
  GEM = File.expand_path("../../..", __dir__)

  # A Rails app in a folder of its own. Its bin/rails writes down every call (rails.log, "[RAILS_ENV] words"), then
  # fails with rails/fail's text when that file is there; else a `runner` (a capture) copies rails/out/ into its
  # --out, and anything else (poetry:figma:import) writes the design overrides, wires them into the Tailwind entry,
  # as the real importer does, and says so. With rails/fail-late, it fails with that text after doing its work.
  class App
    RAILS = <<~SH
      #!/bin/sh
      app="$(cd "$(dirname "$0")/.." && pwd)"
      printf '[%s] %s\\n' "$RAILS_ENV" "$*" >> "$app/rails.log"
      if [ -f "$app/rails/fail" ]; then cat "$app/rails/fail"; exit 1; fi
      if [ "$1" = "runner" ]; then
        out=""
        previous=""
        for word in "$@"; do
          if [ "$previous" = "--out" ]; then out="$word"; fi
          previous="$word"
        done
        mkdir -p "$out" && cp -R "$app/rails/out/." "$out/"
      else
        mkdir -p "$app/app/assets/tailwind/poetry"
        printf ':root {}\\n' > "$app/app/assets/tailwind/poetry/design-overrides.css"
        printf '@import "./poetry/design-overrides.css";\\n' >> "$app/app/assets/tailwind/application.css"
        echo "Imported the token edits${POETRY_DESIGN_FORCE:+, forced}."
      fi
      if [ -f "$app/rails/fail-late" ]; then cat "$app/rails/fail-late"; exit 1; fi
    SH

    attr_reader :root

    def initialize
      @root = File.realpath(Dir.mktmpdir("poetry-figma-app"))
      File.write(File.join(@root, "Gemfile"), %(eval_gemfile "#{GEM}/Gemfile"\n))
      # The gem's lock, its own path written as Bundler writes it from here, so no child resolves it again.
      lock = File.join(GEM, "Gemfile.lock")
      if File.exist?(lock)
        relative = Pathname(GEM).relative_path_from(Pathname(@root)).to_s
        File.write(File.join(@root, "Gemfile.lock"), File.read(lock).sub("  remote: .\n", "  remote: #{relative}\n"))
      end
      write("bin/rails", RAILS)
      File.chmod(0o755, File.join(@root, "bin/rails"))
      write("app/assets/tailwind/application.css", %(@import "tailwindcss";\n))
      FileUtils.mkdir_p([File.join(@root, "rails/out"), File.join(@root, "config")])
    end

    # Runs the block as `bin/poetry` would run in this app: the app is where the bundle's Gemfile is, and every
    # child Bundler starts keeps to this app's lock.
    def within
      saved = ENV.to_h.slice("BUNDLE_GEMFILE", "BUNDLE_LOCKFILE")
      ENV["BUNDLE_GEMFILE"] = File.join(@root, "Gemfile")
      ENV["BUNDLE_LOCKFILE"] = File.join(@root, "Gemfile.lock")
      yield self
    ensure
      %w[BUNDLE_GEMFILE BUNDLE_LOCKFILE].each { |name| ENV[name] = saved[name] }
    end

    # The app's tmp/poetry-figma/.
    def home(*parts) = File.join(@root, "tmp/poetry-figma", *parts)

    def path(file) = File.join(@root, file)

    def write(file, text)
      FileUtils.mkdir_p(File.dirname(path(file)))
      File.write(path(file), text)
    end

    def read(file) = File.read(path(file))

    def exist?(file) = File.exist?(path(file))

    # What the next capture writes into its --out folder.
    def captures(files)
      files.each { |name, value| write("rails/out/#{name}", value.is_a?(String) ? value : JSON.generate(value)) }
    end

    # bin/rails fails from now on, saying this.
    def rails_fails(text) = write("rails/fail", text)

    # bin/rails does its work, then fails, saying this.
    def rails_fails_late(text) = write("rails/fail-late", text)

    # The calls bin/rails took, one line each.
    def rails_calls = exist?("rails.log") ? read("rails.log").lines(chomp: true) : []

    def close = FileUtils.rm_rf(@root)
  end

  # The bridge on an ephemeral port: /health lists `files` (the plugin's open files), /command answers with
  # what the block returns for the command, as the plugin's result. Every command is kept, in order.
  class Bridge
    attr_reader :port, :commands
    attr_accessor :files

    def initialize(files = [], &answer)
      @files = files
      @answer = answer || ->(_command) { { "ok" => false, "error" => "the fake plugin does not do this" } }
      @commands = []
      @server = TCPServer.new("127.0.0.1", 0)
      @port = @server.addr[1]
      @thread = Thread.new { serve }
    end

    def close
      @server.close
      @thread.join
    end

    private

    def serve
      loop { answer(@server.accept) }
    rescue IOError, SystemCallError
      nil
    end

    def answer(socket)
      method, route = socket.gets.to_s.split
      length = 0
      while (line = socket.gets) && line != "\r\n"
        name, value = line.split(":", 2)
        length = value.to_i if name.strip.casecmp?("content-length")
      end
      body = length.positive? ? socket.read(length) : ""
      payload = JSON.generate(reply(method, route, body))
      socket.write("HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: #{payload.bytesize}\r\n" \
                   "Connection: close\r\n\r\n#{payload}")
    rescue StandardError => e
      socket.write("HTTP/1.1 500 Internal Server Error\r\nContent-Length: #{e.message.bytesize}\r\n\r\n#{e.message}")
    ensure
      socket.close
    end

    def reply(method, route, body)
      return { "ok" => true, "files" => @files } if method == "GET" && route == "/health"

      command = JSON.parse(body)
      @commands << command
      @answer.call(command)
    end
  end

  # A refusal's suggestions, each what to run and why.
  def suggested(error) = error.suggestions.map { [it.run, it.reason] }

  # One open file the plugin polls for.
  def open_file(mark) = { "file" => mark, "open" => true }

  # Runs the block with the bridge, and every command that reaches it, on this port (Poetry::Figma::Bridge.port).
  def on_port(port)
    saved = ENV.fetch(Poetry::Figma::Bridge::TEST_PORT, nil)
    ENV[Poetry::Figma::Bridge::TEST_PORT] = port.to_s
    yield
  ensure
    ENV[Poetry::Figma::Bridge::TEST_PORT] = saved
  end

  # A test's app and bridge, closed after it; plugin answers each command the bridge takes. The commands the test
  # runs reach this bridge (on_port).
  def in_app(files: [], plugin: nil)
    app = App.new
    bridge = Bridge.new(files, &plugin)
    app.within { on_port(bridge.port) { yield app, bridge } }
  ensure
    bridge&.close
    app&.close
  end
end
