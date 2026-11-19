# frozen_string_literal: true

require "fileutils"
require "open3"
require "socket"
require "tempfile"
require "timeout"
require "tmpdir"
require "uri"

module Poetry
  module Core
    # A picture of a page of the running app, for an agent (or a person)
    # to look at: the design guidance says to look at what was built, and
    # this is what produces something to look at. It drives the Chrome or
    # Chromium already on the machine in headless mode, from the command
    # line, so it needs no gem and no script in the page.
    #
    # It photographs the app that is running: start the app first. Only
    # an address on this machine is taken, since a tool an agent can call
    # must not fetch whatever it is handed. The picture is the window,
    # not the whole scroll height: ask for a taller one to see further
    # down. A page behind a sign-in shows the sign-in.
    #
    # @example
    #   Poetry::Core::Screenshot.new.take("/orders").path # => "/tmp/poetry-screenshots/orders.png"
    class Screenshot
      # Raised with a message that says what to do next.
      class Error < StandardError; end

      # What one screenshot produced.
      Result = Struct.new(:path, :url, :width, :height, keyword_init: true)

      # Where a browser is usually found, in the order tried after POETRY_CHROME.
      BROWSERS = [
        "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
        "/Applications/Chromium.app/Contents/MacOS/Chromium",
        "/Applications/Microsoft Edge.app/Contents/MacOS/Microsoft Edge",
        "google-chrome", "google-chrome-stable", "chromium", "chromium-browser"
      ].freeze
      # The names an address on this machine goes by.
      LOCAL_HOSTS = %w[localhost 127.0.0.1 ::1 0.0.0.0].freeze
      # The window, unless the caller says otherwise, and the most it may be.
      DEFAULT_SIZE = [1024, 768].freeze
      # The largest window taken, each way.
      MAX_SIDE = 4000
      # How long the browser is given.
      TIME_LIMIT = 30

      # Sets where the app answers, where pictures go and which browser takes them.
      #
      # @param base [String, nil] where the app answers; POETRY_APP_URL,
      #   else localhost on PORT, else on 3000
      # @param out_dir [String, nil] where pictures are written
      # @param browser [String, nil] the browser to drive; found when nil
      def initialize(base: nil, out_dir: nil, browser: nil)
        @base = base || ENV["POETRY_APP_URL"] || "http://localhost:#{ENV.fetch("PORT", "3000")}"
        @out_dir = out_dir || File.join(Dir.tmpdir, "poetry-screenshots")
        @browser = browser
      end

      # Takes the picture.
      #
      # @param target [String] a path on the app ("/orders") or a whole address on this machine
      # @param width [Integer] the window's width in pixels
      # @param height [Integer] the window's height in pixels
      # @return [Result]
      # @raise [Error] when the address is not this machine's, nothing
      #   answers there, no browser is found, or the browser fails
      def take(target, width: DEFAULT_SIZE[0], height: DEFAULT_SIZE[1])
        url = address(target)
        width, height = [width, height].map { |side| side.to_i.clamp(200, MAX_SIDE) }
        listening!(url)
        path = File.join(@out_dir, "#{slug(url)}.png")
        FileUtils.mkdir_p(@out_dir)
        FileUtils.rm_f(path)
        shoot(url, path, width, height)
        Result.new(path: path, url: url.to_s, width: width, height: height)
      end

      # The address a target names, when it is on this machine.
      #
      # @param target [String] a path or an address
      # @return [URI::HTTP]
      # @raise [Error] for an address anywhere else
      def address(target)
        text = target.to_s.strip
        raise Error, "screenshot: say which page - a path on the app, such as /orders" if text.empty?

        url = URI.parse(text.match?(%r{\Ahttps?://}i) ? text : URI.join("#{@base.chomp("/")}/",
                                                                        text.delete_prefix("/")).to_s)
        return url if url.is_a?(URI::HTTP) && local?(url.host)

        raise Error, "screenshot: only a page of the app on this machine is taken - got #{text.inspect}"
      rescue URI::InvalidURIError
        raise Error, "screenshot: #{target.inspect} is not an address"
      end

      # The browser's path.
      #
      # @return [String]
      # @raise [Error] when none is found
      def browser
        @browser ||= [ENV.fetch("POETRY_CHROME", nil), *BROWSERS].compact.find { |name| executable(name) }
        return executable(@browser) if @browser && executable(@browser)

        raise Error, "screenshot: no Chrome or Chromium found - install one, or set POETRY_CHROME to its path"
      end

      private

      # Whether a host name is this machine's.
      def local?(host)
        name = host.to_s.delete_prefix("[").delete_suffix("]").downcase
        LOCAL_HOSTS.include?(name) || name.end_with?(".localhost")
      end

      # A name for the picture, from the page's path.
      def slug(url)
        words = "#{url.path}#{"-#{url.query}" if url.query}".gsub(/[^a-zA-Z0-9]+/, "-").gsub(/\A-+|-+\z/, "")
        words.empty? ? "root" : words[0, 80]
      end

      # A command's full path when it can be run, else nil.
      def executable(name)
        return name if name.include?("/") && File.executable?(name)

        ENV.fetch("PATH", "").split(File::PATH_SEPARATOR).map { |dir| File.join(dir, name) }
           .find { |path| File.executable?(path) && !File.directory?(path) }
      end

      # Refuses, with what to do, when nothing answers at the address.
      def listening!(url)
        Timeout.timeout(2) { TCPSocket.new(url.host.delete_prefix("[").delete_suffix("]"), url.port).close }
      rescue SystemCallError, Timeout::Error, SocketError
        raise Error, "screenshot: nothing is answering at #{url.scheme}://#{url.host}:#{url.port} - start the app " \
                     "(bin/dev), or pass the address it runs on"
      end

      # Runs the browser once against the page, in a profile of its own
      # that is thrown away.
      def shoot(url, path, width, height)
        err, status = Dir.mktmpdir("poetry-browser") do |profile|
          run([browser, "--headless=new", "--disable-gpu", "--hide-scrollbars", "--no-first-run",
               "--no-default-browser-check", "--user-data-dir=#{profile}", "--window-size=#{width},#{height}",
               "--virtual-time-budget=4000", "--screenshot=#{path}", url.to_s])
        end
        return if status&.success? && File.size?(path)

        raise Error, "screenshot: the browser did not produce a picture of #{url} " \
                     "(#{err.to_s.lines.last.to_s.strip[0, 160]})"
      end

      # Runs a command with the time limit and returns what it wrote to
      # stderr and how it ended. Its output goes to a file, never a pipe,
      # so a browser that logs a great deal cannot stall on a full one; a
      # browser that hangs is stopped.
      def run(command)
        Tempfile.create("poetry-browser") do |log|
          pid = Process.spawn(*command, in: File::NULL, out: File::NULL, err: log.path)
          waiter = Process.detach(pid)
          unless waiter.join(TIME_LIMIT)
            Process.kill("KILL", pid)
            waiter.join
            raise Error, "screenshot: the browser took longer than #{TIME_LIMIT} seconds"
          end
          [File.read(log.path), waiter.value]
        end
      end
    end
  end
end
