# frozen_string_literal: true

module Poetry
  module Figma
    # The whole library, from a host's registry: which components to build,
    # the variants of each (every combination of its style axes), and - read
    # off the first variant Chrome rendered - which of its parts become Figma
    # properties and how an instance of it is written back as ERB.
    #
    # Nothing here is written per component. Text that a slot or the content
    # block puts in a named part becomes a TEXT property; a single slot that
    # holds elements becomes a SLOT property (on a component with no axes,
    # where Figma's slots work today); an icon a slot draws becomes an
    # INSTANCE_SWAP property. The ERB hints follow from the same facts and
    # from each slot's signature (an icon slot that takes name: is written
    # with_icon(name: :x), a block slot with_leading { poetry_icon(name: :x) }).
    #
    # @example
    #   library = Poetry::Figma::Library.new(registry: entries, slots: slot_info)
    #   library.components.first # => {"path" => "poetry/ui/accordion", "axes" => [], ...}
    class Library
      # Slot names that hold an icon.
      ICON_SLOTS = %w[icon leading trailing].freeze
      # The parts of the ERB hints that merge across variants.
      CODE_KINDS = %w[texts swaps slots].freeze

      # @param registry [Hash{String => Hash}] the registry's components section
      # @param slots [Hash{String => Hash}] path => slot name => {"many", "kind" ("icon" | "block" | "component")}
      # @param skip [Array<String>] registry paths to leave out
      def initialize(registry:, slots: {}, skip: [])
        @registry = registry
        @slots = slots
        @skip = skip
      end

      # The file name a variant's picture has on both sides: Chrome's render
      # and the plugin's export (plugin/src/names.ts writes the same).
      #
      # @param dir [String] the component's directory name, e.g. "button"
      # @param key [String] Figma's variant name, e.g. "variant=outline, size=sm"
      # @return [String]
      def self.png_name(dir, key)
        "#{dir}--#{key.gsub(", ", "--").tr("=", "-")}.png"
      end

      # The components to build, leaves first is the caller's job (it knows
      # which nest in which once Chrome has rendered them).
      #
      # @return [Array<Hash>] path, dir, name, helper, axes, variants
      def components
        @registry.filter_map do |path, entry|
          next if @skip.include?(path) || path.count("/") != 2

          dir = path.split("/").last
          axes = Array(entry["styles"]).map do |style|
            { "name" => style["name"], "values" => style["variants"].map(&:to_s), "default" => style["default"].to_s }
          end
          { "path" => path, "dir" => dir, "name" => title(dir), "helper" => entry["helper"],
            "description" => entry["description"].to_s, "axes" => axes, "variants" => variants(axes) }
        end
      end

      # Every combination of the axes' values, in axis order.
      #
      # @return [Array<Hash>] key and props
      def variants(axes)
        return [{ "key" => "default", "props" => {} }] if axes.empty?

        combos = axes.map { |axis| axis["values"].map { |value| [axis["name"], value] } }
        combos.first.product(*combos.drop(1)).map do |pairs|
          props = pairs.to_h
          { "key" => pairs.map { |name, value| "#{name}=#{value}" }.join(", "), "props" => props }
        end
      end

      # The parts of a rendered component that become Figma properties, as
      # the {Compiler}'s roles, and the plan's property list and ERB hints.
      #
      # @param component [Hash] from {#components}
      # @param root [Hash] the walker's facts for one rendered variant
      # @return [Hash] "roles", "properties", "code"
      def derive(component, root)
        dashed = component["dir"].tr("_", "-")
        slots = @slots.fetch(component["path"], {})
        lone = component["axes"].empty?
        roles = {}
        properties = []
        code = { "helper" => component["helper"], "block" => component["dir"],
                 "axes" => component["axes"].to_h do |axis|
                   [axis["name"], { "to" => "style", "default" => axis["default"] }]
                 end,
                 "texts" => {}, "swaps" => {}, "slots" => {} }
        parts = index(root)

        slots.each do |name, slot|
          next if slot["many"]

          if ICON_SLOTS.include?(name) || slot["kind"] == "icon"
            icon = parts[:icons].find { |entry| [name, "#{dashed}-#{name}", "icon", dashed].include?(entry[:parent]) }
            # Two icon slots drawn in the same part (Button's leading and trailing)
            # cannot be told apart; the first claims it.
            next unless icon && !roles.key?("icon:#{icon[:parent]}")

            property = title(name)
            roles["icon:#{icon[:parent]}"] = { swap: property }
            properties << { "type" => "INSTANCE_SWAP", "name" => property, "default" => "icon/#{icon[:name]}" }
            code["swaps"][property] = { "name" => name, "argument" => "name",
                                        "form" => slot["kind"] == "icon" ? "argument" : "block" }
            next
          end

          part = parts[:named]["#{dashed}-#{name}"] || parts[:named][name]
          next unless part

          add_part(part, title(name), lone, roles, properties) do |kind|
            code[kind == :text ? "texts" : "slots"][title(name)] = { "to" => "slot", "name" => name }
          end
        end

        content = parts[:content]
        if content && @registry.dig(component["path"], "content")
          property = content[:name]
          add_part(content, property, lone, roles, properties,
                   prefer_slot: content[:slot].end_with?("-content")) do |kind|
            code[kind == :text ? "texts" : "slots"][property] = { "to" => "content" }
          end
        end
        { "roles" => roles, "properties" => properties, "code" => code }
      end

      # {#derive} over every rendered variant, merged: a part one variant
      # draws (Button's icon, only in its icon sizes) still becomes a property.
      #
      # @param component [Hash]
      # @param roots [Array<Hash>] the walker's facts for each variant
      # @return [Hash] "roles", "properties", "code"
      def derive_all(component, roots)
        merged = { "roles" => {}, "properties" => [], "code" => nil }
        roots.each do |root|
          found = derive(component, root)
          merged["roles"] = found["roles"].merge(merged["roles"])
          found["properties"].each do |property|
            merged["properties"] << property unless merged["properties"].any? { |p| p["name"] == property["name"] }
          end
          if merged["code"]
            CODE_KINDS.each { |kind| merged["code"][kind] = found["code"][kind].merge(merged["code"][kind]) }
          else
            merged["code"] = found["code"]
          end
        end
        merged
      end

      private

      # A part becomes a TEXT property when it holds only text, a SLOT
      # property when it holds elements and the component has no axes.
      def add_part(part, property, lone, roles, properties, prefer_slot: false)
        if part[:text] && !(prefer_slot && lone)
          roles[part[:slot]] = { text: property }
          properties << { "type" => "TEXT", "name" => property, "default" => part[:text] }
          yield :text
        elsif lone
          roles[part[:slot]] = { slot: property }
          properties << { "type" => "SLOT", "name" => property }
          yield :slot
        end
      end

      # The rendered component's named parts, the icons it draws (with the
      # part that holds each), and where its content block went.
      def index(root)
        named = {}
        icons = []
        nil
        walk = lambda do |el, parent_slot|
          slot = el.dig("attrs", "data-slot")
          named[slot] ||= describe(el) if slot && el != root
          if el["tag"] == "svg"
            name = el.dig("attrs", "data-icon")
            icons << { name: name, parent: parent_slot } if name
            next
          end
          Array(el["children"]).each { |child| walk.call(child, slot || parent_slot) if child["kind"] == "element" }
        end
        walk.call(root, root.dig("attrs", "data-slot"))

        dashed = root.dig("attrs", "data-slot").to_s
        content = %W[#{dashed}-content #{dashed}-description label].filter_map { |name| named[name] }.first
        if content.nil?
          text = own_text(root)
          content = { slot: "text", text: text, name: "Label" } if text
        end
        content[:name] ||= title(content[:slot].delete_prefix("#{dashed}-")) if content
        { named: named, icons: icons, content: content }
      end

      # A part's slot name and, when it holds only text, that text.
      def describe(el)
        { slot: el.dig("attrs", "data-slot"), text: only_text(el) }
      end

      def only_text(el)
        kids = Array(el["children"])
        return nil if kids.empty?

        texts = kids.flat_map do |kid|
          next [kid["text"]] if kid["kind"] == "text"
          next only_text(kid) ? [only_text(kid)] : [nil] if kid.dig("style", "display") == "contents"

          [nil]
        end
        texts.all? ? texts.join(" ") : nil
      end

      def own_text(root)
        texts = Array(root["children"]).filter_map { |kid| kid["text"] if kid["kind"] == "text" }
        texts.empty? ? nil : texts.join(" ")
      end

      def title(name)
        name.to_s.split(/[_-]/).map(&:capitalize).join(" ")
      end
    end
  end
end
