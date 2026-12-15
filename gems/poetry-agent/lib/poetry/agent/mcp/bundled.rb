# frozen_string_literal: true

module Poetry
  module Agent
    module MCP
      # The server as the exe assembles it: the registry root defaults to
      # the bundled poetry-ui gem, the bundle's icon sets power check's
      # icon-membership tier (the app's active one answers find_icon), and
      # poetry-ui's skills, helper names, and recipes ride along when the
      # gem is bundled - each a soft require, so the same assembly serves a
      # core-only host. ONE assembly for the exe and the HTTP mount, and
      # one catalog for the server's check tool and `bin/poetry check`
      # ({.catalog}), so no surface can lag another.
      module Bundled
        module_function

        # The MCP server over every bundled gem's registry and the host's, with the controller manifests registered.
        # @param root [String, nil] one more registry root to serve (the
        #   bundle's published registries and the app's committed one are
        #   found on their own)
        # @param app_root [String] the host app (its committed registry, when
        #   `bin/rails poetry:registry` wrote one; build_page's probe/direct
        #   steps read its config/theme)
        # @param local [Boolean] whether the client can read the app's own
        #   files: true for the stdio server, false for a hosted mount (it
        #   decides what the server's instructions hold, and a hosted
        #   server leaves out the tools {Server#hosted} names)
        # @return [Server]
        # @raise [ArgumentError] when no component registry is found
        def server(root: nil, app_root: Dir.pwd, local: true)
          assemble(root: root, app_root: app_root, local: local)
            .refreshed_by(Sources.new(roots: watched_roots(root), app_root: app_root)) do
              assemble(root: root, app_root: app_root, local: local)
            end
        end

        # The roots whose committed files a running server watches: every
        # bundled gem that publishes a registry or a controllers manifest,
        # and the extra root when one was passed. The app is watched by
        # {Sources} whatever it has committed so far.
        #
        # @param root [String, nil] the extra registry root, if any
        # @return [Array<Pathname>]
        def watched_roots(root)
          gems = Poetry::Core::Registry.gem_roots(registry: false).select do |gem_root|
            Sources::FILES.any? { |file| gem_root.join(file).file? }
          end
          (gems + [root && Pathname.new(root)].compact).uniq
        end

        # One assembly of the server from the files as they are now: what
        # {#server} returns first, and what it takes its state from again
        # when one of those files changes.
        #
        # @param root [String, nil] one more registry root to serve
        # @param app_root [String] the host app
        # @param local [Boolean] whether the client can read the app's own files
        # @param instructions [Boolean] whether to compose what the server
        #   says about itself on initialize; false for a caller that never
        #   makes that handshake (a command of `bin/poetry`, which asks one
        #   tool and exits)
        # @return [Server]
        # @raise [ArgumentError] when no component registry is found
        def assemble(root: nil, app_root: Dir.pwd, local: true, instructions: true)
          ui = soft_require("poetry/ui")
          roots = Poetry::Core::Registry.gem_roots(app_root: app_root).map(&:to_s)
          register_manifests(app_root)
          roots.unshift(root) if root && !roots.include?(root)
          raise ArgumentError, "no published component registry in the bundle - pass a root" if roots.empty?

          # The recipes go in as a callable: one tool reads them
          # (list_recipes), and a server never asked for it never does.
          skills, helpers, recipes =
            if ui
              [Poetry::Ui.agent_skills(app_root: app_root), Poetry::Ui.helper_names,
               -> { Poetry::Ui.recipe_items.summaries }]
            else
              [{}, nil, []]
            end
          # The valid helper set: the registries' own sections carry every
          # gem helper and the app's declared ones; poetry-ui's live names
          # ride along when the gem is loaded, for a registry that predates
          # the sections.
          # The catalog goes in as a callable, so a server that takes its
          # state again from changed files builds it again.
          set = icon_set(app_root)
          server = Server.from_registries(roots, icon_names: set&.names, helpers: helpers, skills: skills,
                                                 app_root: app_root, recipes: recipes,
                                                 icon_aliases: (set.aliases if set.respond_to?(:aliases)),
                                                 icon_tags: (set.tags if set.respond_to?(:tags)),
                                                 icon_hint: (set.hint if set.respond_to?(:hint)),
                                                 catalog: -> { catalog(app_root: app_root, roots: roots) })
                         .instructed(ui && instructions ? Instructions.for(app_root: app_root, local: local) : nil)
          local ? server : server.hosted
        end

        # What an app's templates are checked against where the app is
        # never booted: the catalog of its committed files
        # (Poetry::Core::Check::Catalog.committed), with poetry-ui's full
        # helper names when the gem is bundled. The server's check tool and
        # `bin/poetry check` both ask here, so they hold one catalog.
        #
        # @param app_root [String] the host app
        # @param roots [Array<String>, nil] the registry roots; the bundle's
        #   and the app's when left out
        # @return [Poetry::Core::Check::Catalog]
        # @raise [ArgumentError] when no component registry is found
        def catalog(app_root: Dir.pwd, roots: nil)
          helpers = soft_require("poetry/ui") ? Poetry::Ui.helper_names : nil
          Poetry::Core::Check::Catalog.committed(app_root: app_root, roots: roots, helpers: helpers)
        end

        # The check's run over an app that is never booted: the sweep
        # `bin/rails poetry:check` makes (Poetry::Core::Check::Sweep), told
        # what the committed files say. `bin/poetry check` asks here.
        #
        # @param app_root [String] the host app
        # @return [Poetry::Core::Check::Sweep]
        # @raise [ArgumentError] when no component registry is found
        def sweep(app_root: Dir.pwd)
          ui = soft_require("poetry/ui")
          register_manifests(app_root)
          Poetry::Core::Check::Sweep.new(root: app_root, catalog: catalog(app_root: app_root),
                                         compile: Poetry::Core::Check::Compile.tier,
                                         shipped: -> { Poetry::Core::Registry.gem_roots },
                                         tiers: ui ? Poetry::Ui::CheckCatalog.tiers : [])
        end

        # Controllers manifests by the registries' convention, boot-free:
        # every bundled gem's and the app's own, so the check validates
        # chart, agent and host controllers like core's.
        #
        # @param app_root [String] the host app
        # @return [void]
        def register_manifests(app_root)
          manifest_roots = Poetry::Core::Registry.gem_roots(app_root: app_root, registry: false)
          Poetry::Core::Stimulus::Manifest.register_roots(manifest_roots)
        end

        # The app's active icon set: the one its configuration names
        # (Poetry::Core::Icons::Declared), from the icon gems in the bundle.
        # nil where the app's choice cannot be read, or names a set no
        # bundled gem provides (check then validates icon-name shape only).
        #
        # @param app_root [String, nil] the host app; nil answers for the default set
        # @return [Object, nil] the set
        def icon_set(app_root = nil)
          declared = Poetry::Core::Icons::Declared
          sets = declared.load_bundled
          key = app_root ? declared.library(root: app_root) : Poetry::Core::Config::DEFAULT_ICON_LIBRARY
          key && sets[key]
        end

        # The active set's names, or nil for a host without one.
        #
        # @param app_root [String, nil] the host app
        # @return [Array<String>, nil]
        def icon_names(app_root = nil)
          icon_set(app_root)&.names
        end

        # The active set's renamed names => current names, or nil.
        #
        # @param app_root [String, nil] the host app
        # @return [Hash{String => String}, nil]
        def icon_aliases(app_root = nil)
          set = icon_set(app_root)
          set.respond_to?(:aliases) ? set.aliases : nil
        end

        # The words the active set files each icon under, or nil (find_icon
        # then searches by name alone).
        #
        # @param app_root [String, nil] the host app
        # @return [Hash{String => Array<String>}, nil]
        def icon_tags(app_root = nil)
          set = icon_set(app_root)
          set.respond_to?(:tags) ? set.tags : nil
        end

        # What the active set says it does not draw (Lucide's brand marks), or nil.
        #
        # @param app_root [String, nil] the host app
        # @return [String, nil]
        def icon_hint(app_root = nil)
          set = icon_set(app_root)
          set.respond_to?(:hint) ? set.hint : nil
        end

        # Requires a feature and answers whether it loaded.
        def soft_require(feature)
          require feature
          true
        rescue LoadError
          false
        end

        private_class_method :soft_require
      end
    end
  end
end
