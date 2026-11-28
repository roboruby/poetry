# frozen_string_literal: true

module Poetry
  module Figma
    # Turns a design read back from Figma (see plugin/src/read.ts) into
    # Poetry ERB. A Poetry instance becomes its helper call - variants to
    # keyword arguments, text properties to content, options or slots, swapped
    # icons to the icon slot, slot contents to nested ERB - by lookup in the
    # plan's code hints, never by reading the layers it draws. Frames around
    # instances become flex containers whose Tailwind classes come from the
    # variables bound to them (spacing/4 is gap-4), so the spacing a designer
    # picked from Poetry's scale comes back as Poetry's scale.
    #
    # What it cannot translate it reports, line by line, and leaves an ERB
    # comment in its place: nothing is guessed.
    #
    # @example
    #   erb = Poetry::Figma::Erb.new(plan).render(snapshot["root"])
    #   erb.warnings # => []
    class Erb
      # Indentation per level of nesting.
      INDENT = "  "
      # Figma's alignment to Tailwind's.
      JUSTIFY = { "CENTER" => "justify-center", "MAX" => "justify-end", "SPACE_BETWEEN" => "justify-between" }.freeze
      # Figma's counter-axis alignment to Tailwind's.
      ITEMS = { "CENTER" => "items-center", "MAX" => "items-end", "BASELINE" => "items-baseline" }.freeze
      # Text style weights to Tailwind's font classes (regular is the default).
      WEIGHTS = { "medium" => "font-medium", "semibold" => "font-semibold", "bold" => "font-bold",
                  "light" => "font-light" }.freeze

      # What could not be translated, one line each.
      attr_reader :warnings

      # Tailwind's default line height for each text size, in pixels.
      LEADING = { "text-xs" => 16.0, "text-sm" => 20.0, "text-base" => 24.0, "text-lg" => 28.0, "text-xl" => 28.0,
                  "text-2xl" => 32.0, "text-3xl" => 36.0, "text-4xl" => 40.0 }.freeze

      # @param plan [Hash] the build plan (its components carry the code hints and the default slot layouts)
      def initialize(plan)
        @components = plan.fetch("components").to_h { |component| [component["id"], component] }
        @text_styles = plan.fetch("textStyles", []).to_h { |style| [style["name"], style] }
        @warnings = []
      end

      # @param snap [Hash] the snapshot's root
      # @return [String] ERB
      def render(snap)
        lines = []
        node(snap, 0, lines, root: true)
        "#{lines.join("\n")}\n"
      end

      private

      def node(snap, depth, lines, root: false)
        case snap["kind"]
        when "component" then component(snap, depth, lines)
        when "frame" then frame(snap, depth, lines, root: root)
        when "text" then text(snap, depth, lines)
        when "icon" then lines << "#{pad(depth)}<%= poetry_icon(name: #{symbol(snap["name"])}) %>"
        else unknown(snap, depth, lines)
        end
      end

      # --- Poetry instances -------------------------------------------------

      def component(snap, depth, lines)
        spec = @components[snap["id"]]
        code = spec && spec["code"]
        return unknown(snap.merge("type" => "Poetry #{snap["id"]} without code hints"), depth, lines) unless code

        receiver = code.fetch("block", "component")
        arguments = variant_arguments(code, snap["variant"])
        calls = []
        content = []
        (code["texts"] || {}).each do |property, hint|
          value = snap.dig("texts", property)
          next if value.nil?

          case hint["to"]
          when "content" then content << { text: value }
          when "option" then arguments << "#{hint["name"]}: #{value.inspect}"
          when "slot" then calls << "#{receiver}.with_#{hint["name"]} { #{value.inspect} }"
          end
        end
        (code["swaps"] || {}).each do |property, hint|
          value = snap.dig("swaps", property)
          next unless value

          calls << if hint["form"] == "block"
                     "#{receiver}.with_#{hint["name"]} { poetry_icon(name: #{symbol(value)}) }"
                   else
                     "#{receiver}.with_#{hint["name"]}(#{hint["argument"]}: #{symbol(value)})"
                   end
        end
        blocks = []
        (code["slots"] || {}).each do |slot, hint|
          filled = snap.dig("slots", slot)
          next unless filled && !filled["children"].empty?

          if hint["to"] == "content"
            content << { slot: slot, filled: filled }
          elsif hint["to"] == "items"
            filled["children"].each { |child| calls << item_call(receiver, hint, child) }
          else
            blocks << [hint["name"], slot, filled]
          end
        end
        (snap["texts"] || {}).each_key do |property|
          warn("#{snap["id"]}: text property #{property} has no code hint") unless (code["texts"] || {}).key?(property)
        end

        (code["required"] || {}).each do |name, literal|
          next if arguments.any? { |argument| argument.start_with?("#{name}:") }

          if literal
            arguments << "#{name}: #{literal}"
            warn("#{code["helper"]}: #{name}: #{literal} from the component's preview (the design does not show it)")
          else
            warn("#{code["helper"]}: #{name}: is required and the design does not give it")
          end
        end
        call = "#{code["helper"]}#{"(#{arguments.join(", ")})" unless arguments.empty?}"
        if calls.empty? && blocks.empty? && content.all? { |part| part.key?(:text) } && content.length <= 1
          inline = content.empty? ? "" : " { #{content.first[:text].inspect} }"
          lines << "#{pad(depth)}<%= #{call}#{inline} %>"
          return
        end

        lines << "#{pad(depth)}<%= #{call} do |#{receiver}| %>"
        calls.each { |line| lines << "#{pad(depth + 1)}<% #{line} %>" }
        blocks.each do |name, slot, filled|
          lines << "#{pad(depth + 1)}<% #{receiver}.with_#{name} do %>"
          slot_children(snap["id"], slot, filled, depth + 2, lines)
          lines << "#{pad(depth + 1)}<% end %>"
        end
        content.each do |part|
          if part.key?(:text)
            lines << "#{pad(depth + 1)}#{escape(part[:text])}"
          else
            slot_children(snap["id"], part[:slot], part[:filled], depth + 1, lines)
          end
        end
        lines << "#{pad(depth)}<% end %>"
      end

      # One list item, as its slot call: each keyword read from the part it
      # renders into (sentinel rendering found which), the content block from
      # its part. A required keyword nothing shows (an accordion item's value:)
      # is made from the item's first text, and reported.
      def item_call(receiver, hint, child)
        keywords = hint["keywords"] || {}
        arguments = keywords.except("content").filter_map do |keyword, part|
          value = text_in(child, part, hint["item"])
          "#{keyword}: #{value.inspect}" if value
        end
        Array(hint["required"]).each do |keyword|
          next if arguments.any? { |argument| argument.start_with?("#{keyword}:") }

          seed = texts_of(child).first.to_s
          value = seed.downcase.gsub(/[^a-z0-9]+/, "-").gsub(/\A-|-\z/, "")
          warn("#{hint["method"]}: #{keyword}: made from the item's text (#{value.inspect})")
          arguments.unshift("#{keyword}: #{value.inspect}")
        end
        content = keywords["content"] && text_in(child, keywords["content"], hint["item"])
        call = "#{receiver}.#{hint["method"]}#{"(#{arguments.join(", ")})" unless arguments.empty?}"
        return call unless keywords.key?("content")

        # The item took a block when it was discovered; one the design leaves empty (a closed panel) stays a block.
        warn("#{hint["method"]}: an item with no content in the design gets an empty block") unless content
        "#{call} { #{(content || "").inspect} }"
      end

      # The text of the part named +part+ inside an item (the item itself when the part is the item).
      def text_in(snap, part, item)
        return texts_of(snap).join(" ").then { |text| text.empty? ? nil : text } if part == item

        found = find_named(snap, part)
        found && texts_of(found).join(" ").then { |text| text.empty? ? nil : text }
      end

      def find_named(snap, name)
        return snap if snap["name"] == name

        Array(snap["children"]).each do |child|
          found = find_named(child, name)
          return found if found
        end
        nil
      end

      def texts_of(snap)
        return [snap["characters"]] if snap["kind"] == "text"

        Array(snap["children"]).flat_map { |child| texts_of(child) }
      end

      def variant_arguments(code, variant)
        (code["axes"] || {}).flat_map do |axis, hint|
          value = (variant || {})[axis]
          next [] if value.nil?

          if hint.is_a?(Hash) && hint["to"] == "style"
            value == hint["default"] ? [] : ["#{axis}: #{symbol(value)}"]
          elsif hint.is_a?(Hash)
            (hint.dig("values", value) || {}).map { |name, setting| "#{name}: #{setting.inspect}" }
          else
            []
          end
        end
      end

      # A slot's children. When the designer changed the slot's own layout
      # (its gap, say), the children are wrapped in a container that does
      # what the slot did in Figma; otherwise they go in as they are.
      def slot_children(id, slot, filled, depth, lines)
        default = default_slot_layout(id, slot)
        layout = filled["layout"]
        changed = filled["children"].length > 1 && default &&
                  (layout["gap"].to_f - default.dig("gap", "value").to_f).abs > 0.5
        if changed
          # The slot's own padding is the component's; the wrapper carries only the layout the designer changed.
          inner = layout.merge("padding" => {}, "paddingVars" => {})
          lines << %(#{pad(depth)}<div class="#{layout_classes(inner).join(" ")}">)
          filled["children"].each { |child| node(child, depth + 1, lines) }
          lines << "#{pad(depth)}</div>"
        else
          filled["children"].each { |child| node(child, depth, lines) }
        end
      end

      def default_slot_layout(id, slot)
        tree = @components.dig(id, "variants", 0, "tree")
        found = find_slot(tree, slot)
        found && found["layout"]
      end

      def find_slot(tree, slot)
        return nil unless tree
        return tree if tree["slot"] == slot

        Array(tree["children"]).each do |child|
          found = find_slot(child, slot)
          return found if found
        end
        nil
      end

      # --- frames and text --------------------------------------------------

      def frame(snap, depth, lines, root: false)
        return if snap["name"] == "spacer" && Array(snap["children"]).empty?

        classes = layout_classes(snap["layout"])
        classes << "bg-#{snap["fill"]}" if snap["fill"]
        classes << "w-[#{snap["width"].round}px]" if root && snap.dig("sizing", "h") == "FIXED"
        lines << %(#{pad(depth)}<div class="#{classes.join(" ")}">)
        snap["children"].each { |child| node(child, depth + 1, lines) }
        lines << "#{pad(depth)}</div>"
      end

      def layout_classes(layout)
        classes = case layout["mode"]
                  when "VERTICAL" then %w[flex flex-col]
                  when "HORIZONTAL" then ["flex", ("flex-wrap" if layout["wrap"])].compact
                  else
                    warn("a frame without auto layout keeps its children's order only")
                    []
                  end
        classes << spacing("gap", layout["gapVar"], layout["gap"]) if layout["gap"].to_f.positive?
        classes.concat(padding_classes(layout))
        classes << JUSTIFY[layout["primary"]] if JUSTIFY[layout["primary"]]
        classes << ITEMS[layout["counter"]] if ITEMS[layout["counter"]]
        classes.compact
      end

      def padding_classes(layout)
        pad = layout["padding"] || {}
        vars = layout["paddingVars"] || {}
        sides = %w[t r b l].to_h { |side| [side, [vars[side], pad[side].to_f]] }
        return [] if sides.values.all? { |_, value| value.zero? }
        return [spacing("p", *sides["t"])] if sides.values.uniq.length == 1
        if sides["t"] == sides["b"] && sides["l"] == sides["r"]
          return [spacing("py", *sides["t"]), spacing("px", *sides["l"])].reject { |klass| klass.end_with?("-0") }
        end

        { "t" => "pt", "r" => "pr", "b" => "pb", "l" => "pl" }.filter_map do |side, prefix|
          spacing(prefix, *sides[side]) unless sides[side][1].zero?
        end
      end

      # A spacing class: the step of a bound spacing variable, else the raw
      # pixels as an arbitrary value (reported, since it left Poetry's scale).
      def spacing(prefix, variable, pixels)
        return "#{prefix}-#{variable.delete_prefix("spacing/").tr("_", ".")}" if variable.to_s.start_with?("spacing/")
        return "#{prefix}-0" if pixels.to_f.zero?

        warn("#{prefix} #{pixels}px is not on Poetry's spacing scale")
        "#{prefix}-[#{pixels.to_f.round(2)}px]"
      end

      def text(snap, depth, lines)
        size, weight, named_leading = snap["style"].to_s.split("/", 3)
        classes = []
        classes << size if size.to_s.start_with?("text-")
        classes << WEIGHTS[weight] if WEIGHTS[weight]
        leading = named_leading || leading_class(snap["style"], size)
        classes << leading if leading
        classes << "text-#{snap["fill"]}" if snap["fill"]
        warn("text #{snap["characters"].inspect} has no text style") unless snap["style"]
        lines << %(#{pad(depth)}<p class="#{classes.join(" ")}">#{escape(snap["characters"])}</p>)
      end

      # A text style carries its line height; when it is not Tailwind's
      # default for the size, the class says so.
      def leading_class(style_name, size)
        style = @text_styles[style_name]
        line = style && style["lineHeight"]
        return nil unless line && LEADING[size]
        return nil if (line - LEADING[size]).abs < 0.5
        return "leading-none" if (line - style["size"].to_f).abs < 0.5

        "leading-[#{line.round(2)}px]"
      end

      def unknown(snap, depth, lines)
        warn("#{snap["type"]} #{snap["name"].inspect} is not a Poetry instance or a frame; left out")
        lines << %(#{pad(depth)}<%# Figma: #{snap["type"]} "#{snap["name"]}" not translated %>)
      end

      # --- helpers ----------------------------------------------------------

      def symbol(value)
        value.to_s.to_sym.inspect
      end

      def escape(text)
        text.to_s.gsub("&", "&amp;").gsub("<", "&lt;").gsub(">", "&gt;")
      end

      def pad(depth)
        INDENT * depth
      end

      def warn(line)
        @warnings << line
      end
    end
  end
end
