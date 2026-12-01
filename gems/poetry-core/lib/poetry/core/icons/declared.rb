# frozen_string_literal: true

require "prism"

module Poetry
  module Core
    module Icons
      # An app's icon sets as its files declare them, for a reader that
      # never boots the app (the MCP server, `bin/poetry check`). A booted
      # app knows its sets: Bundler required every icon gem, each
      # registered itself, and an initializer chose the active one. Here
      # the same three facts are read where they are written:
      #
      # - the icon gems in the bundle are required, so each registers its
      #   set as it does at boot ({.load_bundled});
      # - the active set is read from the app's configuration source, where
      #   `icon_library = :key` is a literal ({.library});
      # - the keys the app registers sets of its own under are read from
      #   the same files ({.registered}). Their names are in the app's own
      #   code and stay unknown here.
      #
      # What cannot be read is answered with "unknown", never a guess: a
      # check told nothing of a set checks an icon name's shape and leaves
      # its membership alone.
      #
      # @example
      #   Poetry::Core::Icons::Declared.catalog(root: Dir.pwd)[:icon_libraries].keys
      #   # => ["lucide", "simple_icons"]
      #
      # @api private
      module Declared
        # Where an app sets its configuration, from its root.
        CONFIG_FILES = ["config/application.rb", "config/environments/*.rb", "config/initializers/**/*.rb"].freeze

        # The directory an icon gem keeps its drawings in, from its root.
        ICONS_DIR = "icons"

        # An icon gem's entry files, from its root.
        ENTRY_FILES = "lib/poetry/*.rb"

        # Reads `icon_library = <literal>` writes and `Icons.register(<literal>, ...)`
        # calls out of one file's syntax tree.
        class Reader < Prism::Visitor
          # The library keys written as literals.
          #
          # @return [Array<Symbol>]
          attr_reader :libraries

          # The keys sets are registered under.
          #
          # @return [Array<Symbol>]
          attr_reader :registered

          # Whether a library was written as something other than a literal.
          #
          # @return [Boolean]
          attr_reader :computed

          # A reader with nothing read yet.
          def initialize
            super
            @libraries = []
            @registered = []
            @computed = false
          end

          # Notes a library write or a set registration, then reads on.
          #
          # @param node [Prism::CallNode]
          # @return [void]
          def visit_call_node(node)
            first = node.arguments&.arguments&.first
            if node.name == :icon_library=
              key = literal(first)
              key ? @libraries << key : @computed = true
            elsif node.name == :register && node.receiver&.slice.to_s.end_with?("Icons")
              key = literal(first)
              @registered << key if key
            end
            super
          end

          private

          # A symbol or string literal as a key, or nil for anything computed.
          def literal(node)
            node.unescaped.to_sym if node.is_a?(Prism::SymbolNode) || node.is_a?(Prism::StringNode)
          end
        end

        # A set's finder, built the first time it is asked. A check asks
        # only when it meets an icon name nothing is close to, and building
        # one reads every word the set files its icons under.
        class Advice
          # The advice of one set.
          #
          # @param set [Object] an icon set
          def initialize(set)
            @set = set
          end

          # What the set's finder says of an unknown name ({Finder#advice}).
          #
          # @param name [String] the unknown name
          # @return [String]
          def advice(name)
            (@finder ||= Icons.finder(@set)).advice(name)
          end
        end

        module_function

        # Requires the entry file of every icon gem in the bundle, so each
        # registers its set here as it does in the booted app. An icon gem
        # is one that keeps an `icons/` directory beside a `lib/poetry/`
        # entry file; one that cannot load is skipped.
        #
        # @param roots [Array<Pathname>] the bundled gems' roots
        # @return [Hash{Symbol => Object}] the registered sets
        def load_bundled(roots = Registry.gem_roots(registry: false))
          roots.map { |root| Pathname.new(root) }.each do |root|
            next unless root.join(ICONS_DIR).directory?

            Dir.glob(ENTRY_FILES, base: root.to_s).each do |entry|
              require root.join(entry).to_s
            rescue LoadError, StandardError
              next
            end
          end
          Icons.registry
        end

        # The key of the app's active icon set, read from its configuration
        # source: the one literal it writes, or the default where it writes
        # none. nil where the choice cannot be read (it is computed, or the
        # files disagree).
        #
        # @param root [String, Pathname] the app root
        # @param read [Reader] a reading of the app's configuration already made
        # @return [Symbol, nil]
        def library(root:, read: read(root))
          return nil if read.computed || read.libraries.uniq.size > 1

          read.libraries.first || Config::DEFAULT_ICON_LIBRARY
        end

        # The keys the app registers icon sets of its own under.
        #
        # @param root [String, Pathname] the app root
        # @param read [Reader] a reading of the app's configuration already made
        # @return [Array<Symbol>] unique, in the order written
        def registered(root:, read: read(root))
          read.registered.uniq
        end

        # What a check catalog is told of the app's icons
        # ({Check::Catalog#initialize}'s icon options): the active set's
        # names, renames and finder, and every set by key. A set the app
        # registers itself is known by its key and unknown by its names.
        #
        # @param root [String, Pathname, nil] the app root; nil reads no app
        #   and answers for the default set
        # @param sets [Hash{Symbol => Object}] the registered sets; the
        #   bundle's icon gems are required for them when left out
        # @return [Hash] the catalog's icon options
        def catalog(root:, sets: load_bundled)
          read = root && read(root)
          active = root ? library(root: root, read: read) : Config::DEFAULT_ICON_LIBRARY
          own = root ? registered(root: root, read: read) : []
          set = active && sets[active]
          aliases = sets.transform_values { |one| one.respond_to?(:aliases) ? one.aliases : {} }
          libraries = sets.transform_values(&:names)
          ([active] + own).compact.each { |key| libraries[key] = nil unless libraries.key?(key) }
          { icon_names: set&.names, icon_finder: set && Advice.new(set), icon_libraries: libraries,
            icon_aliases: active ? aliases.fetch(active, {}) : {}, icon_library_aliases: aliases }
        end

        # One reading of the app's configuration files.
        #
        # @param root [String, Pathname] the app root
        # @return [Reader]
        def read(root)
          reader = Reader.new
          CONFIG_FILES.flat_map { |pattern| Dir.glob(pattern, base: root.to_s) }.sort.each do |file|
            result = Prism.parse(File.read(File.join(root.to_s, file)))
            result.value.accept(reader) if result.success?
          rescue SystemCallError, ArgumentError
            next
          end
          reader
        end
      end
    end
  end
end
