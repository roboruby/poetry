# frozen_string_literal: true

require_relative "dialect"
require_relative "pointer"

module Poetry
  module Agent
    module A2UI
      # Reads an incoming component's envelope as its surface's protocol
      # version writes it ({Dialect}) and answers the component as the
      # surface keeps it: every envelope member under its version's key.
      #
      # v1.0 writes the envelope under `@` keys, which leaves `catalogId`,
      # `accessibility`, `metadata` and `checks` to a catalog's own
      # properties. While agents move over from v1.0's earlier drafts, a bare
      # one of those keys is still read as the envelope's when the
      # component's schema declares no property of that name: it moves to
      # its `@` key, and a component that gives both spellings of such a
      # member is refused. The schema that decides is the component's in the
      # catalog it resolves to, except for a bare `catalogId`: the catalog it
      # would name is not known before it is read, so the component's schema
      # in the surface's default catalog decides.
      #
      # v0.9 and v0.9.1 keep `accessibility` and `checks` bare. A `catalogId`
      # or a `metadata` there is the catalog's property, and a v1.0 `@` key
      # the component's schema does not declare is refused.
      module Envelope
        # The schema keywords whose branches each may declare properties.
        COMBINERS = %w[allOf anyOf oneOf].freeze

        module_function

        # A component as its surface keeps it, and what is wrong with its envelope.
        # @param component [Hash] an incoming component that names its `component`
        # @param surface [Surface]
        # @return [Array(Hash, String)] the component, then nil or the problem
        def read(component, surface)
          dialect = surface.dialect
          return [component, stray(component, surface)] unless dialect.v1?

          named = component.key?(dialect.envelope_key("catalogId"))
          kept, problem = settle(component, "catalogId", named ? surface.catalog_of(component) : surface.catalog,
                                 dialect)
          catalog = surface.catalog_of(kept)
          (Dialect::ENVELOPE - ["catalogId"]).each do |member|
            kept, found = settle(kept, member, catalog, dialect)
            problem ||= found
          end
          [kept, problem]
        end

        # Whether a catalog's schema for a component declares a property of
        # an envelope member's bare name as the component's own. A
        # declaration that only restates the envelope is not one.
        # @param catalog [Object, nil] a catalog binding (one without a `document` declares nothing)
        # @param type [String] the component's name
        # @param member [String] `"catalogId"`, `"accessibility"`, `"metadata"` or `"checks"`
        # @return [Boolean]
        def own?(catalog, type, member)
          declarations(catalog, type, member).any? { |properties| !restated?(member, properties) }
        end

        # One envelope member of a v1.0 component: a bare key its schema
        # does not declare as its own moves to the member's `@` key, and is
        # a problem beside it.
        # @api private
        def settle(component, member, catalog, dialect)
          return [component, nil] if !component.key?(member) || own?(catalog, component["component"], member)

          key = dialect.envelope_key(member)
          if component.key?(key)
            return [component, "'#{member}' and '#{key}' are both given: v1.0 writes '#{key}', and " \
                               "#{component["component"]} declares no '#{member}' property of its own"]
          end
          [component.to_h { |name, value| [name == member ? key : name, value] }, nil]
        end

        # Why a v0.9 component may not carry what it carries: a v1.0
        # envelope key its schema does not declare. Nil when it carries none.
        # @api private
        def stray(component, surface)
          catalog = surface.catalog_of(component)
          member, key = Dialect::ENVELOPE_V1_0.find do |_, name|
            component.key?(name) && declarations(catalog, component["component"], name).empty?
          end
          return unless key

          bare = surface.dialect.envelope_key(member)
          "'#{key}' is a v1.0 component key; #{surface.dialect.version} " \
            "#{bare ? "writes '#{bare}'" : "components have no #{member}"}"
        end

        # The `properties` blocks of a component's schema that declare a name.
        # @api private
        def declarations(catalog, type, name)
          document = catalog.respond_to?(:document) ? catalog.document : nil
          components = document.is_a?(Hash) ? document["components"] : nil
          entry = components.is_a?(Hash) ? components[type] : nil
          blocks(entry, document, []).select { |properties| properties.key?(name) }
        end

        # Every `properties` block a schema declares: its own, those of its
        # combiners' branches, and those of the definitions it references
        # inside its catalog. A reference into the common types is the
        # envelope's, and is not followed.
        # @api private
        def blocks(schema, document, seen)
          return [] unless schema.is_a?(Hash)

          found = schema["properties"].is_a?(Hash) ? [schema["properties"]] : []
          reference = schema["$ref"]
          if reference.is_a?(String) && reference.start_with?("#/") && !seen.include?(reference)
            found.concat(blocks(Pointer.get(document, reference.delete_prefix("#")), document, seen + [reference]))
          end
          COMBINERS.each do |keyword|
            Array(schema[keyword]).each { |branch| found.concat(blocks(branch, document, seen)) }
          end
          found
        end

        # Whether a block's declaration of an envelope member's bare name
        # only restates the envelope: `accessibility` as the common types'
        # attributes, `checks` as a list of the common types' rules, and, in
        # a block that declares `id` too (the common envelope written out in
        # place), a string `catalogId` or a `metadata` object that holds
        # only `extensions`.
        # @api private
        def restated?(member, properties)
          schema = properties[member]
          return false unless schema.is_a?(Hash)

          case member
          when "accessibility" then refers?(schema, "AccessibilityAttributes")
          when "checks" then refers?(schema["items"], "CheckRule")
          when "catalogId" then properties.key?("id") && schema["type"] == "string"
          else
            properties.key?("id") && schema["type"] == "object" && schema["properties"].is_a?(Hash) &&
              schema["properties"].keys == ["extensions"]
          end
        end

        # Whether a schema is a reference to one of the common types.
        # @api private
        def refers?(schema, name)
          schema.is_a?(Hash) && schema["$ref"].to_s.end_with?("/#{name}")
        end

        private_class_method :settle, :stray, :declarations, :blocks, :restated?, :refers?
      end
    end
  end
end
