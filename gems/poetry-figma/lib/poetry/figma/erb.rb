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
      # How a paragraph's lines are set, by how the row of its items is aligned (left is the default).
      TEXT_ALIGN = { "CENTER" => "text-center", "MAX" => "text-right" }.freeze
      # The layers a paragraph holds: its texts, and instances and icons inline among them.
      INLINE_KINDS = %w[text component icon].freeze
      # The layers that come back as one paragraph: a row of a block's line items, its lines gathered, and a line
      # left on its own.
      PARAGRAPHS = %w[::inline ::lines ::line].freeze
      # Text style weights to Tailwind's font classes (regular is the default).
      WEIGHTS = { "medium" => "font-medium", "semibold" => "font-semibold", "bold" => "font-bold",
                  "light" => "font-light" }.freeze

      # What could not be translated, one line each.
      attr_reader :warnings

      # Tailwind's max-width steps, by pixels.
      MAX_WIDTHS = { 320 => "xs", 384 => "sm", 448 => "md", 512 => "lg", 576 => "xl", 672 => "2xl", 768 => "3xl",
                     896 => "4xl", 1024 => "5xl", 1152 => "6xl", 1280 => "7xl" }.freeze
      # Tailwind's shadows, by the first shadow's offset and blur.
      SHADOWS = { [1, 0] => "shadow-2xs", [1, 2] => "shadow-xs", [1, 3] => "shadow-sm", [4, 6] => "shadow-md",
                  [10, 15] => "shadow-lg", [20, 25] => "shadow-xl" }.freeze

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

      def node(snap, depth, lines, root: false, extra: [])
        # A hidden layer is not on the page (an item's closed panel is read as the item's content instead).
        return if snap["hidden"]
        # A list item's bullet or number is the list's CSS, drawn by the browser.
        return if snap["kind"] == "text" && snap["name"] == "::marker"
        # A text's underline drawn as a layer of its own is its CSS's too.
        return if snap["name"] == "::underline"

        case snap["kind"]
        when "component" then component(snap, depth, lines, extra)
        when "frame" then frame(snap, depth, lines, root: root, extra: extra)
        when "text" then text(snap, depth, lines, extra)
        when "icon"
          classes = extra.dup
          classes << spacing("size", nil, snap["size"]) if snap["size"]
          classes << color_class("text", snap["color"]) if snap["color"]
          klass = classes.empty? ? "" : ", class: #{classes.join(" ").inspect}"
          lines << "#{pad(depth)}<%= poetry_icon(name: #{symbol(snap["name"])}#{klass}) %>"
        else unknown(snap, depth, lines)
        end
      end

      # --- Poetry instances -------------------------------------------------

      def component(snap, depth, lines, extra = [])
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
          # A select's chosen option: the one option the design shows.
          when "selected" then arguments << "options: [#{value.inspect}]"
          when "slot"
            # A slot rendered as a component of its own (a menu's trigger Button) comes back as that one.
            held = snap.dig("nested", "#{code.fetch("block", "component").tr("_", "-")}-#{hint["name"]}")
            calls << ((held && held_call(receiver, hint["name"], held)) ||
                      "#{receiver}.with_#{hint["name"]} { #{value.inspect} }")
          end
        end
        # A slot rendered as a component of its own the texts did not already write (a Sheet's trigger).
        (code["held"] || {}).each do |slot, hint|
          held = snap.dig("nested", hint["layer"])
          call = held && held_call(receiver, slot, held)
          calls << call if call && calls.none? { |each| each.start_with?("#{receiver}.with_#{slot}") }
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
        opened = []
        (code["slots"] || {}).each do |slot, hint|
          filled = snap.dig("slots", slot)
          next unless filled && !filled["children"].empty?

          # A slot the design grows (a pricing card's body), through the option that classes its part.
          arguments << "#{hint["class"]}: \"grow\"" if filled["grow"] && hint["class"]
          if hint["to"] == "content"
            content << { slot: slot, filled: filled }
          elsif hint["to"] == "items"
            filled["children"].reject { |child| child["hidden"] }.each do |child|
              call, value, open = item_call(receiver, hint, child)
              calls << call
              opened << value if open && value
            end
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
        # The items the design shows open (an accordion's), as the component server-renders them.
        arguments << "open: %w[#{opened.join(" ")}]" unless opened.empty?
        # Where the page restyled the instance (its own classes on the component), and how it sits in its parent.
        classes = extra + surface_classes(snap["look"] || {}, instance: true)
        classes << "text-#{snap["textColor"]}" if snap["textColor"]
        arguments << "class: #{classes.join(" ").inspect}" unless classes.empty?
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
        value = arguments.find { |argument| argument.start_with?("value: ") }&.delete_prefix("value: ")&.undump
        # An item whose panel shows is open; a closed one's panel is a hidden layer, still its content.
        panel = keywords["content"] && find_named(child, keywords["content"])
        open = panel && !panel["hidden"] && !content.to_s.empty?
        return [call, value, open] unless keywords.key?("content")

        warn("#{hint["method"]}: an item with no content in the design gets an empty block") unless content
        ["#{call} { #{(content || "").inspect} }", value, open]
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

      # A slot that renders a component of its own (with_trigger renders a
      # Button): its options, and its content. An icon form with its text off
      # holds its icon, its label its accessible name (label:).
      def held_call(receiver, slot, held)
        code = @components.dig(held["id"], "code")
        return nil unless code

        arguments = variant_arguments(code, held["variant"])
        label = (code["texts"] || {}).find { |_, hint| hint["to"] == "content" }&.first
        text = label ? held.dig("texts", label).to_s : ""
        icon = (held["swaps"] || {}).values.first
        icon_form = held.dig("variant", "size").to_s.start_with?("icon") && !held.dig("booleans", "Text")
        if icon_form
          arguments << "label: #{text.inspect}" unless text.empty?
          body = icon ? "poetry_icon(name: #{symbol(icon)})" : text.inspect
        else
          body = text.inspect
        end
        options = arguments.empty? ? "" : "(#{arguments.join(", ")})"
        "#{receiver}.with_#{slot}#{options} { #{body} }"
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
          filled["children"].each { |child| node(child, depth + 1, lines, extra: placement(child, layout, false)) }
          lines << "#{pad(depth)}</div>"
        else
          # Each child sits in the slot as it did in Figma (a wrapper that fills the footer).
          filled["children"].each { |child| node(child, depth, lines, extra: placement(child, layout, false)) }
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

      def frame(snap, depth, lines, root: false, extra: [])
        # A block's line items (a label and its tags, an icon in a sentence), which the compiler gathered into a
        # row of their own, or set line by line where its text broke beside a box, come back as the one paragraph
        # they were: in the block's place when the block is that paragraph alone, else inside its box.
        snap = gathered(snap)
        row = PARAGRAPHS.include?(snap["name"]) ? snap : lone_row(snap, root)
        return paragraph(row, depth, lines, extra) if row && joinable?(row)

        if PARAGRAPHS.include?(snap["name"])
          warn("#{snap["name"]} holds a layer that is not a text, an instance or an icon: written as frames, " \
               "not one paragraph")
        end
        layout = snap["layout"]
        children = snap["children"]
        children = children.reject { |child| child["hidden"] }
        flow = children.reject { |child| spacer?(child) }
        # A column holding a child that hugs, where stretching would show (an
        # instance, a frame with a surface), holds them at its start; those that
        # fill stretch themselves.
        hugging = layout["mode"] == "VERTICAL" && layout["counter"] == "MIN" &&
                  flow.any? { |child| child.dig("sizing", "h") == "HUG" && shows_width?(child) }
        classes = layout_classes(layout)
        classes << "items-start" if hugging
        classes.concat(snap["surface"] ? surface_classes(snap["surface"]) : Array((if snap["fill"]
                                                                                     "bg-#{snap["fill"]}"
                                                                                   end)))
        classes << "w-[#{snap["width"].round}px]" if root && snap.dig("sizing", "h") == "FIXED" && !snap["surface"]
        classes.concat(extra)
        lines << %(#{pad(depth)}<div class="#{classes.uniq.join(" ")}">)
        margin = nil
        children.each do |child|
          if spacer?(child)
            size = layout["mode"] == "HORIZONTAL" ? child["width"] : child["height"]
            margin = size.to_f + layout["gap"].to_f
            next
          end
          inner = placement(child, layout, hugging)
          inner << spacing(layout["mode"] == "HORIZONTAL" ? "ml" : "mt", nil, margin) if margin
          margin = nil
          node(child, depth + 1, lines, extra: inner)
        end
        lines << "#{pad(depth)}</div>"
      end

      # The row of a block's line items, when the block draws nothing around it: no fill, surface or padding,
      # nothing else shown, and not the design's root, which keeps its width. The reader sends every frame's
      # surface and padding, empty where they draw none; a snapshot written by hand may leave them out.
      def lone_row(snap, root)
        return nil if root || snap["fill"] || !surface_classes(snap["surface"] || {}).empty?
        return nil unless (snap.dig("layout", "padding") || {}).values.all? { |value| value.to_f.zero? }

        row, *others = shown(snap)
        row if others.empty? && row && row["kind"] == "frame" && PARAGRAPHS.include?(row["name"])
      end

      # Whether every item a row or its lines show can sit in a paragraph: a text, an instance, an icon, or a
      # spacer.
      def joinable?(row)
        items_of(row).all? { |child| INLINE_KINDS.include?(child["kind"]) || spacer?(child) }
      end

      # The items a paragraph's layer shows, a line's in its place.
      def items_of(row)
        shown(row).flat_map { |child| line?(child) ? shown(child) : [child] }
      end

      def shown(snap)
        Array(snap["children"]).reject { |child| child["hidden"] }
      end

      def line?(snap)
        snap["kind"] == "frame" && snap["name"] == "::line"
      end

      # A block whose lines the compiler set one by one (each line holding a box a "::line" row, each stretch of
      # lines with none a text), its lines and the texts between them gathered into one layer, "::lines", in
      # the place of the first, set as its rows are. A line holding what no paragraph can is left a frame.
      def gathered(snap)
        return snap if PARAGRAPHS.include?(snap["name"])

        shown = shown(snap)
        rows = shown.select { |child| line?(child) }
        return snap if rows.empty? || !rows.all? { |child| joinable?(child) }

        run = shown.each_index.select { |index| line?(shown[index]) || shown[index]["kind"] == "text" }
        return snap unless run.each_cons(2).all? { |one, other| other == one + 1 }

        layout = rows.first["layout"].merge("mode" => "VERTICAL", "counter" => "MIN", "gap" => 0,
                                            "padding" => { "t" => 0, "r" => 0, "b" => 0, "l" => 0 })
        lined = { "kind" => "frame", "name" => "::lines", "layout" => layout, "surface" => {},
                  "sizing" => { "h" => "FILL", "v" => "HUG" }, "children" => shown.values_at(*run) }
        snap.merge("children" => shown[0...run.first] + [lined] + shown[(run.last + 1)..])
      end

      # One paragraph of a row's items, a line's in its place: its first text's classes, each text's characters
      # as they are (the spaces Chrome drew are its own), each instance or icon as its helper call. A space
      # stands where the row's gap (the one space the compiler measured between the items: more than half a
      # pixel, as it measures one) or a spacer does; one before the first item goes with the paragraph's ends.
      def paragraph(row, depth, lines, extra)
        items = items_of(row)
        first = items.find { |child| child["kind"] == "text" }
        classes = first ? text_classes(first) : []
        aligned = TEXT_ALIGN[row.dig("layout", "primary")]
        classes << aligned if aligned
        classes += extra
        spaced = row.dig("layout", "gap").to_f > 0.5
        words = items.each_with_index.with_object(+"") do |(child, index), out|
          next if spacer?(child)

          piece = child["kind"] == "text" ? escape(child["characters"]) : inline_call(child)
          apart = spaced || spacer?(items[index - 1])
          out << " " if apart && !out.end_with?(" ") && !piece.start_with?(" ")
          out << piece
        end
        attribute = classes.empty? ? "" : %( class="#{classes.join(" ")}")
        lines << %(#{pad(depth)}<p#{attribute}>#{words.strip}</p>)
      end

      # An instance's or an icon's call, on one line.
      def inline_call(snap)
        written = []
        node(snap, 0, written)
        written.map(&:strip).join(" ")
      end

      def shows_width?(snap)
        case snap["kind"]
        when "component" then true
        when "frame" then surface_classes(snap["surface"] || {}).any? do |klass|
          klass.start_with?("bg-", "border", "shadow")
        end
        else false
        end
      end

      def spacer?(snap)
        snap["kind"] == "frame" && snap["name"] == "spacer" && Array(snap["children"]).empty?
      end

      # How a child sits in its parent: filling the row (flex-1), stretching
      # in a column that holds the rest at its start, a fixed column centered
      # or held to its width as a max-width.
      def placement(child, layout, hugging)
        sizing = child["sizing"] || {}
        case layout["mode"]
        when "HORIZONTAL"
          sizing["h"] == "FILL" ? ["flex-1"] : []
        when "VERTICAL"
          if sizing["h"] == "FILL" && hugging then ["self-stretch"]
          elsif sizing["h"] == "FIXED" && child["kind"] == "frame" then max_width(child["width"],
                                                                                  layout["counter"] == "CENTER")
          else []
          end
        else []
        end
      end

      def max_width(pixels, centered)
        step = MAX_WIDTHS[pixels.to_f.round]
        [("mx-auto" if centered), "w-full", step ? "max-w-#{step}" : "max-w-[#{pixels.to_f.round}px]"].compact
      end

      # A frame's surface, or an instance's restyled one, as Tailwind classes:
      # fill, border, corner radius, shadow.
      def surface_classes(surface, instance: false)
        classes = []
        classes << color_class("bg", surface["fill"]) if surface["fill"]
        if surface["stroke"]
          classes.concat(border_classes(surface["weights"] || [1, 1, 1, 1])) unless instance
          color = color_class("border", surface["stroke"])
          classes << color unless color == "border-border"
        end
        classes << radius_class(surface) if surface["radius"] && !instance
        classes << shadow_class(surface["shadows"]) if surface.key?("shadows")
        classes.compact
      end

      def color_class(prefix, paint)
        base = paint["var"] ? "#{prefix}-#{paint["var"]}" : "#{prefix}-[#{paint["hex"]}]"
        opacity = paint["opacity"].to_f
        opacity.positive? && opacity < 0.995 ? "#{base}/#{(opacity * 100).round}" : base
      end

      def border_classes(weights)
        return ["border"] if weights.all? { |weight| (weight.to_f - 1.0).abs < 0.01 }

        %w[t r b l].zip(weights).filter_map { |side, weight| "border-#{side}" if weight.to_f.positive? }
      end

      def radius_class(surface)
        name = surface["radiusVar"].to_s
        return "rounded-#{name.delete_prefix("radius-")}" if name.start_with?("radius-")
        return "rounded-full" if surface["radius"].to_f >= 999

        "rounded-[#{surface["radius"].to_f.round(2)}px]"
      end

      def shadow_class(shadows)
        return "shadow-none" if Array(shadows).empty?

        first = shadows.first
        SHADOWS[[first["y"].to_f.round, first["blur"].to_f.round]] || "shadow-sm"
      end

      def layout_classes(layout)
        classes = case layout["mode"]
                  when "VERTICAL" then %w[flex flex-col]
                  when "HORIZONTAL" then ["flex", ("flex-wrap" if layout["wrap"])].compact
                  when "GRID" then grid_classes(layout["grid"] || {})
                  else
                    warn("a frame without auto layout keeps its children's order only")
                    []
                  end
        # Spread apart (justify-between), Figma ignores the spacing it holds: only one
        # bound to a spacing variable was the page's own gap.
        spread = layout["primary"] == "SPACE_BETWEEN" && !layout["gapVar"]
        if layout["gap"].to_f.positive? && layout["mode"] != "GRID" && !spread
          classes << spacing("gap", layout["gapVar"],
                             layout["gap"])
        end
        classes.concat(padding_classes(layout))
        classes << JUSTIFY[layout["primary"]] if JUSTIFY[layout["primary"]]
        classes << ITEMS[layout["counter"]] if ITEMS[layout["counter"]]
        classes.compact
      end

      def grid_classes(grid)
        classes = ["grid", "grid-cols-#{grid["columns"] || 1}"]
        column = grid["columnGap"].to_f
        row = grid["rowGap"].to_f
        if (column - row).abs < 0.5
          classes << spacing("gap", nil, column) if column.positive?
        else
          classes << spacing("gap-x", nil, column) if column.positive?
          classes << spacing("gap-y", nil, row) if row.positive?
        end
        classes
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

        # Pixels on the scale (quarter-rem steps, halves allowed) are its step.
        steps = pixels.to_f / 4
        snapped = (steps * 2).round / 2.0
        return "#{prefix}-#{format("%g", snapped)}" if (steps - snapped).abs < 0.01

        warn("#{prefix} #{pixels}px is not on Poetry's spacing scale")
        "#{prefix}-[#{pixels.to_f.round(2)}px]"
      end

      def text(snap, depth, lines, extra = [])
        classes = text_classes(snap) + extra
        lines << %(#{pad(depth)}<p class="#{classes.join(" ")}">#{escape(snap["characters"])}</p>)
      end

      def text_classes(snap)
        # A style's name is its classes: size, weight, then leading, tracking, font-mono, italic and uppercase when
        # it has them.
        size, weight, *named = snap["style"].to_s.split("/")
        classes = []
        classes << size if size.to_s.start_with?("text-")
        classes << WEIGHTS[weight] if WEIGHTS[weight]
        leading = named.find { |part| part.start_with?("leading-") } || leading_class(snap["style"], size)
        classes << leading if leading
        classes.concat(named.select do |part|
          part.start_with?("tracking-") || %w[font-mono italic uppercase].include?(part)
        end)
        classes << "text-[#{snap["hex"]}]" if snap["hex"] && !snap["fill"]
        if snap["fill"]
          opacity = snap["opacity"].to_f
          base = "text-#{snap["fill"]}"
          classes << (opacity.positive? && opacity < 0.995 ? "#{base}/#{(opacity * 100).round}" : base)
        end
        warn("text #{snap["characters"].inspect} has no text style") unless snap["style"]
        classes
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
