# frozen_string_literal: true

require "fileutils"
require "json"
require "open3"
require "tmpdir"

module Releaser
  # What a host gets from the built gems, proved the way a host gets it: a
  # new Rails app installs every published gem from its .gem file, runs the
  # install generator, and renders a page in production, which loads every
  # file of every gem. The tests run from the tree, so a file left out of a
  # gem's file list passes them all; here it fails.
  #
  # The built gems are served from a gem index of their own, and the app's
  # Gemfile takes them from that source alone: a version the family has
  # already published must still come from these files. The app's bundle
  # goes in its own folder, so nothing is installed into the Ruby that runs
  # the check.
  module InstallCheck
    # rails new, without what the check does not need.
    NEW_APP = %w[--css=tailwind --skip-bundle --skip-git --skip-docker --skip-kamal --skip-thruster --skip-solid
                 --skip-ci --skip-test --skip-system-test --skip-jbuilder --skip-action-mailbox --skip-action-text
                 --skip-bootsnap --skip-rubocop --skip-brakeman --skip-bundler-audit --skip-devcontainer].freeze
    # Production, without a secret of its own.
    PRODUCTION = { "RAILS_ENV" => "production", "SECRET_KEY_BASE_DUMMY" => "1" }.freeze
    # The page: a component of each kind the umbrella brings, and an icon.
    PAGE = <<~ERB
      <%= poetry_button { "Save" } %>
      <%= poetry_badge(variant: :secondary) { "New" } %>
      <%= poetry_icon(name: :check) %>
    ERB
    # What the rendered page must carry.
    MARKERS = ['data-component="button"', 'data-component="badge"', 'data-component="icon"'].freeze
    # Run in the app by bin/rails runner: the page, requested over HTTPS as
    # production asks, and the importmap it serves, read as the browser
    # reads it. A pin the app declares that the map leaves out has no asset;
    # each module the map serves must be on disk, and each module it imports
    # must be a name the map holds. A gem pins its controllers folder by
    # folder, so a controller left out of the gem is no pin's problem, but
    # the file that imports it names it.
    PROBE = <<~'RUBY'
      require "json"
      session = ActionDispatch::Integration::Session.new(Rails.application)
      session.https!
      session.get "/"
      body = session.response.body
      map = body[%r{<script type="importmap"[^>]*>(.*?)</script>}m, 1]
      imports = map ? JSON.parse(map).fetch("imports") : {}
      missing = Rails.application.importmap.packages.keys - imports.keys
      unresolved = imports.flat_map do |name, url|
        file = Rails.public_path.join(url.delete_prefix("/"))
        next ["#{name} is served from #{url}, and nothing is there"] unless file.file?

        file.read.scan(/(?:\bfrom\s*|\bimport\s*\(?\s*)["']([@\w.][\w@.\/+-]*)["']/).flatten.uniq.filter_map do |import|
          "#{name} imports #{import}" unless imports.key?(import) || import.match?(%r{\A(?:https?:)?//})
        end
      end
      css = Dir[Rails.public_path.join("assets/tailwind-*.css")].map { |file| File.read(file) }.join
      puts JSON.generate("status" => session.response.status, "body" => body, "pins" => imports.keys,
                         "missing" => missing, "unresolved" => unresolved, "css" => css.bytesize,
                         "tokens" => css.include?("--primary"))
    RUBY

    module_function

    # Runs the whole check and says what it found.
    #
    # @param gems [Array<String>] the built .gem files
    # @param keep [String, nil] a folder to work in and leave behind; a temporary one otherwise
    # @param log [IO] where each step is said
    # @return [Hash] the probe's answer
    # @raise [Releaser::Error] when a step fails or the page is not what it must be
    def run(gems, keep: nil, log: $stdout)
      raise Error, "no built gems - run rake build first" if gems.empty?

      within(keep) do |dir|
        repo = index(gems, File.join(dir, "repo"))
        app = File.join(dir, "app")
        step(log, "a new Rails app", ["rails", *rails_version, "new", app, *NEW_APP], chdir: dir)
        File.write(File.join(app, "Gemfile"), gemfile_lines(repo, gems), mode: "a")
        step(log, "the bundle, in the app", %w[bundle config set --local path vendor/bundle], chdir: app)
        step(log, "bundle install", %w[bundle install], chdir: app)
        step(log, "importmap", %w[bin/rails importmap:install], chdir: app)
        step(log, "turbo and stimulus", %w[bin/rails turbo:install stimulus:install], chdir: app)
        step(log, "tailwind", %w[bin/rails tailwindcss:install], chdir: app)
        step(log, "poetry:install", %w[bin/rails generate poetry:install], chdir: app)
        write_page(app)
        step(log, "assets in production", %w[bin/rails assets:precompile], chdir: app, env: PRODUCTION)
        judge(step(log, "the page in production", ["bin/rails", "runner", probe_file(app)],
                   chdir: app, env: PRODUCTION))
      end
    end

    # The probe's answer, or what is wrong with the page and the server's
    # first errors (production logs to the output the probe prints into).
    #
    # @param out [String] what the probe's run printed
    # @return [Hash] the answer
    # @raise [Releaser::Error] when the page is not what it must be
    def judge(out)
      line = out.lines.grep(/\A\{"status"/).last or raise Error, "the probe said nothing:\n#{tail(out)}"
      answer = JSON.parse(line)
      found = problems(answer) + out.lines.grep(/Error \(/).first(3).map { |error| "the log: #{error.strip}" }
      raise Error, "the page:\n  #{found.join("\n  ")}" unless found.empty?

      answer
    end

    # A gem index of the built files, which Bundler reads as a source.
    #
    # @return [String] the index's folder
    def index(gems, repo)
      FileUtils.mkdir_p(File.join(repo, "gems"))
      FileUtils.cp(gems, File.join(repo, "gems"))
      out, ok = capture(%W[gem generate_index --directory #{repo}], chdir: repo)
      raise Error, "gem generate_index failed (gem install rubygems-generate_index):\n#{tail(out)}" unless ok

      repo
    end

    # The Gemfile's lines for the built gems: each one by name and version,
    # from the index alone.
    #
    # @return [String]
    def gemfile_lines(repo, gems)
      lines = gems.map { |file| File.basename(file, ".gem") }.sort.map do |stem|
        name, version = stem.match(/\A(.+)-(\d[^-]*)\z/).captures
        %(  gem "#{name}", "#{version}"\n)
      end
      %(\nsource "file://#{repo}" do\n#{lines.join}end\n)
    end

    # The page at the root, through a controller of its own.
    def write_page(app)
      File.write(File.join(app, "app/controllers/pages_controller.rb"),
                 "class PagesController < ApplicationController\n  def show; end\nend\n")
      FileUtils.mkdir_p(File.join(app, "app/views/pages"))
      File.write(File.join(app, "app/views/pages/show.html.erb"), PAGE)
      routes = File.join(app, "config/routes.rb")
      File.write(routes, File.read(routes).sub(/^end\s*\z/) { %(  root "pages#show"\nend\n) })
    end

    # @return [String] the probe, written where the app's runner reads it
    def probe_file(app)
      File.join(app, "tmp/install_check.rb").tap do |file|
        FileUtils.mkdir_p(File.dirname(file))
        File.write(file, PROBE)
      end
    end

    # @param answer [Hash] the probe's
    # @return [Array<String>] what is wrong with the page, or nothing
    def problems(answer)
      found = []
      found << "answered #{answer["status"]}, not 200" unless answer["status"] == 200
      MARKERS.each { |marker| found << "has no #{marker}" unless answer["body"].to_s.include?(marker) }
      answer["missing"].each { |pin| found << "the importmap pins #{pin}, and no asset answers it" }
      answer["unresolved"].each { |import| found << "#{import}, which the importmap does not pin" }
      found << "pins nothing of poetry's" if answer["pins"].none? { |pin| pin.include?("poetry") }
      found << "its stylesheet holds no poetry token (--primary)" unless answer["tokens"]
      found
    end

    # @return [Array<String>] rails _VERSION_ when RAILS_VERSION names one
    def rails_version = ENV["RAILS_VERSION"] ? ["_#{ENV.fetch("RAILS_VERSION")}_"] : []

    # One step, said before it runs; its output when it fails.
    #
    # @return [String] what it printed
    def step(log, label, command, chdir:, env: {})
      log.puts "install check: #{label}"
      out, ok = capture(command, chdir: chdir, env: env)
      raise Error, "#{label} failed: #{command.join(" ")}\n#{tail(out)}" unless ok

      out
    end

    # Runs a command outside the releaser's bundle, standard input closed.
    #
    # @return [Array(String, Boolean)] the output and whether it succeeded
    def capture(command, chdir:, env: {})
      run_env = { "BUNDLE_GEMFILE" => nil, "BUNDLE_LOCKFILE" => nil, "BUNDLE_BIN_PATH" => nil, "RUBYOPT" => nil,
                  "RUBYLIB" => nil }.merge(env)
      out, status = unbundled { Open3.capture2e(run_env, *command, chdir: chdir, stdin_data: "") }
      [out, status.success?]
    end

    # The block, outside any bundle the check itself runs in.
    def unbundled(&)
      defined?(Bundler) ? Bundler.with_unbundled_env(&) : yield
    end

    # @return [String] the last lines of a step's output
    def tail(out) = out.lines.last(25).join

    # Yields the folder to work in: the one given, which must be new or
    # empty and is left behind, or a temporary one.
    def within(keep, &)
      return Dir.mktmpdir("poetry-install-check", &) unless keep

      FileUtils.mkdir_p(keep)
      raise Error, "#{keep} is not empty - name a new folder to keep the app in" unless Dir.empty?(keep)

      yield File.expand_path(keep)
    end
  end
end
