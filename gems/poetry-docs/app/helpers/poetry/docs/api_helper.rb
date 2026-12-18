# frozen_string_literal: true

# View-side massaging of the YARD export for the gallery pages' API
# section: the handler-synthesized boilerplate sentences become table
# columns, leaving the hand-written reference prose as the description.
# What the export cannot see, the registry fills in: options and slots a
# shared declaration adds (a chart's fit: and with_brush, an effect's
# spring:) or a parent class declares (a Sheet's open:).
module Poetry
  module Docs
    module ApiHelper
      SECTION_GEMS = { "components" => "poetry-ui", "charts" => "poetry-charts", "motion" => "poetry-motion" }.freeze

      BOILERPLATE = [
        /\AConstructor option `[^`]+`\.\z/,
        /\AStyle axis `[^`]+`\.\z/,
        /\ASlot writer for the `[^`]+` slot( \(repeatable\))?\.\z/,
        /\ASlot: the rendered `[^`]+` content\.\z/,
        /\ASlot collection: the rendered `[^`]+` set\.\z/
      ].freeze

      # Lifecycle noise that may linger in exports generated before the
      # @api private sweep - never consumer API.
      NOISE = %w[initialize before_render call].freeze

      # The registry's option types as the YARD export names them.
      REGISTRY_TYPES = {
        "string" => "String", "symbol" => "Symbol", "boolean" => "Boolean", "integer" => "Integer",
        "numeric" => "Numeric", "float" => "Float", "hash" => "Hash", "list" => "Array", "array" => "Array",
        "proc" => "Proc", "date" => "Date", "time" => "Time"
      }.freeze

      # The one place API prose is marked safe: ApiMarkdown escapes every
      # docstring before formatting (app/lib/api_markdown.rb), so its output
      # is our own markup. Templates call this instead of `.html_safe`.
      def api_inline(text)
        ApiMarkdown.inline(text).html_safe # rubocop:disable Rails/OutputSafety
      end

      # The class's export entry, or an empty one for a class the export
      # holds nothing of (an effect whose every option comes from a shared
      # declaration), so the registry can still fill its tables.
      def api_component_object(section, slug)
        gem = SECTION_GEMS[section]
        return nil unless gem && ApiReference.slugs.include?(gem)

        class_name = DocsCatalog.class_name_for(section, slug)
        return nil unless class_name

        ApiReference.object(gem, class_name) || { "path" => class_name, "methods" => [] }
      end

      # The API page that documents a Stimulus controller, at its anchor:
      # the controllers page whose export holds the identifier (charts,
      # motion, agent, island), poetry-core's for any other.
      def api_controller_path(identifier)
        api_page_path(ApiReference.controller_page(identifier) || "poetry-controllers",
                      anchor: identifier.parameterize)
      end

      # Style axes first (the visual contract), then options, both as
      # constructor-keyword rows. An option the registry has and the export
      # lacks joins in name order, so the table lists every keyword the
      # class takes.
      def api_option_rows(object, registry = nil)
        grouped = object["methods"].group_by { |m| m["group"] }
        added = Array(registry&.dig("options")).reject { |option| api_documented?(object, option["name"]) }
                                                .map { |option| registry_option_row(option) }
        (grouped["Style axes"] || []) + ((grouped["Options"] || []) + added).sort_by { |row| row["name"] }
      end

      # One row per slot WRITER - the composition verbs a caller uses. The
      # registry's writers the export lacks follow, in declaration order.
      def api_slot_rows(object, registry = nil)
        writers = (object["methods"].group_by { |m| m["group"] }["Slots"] || [])
                  .select { |m| m["name"].start_with?("with_") }
        added = Array(registry&.dig("slots")).flat_map do |slot|
          registry_slot_writers(slot).reject { |name| api_documented?(object, name) }
                                     .map { |name| { "name" => name, "group" => "Slots", "docstring" => registry_slot_doc(slot) } }
        end
        writers + added
      end

      def api_public_methods(object)
        (object["methods"].group_by { |m| m["group"] }[nil] || [])
          .reject { |m| NOISE.include?(m["name"]) }
      end

      # The hand-written reference prose: the docstring minus the
      # handler-synthesized sentences.
      def api_description(method)
        method["docstring"].to_s.split(/\n{2,}/).map(&:strip)
                           .reject { |para| BOILERPLATE.any? { |re| para.match?(re) } }
                           .join(" ")
      end

      # "defaults to `x`; one of: `a, b`" from the synthesized @return tag.
      def api_details(method)
        method.dig("return", "text").to_s
      end

      def api_types(method)
        Array(method.dig("return", "types")).join(", ")
      end

      # A param's or a return's types in parentheses, or nothing when its docs
      # name none: a writer with no docs of its own once read "value ()".
      def api_type_list(types)
        return if types.blank?

        tag.span("(#{types.join(", ")})", class: "font-mono text-xs")
      end

      private

      def api_documented?(object, name)
        object["methods"].any? { |m| m["name"] == name }
      end

      # A registry option as an export row, its facts in the export's words.
      def registry_option_row(option)
        details = []
        details << "one of: `#{option["variants"].join(", ")}`" if option["variants"].present?
        details << "defaults to `#{registry_default(option)}`" unless option["default"].nil?
        details << "required" if option["required"]
        { "name" => option["name"], "group" => "Options", "docstring" => option["description"].to_s,
          "return" => { "types" => [ REGISTRY_TYPES.fetch(option["type"].to_s, "Object") ],
                        "text" => details.join("; ") } }
      end

      # A default as Ruby writes it: a token as a Symbol, text as a String.
      def registry_default(option)
        value = option["default"]
        return value.inspect unless value.is_a?(String)

        option["type"] == "string" ? value.inspect : ":#{value}"
      end

      # The writers a registry slot answers to: one per kind for a slot that
      # takes several, else with_<name> (singular for a collection).
      def registry_slot_writers(slot)
        kinds = slot["setter_args"]&.keys.presence || Array(slot["types"]).presence
        return kinds.map { |kind| "with_#{kind}" } if kinds

        [ slot["many"] ? "with_#{slot["name"].to_s.singularize}" : "with_#{slot["name"]}" ]
      end

      # A registry slot's description, or the keywords its writer takes.
      def registry_slot_doc(slot)
        return slot["description"] if slot["description"].present?

        keywords = Array(slot["setter_kwargs"]&.values).flatten.uniq
        keywords.any? ? "Takes #{keywords.map { |keyword| "`#{keyword}:`" }.to_sentence}." : ""
      end
    end
  end
end
