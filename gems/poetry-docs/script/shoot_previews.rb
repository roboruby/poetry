# frozen_string_literal: true

require "fileutils"
require "net/http"
require "open3"
require "socket"
require "tempfile"
require "tmpdir"

module Poetry
  module Docs
    # Takes the gallery indexes' pictures (Gallery): starts the dummy app
    # on a free port, photographs each entry's example in light and in
    # dark with headless Chrome, a few at a time, and stops the app.
    # `bundle exec rake poetry_docs:previews` runs it.
    #
    # An example is shot at twice its size, cut out of the page round its
    # edges with ImageMagick and set in the middle of the picture on the
    # page's background, shrunk when it would fill more than FILL and never
    # enlarged: a button shows near the size it has on a page, a calendar
    # fits whole. A block is a page, so it is shot at a desktop width and
    # shrunk whole to the picture.
    #
    # Each browser starts with a profile of its own, so the page finds no
    # stored theme and follows the colour scheme the browser is told to
    # prefer, in the default style. It asks for reduced motion, so a chart
    # that sweeps in and an effect that plays are shot in the finished
    # state the server drew, the same picture every time.
    class PreviewCamera
      # Browsers running at once.
      PARALLEL = 4
      # How long one picture may take, and the app to start, in seconds.
      TIME_LIMIT = 40
      BOOT_LIMIT = 90
      # Blink's preferredColorScheme setting for each scheme.
      BLINK_SCHEME = { "light" => 1, "dark" => 0 }.freeze
      # The picture, in pixels: twice the widest card it is shown on.
      SIZE = "720x450"
      # The most of the picture an example may fill, leaving a margin.
      FILL = "576x360"
      # The windows, in CSS pixels, and the scale each is shot at.
      EXAMPLE_WINDOW = { width: 800, height: 1000, scale: 2 }.freeze
      BLOCK_WINDOW = { width: 1280, height: 800, scale: 0.5625 }.freeze
      # How far a pixel may be from the page's background and still be cut away.
      FUZZ = "1%"
      # Two shots of an unchanged page differ in a few antialiased pixels
      # (under 0.02 percent of them, at a 5 percent colour tolerance); a new
      # picture that differs from the kept one by less than SAME is that
      # noise, and the kept one stays, so a retake rewrites only what changed.
      SAME = 0.001
      SAME_FUZZ = "5%"

      # @param jobs [Array<Array(DocsCatalog::Entry, String)>] the entries and schemes to take
      # @param browser [String] the Chrome or Chromium to drive
      # @param out [IO] where progress is written
      def initialize(jobs:, browser:, out: $stdout)
        @jobs = jobs
        @browser = browser
        @out = out
      end

      # Takes every picture, keeping the ones taken when another fails.
      #
      # @return [Array<String>] the pictures that failed, as "section/slug scheme"
      def run
        failed = []
        with_app do |base|
          queue = Queue.new
          @jobs.each { |job| queue << job }
          queue.close
          lock = Mutex.new
          Array.new([ PARALLEL, @jobs.size ].min) do
            Thread.new do
              while (job = queue.pop)
                entry, scheme = job
                name = "#{entry.section}/#{entry.slug} #{scheme}"
                result = take(base, entry, scheme)
                lock.synchronize do
                  failed << name unless result
                  size = "#{(Gallery.file(entry, scheme).size / 1024.0).round(1)} KB" if result
                  @out.puts "#{name.ljust(44)} #{{ taken: size, kept: "unchanged" }.fetch(result, "FAILED")}"
                end
              end
            end
          end.each(&:join)
        end
        failed
      end

      private

      # One picture, written to its place only when the browser and
      # ImageMagick both made theirs and it differs from the one kept.
      # Answers :taken, :kept or false.
      def take(base, entry, scheme)
        block = entry.section == "blocks"
        window = block ? BLOCK_WINDOW : EXAMPLE_WINDOW
        target = Gallery.file(entry, scheme)
        FileUtils.mkdir_p(target.dirname)
        Dir.mktmpdir("poetry-preview") do |dir|
          shot = File.join(dir, "shot.png")
          # WebGL drawn in software (SwiftShader): without it the globe declines
          # to draw, and its card would be empty.
          ok = run_browser([ @browser, "--headless=new", "--enable-unsafe-swiftshader", "--hide-scrollbars",
                             "--no-first-run", "--no-default-browser-check",
                             "--user-data-dir=#{File.join(dir, "profile")}",
                             "--window-size=#{window[:width]},#{window[:height]}",
                             "--force-device-scale-factor=#{window[:scale]}",
                             "--blink-settings=preferredColorScheme=#{BLINK_SCHEME.fetch(scheme)}",
                             "--force-prefers-reduced-motion",
                             "--virtual-time-budget=4000", "--screenshot=#{shot}",
                             "#{base}#{Gallery.example_path(entry)}" ])
          next false unless ok && File.size?(shot)

          picture = File.join(dir, "picture.webp")
          made = block ? magick(shot, "-resize", "#{SIZE}!", picture) : frame(shot, picture)
          next false unless made && File.size?(picture)
          next :kept if target.exist? && same?(picture, target)

          FileUtils.mv(picture, target)
          :taken
        end
      end

      # The example cut out round its edges, shrunk to FILL when larger and
      # centred at SIZE on the page's background. A page with nothing on it
      # to cut round (an effect that draws later) is kept whole.
      def frame(shot, picture)
        background = capture("magick", shot, "-format", "%[pixel:p{1,1}]", "info:")
        box = capture("magick", shot, "-fuzz", FUZZ, "-trim", "-format", "%w %h", "info:")
        return false unless background && box

        cut = box.split.map(&:to_i).min.to_i >= 8 ? [ "-fuzz", FUZZ, "-trim", "+repage" ] : []
        magick(shot, *cut, "-resize", "#{FILL}>", "-background", background, "-gravity", "center",
               "-extent", SIZE, picture)
      end

      # Whether two pictures differ by no more than rendering noise.
      def same?(picture, kept)
        _, report, result = Open3.capture3("magick", "compare", "-metric", "AE", "-fuzz", SAME_FUZZ,
                                           picture, kept.to_s, "null:")
        return false if result.exitstatus.to_i > 1 # a failure, or pictures of different sizes

        fraction = report[/\(([\d.e+-]+)\)/, 1]
        !fraction.nil? && fraction.to_f < SAME
      end

      # Runs ImageMagick to write a picture; true when it did.
      def magick(source, *steps, picture)
        system("magick", source, *steps, "-quality", "85", "-define", "webp:method=6", picture,
               out: File::NULL, err: File::NULL)
      end

      # A command's output, stripped, or nil when it failed.
      def capture(*command)
        output, result = Open3.capture2(*command, err: File::NULL)
        result.success? ? output.strip : nil
      end

      # Runs the browser with the time limit; true when it ended well.
      def run_browser(command)
        pid = Process.spawn(*command, in: File::NULL, out: File::NULL, err: File::NULL)
        waiter = Process.detach(pid)
        return waiter.value.success? if waiter.join(TIME_LIMIT)

        Process.kill("KILL", pid)
        waiter.join
        false
      end

      # Starts the dummy app on a free port for the block, then stops it.
      def with_app
        port = free_port
        Dir.mktmpdir("poetry-preview-app") do |dir|
          log = File.join(dir, "server.log")
          pid = Process.spawn({ "PORT" => port.to_s }, "bin/rails", "server", "-p", port.to_s, "-b", "127.0.0.1",
                              "-P", File.join(dir, "server.pid"),
                              chdir: Poetry::Docs.root.join("test/dummy").to_s, out: log, err: log)
          begin
            wait_for(port, pid, log)
            yield "http://127.0.0.1:#{port}"
          ensure
            stop(pid)
          end
        end
      end

      # Stops the app, which may have stopped already.
      def stop(pid)
        Process.kill("TERM", pid)
        Process.wait(pid)
      rescue Errno::ESRCH, Errno::ECHILD
        nil
      end

      # A port nothing listens on.
      def free_port
        server = TCPServer.new("127.0.0.1", 0)
        server.addr[1]
      ensure
        server&.close
      end

      # Waits until the app answers its root, or raises with its log.
      def wait_for(port, pid, log)
        deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + BOOT_LIMIT
        loop do
          raise "the docs app stopped while starting:\n#{File.read(log).lines.last(20).join}" if exited?(pid)
          return if answering?(port)
          raise "the docs app did not answer within #{BOOT_LIMIT} s:\n#{File.read(log).lines.last(20).join}" if
            Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline

          sleep 0.5
        end
      end

      def exited?(pid) = !Process.waitpid(pid, Process::WNOHANG).nil?

      def answering?(port)
        Net::HTTP.start("127.0.0.1", port, open_timeout: 1, read_timeout: 30) { |http| http.head("/docs") }
        true
      rescue SystemCallError, Net::OpenTimeout, Net::ReadTimeout, IOError
        false
      end
    end
  end
end
