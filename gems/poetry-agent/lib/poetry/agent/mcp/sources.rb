# frozen_string_literal: true

require "pathname"

module Poetry
  module Agent
    module MCP
      # The files a server was assembled from, and whether any of them has
      # changed since it last looked. A server lives as long as an agent's
      # session, and the app changes under it: the agent writes a component
      # and runs `bin/rails poetry:registry`, or adds a controller and
      # regenerates the manifest. A server that read those files once at
      # start would go on describing the app as it was.
      #
      # What is watched: each root's committed registry and controllers
      # manifest, present or not (an app that commits its first registry
      # mid-session is seen), and the app's component and helper sources,
      # which the server scans without booting for the helpers they declare.
      # A file is told apart by its modification time and its size; nothing
      # is read.
      #
      # @example
      #   sources = Sources.new(roots: [gem_root], app_root: Dir.pwd)
      #   sources.changed? # => false
      #   File.write("config/component_registry.yml", registry)
      #   sources.changed? # => true, once
      class Sources
        # The committed files of a root that a server reads.
        FILES = [Poetry::Core::Registry::RELATIVE_PATH, "config/controllers_manifest.json"].freeze
        # The app's sources the boot-free scans read (`helper :name` in a
        # component, a `poetry_*` method in a helper).
        APP_GLOBS = ["app/components/**/*.rb", "app/helpers/**/*.rb"].freeze

        # The watched files of these roots, as they are now.
        #
        # @param roots [Array<String, Pathname>] the roots whose committed files are watched
        # @param app_root [String, Pathname, nil] the host app, whose sources are watched too
        def initialize(roots:, app_root: nil)
          @app_root = app_root && Pathname.new(app_root)
          @roots = (roots.map { |root| Pathname.new(root) } + [@app_root].compact).uniq
          @stamp = stamp
        end

        # Whether a watched file was added, removed or rewritten since the
        # last call (or since the sources were built). Answers true once
        # for each change.
        #
        # @return [Boolean]
        def changed?
          now = stamp
          return false if now == @stamp

          @stamp = now
          true
        end

        private

        # Every watched file there is, with its modification time and size.
        def stamp
          committed = @roots.flat_map { |root| FILES.map { |file| root.join(file) } }
          sources = @app_root ? APP_GLOBS.flat_map { |glob| Dir.glob(@app_root.join(glob).to_s).sort } : []
          (committed.map(&:to_s) + sources).filter_map do |path|
            stat = File.stat(path)
            [path, stat.mtime.to_f, stat.size] if stat.file?
          rescue SystemCallError
            nil
          end
        end
      end
    end
  end
end
