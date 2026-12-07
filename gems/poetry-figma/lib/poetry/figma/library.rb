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
    # where Figma's slots work today), and so does one Poetry's own blocks
    # fill with more than text, though the preview puts text in it (every
    # block puts a button in a card's footer); an icon a slot draws becomes an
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
      # The states a pointer or keyboard puts an element in, which Chrome is
      # made to show (the capture forces them); a component keeps those that
      # change how it looks.
      PSEUDO_STATES = %w[hover pressed focus].freeze
      # The parts of the ERB hints that merge across variants.
      CODE_KINDS = %w[texts swaps slots].freeze

      # @param registry [Hash{String => Hash}] the registry's components section
      # @param slots [Hash{String => Hash}] path => slot name => {"many", "kind" ("icon" | "block" | "component")}
      # @param skip [Array<String>] registry paths to leave out
      # @param structured [Hash{String => Array<String>}] path => the slots Poetry's blocks fill with elements
      def initialize(registry:, slots: {}, skip: [], structured: {})
        @registry = registry
        @slots = slots
        @skip = skip
        @structured = structured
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
            { "name" => style["name"], "values" => style["variants"].map(&:to_s), "default" => style["default"].to_s,
              "kind" => "style" }
          end
          axes.concat(option_axes(entry))
          { "path" => path, "dir" => dir, "name" => title(dir), "helper" => entry["helper"],
            "description" => entry["description"].to_s, "axes" => axes, "variants" => variants(axes) }
        end
      end

      # Every combination of the axes' values, in axis order. An open
      # overlay is drawn in its resting state only (hovering or disabling an
      # open one adds nothing). A variant whose state and open axes sit at
      # their defaults also answers to the name it had before those axes
      # existed, so an earlier library's nodes are updated, not duplicated.
      #
      # @return [Array<Hash>] key, props and (where there is one) aliases
      def variants(axes)
        return [{ "key" => "default", "props" => {} }] if axes.empty?

        combos = axes.map { |axis| axis["values"].map { |value| [axis["name"], value] } }
        added = axes.reject { |axis| axis["kind"].nil? || axis["kind"] == "style" }
        combos.first.product(*combos.drop(1)).filter_map do |pairs|
          props = pairs.to_h
          next if props["open"] == "true" && props.fetch("state", "default") != "default"

          variant = { "key" => pairs.map { |name, value| "#{name}=#{value}" }.join(", "), "props" => props }
          aliases = legacy_names(pairs, added)
          variant["aliases"] = aliases unless aliases.empty?
          variant
        end
      end

      # The names a variant had before some of its added axes existed: its key with each set of
      # those at their default left out, "default" when none is left. Collapsible had open before
      # it had state, so open=true, state=default was open=true; with only the all-default name
      # answered for, its old open=true stayed beside the new variants and put the set in error.
      def legacy_names(pairs, added)
        resting = added.map { |axis| axis["name"] }.select do |name|
          pairs.to_h[name] == added.find { |axis| axis["name"] == name }["default"]
        end
        (1..resting.length).flat_map { |size| resting.combination(size).to_a }.map do |dropped|
          kept = pairs.to_h.except(*dropped)
          kept.empty? ? "default" : kept.map { |name, value| "#{name}=#{value}" }.join(", ")
        end
      end

      # The options a variant renders with: style values as symbols, the
      # open axis as the open: option, the checked axis as checked:, the
      # disabled state as disabled: true.
      # Hover, pressed and focus are not options (the capture forces them).
      #
      # @param axes [Array<Hash>]
      # @param props [Hash{String => String}]
      # @return [Hash{Symbol => Object}]
      def self.overrides(axes, props)
        axes.each_with_object({}) do |axis, out|
          value = props[axis["name"]]
          next if value.nil?

          case axis["kind"]
          when nil, "style" then out[axis["name"].to_sym] = value.to_sym
          # Said either way: an example may render its overlay open, or its control disabled.
          when "open" then out[:open] = value == "true"
          when "checked" then out[:checked] = value == "true"
          when "state" then out[:disabled] = value == "disabled" if axis.fetch("options", {}).key?("disabled")
          end
        end
      end

      # A state axis with the pointer and keyboard states added (the host
      # knows the component has an element they apply to).
      #
      # @param axes [Array<Hash>] a component's axes
      # @return [Array<Hash>] the axes with the state axis holding every candidate
      def self.with_pseudo_states(axes)
        state = axes.find { |axis| axis["name"] == "state" }
        values = ["default"] + PSEUDO_STATES + (state ? state["values"] - ["default"] : [])
        axis = { "name" => "state", "values" => values, "default" => "default", "kind" => "state",
                 "options" => state ? state["options"] : {} }
        axes.reject { |entry| entry["name"] == "state" } + [axis]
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
        # Slots belong to components with no style axes (their open and state variants share them).
        lone = component["axes"].none? { |axis| axis["kind"].nil? || axis["kind"] == "style" }
        roles = {}
        properties = []
        code = { "helper" => component["helper"], "block" => component["dir"],
                 "axes" => component["axes"].to_h do |axis|
                   if axis["kind"].nil? || axis["kind"] == "style"
                     [axis["name"], { "to" => "style", "default" => axis["default"] }]
                   else
                     # The open and state axes become options (open: true, disabled: true) or nothing.
                     [axis["name"], { "values" => axis.fetch("options", {}) }]
                   end
                 end,
                 "texts" => {}, "swaps" => {}, "slots" => {} }
        parts = index(root)

        slots.each do |name, slot|
          next if slot["many"]

          hold(code, name, slot, root, dashed, alone: slots.one? { |_, each| each["renders"] }) if slot["renders"]

          if ICON_SLOTS.include?(name) || slot["kind"] == "icon"
            # Two icon slots drawn in the same part (Button's leading and trailing) are
            # told apart by the slot a filled-in icon was marked with; otherwise the
            # first claims the part.
            icon = slot_icon(parts[:icons], name, dashed)
            role = icon && (icon[:optional] ? "icon:#{icon[:parent]}:#{name}" : "icon:#{icon[:parent]}")
            next unless icon && !roles.key?(role)

            property = title(name)
            roles[role] = { swap: property }
            properties << { "type" => "INSTANCE_SWAP", "name" => property, "default" => "icon/#{icon[:name]}" }
            code["swaps"][property] = { "name" => name, "argument" => "name",
                                        "form" => slot["kind"] == "icon" ? "argument" : "block" }
            # An icon filled in where the preview had none: a boolean shows it.
            if icon[:optional]
              toggle = "#{property} icon"
              properties << { "type" => "BOOLEAN", "name" => toggle, "default" => false }
              code["swaps"][property]["toggle"] = toggle
            end
            next
          end

          part = parts[:named]["#{dashed}-#{name}"] || parts[:named][name]
          next unless part

          add_part(part, title(name), lone, roles, properties,
                   prefer_slot: Array(@structured[component["path"]]).include?(name)) do |kind|
            code[kind == :text ? "texts" : "slots"][title(name)] = { "to" => "slot", "name" => name }
          end
        end

        # Slots whose components share one layer name (an alert dialog's three buttons) cannot be told apart.
        if code["held"]
          shared = code["held"].values.map { |hint| hint["layer"] }.tally.select { |_, count| count > 1 }.keys
          code["held"].reject! { |_, hint| shared.include?(hint["layer"]) }
          code.delete("held") if code["held"].empty?
        end

        (component["option_parts"] || {}).each do |option, slot|
          property = title(option)
          if slot == "placeholder"
            next if roles.key?("placeholder") || parts[:placeholder].nil?

            roles["placeholder"] = { text: property }
            properties << { "type" => "TEXT", "name" => property, "default" => parts[:placeholder] }
          else
            part = parts[:named][slot] || (slot == root.dig("attrs", "data-slot") && parts[:content])
            next unless part && part[:text] && !roles.key?(part[:slot])

            roles[part[:slot]] = { text: property }
            properties << { "type" => "TEXT", "name" => property, "default" => part[:text] }
          end
          code["texts"][property] = { "to" => "option", "name" => option }
        end

        # A select's shown option (a sort order, a job board) is a text a designer sets.
        if parts[:value] && !roles.key?("value")
          roles["value"] = { text: "Value" }
          properties << { "type" => "TEXT", "name" => "Value", "default" => parts[:value] }
          code["texts"]["Value"] = { "to" => "selected" }
        end

        (component["item_parts"] || {}).each do |name, item|
          next unless lone

          container = parent_of(root, item["item"])
          next unless container

          property = title(name)
          if container.equal?(root)
            roles["items:#{item["item"]}"] = { items: property }
          else
            # An unnamed container cannot be found again; its items stay as they are.
            next if container.dig("attrs", "data-slot").nil? || roles.key?(container.dig("attrs", "data-slot"))

            roles[container.dig("attrs", "data-slot")] = { slot: property }
          end
          properties << { "type" => "SLOT", "name" => property }
          code["slots"][property] = { "to" => "items", "method" => item["method"], "item" => item["item"],
                                      "keywords" => item["keywords"], "required" => item["required"] }
        end

        code["required"] = Array(@registry.dig(component["path"], "options")).select { |option| option["required"] }
                                                                             .to_h do |option|
          [option["name"], component.dig("example_props", option["name"])]
        end

        content = parts[:content]
        if content && @registry.dig(component["path"], "content")
          property = content[:name]
          add_part(content, property, lone, roles, properties,
                   prefer_slot: content[:slot].end_with?("-content")) do |kind|
            code[kind == :text ? "texts" : "slots"][property] = { "to" => "content" }
          end
        end
        marked = root_content(component, root) if lone && content.nil? && !code["slots"].key?("Content")
        if marked
          roles["content:root"] = { content: "Content" }
          properties << { "type" => "SLOT", "name" => "Content" }
          code["slots"]["Content"] = { "to" => "content", "at" => "root", "parts" => marked }
        end
        # A slot whose part the host restyles through an option (Card's content_class:).
        option_names = Array(@registry.dig(component["path"], "options")).map { |option| option["name"].to_s }
        code["slots"].each_value do |hint|
          part = hint["to"] == "content" ? "content" : hint["name"]
          hint["class"] = "#{part}_class" if part && option_names.include?("#{part}_class")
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
            # A hint keeps what any variant adds to it (a swap's toggle, found where the icon was filled in).
            CODE_KINDS.each do |kind|
              merged["code"][kind] = found["code"][kind].merge(merged["code"][kind]) { |_, its, kept| its.merge(kept) }
            end
            # A held slot found in any variant (its trigger drawn in one of them).
            held = found["code"]["held"]
            merged["code"]["held"] = held.merge(merged["code"]["held"] || {}) if held
          else
            merged["code"] = found["code"]
          end
        end
        merged
      end

      private

      # The axes a component's options give it: open (a boolean open: option),
      # checked (a checked: option that is off or on, Checkbox's and Switch's),
      # and state (disabled, when it has a boolean disabled: option).
      def option_axes(entry)
        options = Array(entry["options"]).to_h { |option| [option["name"], option] }
        axes = []
        open = options["open"]
        if open && open["type"] == "boolean"
          default = open["default"] ? "true" : "false"
          other = default == "true" ? "false" : "true"
          axes << { "name" => "open", "values" => %w[false true], "default" => default, "kind" => "open",
                    "options" => { other => { "open" => other == "true" } } }
        end
        checked = options["checked"]
        if checked && [true, false].include?(checked["default"])
          axes << { "name" => "checked", "values" => %w[false true], "default" => checked["default"].to_s,
                    "kind" => "checked",
                    "options" => { "false" => { "checked" => false }, "true" => { "checked" => true } } }
        end
        disabled = options["disabled"]
        if disabled && disabled["type"] == "boolean"
          axes << { "name" => "state", "values" => %w[default disabled], "default" => "default", "kind" => "state",
                    "options" => { "disabled" => { "disabled" => true } } }
        end
        axes
      end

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
        placeholder = nil
        value = nil
        walk = lambda do |el, parent_slot|
          slot = el.dig("attrs", "data-slot")
          named[slot] ||= describe(el) if slot && el != root
          placeholder ||= el.dig("input", "placeholder").to_s.then { |text| text.empty? ? nil : text }
          value ||= el.dig("input", "value").to_s.then { |text| text.empty? ? nil : text } if el["tag"] == "select"
          if el["tag"] == "svg"
            name = el.dig("attrs", "data-icon")
            icons << { name: name, parent: parent_slot, optional: el.dig("attrs", "data-figma-optional") } if name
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
        { named: named, icons: icons, content: content, placeholder: placeholder, value: value }
      end

      # A content block put straight into the root (a table's sections into its
      # <table>), with no part of its own: the elements the capture marked as
      # the block's (data-figma-content) become a Content slot, which the
      # compiler gathers into a frame (a component's top layer cannot be a
      # slot). Returns the parts they are, for a page whose capture has no
      # marks, or nil.
      def root_content(component, root)
        return unless @registry.dig(component["path"], "content")

        marked = Array(root["children"]).select do |kid|
          kid["kind"] == "element" && kid.dig("attrs", "data-figma-content")
        end
        marked.filter_map { |kid| kid.dig("attrs", "data-slot") }.uniq unless marked.empty?
      end

      # A slot rendered as a component of its own: the layer its instance becomes, for the way back.
      def hold(code, name, slot, root, dashed, alone: true)
        layer = held_layer(root, slot["renders"], dashed, name, alone: alone)
        (code["held"] ||= {})[name] = { "component" => slot["renders"], "layer" => layer } if layer
      end

      # The layer name a component's own nested instance of `path` gets (as the
      # compiler names it: for its part when it is one of this component's, else
      # for the component).
      # The part named for the slot comes first (an alert dialog's
      # alert-dialog-action); the first such component in the part is taken
      # only when it is the component's one slot of its kind (a Sheet's trigger).
      def held_layer(root, path, dashed, name = nil, alone: true)
        title = path.split("/").last
        found = []
        stack = Array(root["children"]).dup
        until stack.empty?
          el = stack.shift
          next unless el["kind"] == "element"

          found << el.dig("attrs", "data-slot").to_s if el.dig("attrs", "data-component") == title
          stack.concat(Array(el["children"]))
        end
        named = "#{dashed}-#{name}"
        return named if name && found.include?(named)
        return nil unless alone && found.first

        found.first.start_with?("#{dashed}-") ? found.first : title
      end

      # The icon a slot draws: the one the capture marked with the slot, else the first in its part.
      def slot_icon(icons, name, dashed)
        icons.find { |entry| entry[:optional] == name } ||
          icons.find do |entry|
            !entry[:optional] && [name, "#{dashed}-#{name}", "icon", dashed].include?(entry[:parent])
          end
      end

      # The element whose children include the first element of a part.
      def parent_of(el, part)
        children = Array(el["children"]).select { |child| child["kind"] == "element" }
        return el if children.any? { |child| child.dig("attrs", "data-slot") == part }

        children.each do |child|
          found = parent_of(child, part)
          return found if found
        end
        nil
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
