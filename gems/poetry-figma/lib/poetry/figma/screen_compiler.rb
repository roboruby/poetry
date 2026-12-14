# frozen_string_literal: true

module Poetry
  module Figma
    # A page of the app compiled into a Figma screen: the page's own markup
    # becomes auto-layout frames, as the library compiler draws a
    # component's parts, and every Poetry component in it becomes an
    # instance of the library's component, never a copy of its layers.
    #
    # An instance carries the page's content through the component's own
    # properties, found from the library plan's code hints and its variant
    # trees: a text part sets its TEXT property, a slot part's content is
    # compiled into the instance's slot, and a part the page leaves out is
    # hidden in the instance. A component whose content its properties
    # cannot carry (a text property holding a button, say) stays as layers,
    # and the reason is kept in {#misses}.
    #
    # @example
    #   compiler = Poetry::Figma::ScreenCompiler.new(library: plan["components"], colors: colors, ...)
    #   tree = compiler.screen(root)
    #   compiler.placed # => ["Card", "Button", ...]
    class ScreenCompiler < Compiler
      # Elements that make a text part a structure no text property can carry.
      STRUCTURE = %w[div p ul ol li table img button a input select textarea form section header footer nav svg].freeze

      # @return [Array<String>] the components placed as instances, by name
      attr_reader :placed
      # @return [Array<String>] the components kept as layers, each with why
      attr_reader :misses

      # Takes the library plan's components, and the rest as {Compiler#initialize} does.
      #
      # @param library [Array<Hash>] the library plan's components
      def initialize(library:, **)
        @library = library.to_h { |component| [component["id"], component] }
        style_axes = @library.transform_values do |component|
          component["axes"].map { |axis| axis["name"] } - %w[state open checked]
        end
        super(components: style_axes, **)
        # Each component's variants, so one whose content differs from its main's shows its own (see {Overrides}).
        @library.each { |path, component| main(path, component["axes"], component["variants"]) }
        @placed = []
        @misses = []
      end

      # The page's tree, from the root the walker read.
      #
      # @param root [Hash] the walker's facts for the page's root element
      # @return [Hash] a FRAME spec
      def screen(root)
        variant(root, roles: {}, self_path: nil)
      end

      private

      def built_element(el, ctx)
        title = el.dig("attrs", "data-component")
        target = title && nested_target(title)
        if ctx && target && @library[target]
          placed = place(el, ctx, title, target)
          return placed if placed
        end
        super
      end

      # Compiling a component as its own variant places and misses what it holds: none of it is the page's.
      def as_own(el, target)
        placed = @placed.length
        misses = @misses.length
        super
      ensure
        @placed.slice!(placed..)
        @misses.slice!(misses..)
      end

      # In a screen a component that does not fit its instance stays as layers.
      def same_size?(_el, _target) = false

      # Slot contents sit in their part; each is placed relative to it.
      def relativize(node, parent_x, parent_y)
        (node["slots"] || {}).each do |name, slot|
          slot["children"].each { |child| relativize(child, slot["x"].to_f, slot["y"].to_f) }
          node["slots"][name] = slot["children"]
        end
        super
      end

      # The component as an instance, or nil (and a miss) when its content
      # does not fit the component's properties. What its nested components
      # placed or missed is undone with it: kept as layers, the page compiles
      # them again.
      def place(el, ctx, title, target)
        placed_mark = @placed.length
        misses_mark = @misses.length
        node = place_component(el, ctx, title, target)
        return node if node

        why = @misses.last
        @placed.slice!(placed_mark..)
        @misses.slice!(misses_mark..)
        @misses << why if why
        nil
      end

      def place_component(el, ctx, title, target)
        spec = @library.fetch(target)
        code = spec["code"] || {}
        prefix = title.tr("_", "-")
        props = Array(@components[target]).to_h { |axis| [axis, el.dig("attrs", "data-#{axis}")] }.compact
        # On or off as the page has it (aria-checked; data-checked when that is all there is).
        if spec["axes"].any? { |axis| axis["name"] == "checked" }
          on = if el.dig("attrs",
                         "aria-checked")
                 el.dig("attrs", "aria-checked") == "true"
               else
                 el.dig("attrs", "data-checked")
               end
          props["checked"] = on ? "true" : "false"
        end
        tree = pick_variant(spec, props)["tree"]
        layers = layers_by_property(tree)
        parts = own_parts(el, prefix)
        nested, nested_els = place_nested(el, ctx, tree)
        texts = {}
        slots = {}
        hidden = []
        text_fills = {}
        text_looks = {}
        grow = []
        empty = []
        swaps = {}
        swapped = []
        toggles = {}
        # An icon the component lets a designer swap (a button's leading icon) takes the page's icon.
        (code["swaps"] || {}).each do |property, hint|
          next unless icon_layer(tree, property)

          # An icon a boolean shows sits on its slot's side of the text (a Next link's chevron trails it).
          icon = if toggle_of(tree, property) then sided_icon(el, hint["name"])
                 else own_icons(el).find { |svg| !swapped.include?(svg) }
                 end
          next unless icon && !swapped.include?(icon)

          swapped << icon
          swaps[property] = swapped_icon(icon)
          # An icon the component hides until asked (a text button's leading icon) is shown.
          toggle = toggle_of(tree, property)
          toggles[toggle] = true if toggle
        end

        (code["texts"] || {}).each do |property, hint|
          # A field's own text (an input's placeholder, a select's chosen option) is read
          # from its control, wherever the component wraps it.
          control = field_control(el, hint)
          if control
            texts[property] = field_text(control)
            next
          end

          named = text_part(prefix, hint, layers[property])
          part = named ? parts[named] : el
          if part.nil?
            hidden << hidden_layer(tree, named, layers[property])
            next
          end
          # A part that is a component placed in its own right carries its own text.
          next if nested_els.any? { |placed| placed.equal?(part) }
          if structured?(part, el, swapped + nested_els + icon_images(el, tree))
            return miss(spec, "#{property} holds more than text in this page (#{inner(part, el)})")
          end

          texts[property] = text_of(part)
          # An icon-only control draws no text: its accessible name is what its label holds.
          if texts[property].empty? && hint["to"] == "content" && el.dig("attrs", "aria-label")
            texts[property] = el.dig("attrs", "aria-label")
          end
          # The page may color a part its own way (a card on the primary surface), or set
          # its type its own way (a table's links underlined, a status badge in capitals).
          drawn = text_node_of(part, ctx)
          fills = drawn && drawn["fills"]
          layer = layers[property]
          text_fills[layer["name"]] = fills if layer && fills && differs?(fills, layer["fills"])
          look = layer && drawn && text_look(drawn, layer)
          text_looks[layer["name"]] = look if look && !look.empty?
        end

        (code["slots"] || {}).each do |property, hint|
          layer = layers[property]
          part = slot_part(el, parts, prefix, hint, layer)
          # A slot the page leaves empty is emptied, not hidden: Figma's grid keeps
          # a hidden child's width in its column (a card's header without an action).
          if part.nil?
            empty << property if layer
            next
          end
          # The root's content goes in as one frame laid out as the page lays it out (a table's half-pixel gap
          # between its header and body), not as loose children taking the main's layout.
          slots[property] = if hint["at"] == "root"
                              slot_content(part.merge("children" => root_content(el, hint)), ctx)
                            else
                              slot_content(part, ctx, items: hint["to"] == "items")
                            end
          grow << property if part.dig("style", "flexGrow").to_f.positive?
        end

        # Outside its properties an instance draws its main's content: the page
        # must draw the same there, or the instance would show the preview's (a
        # table's rows, an avatar's initials, a chart's line).
        used = parts_used(el, parts, prefix, code, layers) + swapped + nested_els
        content = (code["texts"] || {}).values.any? { |hint| hint["to"] == "content" }
        page = residual(el, used, [], [], content)
        library = tree_residual(tree, [], [], content, swaps.keys, nested.keys)
        # Content of its own the main has layers for (a pager's own pages) is carried as overrides of them.
        at = own_content(el, target, props) unless page == library
        if page != library && (at.nil? || at.empty?)
          return miss(spec, "draws content outside its properties (#{difference(page, library)})")
        end

        @placed << spec["name"]
        attrs = el["attrs"] || {}
        slot = attrs["data-slot"].to_s
        node = { "type" => "INSTANCE", "name" => slot.empty? ? spec["name"] : slot, "component" => target,
                 "props" => props, "x" => el.dig("rect", "x").round(2), "y" => el.dig("rect", "y").round(2),
                 "w" => el.dig("rect", "w").round(2), "h" => el.dig("rect", "h").round(2),
                 "sizing" => sizing(el, ctx) }
        node["texts"] = texts unless texts.empty?
        node["slots"] = slots unless slots.empty?
        node["hidden"] = hidden.compact.uniq unless hidden.compact.empty?
        # A select is as wide as its widest option, which no property carries: the instance keeps Chrome's width.
        if own_controls(el).any? { |control| control["tag"] == "select" }
          node["sizing"] = node["sizing"].merge("h" => "FIXED")
        end
        align = stretched_align(el, node["sizing"])
        node["align"] = align if align
        node["textFills"] = text_fills unless text_fills.empty?
        node["textLooks"] = text_looks unless text_looks.empty?
        node["grow"] = grow unless grow.empty?
        node["empty"] = empty unless empty.empty?
        node["swaps"] = swaps unless swaps.empty?
        icon_form_text(tree, el, texts, toggles)
        node["toggles"] = toggles unless toggles.empty?
        node["nested"] = nested unless nested.empty?
        node["at"] = at if at
        look = overrides(el, ctx, tree)
        node["overrides"] = look unless look.empty?
        node
      end

      # The root's look where the page restyles it (its own classes on the
      # component): fill, border, border widths and shadow, as an instance
      # overrides them.
      def overrides(el, ctx, tree)
        look = box(el, ctx, "look")
        found = %w[fills strokes strokeWeights effects].each_with_object({}) do |key, out|
          none = key == "strokeWeights" ? { "t" => 0, "r" => 0, "b" => 0, "l" => 0 } : []
          out[key] = look[key] || none if differs?(look[key], tree[key])
        end
        # Its corners where the page rounds them its own way (robosite's status badges as pills on a square theme).
        if differs?(look["radius"], tree["radius"])
          found["radius"] = look["radius"] || { "tl" => 0, "tr" => 0, "br" => 0, "bl" => 0 }
          found["radiusVars"] = look["radiusVars"] if look["radiusVars"]
        end
        found
      end

      # Whether two values differ beyond rounding, an empty list being none.
      def differs?(left, right)
        clean = lambda do |value|
          value = nil if value.respond_to?(:empty?) && value.empty?
          JSON.generate(value).gsub(/\d+\.\d+/) { |number| format("%.2f", number.to_f) }
              .gsub(/,"matched":"[a-z]+"/, "")
        end
        clean.call(left) != clean.call(right)
      end

      # The text a page part draws, compiled as the page has it.
      def text_node_of(part, ctx)
        bare = part.merge("attrs" => (part["attrs"] || {}).except("data-component", "data-slot"))
        node = element(bare, ctx)
        node = Array(node["children"]).find do |child|
          child["type"] == "TEXT"
        end until node.nil? || node["type"] == "TEXT"
        node
      end

      # How the page sets a text unlike the library's layer: its text style (weight,
      # size, tracking), its case and its decoration.
      def text_look(drawn, layer)
        look = {}
        look["style"] = drawn["style"] if drawn["style"] && drawn["style"] != layer["style"]
        look["case"] = drawn["case"] || "ORIGINAL" if (drawn["case"] || "ORIGINAL") != (layer["case"] || "ORIGINAL")
        # A main's underline drawn as a layer of its own is its text's (see Compiler#underline_layers).
        if (drawn["decoration"] || "NONE") != (layer["decoration"] || layer["lined"] || "NONE")
          look["decoration"] = drawn["decoration"] || "NONE"
        end
        # Drawn underlined, its line as the page draws it (a muted color, an offset).
        look["underline"] = drawn["underline"] if drawn["decoration"] == "UNDERLINE" && drawn["underline"] &&
                                                  drawn["underline"] != layer["underline"]
        look
      end

      # The page parts the instance's properties carry: named parts, and the
      # items of an items slot that sits in the component itself.
      def parts_used(el, parts, prefix, code, layers)
        used = (code["texts"] || {}).filter_map { |property, hint| parts[text_part(prefix, hint, layers[property])] }
        used + (code["slots"] || {}).filter_map do |property, hint|
          part = slot_part(el, parts, prefix, hint, layers[property])
          if part.equal?(el) && hint["at"] == "root"
            root_content(el, hint)
          elsif part.equal?(el)
            Array(el["children"]).select { |kid| kid.dig("attrs", "data-slot") == hint["item"] }
          else
            part
          end
        end.flatten.compact
      end

      # What the page draws in a component outside the parts its properties
      # carry: its text, and its drawings (an icon by name, other SVG by shape).
      def residual(node, used, texts, drawings, content)
        # A component that is a drawing (a sparkline) is its drawing, and one that is a named
        # icon (a spinner's glyph) is that icon, as tree_residual answers for an ICON root.
        if node["tag"] == "svg" && drawings.empty? && texts.empty?
          return [[], [icon_name(node) || self.class.shape(node["svg"])]]
        end

        Array(node["children"]).each do |kid|
          next if used.any? { |part| part.equal?(kid) }
          # What is kept in place but not drawn (an unchecked box's check) is not what the page draws.
          next if kid["invisible"]

          if kid["kind"] == "text"
            texts << kid["text"].to_s.gsub(/\s+/, " ").strip unless content
          elsif kid["tag"] == "svg"
            drawings << (icon_name(kid) || self.class.shape(kid["svg"]))
          elsif kid["tag"] == "img"
            # An image no main draws (an avatar in an icon button): the instance must carry it.
            drawings << "image"
          else
            residual(kid, used, texts, drawings, content)
          end
        end
        [texts.reject(&:empty?), drawings.sort]
      end

      # What the library's variant draws outside its property layers.
      def tree_residual(node, texts, drawings, content, swaps = [], nested = [])
        return [[], [node["icon"] || self.class.shape(node["svg"])]] if node["type"] == "ICON" && texts.empty?

        Array(node["children"]).each do |child|
          # A layer a boolean shows is not drawn unless the page asks for it; a nested
          # instance the page's own component fills carries its own content.
          next if child["property"] || child["slot"] || child["toggle"] || swaps.include?(child["swap"])
          next if child["type"] == "INSTANCE" && nested.include?(child["name"])
          # Nor is a hidden layer what the main draws (an unchecked box's check), as the page leaves out what it
          # does not draw.
          next if child["visible"] == false

          case child["type"]
          when "TEXT" then texts << child["characters"].to_s.gsub(/\s+/, " ").strip unless content
          when "ICON" then drawings << (child["icon"] || self.class.shape(child["svg"]))
          when "INSTANCE" then texts.concat(Array(child["texts"]&.values).map(&:to_s)) unless content
          # place_nested finds held components at any depth, so one inside a frame (a menu's trigger in
          # a wrapper) carries its own content there too.
          else tree_residual(child, texts, drawings, content, swaps, nested)
          end
        end
        [texts.reject(&:empty?), drawings.sort]
      end

      # The variant's icon layer a swap property drives.
      def icon_layer(node, property)
        return node if node["type"] == "ICON" && node["swap"] == property

        Array(node["children"]).each do |child|
          found = icon_layer(child, property)
          return found if found
        end
        nil
      end

      # The components a main holds as instances (a menu's trigger Button), each
      # placed in its own right from the page's element for it: its variant and
      # content go to that nested instance, by its layer's name.
      def place_nested(el, ctx, tree)
        layers = []
        collect = lambda do |node|
          node["type"] == "INSTANCE" ? layers << node : Array(node["children"]).each(&collect)
        end
        collect.call(tree)
        nested = {}
        placed_els = []
        own_components(el).each do |kid|
          title = kid.dig("attrs", "data-component")
          target = nested_target(title)
          next unless target && @library[target]

          candidates = layers.select { |layer| layer["component"] == target && !nested.key?(layer["name"]) }
          layer = candidates.find { |each| each["name"] == kid.dig("attrs", "data-slot") } || candidates.first
          next unless layer

          placed = place(kid, ctx, title, target)
          next unless placed

          nested[layer["name"]] = placed.slice("props", "texts", "swaps", "toggles", "hidden", "at")
          placed_els << kid
        end
        [nested, placed_els]
      end

      # The Poetry components a component draws itself, not those inside them.
      def own_components(el, out = [])
        Array(el["children"]).each do |kid|
          next unless kid["kind"] == "element"

          kid.dig("attrs", "data-component") ? out << kid : own_components(kid, out)
        end
        out
      end

      # An icon form holding text and no icon (a pager's page number): its text
      # shown, its icon not, by the booleans the library gave it.
      def icon_form_text(tree, el, texts, toggles)
        layers = []
        walk = lambda do |node|
          layers << node if node["toggle"]
          Array(node["children"]).each(&walk)
        end
        walk.call(tree)
        text = layers.find { |layer| layer["type"] == "TEXT" && layer["visible"] == false }
        icon = layers.find { |layer| layer["type"] != "TEXT" && layer["visible"] != false }
        return unless text && own_icons(el).empty? && !text_of(el).strip.empty? && texts.values.any?

        toggles[text["toggle"]] = true
        toggles[icon["toggle"]] = false if icon
      end

      # The boolean that shows a swap's icon layer, when a hidden layer holds it.
      def toggle_of(node, property, toggle = nil)
        return toggle if node["type"] == "ICON" && node["swap"] == property

        Array(node["children"]).each do |child|
          # Only a layer hidden until asked: an icon form's icon is shown by default.
          found = toggle_of(child, property, (child["toggle"] if child["visible"] == false) || toggle)
          return found if found
        end
        nil
      end

      def difference(page, library)
        if page[0] == library[0]
          "drawings"
        else
          shown = (page[0] - library[0]).first || (library[0] - page[0]).first
          "text #{shown.to_s[0, 40].inspect}"
        end
      end

      def miss(spec, why)
        @misses << "#{spec["name"]}: #{why}"
        nil
      end

      # The variant with the page's style values, the rest at their defaults.
      def pick_variant(spec, props)
        wanted = spec["axes"].to_h { |axis| [axis["name"], props[axis["name"]] || axis["default"]] }
        spec["variants"].find { |variant| variant["props"] == wanted } ||
          spec["variants"].find { |variant| props.all? { |axis, value| variant["props"][axis] == value } } ||
          spec["variants"].first
      end

      # The variant tree's layers that carry a property, by property name.
      def layers_by_property(node, out = {})
        out[node["property"]] ||= node if node["property"]
        out[node["slot"]] ||= node if node["slot"]
        Array(node["children"]).each { |child| layers_by_property(child, out) }
        out
      end

      # The layer to hide for a part the page leaves out: the part's own
      # frame when the tree has one, else the text layer itself.
      def hidden_layer(node, part_name, text_layer)
        return node["name"] if node["name"] == part_name

        Array(node["children"]).each do |child|
          found = hidden_layer(child, part_name, nil)
          return found if found
        end
        text_layer && text_layer["name"]
      end

      # The component's own parts in the page (data-slot => element), not
      # those of a component nested in it.
      def own_parts(el, prefix, out = {})
        Array(el["children"]).each do |kid|
          next unless kid["kind"] == "element"

          slot = kid.dig("attrs", "data-slot").to_s
          out[slot] ||= kid if slot.start_with?("#{prefix}-")
          own_parts(kid, prefix, out) unless kid.dig("attrs", "data-component")
        end
        out
      end

      # The part a text property reads, by its data-slot, or nil when the
      # component itself draws the text (a button's label, a field's own text).
      # A slot's part is named for the slot. An option or content drawn in a
      # part of its own (an empty state's title, an alert's description) has
      # its layer named for that part, which need not be the hint's name (a
      # meter's value_text in meter-value).
      def text_part(prefix, hint, layer)
        return "#{prefix}-#{hint["name"]}" if hint["to"] == "slot"

        layer["name"] if layer && layer["name"].start_with?("#{prefix}-")
      end

      # The page element whose children fill a slot: the named part, or for
      # content and items the part the slot's layer stands for, or the
      # component itself when the items sit directly in it.
      def slot_part(el, parts, prefix, hint, layer)
        return parts["#{prefix}-#{hint["name"]}"] if hint["to"] == "slot"
        # Content put straight into the root (a table's sections) is the root's to give.
        return el if hint["at"] == "root"
        return parts[layer["name"]] || (hint["to"] == "items" ? el : nil) if layer

        parts["#{prefix}-content"]
      end

      # Whether a part holds structure no text property can carry.
      # Images the component can show where its main draws an icon (an avatar in an icon button), carried
      # as overrides: no structure its properties must refuse.
      def icon_images(el, tree)
        boxes = []
        walk = lambda do |node|
          boxes << node if node["type"] == "FRAME" && Overrides.boxes_icon?(node)
          Array(node["children"]).each(&walk)
        end
        walk.call(tree)
        return [] if boxes.empty?

        found = []
        seek = lambda do |node|
          Array(node["children"]).each do |kid|
            next unless kid["kind"] == "element"
            next if kid.dig("attrs", "data-component")

            kid["tag"] == "img" ? found << kid : seek.call(kid)
          end
        end
        seek.call(el)
        found
      end

      def structured?(part, root, swapped = [])
        Array(part["children"]).any? do |kid|
          next false unless kid["kind"] == "element"
          next false if swapped.any? { |icon| icon.equal?(kid) }
          next true if kid.dig("attrs", "data-component") && kid != root
          next true if STRUCTURE.include?(kid["tag"])

          structured?(kid, root, swapped)
        end
      end

      def inner(part, root)
        found = nil
        stack = Array(part["children"]).dup
        until stack.empty? || found
          kid = stack.shift
          next unless kid["kind"] == "element"

          title = kid.dig("attrs", "data-component")
          found = title ? "a #{title}" : ("a #{kid["tag"]}" if STRUCTURE.include?(kid["tag"]))
          stack.concat(Array(kid["children"])) if kid != root
        end
        found || "markup"
      end

      # The control a field's text property reads: its select for the chosen
      # option, its input for a placeholder; nil for any other property.
      def field_control(el, hint)
        tags = if hint["to"] == "selected" then %w[select]
               elsif hint["to"] == "option" && hint["name"] == "placeholder" then %w[input textarea]
               end
        tags && own_controls(el).find { |control| tags.include?(control["tag"]) }
      end

      def text_of(part)
        runs = []
        collect_text(part, runs)
        runs.join(" ").gsub(/\s+/, " ").strip
      end

      # A slot part's children, compiled as the page draws them, at their
      # page positions (relativized against the part with the rest).
      #
      # The part comes as one frame holding its layout (its gap and spacers),
      # without its padding, which the slot itself already has.
      # The root's elements a content block put there: marked by a capture that marks them, else
      # the parts the library's content held (a table's header, body and footer).
      def root_content(el, hint)
        kids = Array(el["children"]).select { |kid| kid["kind"] == "element" }
        marked = kids.select { |kid| kid.dig("attrs", "data-figma-content") }
        return marked unless marked.empty?
        # Content of no named parts (a typeset's prose) was all the root held in the library.
        return kids if Array(hint["parts"]).empty?

        kids.select { |kid| Array(hint["parts"]).include?(kid.dig("attrs", "data-slot")) }
      end

      def slot_content(part, ctx, items: false)
        bare = part.merge("attrs" => (part["attrs"] || {}).except("data-component", "data-slot"))
        frame = element(bare, ctx)
        # An items slot holds its items, each one an item to the reader, not one wrapper.
        if items && frame["type"] == "FRAME"
          return { "x" => part.dig("rect", "x"), "y" => part.dig("rect", "y"), "children" => Array(frame["children"]) }
        end

        if frame["type"] == "FRAME"
          frame["layout"]["padding"] = { "t" => 0, "r" => 0, "b" => 0, "l" => 0 } if frame["layout"]
          frame["sizing"] = { "h" => "FILL", "v" => "HUG" }
          %w[fills strokes effects].each { |key| frame[key] = [] }
          frame.delete("strokeWeights")
          frame.delete("radius")
        end
        { "x" => part.dig("rect", "x"), "y" => part.dig("rect", "y"), "children" => [frame] }
      end

      # A grid that stretches its items (the default) gives each its row's
      # height, which Chrome measured: kept fixed, since a filling child of a
      # hugging Figma row collapses it.
      def sizing(el, ctx)
        out = super
        return out unless ctx && ctx[:mode] == "GRID" && out["v"] == "HUG"
        return out unless %w[auto normal stretch].include?(el.dig("style", "alignSelf").to_s)
        return out unless %w[normal stretch].include?(ctx[:parent]&.dig("style", "alignItems").to_s)

        out.merge("v" => "FIXED")
      end
    end
  end
end
