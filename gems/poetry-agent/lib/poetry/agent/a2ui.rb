# frozen_string_literal: true

require_relative "a2ui/protocol"
require_relative "a2ui/dialect"
require_relative "a2ui/catalog"
require_relative "a2ui/pointer"
require_relative "a2ui/markdown"
require_relative "a2ui/expression"
require_relative "a2ui/regex_subset"
require_relative "a2ui/functions"
require_relative "a2ui/agent_calls"
require_relative "a2ui/evaluator"
require_relative "a2ui/checks"
require_relative "a2ui/envelope"
require_relative "a2ui/strict"
require_relative "a2ui/schema"
require_relative "a2ui/schemas"
require_relative "a2ui/surface"
require_relative "a2ui/session"
require_relative "a2ui/renderer"
require_relative "a2ui/catalogs/basic"
require_relative "a2ui/catalogs/native"
require_relative "a2ui/catalogs/workspace"
require_relative "a2ui/streams"

module Poetry
  module Agent
    # The A2UI surface: Google's declarative generative-UI format, where
    # an agent emits a flat component list against a client-owned catalog
    # and the client renders it with its own components. Two halves ship:
    #
    # - {Catalog} projects Poetry's registry into an A2UI v1.0 catalog
    #   document, so any A2UI agent generates against Poetry's vocabulary
    #   and a renderer validates what arrives against the same document.
    # - The renderer: {Session} folds the envelope (`createSurface`,
    #   `updateComponents`, `updateDataModel`, `deleteSurface`) into
    #   {Surface}s, {Renderer} renders a surface through the host's view
    #   context with a catalog binding ({Catalogs::Basic} for the spec's
    #   basic catalog, {Catalogs::Native} for Poetry's own), {Streams}
    #   delivers changes as versioned Turbo Streams, and a submitted
    #   surface form becomes the spec's `action` message
    #   ({Session#action}). {Functions} holds the basic catalog's function
    #   set - the `formatString` grammar ({Expression}), the formatters,
    #   the validators behind a component's checks ({Checks}) - which
    #   {Evaluator} runs for both catalogs.
    module A2UI
      # The words in the catalogs' sources that may be utility classes. The
      # catalogs write their classes in Ruby, inside the gem, where an app's
      # Tailwind build does not look; `poetry:install` puts these in the
      # app's safelist. Only words with a hyphen or a variant count: the
      # plain ones (`flex`, `grid`) are in every app's safelist from the
      # components, and here they would be the prose of the vocabulary. A
      # word that is no utility generates nothing.
      # @return [Array<String>]
      def self.class_candidates
        Dir[File.join(__dir__, "a2ui/catalogs/*.rb")].flat_map do |file|
          File.read(file).scan(/"([^"\n]*)"/).flat_map { |(text)| text.split }
        end.grep(/\A(?=.*[-:])(?:@?[a-z0-9]+:)*[a-z][a-z0-9.-]*[a-z0-9]\z/).uniq.sort
      end

      # The catalog bindings a {Session} starts with, keyed by catalog id:
      # the spec's basic catalog and Poetry's own, each in v1.0 and v0.9.
      #
      # @return [Hash{String => Object}]
      def self.catalogs
        basic_legacy = Catalogs::Basic.new(dialect: Dialect::V0_9)
        { Catalogs::Basic::ID => Catalogs::Basic.new, Catalog::DEFAULT_ID => Catalogs::Native.new,
          Catalog::V0_9_ID => Catalogs::Native.new(id: Catalog::V0_9_ID, dialect: Dialect::V0_9),
          **Catalogs::Basic::V0_9_IDS.to_h { |id| [id, basic_legacy] } }
      end
    end
  end
end
