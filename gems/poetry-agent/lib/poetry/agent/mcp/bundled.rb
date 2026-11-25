# frozen_string_literal: true

module Poetry
  module Agent
    module MCP
      # The server as the exe assembles it: the registry root defaults to
      # the bundled poetry-ui gem, poetry-lucide's icon names power check's
      # icon-membership tier, and poetry-ui's skills, helper names, and
      # recipes ride along when the gem is bundled - each a soft require,
      # so the same assembly serves a core-only host. ONE assembly for the
      # exe and the HTTP mount, so no surface can lag another.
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
        #   decides what the server's instructions hold)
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
          # Controllers manifests by the same convention, boot-free: every
          # bundled gem's and the app's own, so the check tool validates
          # chart, agent and host controllers like core's.
          manifest_roots = Poetry::Core::Registry.gem_roots(app_root: app_root, registry: false)
          Poetry::Core::Stimulus::Manifest.register_roots(manifest_roots)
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
          Server.from_registries(roots, icon_names: icon_names, helpers: helpers, skills: skills,
                                        app_root: app_root, recipes: recipes, icon_aliases: icon_aliases,
                                        icon_tags: icon_tags, icon_hint: icon_hint)
                .instructed(ui && instructions ? Instructions.for(app_root: app_root, local: local) : nil)
        end

        # The lucide names, or nil for a host without poetry-lucide (check
        # then validates icon-name shape only).
        def icon_names
          return nil unless soft_require("poetry/lucide")

          Poetry::Core::Icons.set(:lucide).names
        rescue Poetry::Core::Error
          nil
        end

        # Lucide's renamed names => current names, or nil without poetry-lucide.
        def icon_aliases
          return nil unless soft_require("poetry/lucide")

          set = Poetry::Core::Icons.set(:lucide)
          set.respond_to?(:aliases) ? set.aliases : nil
        rescue Poetry::Core::Error
          nil
        end

        # The words Lucide files each icon under, or nil without poetry-lucide
        # (find_icon then searches by name alone).
        def icon_tags
          return nil unless soft_require("poetry/lucide")

          set = Poetry::Core::Icons.set(:lucide)
          set.respond_to?(:tags) ? set.tags : nil
        rescue Poetry::Core::Error
          nil
        end

        # What Lucide says it does not draw (brand marks), or nil without
        # poetry-lucide.
        def icon_hint
          return nil unless soft_require("poetry/lucide")

          set = Poetry::Core::Icons.set(:lucide)
          set.respond_to?(:hint) ? set.hint : nil
        rescue Poetry::Core::Error
          nil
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
