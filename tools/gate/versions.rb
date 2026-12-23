# frozen_string_literal: true

require "open3"

module Gate
  # The versions a pass is remembered for: the Ruby and the Node a unit's
  # folder runs, and the browser a test drives when the machine has one.
  #
  # Ruby and Node are asked in the unit's own folder, since a version
  # manager reads the nearest file that names one; folders that share that
  # file share the answer, so most of the tree costs one process each. The
  # browser is found where poetry-core looks for it and read from its
  # bundle's Info.plist, without starting it.
  class Versions
    # The files a version manager reads, nearest first.
    PINS = %w[.tool-versions .ruby-version .node-version .nvmrc].freeze
    # Where a browser is usually found, after POETRY_CHROME.
    BROWSERS = ["/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
                "/Applications/Chromium.app/Contents/MacOS/Chromium",
                "/Applications/Microsoft Edge.app/Contents/MacOS/Microsoft Edge"].freeze
    # The commands that name a browser on a search path.
    COMMANDS = %w[google-chrome google-chrome-stable chromium chromium-browser].freeze
    # What a tool that is not installed answers.
    NONE = "none"

    # @param root [String] the checkout
    # @param env [Hash] what the units are started with
    def initialize(root, env = {})
      @root = root
      @env = env
      @asked = {}
    end

    # @param dir [String] a unit's folder, from the repository's root
    # @return [String] the Ruby that folder runs
    def ruby(dir) = ask(dir, "ruby", "-e", "print RUBY_DESCRIPTION")

    # @param dir [String]
    # @return [String] the Node that folder runs
    def node(dir) = ask(dir, "node", "--version")

    # @return [String] the browser's version, its size and time when it names none, or NONE
    def browser
      @browser ||= begin
        path = [ENV.fetch("POETRY_CHROME", nil), *BROWSERS, *COMMANDS.filter_map { |name| which(name) }]
               .compact.find { |candidate| File.executable?(candidate) }
        path ? "#{path} #{named(path)}" : NONE
      end
    end

    private

    # Asks once for every folder that shares a pin.
    def ask(dir, *command)
      @asked[[pinned(dir), command]] ||= begin
        out, status = Open3.capture2(@env, *command, chdir: File.join(@root, dir), err: File::NULL)
        status.success? ? out.strip : NONE
      rescue Errno::ENOENT
        NONE
      end
    end

    # @return [String] the nearest folder, from the unit's up to the root, that names a version
    def pinned(dir)
      folders = dir == "." ? [] : dir.split("/").each_with_object([]) { |part, all| all << [*all.last, part] }
      nearest = folders.reverse.map { |parts| parts.join("/") }
                       .find { |folder| PINS.any? { |pin| File.exist?(File.join(@root, folder, pin)) } }
      nearest || "."
    end

    def which(name)
      ENV.fetch("PATH", "").split(File::PATH_SEPARATOR).map { |folder| File.join(folder, name) }
         .find { |candidate| File.executable?(candidate) }
    end

    # @return [String] the version in the application's Info.plist, or the binary's size and time
    def named(path)
      plist = File.expand_path("../../Info.plist", path)
      version = File.exist?(plist) && File.binread(plist)[%r{CFBundleShortVersionString</key>\s*<string>([^<]+)<}, 1]
      version || File.stat(path).then { |stat| "#{stat.size} #{stat.mtime.to_i}" }
    end
  end
end
