# frozen_string_literal: true

module Poetry
  module Figma
    # Turns the facts Chrome reported for one rendered component (see
    # {Capture}) into a tree of Figma nodes for the build plan.
    #
    # Layout is translated, not traced: flex becomes auto layout, a grid
    # becomes Figma's grid layout (or a vertical stack when it has one
    # column), and each child is sized the way CSS sized it - hugging its
    # content, filling its parent, or fixed where a width or height was
    # declared. Values are bound by where they came from: a declared
    # var(--primary) binds the variable primary, calc(var(--spacing) * 4)
    # binds spacing/4. Every binding is checked against the value Chrome
    # computed, and dropped with a warning when the two disagree, so a
    # misread declaration can never bind the wrong token.
    #
    # @example
    #   compiler = Poetry::Figma::Compiler.new(colors:, spacing: 4.0, radius: 10.0, radius_names:)
    #   tree = compiler.variant(cell["root"], roles: { "label" => { text: "Label" } })
    class Compiler
      # The one font family the generated library uses where a theme names none (Matt, 2026-11-27).
      FONT = "Inter"
      # Monospace text (font-mono, ui-monospace first): Chrome draws it in SF Mono on a Mac, which Figma
      # cannot load. Menlo, third in the stack and on every Mac, is as wide a character (Matt, 2026-12-10).
      MONO = "Menlo"
      # The first families of a stack that mean monospace.
      MONO_FAMILIES = ["ui-monospace", "sfmono-regular", "sf mono", "menlo", "monaco", "monospace"].freeze
      # CSS justify-content to Figma's primary-axis alignment.
      JUSTIFY = { "center" => "CENTER", "flex-end" => "MAX", "end" => "MAX", "flow-end" => "MAX", "right" => "MAX",
                  "space-between" => "SPACE_BETWEEN" }.freeze
      # CSS align-items to Figma's counter-axis alignment.
      ALIGN = { "center" => "CENTER", "flex-end" => "MAX", "end" => "MAX", "flow-end" => "MAX", "self-end" => "MAX",
                "baseline" => "BASELINE" }.freeze
      # CSS text-align to Figma's.
      # (-webkit-center is what Chrome's own sheet gives a table's caption.)
      TEXT_ALIGN = { "center" => "CENTER", "-webkit-center" => "CENTER", "right" => "RIGHT", "-webkit-right" => "RIGHT",
                     "end" => "RIGHT", "justify" => "JUSTIFIED" }.freeze
      # Font weights to the names text styles carry.
      WEIGHT_NAMES = { 100 => "thin", 200 => "extralight", 300 => "light", 400 => "regular", 500 => "medium",
                       600 => "semibold", 700 => "bold", 800 => "extrabold", 900 => "black" }.freeze
      # Displays that lay their children out inline, so the element hugs them.
      INLINE = %w[inline inline-flex inline-block inline-grid].freeze
      # Displays that lay their children out themselves, on no lines of text.
      LAID_OUT = %w[flex inline-flex grid inline-grid table-row].freeze
      # Widths that size a box to its content (w-fit): CSS never stretches it to its column.
      FITTED = %w[fit-content max-content min-content].freeze
      # Tailwind's text scale, for naming a size no token declared.
      TEXT_SCALE = { 12.0 => "text-xs", 14.0 => "text-sm", 16.0 => "text-base", 18.0 => "text-lg", 20.0 => "text-xl",
                     24.0 => "text-2xl", 30.0 => "text-3xl", 36.0 => "text-4xl" }.freeze
      # Tailwind's default line height for each text size, in pixels.
      DEFAULT_LEADING = { "text-xs" => 16.0, "text-sm" => 20.0, "text-base" => 24.0, "text-lg" => 28.0,
                          "text-xl" => 28.0, "text-2xl" => 32.0, "text-3xl" => 36.0, "text-4xl" => 40.0 }.freeze
      # Tailwind's leading steps, as line height over font size.
      LEADING_STEPS = { 1.0 => "leading-none", 1.25 => "leading-tight", 1.375 => "leading-snug",
                        1.5 => "leading-normal", 1.625 => "leading-relaxed", 2.0 => "leading-loose" }.freeze
      TRACKING_STEPS = { -0.05 => "tracking-tighter", -0.025 => "tracking-tight", 0.025 => "tracking-wide",
                         0.05 => "tracking-wider", 0.1 => "tracking-widest" }.freeze
      # Displays whose box CSS sizes around a line strut no auto layout has.
      STRUT = %w[inline inline-block].freeze
      # Positions that take an element out of the flow.
      OUT_OF_FLOW = %w[absolute fixed].freeze
      # Inline boxes laid out as one piece: a line an ancestor draws under its text stops at them.
      ATOMIC_INLINE = %w[inline-block inline-flex inline-grid inline-table].freeze
      # Inter 3.19's ascent and descent, shares of its size. Chrome rounds each to a whole pixel: every one-line
      # run the library sets, 12 to 30 px, is a box of the two rounded.
      ASCENT = 0.96875
      DESCENT = 0.2421875
      # How far past Chrome's width Figma's own width of a hugging text can run (see #hug_widths).
      HUG_MARGIN = 0.06
      # The input types that show a line of text.
      TEXT_INPUTS = %w[text search email password number tel url].freeze
      # The row a block's line items are gathered into (see #inline_layer) keeps its block's text style, which its
      # runs are set in, and draws no box: these replace the block's box properties.
      ROW_STYLE = { "display" => "block", "position" => "static", "alignSelf" => "auto", "flexGrow" => "0",
                    "aspectRatio" => "auto", "backgroundImage" => "none", "boxShadow" => "none", "opacity" => "1",
                    "overflowX" => "visible", "overflowY" => "visible", "width" => "auto", "height" => "auto",
                    "minWidth" => "auto", "maxWidth" => "none", "minHeight" => "auto", "maxHeight" => "none" }
                  .merge(%w[Top Right Bottom Left].to_h { |side| ["padding#{side}", "0px"] })
                  .merge(%w[Top Right Bottom Left].to_h { |side| ["margin#{side}", "0px"] })
                  .merge(%w[Top Right Bottom Left].to_h { |side| ["border#{side}Style", "none"] })
                  .merge(%w[Top Right Bottom Left].to_h { |side| ["border#{side}Width", "0px"] })
                  .merge(%w[TopLeft TopRight BottomRight BottomLeft].to_h { |corner| ["border#{corner}Radius", "0px"] })
                  .freeze
      # The declarations a run's text takes from its block: its colors, font and spacing of letters and lines.
      ROW_DECLARED = /\A(color|font|line-height|letter-spacing|text-|white-space|word-|-webkit-text)/

      # Size variables found while compiling: name => {"value", "codeSyntax"}.
      attr_reader :sizes
      # Text styles found while compiling: name => properties.
      attr_reader :text_styles
      # Icons found while compiling: name => svg markup.
      attr_reader :icons
      # What the compiler could not translate or bind, one line each.
      attr_reader :warnings
      # The element each node of the last variant was built from, by the node's
      # path in its tree ("" the root, "0/2" its first child's third child):
      # where a designer's edit to that node comes back to.
      # @return [Hash{String => Hash}]
      attr_reader :origins

      # @param colors [Hash{String => Hash}] color token name => {"light" => sRGB, "dark" => sRGB}
      # @param spacing [Float] the pixel size of var(--spacing)
      # @param radius [Float] the pixel size of var(--radius)
      # @param radius_names [Hash{String => String}] radius expression (no spaces) => Tailwind name
      # @param components [Array<String>, Hash{String => Array<String>}] the components the plan builds, which a
      #   nested one may instance (as a Hash: each one's style axis names, read off a nested root's data-<axis>)
      # @param icon_shapes [Hash{String => String}] an icon's drawing (see {.shape}) => its name
      # @param text_properties [Hash{String => String, nil}] component => the TEXT property its content sets
      # @param component_sizes [Hash{String => Hash{String => Array<Float>}}] component => variant key => [w, h]
      # @param [String] mode
      # @param codes [Hash{String => Hash}] component => its ERB hints (texts, swaps), for its instances in others
      # @param roles [Hash{String => Hash}] component => its parts' roles, to compile one inside another as its own
      def initialize(colors:, spacing:, radius:, radius_names: {}, components: [], icon_shapes: {},
                     text_properties: {}, component_sizes: {}, mode: "light", codes: {}, roles: {})
        @colors = colors
        # The color mode Chrome drew in: a token's value in it is what a binding is checked against.
        @mode = mode
        @spacing = spacing
        @radius = radius
        @radius_names = radius_names
        @components = components
        @icon_shapes = icon_shapes
        @text_properties = text_properties
        @component_sizes = component_sizes
        # Each component's ERB hints (its text, swap and slot properties), for the instances of it inside others.
        @codes = codes
        # Each component's roles, so one inside another compiles as its own variant does.
        @component_roles = roles
        # Each component compiled so far (a nested one is compiled first): its axes and variant trees.
        @mains = {}
        @sizes = {}
        @text_styles = {}
        @icons = {}
        @warnings = []
      end

      # A component as compiled, so an instance of it in another shows what
      # that one draws of its own (see {Overrides}): its axes and each
      # variant's tree.
      #
      # @param path [String]
      # @param axes [Array<Hash>]
      # @param variants [Array<Hash>] props and tree
      def main(path, axes, variants)
        @mains[path] = { axes: axes, trees: variants.to_h { |variant| [variant["props"], variant["tree"]] } }
      end

      # One variant's node tree.
      #
      # @param root [Hash] the walker's facts for the component's root element
      # @param roles [Hash{String => Hash}] data-slot name => {text: property} / {slot: property} / {swap: property}
      # @param self_path [String] the component being compiled (its own data-component never instances itself)
      # @return [Hash] the root node; its "type" is FRAME and the applier makes it the component
      def variant(root, roles: {}, self_path: nil)
        @roles = roles
        @self = self_path
        @built = {}.compare_by_identity
        @lines = {}.compare_by_identity
        tree = element(root, nil)
        release_caps(tree, [])
        room_to_round(tree)
        hug_widths(tree)
        # A panel the viewport places (a Dialog centred, a Sheet pinned to an edge) sits wherever
        # the page puts it, not on the whole pixel its own top is measured from: no places to aim at.
        place_texts(tree, tree["y"].to_f) unless root.dig("style", "position") == "fixed"
        relativize(tree, tree["x"].to_f, tree["y"].to_f)
        @origins = {}
        trace(tree, "")
        tree
      end

      # A set's underlines a text cannot carry. Figma gives a text bound to a TEXT property one decoration
      # across its set (set in one variant, it is set in every one, measured), and the plugin lets the default
      # variant's decide: Link's underline, always or on hover, and a link Button's on hover were never drawn.
      # Where one property's texts differ in their underline across the set, none keeps it ("lined" says it
      # had one, for a screen's instances), and each underlined one has its line drawn as a layer of its own,
      # "::underline", where Chrome draws it: the baseline plus the offset, as wide as the text, stretching
      # with its parent when a designer edits the label (Matt's pick "Link underlines", 2026-12-11).
      #
      # @param variants [Array<Hash>] props and tree
      # @return [Array<Hash>] the variants, changed in place
      def underline_layers(variants)
        bound = Hash.new { |hash, key| hash[key] = [] }
        variants.each { |variant| bound_texts(variant["tree"], nil, bound) }
        bound.each_value do |texts|
          looks = texts.map { |text, _| [text["decoration"], text["underline"]] }.uniq
          next if looks.length < 2 || looks.any? { |drawn, _| drawn && drawn != "UNDERLINE" }

          texts.each do |text, parent|
            next unless text.delete("decoration")

            text["lined"] = "UNDERLINE"
            # It shows with its text: an icon-only Button's label is hidden, and its line was drawn under the icon.
            line = underline_layer(text, parent)
            line["visible"] = false if text["visible"] == false
            line["toggle"] = text["toggle"] if text["toggle"]
            parent["children"] << line
          end
        end
        variants
      end

      # A wrapping row Chrome filled to the pixel (Tag Group's tags, as wide as their fit-content box) has no
      # room for Figma's drawing each hugging text a whole pixel wide: its last tag went to a second line. The
      # row widens by what that rounding takes, and so does each box it fills, up to the first that is fixed.
      def room_to_round(node, chain = [])
        Array(node["children"]).each { |child| room_to_round(child, chain + [node]) }
        need = rounding_past_slack(node)
        return unless need.positive?

        widened = [node]
        chain.reverse_each do |box|
          break unless widened.last.dig("sizing", "h") == "FILL"

          widened << box
        end
        widened.each { |box| box["w"] = (box["w"].to_f + need).round(2) }
      end

      # What a wrapping row Chrome laid on one line lacks for Figma's rounding up of its hugging texts.
      def rounding_past_slack(node)
        layout = node["layout"]
        return 0 unless layout && layout["wrap"] && layout["mode"] == "HORIZONTAL"

        kids = Array(node["children"]).reject { |kid| kid["absolute"] || kid["visible"] == false }
        return 0 if kids.length < 2 || kids.map { |kid| kid["y"].to_f.round }.uniq.length > 1

        pad = layout["padding"] || {}
        used = kids.sum { |kid| kid["w"].to_f } + (layout.dig("gap", "value").to_f * (kids.length - 1))
        slack = node["w"].to_f - pad["l"].to_f - pad["r"].to_f - used
        (kids.sum { |kid| rounding(kid) } - slack).round(2)
      end

      def rounding(node)
        own = node["type"] == "TEXT" && node.dig("sizing", "h") == "HUG" ? node["w"].to_f.ceil - node["w"].to_f : 0
        own + Array(node["children"]).sum { |child| rounding(child) }
      end

      # An element's own background and border colors, as Chrome computed them.
      #
      # @param el [Hash] walker facts
      # @return [Array<String>]
      def self.look(el)
        [el.dig("colors", "backgroundColor"), el.dig("colors", "borderTopColor")]
      end

      # An icon's drawing: the svg's contents without its size, color or ids.
      #
      # @param svg [String]
      # @return [String]
      def self.shape(svg)
        svg.to_s.sub(/\A<svg[^>]*>/, "").delete_suffix("</svg>").gsub(/\s*data-pf-id="\d+"/, "").gsub(/\s+/, "")
      end

      # An svg Figma can read: every color as hex (Figma's svg import does
      # not read oklch), and black where the icon is a component's master.
      #
      # @param svg [String]
      # @param black [Boolean]
      # @return [String]
      def self.portable_svg(svg, black: false)
        svg.to_s.gsub(/\s*data-pf-id="\d+"/, "").gsub(/(stroke|fill)="([^"]+)"/) do
          attribute = Regexp.last_match(1)
          value = Regexp.last_match(2)
          color = value == "none" ? nil : Color.parse(value)
          next %(#{attribute}="#{value}") unless color

          channels = %w[r g b].map { |key| (color[key] * 255).round }
          hex = black ? "#000000" : format("#%<r>02x%<g>02x%<b>02x", r: channels[0], g: channels[1], b: channels[2])
          %(#{attribute}="#{hex}")
        end
      end

      private

      # --- elements ---------------------------------------------------------

      def element(el, ctx)
        node = remember(built_element(el, ctx), el)
        # A closed panel the walker read open, or an element kept in place but
        # not drawn (visibility: hidden): a hidden layer.
        node["visible"] = false if el["hidden"] || el["invisible"]
        # An icon the capture filled in (a text Button draws none in its preview):
        # a hidden layer its component's boolean shows.
        optional = optional_icon(el)
        if optional
          node["visible"] = false
          node["toggle"] = "#{optional.capitalize} icon"
        end
        node
      end

      # The slot a part's filled-in icon stands for, when that icon is all it holds. A row of a block's line items
      # is no part: an icon in it sits among the block's text.
      def optional_icon(el)
        return nil if el["row"]

        kids = Array(el["children"]).select { |kid| kid["kind"] == "element" }
        kids.length == 1 && kids.first["tag"] == "svg" ? kids.first.dig("attrs", "data-figma-optional") : nil
      end

      def built_element(el, ctx)
        name = el.dig("attrs", "data-slot") || el["tag"]
        nested = el.dig("attrs", "data-component")
        if ctx && nested && nested_target(nested) && nested_target(nested) != @self
          return instance(el, ctx, nested) if same_size?(el, nested_target(nested))

          warn(name, "renders unlike its #{nested_target(nested)} component here; kept as layers, not an instance")
        end
        return icon(el, ctx) if el["tag"] == "svg"
        return input(el, ctx) if %w[input textarea select].include?(el["tag"])

        kids = flatten(el)
        lined = decorator(el, ctx)
        # The text a line holds between two boxes, or a stretch of lines with none (see #line_layers): one text,
        # named as a block's loose run is.
        return rich_text(el, kids, ctx, "text", lined) if el["joined"]
        if kids.length == 1 && kids.first["kind"] == "text" && plain?(el)
          return text(kids.first, kids.first["owner"] || el, ctx, name, decorator: lined)
        end

        # A row of a block's line items holds a box (see #inline_layer), an empty <i> of an icon font among them:
        # it is a row, never one text.
        if !el["row"] && inline_run?(el, kids)
          return rich_text(el, kids, ctx, name, lined) if plain?(el)

          # A decorated block of inline content: its box, holding the one text.
          frame = box(el, ctx, name)
          frame["layout"] = { "mode" => "VERTICAL", "primary" => "MIN", "counter" => "MIN", "gap" => { "value" => 0 },
                              "padding" => padding(el) }
          inner = { mode: "VERTICAL", parent: el, stretch: true, flow: "block", parent_sizing: frame["sizing"],
                    decorator: lined }
          frame["children"] = [rich_text(el, kids, inner, "text", lined)]
          return frame
        end

        frame = box(el, ctx, name)
        mark_displaced(kids)
        kids, frozen = inline_layer(el, kids)
        # An image's pixels fill its frame, cropped as object-fit: cover (and fill) crop, contain fits.
        if el["image"]
          frame["image"] = { "data" => el.dig("image", "data").sub(%r{\Adata:image/[a-z+]+;base64,}, ""),
                             "scaleMode" => el.dig("image", "fit") == "contain" ? "FIT" : "FILL" }
        end
        # A hidden child (a closed panel, read open) takes no part in how its parent lays out.
        shown = kids.reject { |kid| kid["hidden"] }
        layout = frozen || layout(el, shown)
        frame["layout"] = layout
        scrolled(frame, el, layout) if el["scroll"] || overflowing?(el, shown)
        justified_lines(el, shown, layout)
        packed(frame, layout)
        gaps = layout.delete("gaps") || measured_gaps(el, shown, layout)
        edges = layout.delete("edges")
        bleed = layout.delete("bleed")
        hold = layout.delete("hold")
        child_ctx = { mode: layout["mode"], parent: el, stretch: layout.delete("stretch"), grid: layout["grid"],
                      flow: layout.delete("flow"), wrap: layout["wrap"], parent_sizing: frame["sizing"],
                      all_grow: all_grow?(shown), primary: layout["primary"], counter: layout["counter"],
                      alone: shown.length == 1, decorator: lined }
        # Block flow stacks in visual order (a table's caption can sit below its rows). A row of line items keeps
        # its text's place, before a badge set over its corner.
        if child_ctx[:flow] && kids.all? { |kid| kid["kind"] == "element" && !kid["row"] }
          kids = kids.sort_by.with_index do |kid, i|
            [kid.dig("rect", "y").to_f, i]
          end
        end
        frame["children"] = kids.map do |kid|
          node = if kid["kind"] == "text"
                   remember(text(kid, kid["owner"] || el, child_ctx, kid["role"] || "text"), kid["owner"] || el)
                 else
                   element(kid, child_ctx)
                 end
          node["grid"] = grid_position(kid, layout, el) if layout["mode"] == "GRID"
          # Out of the flow in CSS (a slider's thumb, a select's chevron): out of auto layout in Figma.
          node["absolute"] = true if kid["kind"] == "element" && out_of_flow?(kid)
          # An open overlay's panel: drawn outside the component, which does not clip it.
          if kid["portaled"]
            node["absolute"] = true
            node["overlay"] = true
          end
          # Pinned to the edges Chrome drew it against (a select's chevron, right and centered),
          # so it stays there when an instance is resized.
          # Only what CSS positions against this parent: a sticky cell is drawn against its scroller.
          pin = node["absolute"] && !node["overlay"] && kid.dig("style", "position") == "absolute" && pinned(kid, el)
          node["constraints"] = pin if pin
          # Out of auto layout nothing fills: a slider's range or a tooltip keeps the size Chrome gave it.
          if node["absolute"] && node["sizing"]
            node["sizing"] = node["sizing"].transform_values { |value| value == "FILL" ? "FIXED" : value }
          end
          node
        end
        at = hold && kids.index { |kid| kid.equal?(hold["kid"]) }
        held = at && frame["children"][at]
        wrap_side_margins(frame, kids, el) if layout["mode"] == "VERTICAL"
        place_bleeding(frame, bleed)
        add_spacers(frame, gaps, layout) if gaps
        add_edge_spacers(frame, edges, layout) if edges
        inset_frame(frame, el, held, hold, layout) if held
        keep_filling_children(frame)
        keep_filling_cells(frame)
        stretch_lone_row(frame)
        wrap_items(frame, kids, layout) if ctx.nil?
        wrap_content(frame, layout) if ctx.nil?
        keep_root_height(frame, el, layout) if ctx.nil?
        inset_background(frame, el)
        role = @roles[name]
        frame["slot"] = role[:slot] if role&.key?(:slot)
        texts = frame["children"].select { |child| child["type"] == "TEXT" }
        texts.first["property"] ||= role[:text] if role&.key?(:text) && texts.length == 1
        add_markers(frame, kids, child_ctx)
        frame
      end

      # A list item's bullet or number is drawn by CSS outside the item, with no element of its own: a text
      # out of auto layout in the list, where the walker measured Chrome's (Matt's pick "List markers",
      # 2026-12-10). Named "::marker", so the reverse writer leaves it to the list's CSS.
      def add_markers(frame, kids, ctx)
        kids.each do |kid|
          marker = kid["kind"] == "element" && kid["marker"]
          next unless marker

          owner = { "style" => marker["style"], "colors" => { "color" => marker["color"] }, "declared" => {} }
          run = { "text" => marker["text"], "lines" => 1, "rect" => marker["rect"] }
          node = text(run, owner, ctx, "::marker", by_value: true, decorator: nil)
          node["sizing"] = { "h" => "HUG", "v" => "HUG" }
          @lines&.delete(node)
          node["absolute"] = true
          frame["children"] << node
        end
      end

      # A frame that hugs an axis on which every child fills (a block wrapper around
      # a full-width menu) has nothing to size it in Figma, which collapses it and its
      # children to a pixel: there, the children keep the size Chrome gave them.
      # Where an absolute child sits in its parent, as Figma constraints: at the
      # end nearer to it, or centered; nil when it reaches outside or sits at the start.
      def pinned(kid, parent)
        box = kid["rect"]
        outer = parent["rect"]
        edges = lambda do |start, size, outer_start, outer_size|
          before = box[start] - outer[outer_start]
          after = (outer[outer_start] + outer[outer_size]) - (box[start] + box[size])
          return nil if before < -0.5 || after < -0.5

          if before > 0.5 && (before - after).abs <= 1 then "CENTER"
          elsif after < before then "MAX"
          else "MIN"
          end
        end
        h = edges.call("x", "w", "x", "w")
        v = edges.call("y", "h", "y", "h")
        return nil if h.nil? || v.nil? || (h == "MIN" && v == "MIN")

        { "h" => h, "v" => v }
      end

      def keep_filling_children(frame)
        flow = frame["children"].reject { |child| child["absolute"] || child["visible"] == false }

        %w[h v].each do |axis|
          next unless frame.dig("sizing", axis) == "HUG" && flow.all? { |child| child.dig("sizing", axis) == "FILL" }

          flow.each { |child| child["sizing"] = child["sizing"].merge(axis => "FIXED") }
        end
      end

      # The same inside a grid: a column that hugs what it holds, holding only children that fill
      # it (a Field's input, w-full in an auto column), has nothing to hug, and Figma shrinks it to
      # its children's smallest width; Chrome sizes it from the input's own width. They keep theirs.
      def keep_filling_cells(frame)
        grid = frame.dig("layout", "grid")
        return unless frame.dig("layout", "mode") == "GRID" && grid

        grid["columns"].each_with_index do |track, column|
          next unless track["type"] == "HUG"

          held = frame["children"].select do |child|
            !child["absolute"] && child["visible"] != false && child.dig("grid", "column") == column &&
              child.dig("grid", "columnSpan") == 1
          end
          next if held.empty? || held.any? { |child| child.dig("sizing", "h") != "FILL" }

          held.each { |child| child["sizing"] = child["sizing"].merge("h" => "FIXED") }
        end
      end

      # A grid of one row in a box of fixed height: Chrome stretches the row to the box (a
      # Questionnaire's actions, min-h-11, its 28 px button centred in 44), where a row that hugs
      # in Figma shrinks to its tallest child and the child goes to the top. The row fills instead.
      def stretch_lone_row(frame)
        grid = frame.dig("layout", "grid")
        return unless frame.dig("layout", "mode") == "GRID" && grid && grid["rows"].length == 1
        return unless frame.dig("sizing", "v") == "FIXED" && grid["rows"].first["type"] == "HUG"

        size = grid["rowSizes"].first.to_f
        held = frame["children"].reject { |child| child["absolute"] || child["visible"] == false }
        return if held.empty? || held.any? { |child| child["h"].to_f > size - 0.5 }

        grid["rows"] = [{ "type" => "FLEX", "value" => 1 }]
      end

      def remember(node, el)
        @built[node] ||= el if @built
        node
      end

      # Each node's path, and the element it was built from.
      def trace(node, path)
        @origins[path] = @built[node] if @built[node]
        Array(node["children"]).each_with_index do |child, index|
          trace(child, path.empty? ? index.to_s : "#{path}/#{index}")
        end
      end

      # In a flex row or column, the distance between consecutive children as
      # Chrome laid them out, when margins made it differ from the gap: the
      # smallest becomes the gap (negative if need be, which Figma allows) and
      # the rest become spacers. Nil when the gap alone accounts for it.
      def measured_gaps(el, kids, layout)
        return nil unless %w[VERTICAL HORIZONTAL].include?(layout["mode"]) && !layout["wrap"]

        # A layer out of the flow is passed over: a Sheet's close button, absolute in its panel, had
        # kept the footer's auto margin (694 px) from making a spacer, and the footer sat under the body.
        kids = kids.reject { |kid| kid["kind"] == "element" && out_of_flow?(kid) }
        return nil if el.dig("style", "flexDirection").to_s.end_with?("reverse")

        # A bare text run in a flex row is a flex item too (a menu trigger's label beside its chevron).
        spans = kids.map { |kid| flow_span(kid, el, layout["mode"]) }
        gaps = spans.each_cons(2).map { |before, after| (after[0] - before[0] - before[1]).round(2) }
        declared = layout.dig("gap", "value").to_f
        return nil if gaps.all? { |gap| (gap - declared).abs <= 0.5 }

        smallest = gaps.min
        layout["gap"] = { "value" => smallest }.merge(layout["gap"].slice("var").select do
          (smallest - declared).abs <= 0.5
        end)
        warn(el.dig("attrs", "data-slot") || el["tag"], "margins change the spacing between children: spacer layers")
        gaps
      end

      # Where a child starts along a stack, and how long it is. A text run down a column is its lines:
      # Chrome measures its glyphs, 2 px inside the 24 px line of a Dialog's body, whose gaps are even.
      # The half-leading above them is floored, as Chrome lays a line: Nova's 17 px glyphs on a 20 px
      # line sit 1 px down, not 1.5. Centred, the line read half a pixel high, the gap 15.5 while bound
      # to 16 in Figma, and a Sheet's footer landed 1.5 px low.
      def flow_span(kid, el, mode)
        start, size = mode == "VERTICAL" ? %w[y h] : %w[x w]
        at = kid.dig("rect", start).to_f
        length = kid.dig("rect", size).to_f
        return [at, length] unless mode == "VERTICAL" && kid["kind"] == "text"

        line = px((kid["owner"] || el).dig("style", "lineHeight")).to_f
        box = line * [kid["lines"].to_i, 1].max
        return [at, length] unless line.positive? && box > length

        [at - ((box - length) / 2.0).floor, box]
      end

      # Text mixed with inline elements (a link, code, strong in a paragraph)
      # flows as one text in CSS; stacked as separate layers it would not.
      def inline_run?(el, kids)
        return false unless %w[block list-item table-cell].include?(el.dig("style", "display"))
        return false unless kids.all? { |kid| kid["kind"] == "text" || inline_element?(kid) }
        return true if kids.any? { |kid| kid["kind"] == "text" } && kids.any? { |kid| kid["kind"] == "element" }

        # Under white-space: pre, a line of inline elements holding text is one text as well (a code line's
        # tokens and the spaces between them): as layers in a row, its indent and spaces were lost to one gap.
        preserved?(el) && kids.any? { |kid| kid["kind"] == "element" && texts?(kid) }
      end

      def preserved?(el)
        %w[pre pre-wrap break-spaces].include?(el.dig("style", "whiteSpace"))
      end

      def texts?(el)
        Array(el["children"]).any? { |kid| kid["kind"] == "text" || texts?(kid) }
      end

      def inline_element?(el)
        return false unless el.dig("style", "display") == "inline"
        return false if %w[svg input select textarea img].include?(el["tag"])
        return false if el.dig("attrs", "data-component")

        Array(el["children"]).all? { |kid| kid["kind"] == "text" || inline_element?(kid) }
      end

      # One text for an inline run, each inline element's look as a styled range.
      def rich_text(el, kids, ctx, name, lined)
        segments = []
        boxes = []
        # A line under or through an element is drawn under or through all it holds (a link's code).
        walk = lambda do |nodes, owner, decorator|
          nodes.each do |kid|
            if kid["kind"] == "text"
              segments << [kid, kid["owner"] || owner, decorator]
            else
              first = segments.length
              walk.call(Array(kid["children"]), kid, decoration(kid["style"] || {}) ? kid : decorator)
              boxes << [kid, first, segments.length - 1] if segments.length > first
            end
          end
        end
        walk.call(kids, el, nil)
        characters = +""
        spans = []
        previous = nil
        segments.each do |run, owner, decorator|
          characters << " " if !characters.empty? && (run["spaceBefore"] || previous&.dig("spaceAfter"))
          start = characters.length
          characters << run["text"]
          spans << [start, characters.length, owner, decorator]
          previous = run
        end
        line = px(el.dig("style", "lineHeight")).to_f
        lines = line.positive? ? (el.dig("rect", "h").to_f / line).round.clamp(1, 1000) : 1
        run = { "text" => characters, "lines" => lines, "rect" => el["rect"] }
        node = text(run, el, ctx, name, decorator: lined)
        ranges = spans.filter_map do |start, finish, owner, decorator|
          next if owner.equal?(el) && !decorator

          owner_line = owner.dig("style", "lineHeight")
          style = text_style(owner, px(owner.dig("style", "fontSize")).to_f, owner.dig("style", "fontWeight").to_i,
                             owner_line == "normal" ? nil : px(owner_line).to_f.round(2))
          fill = paint(owner, "color", owner.dig("colors", "color"))
          range = { "start" => start, "end" => finish }
          range["style"] = style if style != node["style"]
          range["fills"] = [fill] if fill && fill != node.dig("fills", 0)
          if decorator
            range["decoration"] = decoration(decorator["style"])
            look = underline_look(decorator["style"], owner)
            range["underline"] = look if look
          end
          range if range.length > 2
        end
        figures = Hash.new(0.0)
        segments.each_with_index { |(run, _, _), index| figure_spacing(run, spans[index][0], figures) }
        ranges.concat(box_spacing(el, spans, boxes, figures))
        node["ranges"] = ranges unless ranges.empty?
        # A run in another style can make the line taller than its owner's: no cap, nor a place.
        if ranges.any? { |range| range["style"] }
          node.delete("maxHeight")
          @lines&.delete(node)
        end
        node
      end

      # An inline box's margin, border and padding (inline code's padding) stand between its text and the
      # text beside it. Figma's text has no boxes, so they are letter spacing (Matt's pick "Space only",
      # 2026-12-10): the inset before a box after the character before it, the inset after it after its
      # last character, on top of the spacing the character's style has. Without it, every word after a
      # code span sat left of Chrome's and Markdown's paragraph broke at another word.
      def box_spacing(el, spans, boxes, extra = Hash.new(0.0))
        boxes.each do |box, first, last|
          style = box["style"]
          start = spans[first][0]
          extra[start - 1] += inset(style, "Left") if start.positive?
          extra[spans[last][1] - 1] += inset(style, "Right")
        end
        spacing_ranges(extra) { |at| spans.find { |start, finish, _| at >= start && at < finish }&.dig(2) || el }
      end

      # The spacing after each character given more room, on top of what its own style has (the owner the block
      # names for it).
      def spacing_ranges(extra)
        extra.sort.filter_map do |at, width|
          next if width.abs < 0.01

          letter = yield(at).dig("style", "letterSpacing")
          base = letter == "normal" ? 0.0 : px(letter).to_f
          { "start" => at, "end" => at + 1, "letterSpacing" => (base + width).round(2) }
        end
      end

      # Tabular figures, which Figma cannot set (Matt's pick "Tabular figures as spacing", 2026-12-11): each digit
      # as wide as Chrome draws it (the walker measures how much wider), half of what it lacks after the
      # character before it and half after it, as a figure sits centred in its width; one that starts its text
      # takes it all after. "Question 1 of 3" set " of 3" 2 px left of Chrome's without it.
      def figure_spacing(run, start, extra)
        Array(run["figures"]).each do |index, width|
          at = start + index
          if at.positive?
            extra[at - 1] += width / 2.0
            extra[at] += width / 2.0
          else
            extra[at] += width
          end
        end
        extra
      end

      def inset(style, side)
        %W[margin#{side} border#{side}Width padding#{side}].sum { |key| px(style[key]).to_f }
      end

      # Out of the flow: absolute or fixed, or sticky and drawn away from where the
      # flow put it (see mark_displaced).
      def out_of_flow?(kid)
        OUT_OF_FLOW.include?(kid.dig("style", "position")) || kid["displaced"]
      end

      # A sticky child drawn over an earlier sibling (a table's last column pinned to
      # the right of a table that scrolls sideways), or a child translated off its
      # place when it is its parent's only child (a switch's thumb, a progress bar's
      # indicator), sits where Chrome drew it, not where the flow would put it: out
      # of the flow, at its drawn place.
      def mark_displaced(kids)
        placed = []
        # Only a lone child is moved out for a translation: among siblings it would leave a hole.
        alone = kids.one? { |kid| kid["kind"] == "element" && !OUT_OF_FLOW.include?(kid.dig("style", "position")) }
        kids.each do |kid|
          next unless kid["kind"] == "element"

          sticky = kid.dig("style", "position") == "sticky" && placed.any? do |before|
            overlap?(before["rect"], kid["rect"])
          end
          kid["displaced"] = true if sticky || (alone && translated?(kid))
          placed << kid unless out_of_flow?(kid)
        end
      end

      # Moved off its place in the flow by a translation (a switch's thumb when on,
      # translate-x): drawn where Chrome drew it.
      def translated?(kid)
        moves = kid.dig("style", "translate").to_s.scan(/-?[\d.]+px/).map(&:to_f)
        matrix = kid.dig("style", "transform").to_s[/\Amatrix\(([^)]*)\)/, 1]
        moves += matrix.split(",").map(&:to_f).last(2) if matrix
        moves.any? { |move| move.abs > 0.5 }
      end

      def overlap?(one, other)
        one["x"] < other["x"] + other["w"] - 1 && other["x"] < one["x"] + one["w"] - 1 &&
          one["y"] < other["y"] + other["h"] - 1 && other["y"] < one["y"] + one["h"] - 1
      end

      # Whether every in-flow element child grows.
      def all_grow?(kids)
        flow = kids.select { |kid| kid["kind"] == "element" && !out_of_flow?(kid) }
        !flow.empty? && flow.all? { |kid| kid.dig("style", "flexGrow").to_f.positive? }
      end

      # Where block children sit at different distances, an invisible spacer
      # layer makes up each difference over the smallest gap.
      def add_spacers(frame, gaps, layout)
        base = layout.dig("gap", "value").to_f
        extras = gaps.map { |gap| (gap.to_f - base).round(2) }
        # A spacer sits between two gaps, so it is the extra less one gap. An extra
        # smaller than the gap needs a spacer smaller than nothing: then the frame's
        # gap goes to zero and every space is a spacer.
        if extras.any? { |extra| extra > 0.5 && extra < base - 0.5 }
          layout["gap"] = { "value" => 0 }
          spaces = gaps.map { |gap| gap.to_f.round(2) }
        else
          spaces = extras.map { |extra| [(extra - base).round(2), 0.01].max if extra > 0.5 }
        end
        out = []
        # Gaps are between in-flow children: a layer out of the flow takes no spacer.
        index = -1
        frame["children"].each do |node|
          out << node
          next if node["absolute"]

          index += 1
          extra = spaces[index]
          next unless index < gaps.length && extra

          across = layout["mode"] == "HORIZONTAL"
          out << { "type" => "FRAME", "name" => "spacer", "x" => 0, "y" => 0, "w" => across ? extra : 1,
                   "h" => across ? 1 : extra,
                   "sizing" => { "h" => "FIXED", "v" => "FIXED" }, "fills" => [], "clips" => false,
                   "layout" => { "mode" => "VERTICAL", "padding" => { "t" => 0, "r" => 0, "b" => 0, "l" => 0 } },
                   "children" => [] }
        end
        frame["children"] = out
      end

      # A first or last child's margin that stays inside its box (a table's caption keeps
      # its space below, within the table's border): how far the child sits from the box's
      # content edge, up to its margin. A margin that collapses through the box measures nothing.
      # An inline box sits on a line, whose strut can reach past it: all of that space counts
      # (Nova's Breadcrumb trigger, 20.28 px on a 20 px line of larger text, drawn a pixel down).
      def edge_margins(el, elements)
        pad = padding(el)
        border = stroke_widths(el)
        top = el.dig("rect", "y").to_f + pad["t"].to_f + border["t"]
        bottom = el.dig("rect", "y").to_f + el.dig("rect", "h").to_f - pad["b"].to_f - border["b"]
        first = elements.first
        last = elements.last
        lead = first.dig("rect", "y").to_f - top
        lead = [lead, px(first.dig("style", "marginTop")).to_f].min unless on_line?(el, first)
        trail = bottom - last.dig("rect", "y").to_f - last.dig("rect", "h").to_f
        trail = [trail, px(last.dig("style", "marginBottom")).to_f].min unless on_line?(el, last)
        edges = { "t" => lead.round(2), "b" => trail.round(2) }.select { |_, space| space > 0.5 }
        edges unless edges.empty?
      end

      # An atomic inline box (inline-flex, inline-block, inline-grid) on a line its box sets from
      # the top: its rect is its own box, where a plain inline element's is its text's, and a
      # table cell set middle or bottom places it by that (a Data Table's sort button, centred).
      def on_line?(el, kid)
        display = kid.dig("style", "display")
        return false unless INLINE.include?(display) && display != "inline"

        el.dig("style", "display") != "table-cell" || !%w[middle bottom].include?(el.dig("style", "verticalAlign"))
      end

      # Those margins as spacers at the stack's ends: less the gap the spacer brings with it.
      def add_edge_spacers(frame, edges, layout)
        gap = layout.dig("gap", "value").to_f
        spacer = lambda do |space|
          { "type" => "FRAME", "name" => "spacer", "x" => 0, "y" => 0, "w" => 1, "h" => (space - gap).round(2),
            "sizing" => { "h" => "FIXED", "v" => "FIXED" }, "fills" => [], "clips" => false,
            "layout" => { "mode" => "VERTICAL", "padding" => { "t" => 0, "r" => 0, "b" => 0, "l" => 0 } },
            "children" => [] }
        end
        frame["children"].unshift(spacer.call(edges["t"])) if edges["t"] && edges["t"] - gap > 0.5
        frame["children"].push(spacer.call(edges["b"])) if edges["b"] && edges["b"] - gap > 0.5
      end

      # A root taller than what it holds (a menu centered in a fixed band, say)
      # keeps Chrome's height instead of hugging; text counts at its line height.
      def keep_root_height(frame, el, layout)
        return unless frame.dig("sizing", "v") == "HUG" && %w[VERTICAL HORIZONTAL].include?(layout["mode"])

        flow = frame["children"].reject { |node| node["absolute"] }
        heights = flow.map { |node| node_height(node) }
        pad = layout["padding"]
        border = stroke_widths(el)
        content = if layout["mode"] == "VERTICAL"
                    heights.sum + (layout.dig("gap", "value").to_f * [flow.length - 1, 0].max)
                  else
                    heights.max.to_f
                  end
        content += pad["t"].to_f + pad["b"].to_f + border["t"] + border["b"]
        frame["sizing"]["v"] = "FIXED" if el.dig("rect", "h").to_f - content > 2
      end

      # A text layer is at least its line tall; a frame, with no text style, is its box.
      def node_height(node)
        [node["h"].to_f, @text_styles.dig(node["style"], "lineHeight").to_f].max
      end

      # A component's top layer cannot be a slot, so items that sit directly
      # under the root are gathered into a frame that is: laid out as the root
      # laid them out, so the picture does not change.
      def wrap_items(frame, kids, layout)
        key, role = @roles.find { |name, _| name.to_s.start_with?("items:") }
        return unless key && %w[VERTICAL HORIZONTAL].include?(layout["mode"])

        part = key.delete_prefix("items:")
        indices = kids.each_index.select { |index| kids[index].dig("attrs", "data-slot") == part }
        return if indices.empty?

        items = indices.map { |index| frame["children"][index] }
        left = items.map { |node| node["x"] }.min
        top = items.map { |node| node["y"] }.min
        wrapper = { "type" => "FRAME", "name" => role[:items], "slot" => role[:items], "x" => left, "y" => top,
                    "w" => items.map { |node| node["x"] + node["w"] }.max - left,
                    "h" => items.map { |node| node["y"] + node["h"] }.max - top,
                    "sizing" => { "h" => "FILL", "v" => "HUG" }, "fills" => [], "clips" => false,
                    "layout" => { "mode" => layout["mode"], "primary" => "MIN", "counter" => layout["counter"] || "MIN",
                                  "gap" => layout["gap"] || { "value" => 0 },
                                  "padding" => { "t" => 0, "r" => 0, "b" => 0, "l" => 0 } },
                    "children" => items }
        first = indices.first
        frame["children"] = frame["children"].each_with_index.reject { |_, index| indices.include?(index) }.map(&:first)
        frame["children"].insert(first, wrapper)
      end

      # Children that bleed past the content box across a stack (a sort button's -ml-3, every code
      # line's -mx-3): Figma has no negative margin, so the padding on that side gives way, as far as it
      # can. What it cannot give (8 px of padding under a 12 px bleed) is left in "bleed", for the one
      # child of a fixed box to be placed where Chrome drew it.
      def bleed_into_padding(el, elements, layout)
        left, right = content_box(el)
        reaches = elements.map { |kid| reach(kid) }
        offsets = { "l" => reaches.map { |from, _| from - left }, "r" => reaches.map { |_, to| right - to } }
        offsets.each do |side, each|
          next unless each.all? { |offset| offset < -0.5 } && each.max - each.min < 0.5

          give_way(layout, side, -each.max)
        end
      end

      # How far a child reaches across: its box, or past it on a side where its own children all bleed alike
      # by negative margins and it has no padding or border there to hold them. Code Block's lines, -mx-3,
      # reach past the code grid into the padding of the pre around it, and that padding gives way: kept, it
      # set every line 12 px right of Chrome's.
      def reach(kid)
        from = kid.dig("rect", "x").to_f
        to = from + kid.dig("rect", "w").to_f
        inner = Array(kid["children"]).select { |child| child["kind"] == "element" && !out_of_flow?(child) }
        return [from, to] if inner.empty?

        pad = padding(kid)
        border = stroke_widths(kid)
        lefts = inner.map { |child| child.dig("rect", "x").to_f }
        rights = inner.map { |child| child.dig("rect", "x").to_f + child.dig("rect", "w").to_f }
        edges = { "l" => ["marginLeft", lefts], "r" => ["marginRight", rights] }
        edges.each do |side, (margin, ends)|
          next unless pad[side].to_f.zero? && border[side].to_f.zero? && ends.max - ends.min < 0.5
          next unless inner.all? { |child| px(child.dig("style", margin)).to_f.negative? }

          from = [from, ends.min].min if side == "l"
          to = [to, ends.max].max if side == "r"
        end
        [from, to]
      end

      # A row's first or last child whose margin on its outer side is negative bleeds past the content
      # box the same way (a tag's remove button, -mr-0.5): the padding on that side gives way. Tag
      # Group's tags were each 2 px wider than Chrome's, and its three no longer fit on one line.
      def row_ends(el, kids, layout)
        return layout unless layout["mode"] == "HORIZONTAL" && !layout["wrap"]
        return layout if el.dig("style", "flexDirection").to_s.end_with?("reverse")

        flow = kids.reject { |kid| kid["kind"] == "element" && out_of_flow?(kid) }
        return layout if flow.empty?

        left, right = content_box(el)
        last = flow.last
        { "l" => [flow.first, "marginLeft", flow.first.dig("rect", "x").to_f - left],
          "r" => [last, "marginRight", right - last.dig("rect", "x").to_f - last.dig("rect", "w").to_f] }
          .each do |side, (kid, margin, offset)|
            next unless kid["kind"] == "element" && px(kid.dig("style", margin)).to_f.negative? && offset < -0.5

            give_way(layout, side, -offset)
          end
        layout
      end

      # A stack's first or last child whose margin on its outer side is negative bleeds past the content
      # box down the column the same way (a dialog's footer, -mb-4, its tint reaching the dialog's bottom
      # edge): the padding on that side gives way. Nova's Dialog and Alert Dialog were 16 px taller.
      def column_ends(el, kids, layout)
        return layout unless layout["mode"] == "VERTICAL"
        return layout if el.dig("style", "flexDirection").to_s.end_with?("reverse")

        flow = kids.reject { |kid| kid["kind"] == "element" && out_of_flow?(kid) }
        return layout if flow.empty?

        pad = padding(el)
        border = stroke_widths(el)
        top = el.dig("rect", "y").to_f + pad["t"].to_f + border["t"]
        bottom = el.dig("rect", "y").to_f + el.dig("rect", "h").to_f - pad["b"].to_f - border["b"]
        first = flow.first
        last = flow.last
        { "t" => [first, "marginTop", first.dig("rect", "y").to_f - top],
          "b" => [last, "marginBottom", bottom - last.dig("rect", "y").to_f - last.dig("rect", "h").to_f] }
          .each do |side, (kid, margin, offset)|
            next unless kid["kind"] == "element" && px(kid.dig("style", margin)).to_f.negative? && offset < -0.5

            give_way(layout, side, -offset)
          end
        hold_in(el, flow, layout)
        layout
      end

      # A stack's first or last child stretched past the content box on its sides, alone (Nova's dialog
      # footer, -mx-4, its tint reaching the dialog's edges): the side padding gives way to it, and the
      # children on the other side of it are held in by a frame the compiler makes (`inset_frame`), its
      # padding what was given, so they stay where Chrome drew them. Nova's footer had been 32 px narrower,
      # its right-aligned buttons 16 px left of Chrome's.
      def hold_in(el, flow, layout)
        bleeds = flow.map { |kid| side_bleed(el, kid) }
        ends = [0, flow.length - 1].select { |index| bleeds[index].values.any?(&:positive?) }
        return unless ends.length == 1

        index = ends.first
        return if bleeds.each_with_index.any? { |bleed, other| other != index && bleed.values.any?(&:positive?) }

        bleed = bleeds[index]
        pad = layout["padding"]
        left, right = content_box(el)
        return unless (flow[index].dig("rect", "w").to_f - (right - left) - bleed.values.sum).abs < 0.5
        return unless bleed.all? { |side, give| give <= pad[side].to_f + 0.5 }

        given = bleed.select { |_, give| give.positive? }
        vars = pad["vars"]&.slice(*given.keys)
        given.each { |side, give| give_way(layout, side, give) }
        layout["hold"] = { "kid" => flow[index], "padding" => bleed, "vars" => vars }
      end

      # How far a child reaches past its parent's content box on each side by a negative margin.
      def side_bleed(el, kid)
        left, right = content_box(el)
        rect = kid["rect"]
        { "l" => ["marginLeft", left - rect["x"].to_f],
          "r" => ["marginRight", rect["x"].to_f + rect["w"].to_f - right] }
          .transform_values do |(margin, past)|
            kid["kind"] == "element" && px(kid.dig("style", margin)).to_f.negative? && past > 0.5 ? past.round(2) : 0
          end
      end

      # The padding on one side gives way to a child bleeding into it, as far as it can; what it cannot
      # give is left in "bleed".
      def give_way(layout, side, give)
        pad = layout["padding"]
        taken = [give, pad[side].to_f].min
        pad[side] = (pad[side].to_f - taken).round(2)
        pad["vars"]&.delete(side)
        pad.delete("vars") if pad["vars"] && pad["vars"].empty?
        (layout["bleed"] ||= {})[side] = (give - taken).round(2) if give - taken > 0.5
      end

      # A box of fixed size whose one child bleeds further than its padding could give (Data Table's
      # sort button in its header cell): the child is placed where Chrome drew it, out of auto layout.
      def place_bleeding(frame, bleed)
        return unless bleed && frame["sizing"]&.values_at("h", "v")&.all?("FIXED")

        flowing = frame["children"].reject { |child| child["absolute"] }
        return unless flowing.length == 1

        child = flowing.first
        child["absolute"] = true
        child["sizing"] = child["sizing"].transform_values { |value| value == "FILL" ? "FIXED" : value }
      end

      # A background clipped to the padding box (bg-clip-padding under a transparent border: a filled
      # button in most themes) stops at the border in Chrome, where Figma fills under the stroke. It is
      # drawn by a layer inset by the border, its corners the border's inner ones, stretched with the box.
      def inset_background(frame, el)
        return unless %w[padding-box content-box].include?(el.dig("style", "backgroundClip"))

        border = stroke_widths(el)
        # The 1% fill a focus ring needs is no background (a ghost button's): only real fills are inset.
        fills = Array(frame["fills"]).reject { |fill| (fill["opacity"].to_f - 0.01).abs < 0.001 && !fill["var"] }
        return if border.values.all?(&:zero?) || fills.empty?

        width = (frame["w"] - border["l"] - border["r"]).round(2)
        height = (frame["h"] - border["t"] - border["b"]).round(2)
        back = { "type" => "FRAME", "name" => "background", "x" => frame["x"].to_f + border["l"],
                 "y" => frame["y"].to_f + border["t"], "w" => width, "h" => height,
                 "sizing" => { "h" => "FIXED", "v" => "FIXED" },
                 "fills" => fills, "clips" => false, "absolute" => true,
                 "constraints" => { "h" => "STRETCH", "v" => "STRETCH" },
                 "layout" => { "mode" => "VERTICAL", "padding" => { "t" => 0, "r" => 0, "b" => 0, "l" => 0 } },
                 "children" => [] }
        if frame["radius"]
          inner = { "tl" => %w[t l], "tr" => %w[t r], "br" => %w[b r], "bl" => %w[b l] }
          back["radius"] = frame["radius"].to_h do |corner, value|
            [corner, [value - border.values_at(*inner[corner]).max, 0].max.round(2)]
          end
        end
        # A spread shadow (a focus ring) still needs a fill on the frame to be drawn (see box).
        ring = Array(frame["effects"]).any? { |effect| effect["spread"].to_f != 0 }
        frame["fills"] = ring ? [{ "r" => 1.0, "g" => 1.0, "b" => 1.0, "opacity" => 0.01 }] : []
        frame["children"] = [back] + Array(frame["children"])
      end

      # A content block put straight into the root (a table's sections) is
      # gathered into a frame that is its Content slot, laid out as the root
      # laid it out, with the spacers between its elements; the root's own
      # markup stays outside it. Content interleaved with the root's own
      # markup is left as it is.
      def wrap_content(frame, layout)
        role = @roles["content:root"]
        return unless role && %w[VERTICAL HORIZONTAL].include?(layout["mode"])

        kids = frame["children"]
        marked = kids.each_index.select { |index| @built[kids[index]]&.dig("attrs", "data-figma-content") }
        return if marked.empty?

        run = (marked.first..marked.last).to_a
        return if run.any? { |index| !marked.include?(index) && kids[index]["name"] != "spacer" }

        items = run.map { |index| kids[index] }
        left = items.map { |node| node["x"] }.min
        top = items.map { |node| node["y"] }.min
        wrapper = { "type" => "FRAME", "name" => role[:content], "slot" => role[:content], "x" => left, "y" => top,
                    "w" => items.map { |node| node["x"] + node["w"] }.max - left,
                    "h" => items.map { |node| node["y"] + node["h"] }.max - top,
                    "sizing" => { "h" => "FILL", "v" => "HUG" }, "fills" => [], "clips" => false,
                    "layout" => { "mode" => layout["mode"], "primary" => "MIN", "counter" => layout["counter"] || "MIN",
                                  "gap" => layout["gap"] || { "value" => 0 },
                                  "padding" => { "t" => 0, "r" => 0, "b" => 0, "l" => 0 } },
                    "children" => items }
        frame["children"] = kids[0...run.first] + [wrapper] + kids[(run.last + 1)..]
      end

      # The path a nested component's data-component names, when the plan builds it.
      def nested_target(title)
        return nil if title == "icon"

        paths = @components.is_a?(Hash) ? @components.keys : @components
        paths.find { |path| path.split("/").last == title.tr("-", "_") }
      end

      # An element's children with display: contents ones dissolved into
      # it: their children join the element directly, each text run
      # remembering the element whose font and color it wears. A run of a
      # block's line items (see #inline_layer) was dissolved once already and
      # keeps the element it remembered.
      def flatten(el, owner = nil)
        Array(el["children"]).flat_map do |kid|
          if kid["kind"] == "element" && kid.dig("style", "display") == "contents"
            flatten(kid, kid).each do |inner|
              inner["role"] ||= kid.dig("attrs", "data-slot") if inner["kind"] == "text"
            end
          elsif kid["kind"] == "text"
            [kid.merge("owner" => owner || kid["owner"])]
          else
            [kid]
          end
        end
      end

      # Whether an element is only a run of text: no box of its own to draw.
      def plain?(el)
        style = el["style"]
        return false if %w[flex inline-flex grid inline-grid].include?(style["display"])
        return false if Color.parse(el.dig("colors", "backgroundColor")).to_h.fetch("a", 0).positive?
        return false if stroke_widths(el).values.any?(&:positive?)

        %w[paddingTop paddingRight paddingBottom paddingLeft].all? { |side| px(style[side]).to_f.zero? }
      end

      # The frame properties every element-backed node shares.
      def box(el, ctx, name)
        rect = el["rect"]
        node = { "type" => "FRAME", "name" => name, "x" => rect["x"].round(2), "y" => rect["y"].round(2),
                 "w" => rect["w"].round(2), "h" => rect["h"].round(2) }
        node["sizing"] = sizing(el, ctx)
        bind_dimensions(node, el)
        fill = paint(el, "background-color", el.dig("colors", "backgroundColor"))
        node["fills"] = fill ? [fill] : []
        image = el.dig("style", "backgroundImage").to_s
        warn(name, "a background image is not translated (#{image})") if image.start_with?("linear", "radial", "url")
        strokes(node, el)
        radius(node, el)
        effects = shadows(el.dig("style", "boxShadow"))
        node["effects"] = effects unless effects.empty?
        opacity = el.dig("style", "opacity").to_f
        node["opacity"] = opacity.round(3) if opacity < 1
        # A scroll container clips what overflows it, as hidden and clip do.
        node["clips"] = %w[hidden clip auto scroll].include?(el.dig("style", "overflowX")) ||
                        %w[hidden clip auto scroll].include?(el.dig("style", "overflowY"))
        # Figma draws a shadow's spread (a focus ring) only on a frame that clips its content and has a
        # fill (measured: either alone draws none): such a frame clips, and takes a 1% white fill if it has none.
        if Array(node["effects"]).any? { |effect| effect["spread"].to_f != 0 }
          node["clips"] = true
          node["fills"] = [{ "r" => 1.0, "g" => 1.0, "b" => 1.0, "opacity" => 0.01 }] if Array(node["fills"]).empty?
        end
        node
      end

      # --- layout -----------------------------------------------------------

      def layout(el, kids)
        # The row a block's line items were gathered into (see #inline_layer) was laid out with them.
        return el["row"] if el["row"]

        style = el["style"]
        case style["display"]
        when "flex", "inline-flex" then column_ends(el, kids, row_ends(el, kids, column_edges(el, kids, flex(el))))
        when "grid", "inline-grid" then column_ends(el, kids, grid(el, kids))
        when "table-row"
          { "mode" => "HORIZONTAL", "primary" => "MIN", "counter" => "MIN", "stretch" => true,
            "gap" => { "value" => 0 }, "padding" => padding(el) }
        when "table-cell" then cell(el, block(el, kids))
        else column_ends(el, kids, block(el, kids))
        end
      end

      # A table cell sets its content where its vertical-align says (middle, unless a
      # rule says otherwise): down the column of a stack, across a row of inline boxes.
      def cell(el, layout)
        align = { "middle" => "CENTER", "bottom" => "MAX" }.fetch(el.dig("style", "verticalAlign"), "MIN")
        unless align == "MIN" && layout["mode"] != "VERTICAL"
          layout[layout["mode"] == "VERTICAL" ? "primary" : "counter"] =
            align
        end
        layout
      end

      def flex(el)
        style = el["style"]
        vertical = style["flexDirection"].to_s.start_with?("column")
        main_gap = vertical ? "row-gap" : "column-gap"
        layout = { "mode" => vertical ? "VERTICAL" : "HORIZONTAL",
                   "primary" => JUSTIFY.fetch(position(style["justifyContent"]), "MIN"),
                   "counter" => ALIGN.fetch(position(style["alignItems"]), "MIN"),
                   "stretch" => %w[normal stretch].include?(style["alignItems"]),
                   "gap" => gap(el, main_gap) }
        if style["flexWrap"] == "wrap"
          layout["wrap"] = true
          layout["crossGap"] = gap(el, vertical ? "column-gap" : "row-gap")
        end
        layout.merge("padding" => padding(el))
      end

      # A flex column's first and last child keep their outer margins, as spacers, as a block's do
      # (Command's search field sits 4 px under the top of its box in most themes). A margin never
      # collapses through a flex box, so the space measured is the margin's.
      def column_edges(el, kids, layout)
        return layout unless layout["mode"] == "VERTICAL" && layout["primary"] == "MIN" && !layout["wrap"]
        return layout if el.dig("style", "flexDirection").to_s.end_with?("reverse")
        return layout unless kids.any? && kids.all? { |kid| kid["kind"] == "element" }

        elements = kids.reject { |kid| out_of_flow?(kid) }
        edges = edge_margins(el, elements) if elements.any?
        layout["edges"] = edges if edges
        layout
      end

      # A child stretched across a column but held in from its sides by its margins (Command's
      # search field, 4 px in from each side in most themes): Figma has no margin, so a frame the
      # compiler makes holds the child, its padding the margins, and the child still fills it.
      def wrap_side_margins(frame, kids, el)
        left, right = content_box(el)
        frame["children"] = frame["children"].each_with_index.map do |node, index|
          kid = kids[index]
          next node unless kid && kid["kind"] == "element" && !node["absolute"] && node.dig("sizing", "h") == "FILL"

          before = [kid.dig("rect", "x").to_f - left, px(kid.dig("style", "marginLeft")).to_f].min.round(2)
          after = [right - kid.dig("rect", "x").to_f - kid.dig("rect", "w").to_f,
                   px(kid.dig("style", "marginRight")).to_f].min.round(2)
          next node unless before > 0.5 || after > 0.5

          margin_frame(node, before.clamp(0, Float::INFINITY), after.clamp(0, Float::INFINITY))
        end
      end

      def margin_frame(node, left, right)
        { "type" => "FRAME", "name" => "margin", "x" => (node["x"].to_f - left).round(2), "y" => node["y"],
          "w" => (node["w"].to_f + left + right).round(2), "h" => node["h"],
          "sizing" => { "h" => "FILL", "v" => node.dig("sizing", "v") == "FILL" ? "FILL" : "HUG" },
          "fills" => [], "clips" => false,
          "layout" => { "mode" => "VERTICAL", "primary" => "MIN", "counter" => "MIN", "gap" => { "value" => 0 },
                        "padding" => { "t" => 0, "r" => right, "b" => 0, "l" => left } },
          "children" => [node] }
      end

      # The children on the other side of a stack's held end child (`hold_in`), gathered into a frame held
      # in by what the side padding gave, laid out as the stack laid them out. The spacer between them and
      # the held child stays outside, and what sits out of auto layout stays where it was.
      def inset_frame(frame, el, held, hold, layout)
        children = frame["children"]
        at = children.index { |child| child.equal?(held) }
        # The held child is the stack's first or its last (#hold_in). A spacer at either end is an end child's
        # outer margin (#add_edge_spacers), not one of the children: a header with a margin above it is still
        # the first, and the margin stays outside what is held in.
        edge = ->(index) { children[index]["name"] == "spacer" }
        flow = children.each_index.reject { |index| children[index]["absolute"] }
                       .drop_while(&edge).reverse.drop_while(&edge).reverse
        run = at == flow.last ? flow.select { |index| index < at } : flow.select { |index| index > at }
        beside = at == flow.last ? run.last : run.first
        run.delete(beside) if beside && children[beside]["name"] == "spacer"
        return if run.empty?

        items = run.map { |index| children[index] }
        shown = items.reject { |node| node["visible"] == false }
        # Positions are still the root's (`relativize` comes last): the frame spans the content box and
        # what the padding gave.
        left, right = content_box(el)
        left -= hold.dig("padding", "l")
        right += hold.dig("padding", "r")
        gap = layout["gap"]&.dup || { "value" => 0 }
        padding = { "t" => 0, "r" => hold.dig("padding", "r"), "b" => 0, "l" => hold.dig("padding", "l") }
        padding["vars"] = hold["vars"] if hold["vars"]&.any?
        inset = { "type" => "FRAME", "name" => "inset", "x" => left.round(2),
                  "y" => items.map { |node| node["y"].to_f }.min, "w" => (right - left).round(2),
                  "h" => (shown.sum { |node| node_height(node) } +
                          (gap["value"].to_f * [shown.length - 1, 0].max)).round(2),
                  "sizing" => { "h" => "FILL", "v" => "HUG" }, "fills" => [], "clips" => false,
                  "layout" => { "mode" => "VERTICAL", "primary" => "MIN", "counter" => layout["counter"] || "MIN",
                                "gap" => gap, "padding" => padding },
                  "children" => items }
        frame["children"] = children.each_with_index.reject { |_, index| run.include?(index) }.map(&:first)
        frame["children"].insert(run.first, inset)
      end

      # An alignment keyword without its overflow guard (Tailwind's items-end-safe is
      # "safe flex-end"; items-end computes to flow-end in this Chrome).
      def position(value)
        value.to_s.sub(/\A(?:un)?safe\s+/, "")
      end

      def grid(el, _kids)
        style = el["style"]
        columns = tracks(style["gridTemplateColumns"])
        rows = tracks(style["gridTemplateRows"])
        if columns.length <= 1
          return { "mode" => "VERTICAL", "primary" => "MIN", "counter" => "MIN", "stretch" => true,
                   "gap" => gap(el, "row-gap"), "padding" => padding(el) }
        end

        authored = Css.split(el.dig("declared", "grid-template-columns").to_s)
        sizes = columns.each_with_index.map do |size, index|
          track = authored[index].to_s
          if track.end_with?("fr") then { "type" => "FLEX", "value" => track.to_f }
          elsif track.start_with?("auto", "min-content", "max-content", "fit-content") then { "type" => "HUG" }
          else { "type" => "FIXED", "value" => size.round(2) }
          end
        end
        { "mode" => "GRID", "padding" => padding(el), "stretch" => true,
          "grid" => { "columns" => sizes, "rows" => rows.map { { "type" => "HUG" } },
                      "columnSizes" => columns, "rowSizes" => rows,
                      "columnGap" => gap(el, "column-gap"), "rowGap" => gap(el, "row-gap") } }
      end

      # Inline-level boxes in a block flow along lines: a row, wrapping when they
      # took more than one line, aligned as the text is.
      def inline_flow(el, elements)
        rows = elements.chunk_while do |before, after|
          (after.dig("rect",
                     "y") - before.dig("rect", "y")).abs < [before.dig("rect", "h"), after.dig("rect", "h")].min / 2.0
        end.to_a
        gaps = rows.flat_map do |row|
          row.each_cons(2).map do |before, after|
            after.dig("rect", "x") - (before.dig("rect", "x") + before.dig("rect", "w"))
          end
        end
        layout = { "mode" => "HORIZONTAL", "primary" => line_align(el), "counter" => "BASELINE",
                   "gap" => { "value" => (gaps.min || 0).round(2).clamp(0, Float::INFINITY) }, "padding" => padding(el) }
        if rows.length > 1
          layout["wrap"] = true
          below = rows.each_cons(2).map do |above, under|
            under.first.dig("rect", "y") - (above.first.dig("rect", "y") + above.first.dig("rect", "h"))
          end
          layout["crossGap"] = { "value" => below.min.round(2).clamp(0, Float::INFINITY) }
        end
        layout
      end

      # A block box: its block children stack, so it is a vertical stack
      # whose gap is the space between them.
      def block(el, kids)
        layout = { "mode" => "VERTICAL", "primary" => "MIN", "counter" => "MIN", "stretch" => true,
                   "flow" => "block", "padding" => padding(el) }
        # Only what is in the flow stacks: a fixed toast region or an absolute badge sits elsewhere.
        elements = kids.select { |kid| kid["kind"] == "element" && !out_of_flow?(kid) }
        boxes = kids.all? { |kid| kid["kind"] == "element" }
        # Measured in the order they are drawn, as boxes alone will be stacked (a caption written
        # first sits below its table's rows).
        elements = elements.sort_by.with_index { |kid, index| [kid.dig("rect", "y").to_f, index] }
        # Inline-level children (two links in a table cell) flow in a row, not a stack. Text among them is
        # gathered with them into a row of its own (#inline_layer).
        if boxes && elements.length > 1 && elements.all? { |kid| INLINE.include?(kid.dig("style", "display")) }
          return inline_flow(el, elements)
        end

        gaps = elements.each_cons(2).map do |above, below|
          below.dig("rect", "y") - (above.dig("rect", "y") + above.dig("rect", "h"))
        end
        unless gaps.empty?
          layout["gap"] = { "value" => gaps.min.round(2).clamp(0, Float::INFINITY) }
          # A spacer goes after a layer of the stack (#add_spacers), and a text among the boxes is one: there
          # the gaps are #measured_gaps', which counts it. The boxes' alone put each spacer a place early.
          if boxes && gaps.uniq.length > 1
            layout["gaps"] = gaps
            warn(el.dig("attrs", "data-slot") || el["tag"],
                 "uneven spacing between children: the smallest is the gap, the rest are spacer layers")
          end
        end
        layout["gap"] ||= { "value" => 0 }
        edges = edge_margins(el, elements) if elements.any? && boxes
        layout["edges"] = edges if edges
        # Every child centered in the content box (mx-auto columns): the column centers them.
        left, right = content_box(el)
        centered = elements.any? && elements.all? do |kid|
          before = kid.dig("rect", "x").to_f - left
          after = right - kid.dig("rect", "x").to_f - kid.dig("rect", "w").to_f
          before > 0.5 && (before - after).abs < 1
        end
        layout["counter"] = "CENTER" if centered
        # Inline-level children a right-aligned block puts against its right edge (a table cell's link):
        # the column aligns them right. Only where text-align says so: a long code line reaches the
        # edge too, and is not right-aligned.
        flush_right = %w[right end].include?(el.dig("style", "textAlign")) && elements.any? && elements.all? do |kid|
          next false unless INLINE.include?(kid.dig("style", "display"))

          before = kid.dig("rect", "x").to_f - left
          after = right - kid.dig("rect", "x").to_f - kid.dig("rect", "w").to_f
          before > 0.5 && after.abs < 0.5
        end
        layout["counter"] = "MAX" if flush_right && !centered
        bleed_into_padding(el, elements, layout) if elements.any?
        layout
      end

      # Where a line's items go along it, as text-align says.
      def line_align(el)
        { "center" => "CENTER", "right" => "MAX", "end" => "MAX" }.fetch(el.dig("style", "textAlign"), "MIN")
      end

      # Text runs and inline boxes that share a block's lines (a label and its tags, an icon in a sentence) flow
      # as Chrome laid them out (Matt's "Inline comes back inline", decision 61). Stacked, each box had sat under
      # the text, a gap less than nothing apart. Where every break falls between whole items they are a row of
      # their own, a layer named "::inline" in the block, which the reverse writer joins back into one paragraph
      # (see #inline_row); otherwise each line holding a box is a row (see #line_layers). The kids, with those
      # in the place of the items, and the layout of a block frozen as Chrome drew it; as they were, and nil,
      # where no line holds both.
      def inline_layer(el, kids)
        return [kids, nil] if el["row"] || LAID_OUT.include?(el.dig("style", "display"))

        # A line break draws nothing (where it broke a line, Figma's wrapping does not, and no row is made), and a
        # float stands beside the lines.
        flow = kids.reject { |kid| kid["hidden"] || out_of_flow?(kid) }
        items = flow.reject { |kid| kid["tag"] == "br" || floated?(kid) }
        boxes = items.reject { |kid| text_item?(kid) }
        return [kids, nil] if boxes.empty? || boxes.length == items.length
        return [kids, nil] unless boxes.all? { |kid| INLINE.include?(kid.dig("style", "display")) }

        whole = flow.none? { |kid| floated?(kid) } && items.none? { |kid| text_item?(kid) && broken?(kid) }
        lines = whole && chrome_lines(items)
        row = lines && inline_row(el, items, lines)
        layers, frozen = row ? [[row], nil] : line_layers(el, items, flow)
        kept = kids.flat_map do |kid|
          next [kid] unless flow.any? { |item| item.equal?(kid) }

          kid.equal?(flow.first) ? layers : []
        end
        [kept, frozen]
      end

      # A capture from before the walker read floats has none.
      def floated?(kid)
        ![nil, "none"].include?(kid.dig("style", "float"))
      end

      # A run of text, or an inline element holding text alone (a strong, a link): a piece of the line's text.
      def text_item?(kid)
        kid["kind"] == "text" || (inline_element?(kid) && texts?(kid))
      end

      # A text item Chrome broke across lines, or whose runs it drew in no reading order.
      def broken?(item)
        runs = item["kind"] == "text" ? [item] : text_runs(item)
        lines = chrome_lines(runs)
        runs.any? { |run| run["lines"].to_i > 1 } || lines.nil? || lines.length > 1
      end

      # Items in reading order, gathered into the lines Chrome drew: one follows another on its line while they
      # overlap by more than half the shorter, so a 36 px button is on the line of its 17 px text, whose tops are
      # more than half a line apart. Nil when the order is not one line after another, left to right: each item
      # to the right of the one before it on its line, or below it, starting the next.
      def chrome_lines(items)
        ordered = items.each_cons(2).all? do |before, after|
          axis = same_line?(before["rect"], after["rect"]) ? "x" : "y"
          after.dig("rect", axis) > before.dig("rect", axis)
        end
        items.chunk_while { |before, after| same_line?(before["rect"], after["rect"]) }.to_a if ordered
      end

      # The row the items of a block's lines make, as an element of facts (#layout takes its layout as it is),
      # over the block's content box. The spaces between items: where every pair on a line is a space apart
      # (a label and its tags), the row's gap is that space, measured between two items no space of a run's own
      # stands between, and a run's own space at an edge comes off its box. Where every pair touches, a run keeps
      # the spaces Chrome drew at its edges as characters and the row has no gap. Either way it wraps, when
      # Figma's wrapping at Chrome's widths and at the widths Figma rounds a text up to puts every item on its
      # line. Otherwise a single line is a row that does not wrap, its uneven spaces spacers, and more lines
      # are no row.
      def inline_row(el, items, lines)
        # The lines are the items in order, so each item's line is counted off them.
        chrome = lines.each_with_index.flat_map { |line, index| [index] * line.length }
        pairs = chrome.each_cons(2).map { |above, below| above == below }
        # A space a run ends with is drawn in its box before what follows on its line; at a line's end it hangs,
        # outside the box. One a run begins with is drawn after a box on its line, never after a space.
        trail = pairs.map.with_index { |pair, index| pair && edge_space(items[index], "spaceAfter") }
        lead = pairs.map.with_index do |pair, index|
          pair && !trail[index] && edge_space(items[index + 1], "spaceBefore")
        end
        gaps = items.each_cons(2).map do |before, after|
          after.dig("rect", "x") - before.dig("rect", "x") - before.dig("rect", "w")
        end
        between = pairs.each_index.select { |index| pairs[index] }
        # The space between two items no run's own space stands between (two tags, a whitespace the walker
        # drops), when it is about a space wide: at most half the block's font size.
        bare = between.reject { |index| trail[index] || lead[index] }.map { |index| gaps[index] }
        space = bare.min
        trim = space && space > 0.5 && space <= px(el.dig("style", "fontSize")).to_f / 2 ? space : 0.0
        even = between.all? { |index| (gaps[index] + (trail[index] || lead[index] ? trim : 0) - trim).abs <= 0.5 }
        trim = 0.0 unless even
        # A run the block holds itself is set in its font; only a run's owner is read (an element's own style is
        # its own).
        placed = items.each_with_index.map do |item, index|
          item = item.merge("owner" => el) unless item["owner"]
          spaced(item, index.positive? && lead[index - 1], trail[index], trim)
        end
        left, right = content_box(el)
        layout = { "mode" => "HORIZONTAL", "primary" => line_align(el), "counter" => "BASELINE",
                   "gap" => { "value" => trim.round(2) }, "padding" => { "t" => 0, "r" => 0, "b" => 0, "l" => 0 } }
        widths = placed.map { |item| item.dig("rect", "w") }
        # Figma draws a hugging text a whole pixel wide: up from a little past Chrome's width, or down to it where
        # a layer follows on its line (see #hug_widths).
        low = widths.each_with_index.map do |width, index|
          text_item?(placed[index]) && pairs[index] ? width.floor : width
        end
        high = widths.map { |width| (width + HUG_MARGIN).ceil }
        # Over more lines its gap must be the space Chrome drew between two items on one: none measured, the
        # row's wrapping could not be checked, nor the space at a break written back.
        if even && (trim.positive? || lines.length == 1) &&
           [widths, low, high].all? { |drawn| wraps_alike?(drawn, trim, right - left, chrome) }
          layout["wrap"] = true
          layout["crossGap"] = { "value" => line_gap_across(lines, el) }
        elsif lines.length > 1
          return nil
        elsif !even
          layout["gap"] = { "value" => between.map { |index| gaps[index] }.min.round(2).clamp(0, Float::INFINITY) }
        end
        pad = padding(el)
        border = stroke_widths(el)
        top = el.dig("rect", "y") + pad["t"] + border["t"]
        bottom = el.dig("rect", "y") + el.dig("rect", "h") - pad["b"] - border["b"]
        line_layer(el, "::inline", placed, { "x" => left, "y" => top, "w" => right - left, "h" => bottom - top },
                   "row" => layout)
      end

      # A block's line items where a run breaks across lines beside a box (a sentence citing its sources), or
      # whose breaks Figma's wrapping would not make, as Chrome set them (Matt's "Option B", decision 61): each
      # line holding a box a row of its own, "::line", that does not wrap, the text between two boxes one text
      # with its spaces as characters; each stretch of lines with no box one text, which wraps as Chrome's did.
      # The layers, and nil; or, where the lines cannot be trusted, the items as Chrome placed them (a broken
      # run's lines each where Chrome drew it) and the layout of a frame with none, which keeps them there.
      def line_layers(el, items, flow)
        leaves = items.flat_map { |item| leaves_of(item) }
        reason = unsettled(el, items, flow)
        lines = reason ? nil : chrome_lines(leaves.map(&:first))
        return frozen(el, flow, reason || "lines out of reading order") unless lines

        # Each leaf's inline elements, by the leaf itself: two runs alike are still two.
        chain_of = {}.compare_by_identity
        leaves.each { |leaf, chain| chain_of[leaf] = chain }
        lines = spelled(lines, chain_of)
        bands = line_bands(lines, el)
        left, right = content_box(el)
        groups = lines.each_index.slice_when do |above, below|
          boxed?(lines[above]) || boxed?(lines[below])
        end
        layers = groups.map do |indices|
          leaves = indices.flat_map { |index| lines[index] }
          parts = nested(leaves.map { |leaf| [leaf, chain_of[leaf]] })
          # A stretch takes the block's width and the lines between the rows above and below it, as a row does:
          # the column stacks them with nothing between, and its text's alignment sets its lines as Chrome's.
          span = { "x" => left, "y" => bands[indices.first], "w" => right - left,
                   "h" => bands[indices.last + 1] - bands[indices.first] }
          boxed?(leaves) ? line_row(el, parts, span) : joined(el, parts, span)
        end
        [layers, nil]
      end

      # Why a block's lines cannot be set as rows: nil when they can.
      def unsettled(el, items, flow)
        return "right-to-left text" if el.dig("style", "direction") == "rtl"
        return "a float" if flow.any? { |kid| floated?(kid) }

        runs = items.flat_map { |item| item["kind"] == "text" ? [item] : text_runs(item) }
        broken = runs.select { |run| run["lines"].to_i > 1 }
        return "a run without each line's text: recapture" if broken.any? { |run| run["pieces"].nil? }

        "a run whose lines do not match its text" unless broken.all? do |run|
          [run["pieces"].length, Array(run["lineRects"]).length].all?(run["lines"].to_i)
        end
      end

      # The block frozen as Chrome drew it: each item where Chrome placed it, a broken run's lines each where
      # Chrome drew it, in a frame of no auto layout.
      def frozen(el, flow, reason)
        warn(el.dig("attrs", "data-slot") || el["tag"], "its lines are kept where Chrome drew them (#{reason})")
        placed = flow.reject { |kid| kid["tag"] == "br" }.flat_map { |kid| pieces_of(kid) || [kid] }
        [placed, { "mode" => "NONE", "primary" => "MIN", "counter" => "MIN", "gap" => { "value" => 0 },
                   "padding" => padding(el) }]
      end

      # An item's leaves in reading order, each with the inline elements around it (a strong, a link): a box, or
      # a run on one line (a piece of a broken one, see #pieces_of).
      def leaves_of(item, chain = [])
        return (pieces_of(item) || [item]).map { |piece| [piece, chain] } if item["kind"] == "text"
        return [[item, chain]] unless text_item?(item)

        Array(item["children"]).flat_map { |child| leaves_of(child, chain + [item]) }
      end

      # A run as Chrome set it on its lines: a run for each line's text, in that line's box, remembering the run
      # it is a piece of; nil for one whose lines the capture did not read (the walker reads them only for a run
      # over more than one line beside a box), or read wrongly. Each piece's figures would count from the run's
      # start: it has none.
      def pieces_of(run)
        pieces = run["pieces"]
        return nil unless pieces && pieces.length == Array(run["lineRects"]).length

        pieces.zip(run["lineRects"]).map do |text, rect|
          run.except("pieces", "lineRects", "figures").merge("text" => text, "rect" => rect, "lines" => 1,
                                                             "spaceBefore" => false, "spaceAfter" => false,
                                                             "piece_of" => run)
        end
      end

      def boxed?(line)
        line.any? { |leaf| leaf["kind"] == "element" }
      end

      # Each line's runs with the spaces Chrome drew at their edges as characters, as a line's items stand
      # nothing apart: a space at a line's start is not drawn, nor one CSS collapsed into the space before it,
      # nor one at the block's end. One at the start of a line after a box hangs at the end of the box's line:
      # it stays there, a text of one space, so the paragraph written back keeps it. A run left with no
      # characters is dropped.
      def spelled(lines, chain_of)
        [nil, *lines].each_cons(2) do |above, line|
          line.each_with_index do |leaf, index|
            next unless leaf["kind"] == "text"

            last = line.equal?(lines.last) && index == line.length - 1
            text = "#{" " if leaf["spaceBefore"]}#{leaf["text"]}#{" " if leaf["spaceAfter"]}"
            text = text.rstrip if last
            before = index.positive? ? line[index - 1] : nil
            if text.start_with?(" ") && (before.nil? || before["text"].to_s.end_with?(" "))
              text = text[1..]
              hang(above, leaf, chain_of) if above && before.nil?
            end
            line[index] = leaf.merge("text" => text, "spaceBefore" => false, "spaceAfter" => false)
            chain_of[line[index]] = chain_of[leaf]
          end
          # A run of nothing but spaces is gone; a box has no text.
          line.reject! { |leaf| leaf["text"]&.empty? }
        end
        lines
      end

      # The space at a break kept at the end of the line before, unless that line ends with one: a text of one
      # space after its last item, in the font of the run it came from (not a strong's before it).
      def hang(line, leaf, chain_of)
        last = line.last
        return if last["kind"] == "text" && last["text"].end_with?(" ")

        rect = last["rect"]
        space = leaf.merge("text" => " ", "rect" => rect.merge("x" => rect["x"] + rect["w"], "w" => 0))
        line << space
        chain_of[space] = chain_of[leaf]
      end

      # Where each line starts down the block and where the last ends: line boxes stack with nothing between,
      # so two lines meet halfway between the last of one and the first of the next (a text's line is its
      # line-height, a box its own).
      def line_bands(lines, el)
        spans = lines.map do |line|
          ends = line.map do |leaf|
            at, length = flow_span(leaf, el, "VERTICAL")
            [at, at + length]
          end
          [ends.map(&:first).min, ends.map(&:last).max]
        end
        inner = spans.each_cons(2).map { |(_, bottom), (top, _)| ((bottom + top) / 2.0).round(2) }
        [spans.first.first, *inner, spans.last.last]
      end

      # Leaves back into what they came from: the pieces of one run side by side in one run again, each in a
      # copy of the inline elements around it (rich text reads each run's elements, not which runs share one).
      # A copy spans what it holds across its line; down the lines its text is set by the layer holding it (see
      # #joined).
      def nested(leaves)
        leaves.chunk_while { |(one, _), (other, _)| one["piece_of"]&.equal?(other["piece_of"]) }.map do |group|
          run = group.map(&:first).reduce do |one, other|
            one.merge("text" => one["text"] + other["text"], "rect" => across(one["rect"], [one, other]))
          end
          group.dig(0, 1).reverse.reduce(run) do |inner, outer|
            outer.merge("children" => [inner], "rect" => across(outer["rect"], [inner]))
          end
        end
      end

      # A box from the left of the leftmost of these to the right of the rightmost.
      def across(rect, nodes)
        left = nodes.map { |node| node.dig("rect", "x") }.min
        rect.merge("x" => left, "w" => nodes.map { |node| node.dig("rect", "x") + node.dig("rect", "w") }.max - left)
      end

      # A line holding a box, as a row that does not wrap: the text between two boxes one text, a space Chrome
      # drew between two items where no run holds one (a whitespace the walker drops) a spacer.
      def line_row(el, parts, span)
        items = parts.chunk { |part| text_item?(part) || :_alone }.flat_map do |kind, group|
          kind == :_alone ? group : [joined(el, group, across(span, group))]
        end
        # The spaces between its items are measured here: a layer's own measuring would take them for margins.
        gaps = items.each_cons(2).map do |before, after|
          (after.dig("rect", "x") - before.dig("rect", "x") - before.dig("rect", "w")).round(2)
        end
        layout = { "mode" => "HORIZONTAL", "primary" => line_align(el), "counter" => "BASELINE",
                   "gap" => { "value" => 0 }, "padding" => { "t" => 0, "r" => 0, "b" => 0, "l" => 0 }, "gaps" => gaps }
        line_layer(el, "::line", items, span, "row" => layout)
      end

      # Runs and the inline elements around them, between two boxes on a line or over a stretch of lines with
      # none, as one text in this box (see #built_element). It is the block's text, and says so in a warning
      # about its paint, as a loose run of the block does.
      def joined(el, parts, rect)
        line_layer(el, el["tag"], parts, rect, "joined" => true)
      end

      # An element of facts the compiler makes among a block's lines: set in the block's text style, drawing no
      # box of its own.
      def line_layer(el, tag, children, rect, extra)
        { "kind" => "element", "tag" => tag, "attrs" => {}, "children" => children, "rect" => rect,
          "style" => el["style"].merge(ROW_STYLE),
          "declared" => el["declared"].to_h.select { |property, _| property.match?(ROW_DECLARED) },
          "colors" => el["colors"].to_h.slice("color") }.merge(extra)
      end

      # Whether the text item has a space at that edge ("spaceBefore" or "spaceAfter"): its run's, or the run
      # at that edge of an element.
      def edge_space(item, key)
        return item[key] == true if item["kind"] == "text"

        # A box draws the spaces it holds inside it: a tag's template writes its label between line breaks, and
        # those are not the line's.
        edge = key == "spaceBefore" ? Array(item["children"]).first : Array(item["children"]).last
        inline_element?(item) && !edge.nil? && edge_space(edge, key)
      end

      # A line item with the spaces Chrome drew at its edges: characters of its text, or, given the row's gap
      # that stands for them (trim), taken off its box.
      def spaced(item, lead, trail, trim)
        return item unless lead || trail

        rect = item["rect"].merge("x" => (item.dig("rect", "x") + (lead ? trim : 0)).round(2),
                                  "w" => (item.dig("rect", "w") - ([lead, trail].count(true) * trim)).round(2))
        if item["kind"] == "text"
          text = item["text"]
          text = "#{" " if lead}#{text}#{" " if trail}" unless trim.positive?
          return item.merge("text" => text, "rect" => rect)
        end

        # Only an inline element holding text has a space at an edge (see #edge_space): its first and last runs.
        kids = Array(item["children"]).dup
        kids[0] = spaced(kids[0], lead, false, trim)
        kids[-1] = spaced(kids[-1], false, trail, trim)
        item.merge("rect" => rect, "children" => kids)
      end

      # Whether Figma's wrapping (each item on the line it fits on, at these widths and this gap) puts every
      # item on the line Chrome did.
      def wraps_alike?(widths, gap, room, chrome)
        line = 0
        used = nil
        widths.zip(chrome).all? do |width, wanted|
          if used && used + gap + width > room + 0.01
            line += 1
            used = nil
          end
          used = used ? used + gap + width : width
          line == wanted
        end
      end

      # The space between the lines of a wrapping row: from the bottom of one line's tallest layer (a text's is
      # its line) to the top of the next's, the least of them.
      def line_gap_across(lines, el)
        spans = lines.map do |line|
          ends = line.map do |item|
            # A text element's box is its glyphs', as a run's is: its line is what it takes.
            run = item["kind"] == "element" ? { "kind" => "text", "rect" => item["rect"], "owner" => item } : item
            at, length = text_item?(item) ? flow_span(run, el, "VERTICAL") : item["rect"].values_at("y", "h")
            [at, at + length]
          end
          [ends.map(&:first).min, ends.map(&:last).max]
        end
        gaps = spans.each_cons(2).map { |(_, bottom), (top, _)| top - bottom }
        (gaps.min || 0).round(2).clamp(0, Float::INFINITY)
      end

      # A grid child's row and column, read from where Chrome placed it.
      # Boxes are relative to the component's root, so the grid's own corner
      # (and its border and padding) come off before a child's cell is found.
      def grid_position(kid, layout, parent)
        grid = layout["grid"]
        rect = kid["rect"] || {}
        pad = layout["padding"]
        border = stroke_widths(parent)
        left = rect["x"].to_f - parent.dig("rect", "x").to_f - pad["l"] - border["l"]
        top = rect["y"].to_f - parent.dig("rect", "y").to_f - pad["t"] - border["t"]
        column_gap = grid["columnGap"]["value"]
        row_gap = grid["rowGap"]["value"]
        column = locate(left, grid["columnSizes"], column_gap)
        row = locate(top, grid["rowSizes"], row_gap)
        place = { "row" => row, "column" => column,
                  "rowSpan" => locate(top + rect["h"].to_f - 1, grid["rowSizes"], row_gap) - row + 1,
                  "columnSpan" => locate(left + rect["w"].to_f - 1, grid["columnSizes"], column_gap) - column + 1 }
        # Where it sits in its cell (items-center: a label centered on its input's row).
        vertical = cell_align(top, rect["h"].to_f, grid["rowSizes"], row_gap, row, place["rowSpan"])
        horizontal = cell_align(left, rect["w"].to_f, grid["columnSizes"], column_gap, column, place["columnSpan"])
        place["vAlign"] = vertical if vertical
        place["hAlign"] = horizontal if horizontal
        place
      end

      # CENTER or MAX when a child shorter (or narrower) than its cell sits
      # in its middle or at its end; nil at its start, where Figma puts it.
      def cell_align(offset, size, sizes, gap, index, span)
        start = sizes.first(index).sum + (gap * index)
        extent = sizes[index, span].to_a.sum + (gap * (span - 1))
        free = extent - size
        return nil if free <= 1

        into = offset - start
        if (into - (free / 2)).abs <= 1 then "CENTER"
        elsif (into - free).abs <= 1 then "MAX"
        end
      end

      # A one-line cap (see #text) stays only where the text's height moves another layer. A
      # label centred in a fixed-height row (a Button's) moves nothing: there the exact height
      # only shifts it a quarter pixel, against how Chrome rounds a text's position.
      def release_caps(node, ancestors)
        Array(node["children"]).each { |child| release_caps(child, ancestors + [node]) }
        node.delete("maxHeight") if node["maxHeight"] && !moves_others?(node, ancestors)
      end

      # Whether a layer's height reaches another: one after it in a column (or every one, when
      # the column centres them), or the hugging parent it is the tallest in, when that parent's
      # own height reaches another. The root's height is the component's.
      def moves_others?(node, ancestors)
        parent = ancestors.last
        return true unless parent
        return false if node["absolute"]

        layout = parent["layout"] || {}
        flow = Array(parent["children"]).reject { |kid| kid["absolute"] || kid["visible"] == false }
        hugs = parent.dig("sizing", "v") == "HUG"
        case layout["mode"]
        when "VERTICAL"
          return true unless flow.last.equal?(node)
          return moves_others?(parent, ancestors[0...-1]) if hugs

          !["MIN", nil].include?(layout["primary"])
        when "HORIZONTAL"
          return true if layout["wrap"]
          return false unless hugs

          own = node["type"] == "TEXT" ? node["maxHeight"].to_f.ceil : node["h"].to_f
          return false if flow.any? { |kid| !kid.equal?(node) && kid["type"] != "TEXT" && kid["h"].to_f >= own }

          moves_others?(parent, ancestors[0...-1])
        else
          false
        end
      end

      # Chrome draws a text at its box's position rounded half up to a whole CSS pixel (a line
      # at 33.5 is drawn at 34, one at 36.25 at 36) and a box's edges the same way (a Bubble
      # 40.75 px tall is drawn 41, a box at 82.5 from 83): the capture's scale is emulated. Figma
      # draws both where their boxes are. A one-line text's box is the free choice: as much
      # taller or shorter than its line as puts the layer after it where Chrome draws that layer
      # (its first text, or its top edge when it holds none). Going down from the root each layer
      # learns how far from its measured place it sits; a text's box stays open until what
      # follows it is known, and a column hands its last one up, so a section's last line places
      # the section after it (a Fieldset's hint places its fields, an Empty's description its
      # button). A column centred in a row moves by half what its height does, so its last box
      # also places its first text (an Attachment's name at 11.25, drawn at 11). An end nothing
      # follows makes a drawn box's edge land on the whole pixel, and the component itself ends
      # where Chrome's does. A label alone in a row keeps its box (see #release_caps): centred,
      # it moves nothing else.
      def place_texts(tree, top)
        @top = top
        @first_texts = {}.compare_by_identity
        close_end(settle(tree, 0), 0)
      end

      # A layer placed at an offset (Figma's position less Chrome's measured one): its end, as
      # [the text whose box is still open, that text's offset, a drawn box's bottom it makes]
      # or, when its end is fixed, [nil, the end's offset, nil].
      def settle(node, offset, quiet: true)
        return [node, offset, nil] if node["type"] == "TEXT" && carries?(node)
        return [nil, offset, nil] unless node["type"] == "FRAME" && node["layout"]

        flow = in_flow(node)
        hugs = node.dig("sizing", "v") == "HUG"
        layout = node["layout"]
        ending =
          if layout["mode"] == "VERTICAL" && (hugs || ["MIN", nil].include?(layout["primary"])) && !layout["wrap"]
            settle_column(node, flow, offset, quiet)
          elsif layout["mode"] == "HORIZONTAL"
            settle_row(node, flow, offset, hugs, quiet)
          elsif layout["mode"] == "GRID" && hugs && hugging_rows?(layout["grid"])
            settle_grid(layout["grid"], flow, offset)
          else
            flow.each { |kid| close_end(settle(kid, offset, quiet: false), offset, snap: false, keep: true) }
            nil
          end
        # A panel laid over the rest (a Popover's, a Dialog's) keeps its height: one pinned to the
        # bottom or centred would move its top with it.
        Array(node["children"]).each do |kid|
          close_end(settle(kid, offset), offset, snap: false) if kid["absolute"] && kid["visible"] != false
        end
        return [nil, offset, nil] unless ending
        return close_end(ending, offset, snap: false, keep: true) && [nil, offset, nil] unless hugs
        return ending if ending[2] || !ending[0] || !drawn?(node)

        # Measured as every position is, from the page: #close_end reads its rounding from the component's top.
        [ending[0], ending[1], (node["y"].to_f + node["h"].to_f).round(3)]
      end

      # A column's layers in turn: each one after an open text box is placed where Chrome draws
      # it, and so is one after a margin's spacer, which takes the difference (a Markdown's table
      # after its code block, whose fixed lines hold no text box: drawn from 268, it sat at
      # 268.75), unless it is the column's last and its end cannot be held (a Table's caption,
      # centred across the table: moved, it made the table taller than Chrome's); the others
      # where the layer before them ends. Only texts after a layer (here and in the columns it
      # sits in) leave it quiet: then a layer that is not a text may sit where its first text is
      # drawn, as what it moves are texts too.
      def settle_column(node, flow, offset, quiet)
        open = nil
        at = offset
        flow.each_with_index do |kid, index|
          calm = quiet && flow.drop(index + 1).all? { |after| after["type"] == "TEXT" }
          if open
            at = wanted(kid, quiet: calm)
            hold(open[0], open[1], at)
          elsif index.positive? && (index < flow.length - 1 || open_end?(kid)) && (gap = spacer_before(node, kid))
            aim = wanted(kid, quiet: calm)
            height = (gap["h"].to_f + aim - at).round(2)
            if height.positive?
              gap["h"] = height
              at = aim
            end
          end
          ending = settle(kid, at, quiet: calm)
          open = ending[0] && ending
          at = ending[1] unless open
          # An instance that hugs what it holds can be held too, when a layer follows it (a Fieldset's
          # second row of Fields after a Field 71.5 px tall, drawn from 178).
          open = [kid, at, nil] if !open && index < flow.length - 1 && holds_height?(kid)
        end
        open || [nil, at, nil]
      end

      # The spacer the compiler put just before a layer for its margin, if there is one.
      def spacer_before(node, kid)
        kids = Array(node["children"]).reject { |child| child["absolute"] || child["visible"] == false }
        index = kids.index { |child| child.equal?(kid) }
        before = index&.positive? && kids[index - 1]
        before if before && before["name"] == "spacer" && spacer?(before)
      end

      def holds_height?(node)
        node["type"] == "INSTANCE" && node.dig("sizing", "v") == "HUG"
      end

      # A row's layers: the one that sets a hugging row's height ends it; a column centred
      # beside it is placed through its own height; a lone label keeps its box.
      def settle_row(node, flow, offset, hugs, quiet)
        tallest = setter(flow)
        ending = nil
        lines = node.dig("layout", "wrap") ? settle_lines(flow, offset) : {}.compare_by_identity
        flow.each do |kid|
          offset = lines.fetch(kid, offset)
          # A wrapping row's tallest hands no end up: its lines place what they hold (#settle_lines), and
          # Chrome draws its edge on the whole pixel (a robosite Item 55.25 px tall is drawn 55).
          if hugs && !node.dig("layout", "wrap") && kid.equal?(tallest)
            ending = settle(kid, offset, quiet: quiet)
          elsif node.dig("layout",
                         "counter") == "CENTER" && (tallest || !hugs) && kid.dig("layout", "mode") == "VERTICAL" &&
                open_end?(kid)
            at = wanted(kid)
            centred = settle(kid, at)
            hold(centred[0], centred[1], (2 * offset) - at) if centred[0]
          elsif kid["type"] != "TEXT"
            close_end(settle(kid, offset), offset, snap: false, keep: true)
          end
        end
        tied = hugs && !tallest && !node.dig("layout", "wrap") && tied_texts(flow)
        ending || [tied || nil, offset, nil]
      end

      # A wrapping row starts each line where the tallest layer of the line above ends, and the
      # gap. A line whose height is its one-line texts' is held as tall as lands the next line
      # where Chrome draws it (a Meter's label and value, 19.5 px lines, held at 20 so that its
      # track under them starts at 32, where Chrome draws it from 31.5). Each layer of a later
      # line, by the offset its line sits at.
      def settle_lines(flow, offset)
        lines = flow.slice_when { |before, after| after["y"].to_f >= before["y"].to_f + before["h"].to_f - 0.01 }.to_a
        placed = {}.compare_by_identity
        lines.each_cons(2) do |line, following|
          texts = line.select { |kid| @lines.key?(kid) && kid.dig("sizing", "v") == "HUG" }
          tallest = texts.map { |text| @lines[text] }.max
          at = if tallest && (line - texts).all? { |kid| kid["h"].to_f < tallest - 0.01 }
                 aim = wanted(following.min_by { |kid| kid["y"].to_f })
                 texts.each { |text| hold(text, offset, aim) if @lines[text] > tallest - 0.01 }
                 aim
               else
                 offset
               end
          following.each { |kid| placed[kid] = at }
          offset = at
        end
        placed
      end

      # Rows that each hug what they hold, more than one of them.
      def hugging_rows?(grid)
        grid && Array(grid["rowSizes"]).length > 1 && grid["rows"].all? { it["type"] == "HUG" }
      end

      # A grid's rows hug what they hold, so a row starts where the rows above end, and the
      # text at its top sits there; Chrome draws that text at its position rounded half up (a
      # Field's description under its label row of 19.5 starts at 31.5 and is drawn at 32).
      # The row above is fixed as much taller (or shorter) as lands the row's first text where
      # Chrome draws it, and the last row gives back what the others took, so the grid keeps
      # its height and a cell spanning its rows (a Field's input) stays where it was.
      def settle_grid(grid, flow, offset)
        sizes = grid["rowSizes"]
        shifts = [0.0]
        (1...sizes.length).each do |row|
          tops = flow.select { |kid| top_of_row?(kid, row) }.filter_map { |kid| first_text_of(kid) }
          shift = tops.empty? ? shifts.last : (css_offset(tops.min) - offset).round(3)
          change = (shift - shifts.last).round(3)
          if change.abs > 0.001
            grid["rows"][row - 1] = { "type" => "FIXED", "value" => (sizes[row - 1] + change).round(3) }
          end
          shifts << shift
        end
        if shifts.last.abs > 0.001
          grid["rows"][-1] = { "type" => "FIXED", "value" => (sizes.last - shifts.last).round(3) }
        end
        flow.each do |kid|
          at = offset + (top_of_row?(kid, kid.dig("grid", "row")) ? shifts[kid.dig("grid", "row")] : 0)
          close_end(settle(kid, at, quiet: false), at, snap: false, keep: true)
        end
        nil
      end

      # Whether a grid's child sits at the top of one row, which it moves with.
      def top_of_row?(kid, row)
        place = kid["grid"] || {}
        !row.nil? && place["row"] == row && place.fetch("rowSpan", 1) == 1 && place["vAlign"].nil?
      end

      # An end nothing follows. The component's own ends where Chrome's does, a drawn box's edge
      # on the whole pixel Chrome draws it on; a panel laid over the rest keeps its height;
      # inside a row, a grid or a fixed frame, an end the pass moved goes back to its
      # container's place, and one it did not (a label in a fixed row) keeps the box it has:
      # changing it would only move the label.
      def close_end(ending, home, snap: true, keep: false)
        text, at, edge = ending
        return ending unless text
        return ending if keep && (at - home).abs < 0.001

        hold(text, at, edge && snap ? css_offset(edge) : home)
        ending
      end

      # Where a layer goes against where Chrome measured it: where Chrome draws its first text
      # when only texts come after it; its top edge where it holds none, or where boxes come after
      # it, which it carries with it (a Questionnaire's choices at 82.5, drawn from 83, its Next
      # button after them at 260.5, drawn from 261).
      def wanted(kid, quiet: true)
        text = carried_text(kid)
        return css_offset(text["y"].to_f) if text

        css_offset((quiet && !boxed_top?(kid) && first_text_of(kid)) || kid["y"].to_f)
      end

      # Whether a layer's top edge is a box Chrome draws: its own fill or stroke, an instance's, or
      # that of the layer at its top (an Empty's content, its button at 127.5 drawn from 128,
      # before the label in it at 131.75).
      def boxed_top?(layer)
        return true if layer["type"] == "INSTANCE" || (layer["type"] == "FRAME" && drawn?(layer))
        return false unless layer["type"] == "FRAME"

        top = in_flow(layer).find { |kid| (kid["y"].to_f - layer["y"].to_f).abs < 0.01 }
        !top.nil? && boxed_top?(top)
      end

      # A layer's first text: from the element it was built from, or, for a frame the compiler
      # made (a slot's), from its layers.
      def first_text_of(node)
        return first_text(@built[node]) if @built[node]
        return node["y"].to_f if node["type"] == "TEXT"

        Array(node["children"]).each do |kid|
          next if kid["visible"] == false

          found = first_text_of(kid)
          return found if found
        end
        nil
      end

      # How far Chrome draws a position from where it measured it. The capture's scale is
      # emulated, so Chrome lays out and paints on the CSS pixel, rounding half up: a text's line,
      # and a box's edges too (a Meter's track at 31.5 is drawn from 32, never from the device
      # pixel at 31.5).
      def css_offset(y)
        at = (y - @top).round(3)
        ((at + 0.5).floor - at).round(3)
      end

      # The position of the first text an element draws, from the walker's facts.
      def first_text(el)
        return nil unless el
        return @first_texts[el] if @first_texts.key?(el)

        @first_texts[el] = Array(el["children"]).each do |kid|
          if kid["kind"] == "text"
            break kid.dig("rect", "y") if kid["rect"] && !kid["text"].to_s.strip.empty?
          elsif kid["kind"] == "element" && !kid["hidden"] && !kid["invisible"]
            found = first_text(kid)
            break found if found
          end
        end
        @first_texts[el] = nil if @first_texts[el].is_a?(Array)
        @first_texts[el]
      end

      def in_flow(node)
        Array(node["children"]).reject { |kid| kid["absolute"] || kid["visible"] == false || spacer?(kid) }
      end

      # The layer taller than every other, which sets a hugging row's height: a one-line text by
      # its line, not its glyphs.
      def setter(flow)
        tallest = flow.max_by { |kid| row_height(kid) }
        tallest if tallest && flow.all? { |kid| kid.equal?(tallest) || row_height(kid) < row_height(tallest) - 0.01 }
      end

      # One-line texts of the same line, taller than the rest, which set a hugging row's height
      # together (a Trace's title and its time): held alike.
      def tied_texts(flow)
        line = flow.map { |kid| row_height(kid) }.max
        tied = flow.select { |kid| row_height(kid) > line.to_f - 0.01 }
        tied if tied.length > 1 && tied.all? { |kid| @lines.key?(kid) && kid.dig("sizing", "v") == "HUG" }
      end

      def row_height(kid)
        (kid["type"] == "TEXT" && @lines[kid]) || kid["h"].to_f
      end

      # Whether a layer ends in a text box still open: its last line, or its tallest's.
      def open_end?(node)
        return carries?(node) if node["type"] == "TEXT"
        return false unless node["type"] == "FRAME" && node.dig("sizing", "v") == "HUG"

        flow = in_flow(node)
        case node.dig("layout", "mode")
        when "VERTICAL" then !flow.empty? && open_end?(flow.last)
        when "HORIZONTAL" then (tallest = setter(flow)) ? open_end?(tallest) : !tied_texts(flow).nil?
        else false
        end
      end

      # Whether a frame draws a box: a visible fill or stroke, its own or a background layer's.
      def drawn?(node)
        layers = [node] + Array(node["children"]).select { |kid| kid["absolute"] && kid["type"] == "FRAME" }
        layers.flat_map { |layer| Array(layer["fills"]) + Array(layer["strokes"]) }
              .any? { |paint| paint.is_a?(Hash) && paint.fetch("opacity", 1).to_f.positive? }
      end

      # The one-line text a column's child is, or is the tallest layer of (a title in its row).
      def carried_text(kid)
        return (kid if carries?(kid)) if kid["type"] == "TEXT"
        return unless kid["type"] == "FRAME" && kid.dig("layout", "mode") == "HORIZONTAL"
        return unless kid.dig("sizing", "v") == "HUG"

        flow = Array(kid["children"]).reject { |child| child["absolute"] || child["visible"] == false }
        texts = flow.select { |child| child["type"] == "TEXT" }
        return unless texts.one? && carries?(texts.first)

        line = @lines[texts.first]
        texts.first if (flow - texts).all? { |child| child["h"].to_f < line - 0.01 }
      end

      def carries?(text)
        @lines&.key?(text) && text.dig("sizing", "h") == "HUG" && text.dig("sizing", "v") == "HUG"
      end

      # An empty frame that only spaces its neighbours (see the spacer layers of #block).
      def spacer?(kid)
        kid["type"] == "FRAME" && [kid["children"], kid["fills"], kid["strokes"]].all? { |list| Array(list).empty? }
      end

      # A text's box: its line, plus how far the layer after it moves against where it sits
      # itself. Figma rounds a fractional line's box up; a box between that and the line is
      # kept by a cap, a taller one by a floor. An instance's box is its height, which Figma keeps.
      # Texts tied for a row's height are held alike.
      def hold(text, at, after)
        return text.each { |one| hold(one, at, after) } if text.is_a?(Array)

        line = text["type"] == "INSTANCE" ? text["h"].to_f : @lines[text]
        natural = text["type"] == "INSTANCE" ? line : line.ceil
        height = (line + after - at).round(2)
        text.delete("maxHeight")
        text.delete("minHeight")
        if (height - natural).abs < 0.005
          nil
        elsif height < natural
          text["maxHeight"] = height
        else
          text["minHeight"] = height
        end
      end

      # Each node's x and y relative to its parent (the walker measured them from the root).
      def relativize(node, parent_x, parent_y)
        x = node["x"].to_f
        y = node["y"].to_f
        node["x"] = (x - parent_x).round(2)
        node["y"] = (y - parent_y).round(2)
        Array(node["children"]).each { |child| relativize(child, x, y) }
      end

      # Whether a nested component renders as its own component does: at
      # its size, and in its background and border (an input made
      # transparent inside an input group is not the Input an instance would
      # draw). An instance can only draw what its main component draws.
      def same_size?(el, target)
        sizes = @component_sizes[target]
        return true unless sizes

        axes = @components.is_a?(Hash) ? Array(@components[target]) : []
        key = axes.empty? ? "default" : axes.map { |axis| "#{axis}=#{el.dig("attrs", "data-#{axis}")}" }.join(", ")
        expected = sizes[key] || sizes.values.first
        return true unless expected
        return false if (el.dig("rect", "h").to_f - expected[1]).abs > 2

        look = expected[2]
        look.nil? || self.class.look(el).zip(look).all? do |mine, its|
          Color.close?(Color.parse(mine), Color.parse(its))
        end
      end

      def locate(offset, sizes, gap)
        start = 0.0
        sizes.each_with_index do |size, index|
          return index if offset < start + size + (gap / 2)

          start += size + gap
        end
        sizes.length - 1
      end

      def tracks(css)
        return [] if css.to_s.empty? || css == "none"

        Css.split(css).map { |track| px(track).to_f }
      end

      # --- sizing -----------------------------------------------------------

      # How the node sizes on each axis: HUG, FILL or FIXED, the way CSS
      # sized the element in its parent.
      def sizing(el, ctx)
        declared = el["declared"] || {}
        style = el["style"] || {}
        # A box a max-width holds narrower (a page's centered column, w-full max-w-6xl) keeps its
        # width: it does not fill, though it is declared 100% wide.
        capped = capped?(el, ctx)
        full_width = declared["width"] == "100%" && !capped
        fixed_w = explicit?(declared["width"]) || explicit?(declared["min-width"]) || capped
        # A box declared to fit its content (a Select's w-fit trigger) is as wide as its content
        # under a block or a stretching column and in a grid cell, where it would otherwise fill.
        fitted = FITTED.include?(declared["width"].to_s.strip)
        # Auto layout holds no ratio: an aspect-ratio box keeps the height Chrome gave it.
        fixed_h = explicit?(declared["height"]) || explicit?(declared["min-height"]) ||
                  !["auto", "", nil].include?(style["aspectRatio"])
        # When every child grows in a hugging parent, CSS ignores the growth and Figma collapses
        # them all (a timeline's items); with a sibling of definite size, Figma shares like CSS.
        hugging = ctx && ctx[:parent_sizing] && ctx[:parent_sizing][ctx[:mode] == "HORIZONTAL" ? "h" : "v"] == "HUG"
        grows = style["flexGrow"].to_f.positive? && !(hugging && ctx[:all_grow])
        # A table cell keeps Chrome's box: its row's height is the tallest cell's in CSS.
        return { "h" => "FIXED", "v" => "FIXED" } if style["display"] == "table-cell" && ctx

        fixed_h ||= STRUT.include?(style["display"])
        # A table row keeps Chrome's height: its border lies within its cells' height, where
        # Figma would add it below them (a pixel a row, fifty down a page of postings).
        fixed_h ||= style["display"] == "table-row"
        self_stretch = %w[auto normal stretch].include?(style["alignSelf"])
        case ctx && ctx[:mode]
        when nil
          # An inline root hugs its content, unless it fills its container (an input at width: 100%).
          { "h" => INLINE.include?(style["display"]) && !fixed_w && !full_width ? "HUG" : "FIXED",
            "v" => fixed_h ? "FIXED" : "HUG" }
        when "HORIZONTAL"
          # A full-width child of a wrapping row takes its own line, as CSS puts it: fixed, not filling.
          { "h" => if grows || (full_width && !ctx[:wrap]) then "FILL"
                   elsif fixed_w || full_width then "FIXED"
                   else "HUG"
                   end,
            "v" => if fixed_h then "FIXED"
                   elsif ctx[:stretch] && self_stretch then "FILL"
                   else "HUG"
                   end }
        when "VERTICAL"
          inline = ctx[:flow] == "block" && INLINE.include?(style["display"])
          { "h" => if full_width || (ctx[:stretch] && self_stretch && !fixed_w && !inline && !fitted) then "FILL"
                   elsif fixed_w then "FIXED"
                   else "HUG"
                   end,
            "v" => if grows then "FILL"
                   elsif fixed_h then "FIXED"
                   else "HUG"
                   end }
        when "GRID"
          { "h" => if fixed_w then "FIXED"
                   elsif fitted then "HUG"
                   else "FILL"
                   end,
            "v" => fixed_h ? "FIXED" : "HUG" }
        else
          { "h" => "FIXED", "v" => "FIXED" }
        end
      end

      # A box a max-width holds narrower than its parent's content (a page's
      # centered column): it keeps its width rather than filling.
      def capped?(el, ctx)
        return false unless ctx && ctx[:parent] && explicit?(el.dig("declared", "max-width"))

        el.dig("rect", "w").to_f < content_box(ctx[:parent])[1] - content_box(ctx[:parent])[0] - 0.5
      end

      # An element's content box, left and right, in the walker's coordinates.
      def content_box(el)
        pad = padding(el)
        border = stroke_widths(el)
        left = el.dig("rect", "x").to_f + pad["l"].to_f + border["l"].to_f
        [left, el.dig("rect", "x").to_f + el.dig("rect", "w").to_f - pad["r"].to_f - border["r"].to_f]
      end

      def explicit?(value)
        text = value.to_s.strip
        !text.empty? && !%w[auto 100% fit-content max-content min-content 0 0px].include?(text)
      end

      # A fixed dimension declared as a spacing step binds that step.
      def bind_dimensions(node, el)
        declared = el["declared"] || {}
        { "w" => "width", "h" => "height" }.each do |axis, longhand|
          next unless node.dig("sizing", axis == "w" ? "h" : "v") == "FIXED"

          name = spacing_var(declared[longhand], node[axis])
          (node["vars"] ||= {})[axis] = name if name
        end
      end

      # --- paint ------------------------------------------------------------

      # A solid paint for a computed color, bound to the token the
      # declaration names when the token's value is what Chrome drew.
      #
      # With +by_value+, a color no declaration names binds the one token
      # whose value it is exactly, and says so ("matched" => "value"); that
      # is for the few colors Chrome's protocol does not trace, such as an
      # input's ::placeholder.
      #
      # @return [Hash, nil] {"r","g","b","opacity", "var"?} or nil for a transparent color
      def paint(el, longhand, computed, by_value: false)
        color = Color.parse(computed)
        return nil if color.nil? || color["a"].zero?

        out = { "r" => color["r"], "g" => color["g"], "b" => color["b"], "opacity" => color["a"] }
        reference = Css.reference(el.dig("declared", longhand))
        reference = Css.reference(el.dig("declared", "color")) if reference && reference[:kind] == :current
        return by_value ? value_match(out, color) : out unless reference && reference[:kind] == :token

        token = @colors[reference[:name]]
        return out unless token

        expected = Color.with_opacity(token[@mode], reference[:opacity])
        if Color.close?(expected, color, tolerance: 3.0 / 255)
          out.merge("r" => token[@mode]["r"], "g" => token[@mode]["g"], "b" => token[@mode]["b"],
                    # Figma draws a bound paint in the variable's color at the paint's opacity, never the
                    # variable's alpha: a token with alpha of its own (dark mode's input, white at 15%) multiplies in.
                    "opacity" => expected["a"], "var" => reference[:name])
        else
          warn(el.dig("attrs", "data-slot") || el["tag"],
               "#{longhand} names #{reference[:name]} but Chrome drew another color; left unbound")
          out
        end
      end

      def value_match(out, color)
        names = @colors.select { |_, token| Color.close?(token[@mode], color, tolerance: 0.5 / 255) }.keys
        return out unless names.length == 1

        out.merge("var" => names.first, "matched" => "value")
      end

      def strokes(node, el)
        widths = stroke_widths(el)
        return if widths.values.all?(&:zero?)

        side = widths.max_by { |_, width| width }.first
        css_side = { "t" => "Top", "r" => "Right", "b" => "Bottom", "l" => "Left" }.fetch(side)
        stroke = paint(el, "border-#{css_side.downcase}-color", el.dig("colors", "border#{css_side}Color"))
        stroke ||= { "r" => 0.0, "g" => 0.0, "b" => 0.0, "opacity" => 0.0 }

        node["strokes"] = [stroke]
        node["strokeWeights"] = widths
      end

      def stroke_widths(el)
        style = el["style"]
        %w[Top Right Bottom Left].to_h do |side|
          width = style["border#{side}Style"] == "none" ? 0.0 : px(style["border#{side}Width"]).to_f
          [side[0].downcase, width]
        end
      end

      def radius(node, el)
        corners = { "tl" => "TopLeft", "tr" => "TopRight", "br" => "BottomRight", "bl" => "BottomLeft" }
        values = corners.transform_values { |css| px(el.dig("style", "border#{css}Radius")).to_f }
        return if values.values.all?(&:zero?)

        node["radius"] = values.transform_values { |value| value > 4096 ? 9999.0 : value.round(2) }
        corners.each do |key, css|
          name = radius_var(el.dig("declared", "border-#{css.gsub(/([a-z])([A-Z])/, '\1-\2').downcase}-radius"),
                            values[key])
          (node["radiusVars"] ||= {})[key] = name if name
        end
      end

      # Box shadows as Figma effects, the empty ring placeholders Tailwind
      # writes (0 0 #0000) left out.
      def shadows(css)
        return [] if css.to_s.empty? || css == "none"

        top_level_commas(css).filter_map do |shadow|
          parts = Css.split(shadow)
          inset = parts.delete("inset")
          color_text = parts.find { |part| !part.match?(/\A-?[\d.]+(px)?\z/) }
          lengths = (parts - [color_text]).map { |part| px(part).to_f }
          color = Color.parse(color_text)
          next if color.nil? || color["a"].zero?

          x, y, blur, spread = (lengths + [0.0, 0.0, 0.0, 0.0]).first(4)
          { "type" => inset ? "INNER_SHADOW" : "DROP_SHADOW", "color" => color, "x" => x, "y" => y,
            "blur" => blur, "spread" => spread }
        end
      end

      def top_level_commas(css)
        parts = []
        depth = 0
        current = +""
        css.each_char do |ch|
          depth += 1 if ch == "("
          depth -= 1 if ch == ")"
          if ch == "," && depth.zero?
            parts << current.strip
            current = +""
          else
            current << ch
          end
        end
        parts << current.strip unless current.strip.empty?
        parts
      end

      # --- spacing ----------------------------------------------------------

      def padding(el)
        style = el["style"]
        declared = el["declared"] || {}
        out = {}
        vars = {}
        { "t" => "Top", "r" => "Right", "b" => "Bottom", "l" => "Left" }.each do |key, side|
          value = px(style["padding#{side}"]).to_f.round(2)
          out[key] = value
          name = spacing_var(declared["padding-#{side.downcase}"], value)
          vars[key] = name if name
        end
        out["vars"] = vars unless vars.empty?
        out
      end

      def gap(el, longhand)
        computed = el.dig("style", longhand == "row-gap" ? "rowGap" : "columnGap")
        value = px(computed).to_f.round(2)
        out = { "value" => value }
        name = spacing_var(el.dig("declared", longhand), value)
        out["var"] = name if name
        out
      end

      # The spacing variable a declared value names, when its step times
      # the spacing unit is the pixel value Chrome computed.
      def spacing_var(declared, pixels)
        reference = Css.reference(declared)
        return nil unless reference && reference[:kind] == :spacing

        step = reference[:step]
        value = (step * @spacing).round(2)
        return nil unless (value - pixels.to_f).abs <= 0.5

        label = step == step.to_i ? step.to_i.to_s : step.to_s.tr(".", "_")
        name = "spacing/#{label}"
        syntax = if step == 1
                   "var(--spacing)"
                 else
                   "calc(var(--spacing) * #{step == step.to_i ? step.to_i : step})"
                 end
        @sizes[name] = { "value" => value, "codeSyntax" => syntax }
        name
      end

      # A box that clips what runs past its bottom, not scrolled: it is a window onto its content all the
      # same (Command's list, max-h-72, its last item cut through in Sera's, Luma's and Maia's, whose items
      # are taller). Hugging, it showed the whole list, 9 to 29 px taller than Chrome's.
      def overflowing?(el, kids)
        return false unless %w[auto scroll hidden clip].include?(el.dig("style", "overflowY"))

        # Each child's margin box: a footer bleeding into the padding (Nova's dialog, -mb-4) runs past nothing.
        ends = kids.filter_map do |kid|
          next unless kid["kind"] == "element" && !out_of_flow?(kid)

          kid.dig("rect", "y").to_f + kid.dig("rect", "h").to_f + px(kid.dig("style", "marginBottom")).to_f
        end
        return false if ends.empty?

        inset = padding(el)["b"].to_f + stroke_widths(el)["b"].to_f
        ends.max > el.dig("rect", "y").to_f + el.dig("rect", "h").to_f - inset + 0.5
      end

      # A scrolled container shows a window onto its content: it keeps its height,
      # and one scrolled to its end (a transcript at its latest message) is aligned
      # to the bottom, so Figma shows the end of what overflows, as Chrome does.
      def scrolled(frame, el, layout)
        frame["sizing"] = frame["sizing"].merge("v" => "FIXED") if frame.dig("sizing", "v") == "HUG"
        layout["primary"] = "MAX" if el.dig("scroll", "end") && layout["mode"] == "VERTICAL"
      end

      # A wrapping row whose lines Chrome sets from end to end: an auto margin takes a line's spare room, and spacers
      # cannot, wrapping with the layers they stand between. Meter's value, `ml-auto` beside its label above the
      # track's line, was drawn against the label, 317 px left of Chrome's (Matt's pick "Fix it in this round",
      # 2026-12-11). Figma spreads each line of a wrapping row apart (SPACE_BETWEEN), a lone layer at its start:
      # where that puts every layer where Chrome does, and some line is spread wider than the gap, so is the row.
      def justified_lines(el, kids, layout)
        # A block's line items are never set end to end (text-align: justify spreads words, not boxes).
        return if el["row"]
        return unless layout["mode"] == "HORIZONTAL" && layout["wrap"] && layout["primary"] == "MIN"

        flow = kids.reject { |kid| kid["kind"] == "element" && out_of_flow?(kid) }
        return if flow.length < 2 || flow.any? { |kid| !kid["rect"] }

        pad = padding(el)
        start = el.dig("rect", "x").to_f + pad["l"].to_f
        room = el.dig("rect", "w").to_f - pad["l"].to_f - pad["r"].to_f
        lines = flow.slice_when { |before, after| after.dig("rect", "x").to_f < before.dig("rect", "x").to_f + 0.5 }
                    .to_a
        spread = lines.all? { |line| spread_line?(line, start, room) }
        wider = lines.any? { |line| line.length > 1 && line_gap(line, room) > layout.dig("gap", "value").to_f + 0.5 }
        layout["primary"] = "SPACE_BETWEEN" if spread && wider
      end

      def spread_line?(line, start, room)
        gap = line.length > 1 ? line_gap(line, room) : 0.0
        at = start
        line.all? do |kid|
          placed = (kid.dig("rect", "x").to_f - at).abs <= 0.5
          at += kid.dig("rect", "w").to_f + gap
          placed
        end
      end

      def line_gap(line, room)
        (room - line.sum { |kid| kid.dig("rect", "w").to_f }) / (line.length - 1)
      end

      # A box that hugs along its main axis has no room to spread its children apart: Chrome packs a
      # space-between with its gap, and Figma spreads with no gap at all (its "Auto" spacing, which its own
      # panel refuses on a hugging axis). Select's trigger, w-fit, was 6 px narrow, its chevron against its
      # value. Packed, it keeps its gap, and its value, set to fill, still takes a trigger a designer widens.
      def packed(frame, layout)
        main = { "HORIZONTAL" => "h", "VERTICAL" => "v" }[layout["mode"]]
        layout["primary"] = "MIN" if main && layout["primary"] == "SPACE_BETWEEN" && frame.dig("sizing", main) == "HUG"
      end

      def radius_var(declared, pixels)
        reference = Css.reference(declared)
        return nil unless reference && reference[:kind] == :radius

        # A stylesheet may write .8 where the theme writes 0.8.
        expression = reference[:expression].gsub(/(?<![\d.])\.(\d)/, '0.\1')
        if expression == "var(--radius)"
          name = "radius"
          value = @radius
        else
          # A radius the theme does not name: named for its expression, in characters Figma takes.
          name = @radius_names[expression] || "radius/#{expression.gsub(/[^a-z0-9]+/, "-").gsub(/\A-|-\z/, "")}"
          value = radius_value(expression)
        end
        return nil unless value && (value - pixels).abs <= 0.5

        @sizes[name] =
          { "value" => value.round(2), "codeSyntax" => name == "radius" ? "var(--radius)" : "var(--#{name})" }
        name
      end

      def radius_value(expression)
        if (times = expression.match(/\Acalc\(var\(--radius\)\*([\d.]+)\)\z/))
          @radius * times[1].to_f
        elsif (minus = expression.match(/\Acalc\(var\(--radius\)-([\d.]+)px\)\z/))
          @radius - minus[1].to_f
        end
      end

      # --- text -------------------------------------------------------------

      def text(run, owner, ctx, name, by_value: false, decorator: ctx && ctx[:decorator])
        style = owner["style"]
        rect = run["rect"]
        weight = style["fontWeight"].to_i
        size = px(style["fontSize"]).to_f
        line = style["lineHeight"] == "normal" ? nil : px(style["lineHeight"]).to_f.round(2)
        node = { "type" => "TEXT", "name" => name, "characters" => run["text"],
                 "x" => rect["x"].round(2), "y" => rect["y"].round(2), "w" => rect["w"].round(2),
                 "h" => rect["h"].round(2), "style" => text_style(owner, size, weight, line),
                 "align" => TEXT_ALIGN.fetch(style["textAlign"], "LEFT") }
        node["case"] = "UPPER" if style["textTransform"] == "uppercase"
        # Its own line, or one an element around it draws through its text (a link Button's underline on hover,
        # set on the button, its label a span of its own).
        source = decoration(style) ? owner : decorator
        drawn = source && decoration(source["style"] || {})
        if drawn
          node["decoration"] = drawn
          underline = underline_look(source["style"], owner)
          node["underline"] = underline if underline
        end
        fill = paint(owner, "color", owner.dig("colors", "color"), by_value: by_value)
        node["fills"] = fill ? [fill] : []
        node["sizing"] = text_sizing(ctx, run, node["align"])
        # Figma draws no tabular figures (a citation's number): a line set in them keeps Chrome's width.
        if node.dig("sizing", "h") == "HUG" && !node.dig("sizing", "wrap") &&
           style["fontVariantNumeric"].to_s.include?("tabular-nums")
          node["sizing"] = node["sizing"].merge("h" => "FIXED")
        end
        hugs = node.dig("sizing", "h") == "HUG" && !node.dig("sizing", "wrap")
        node["align"] = hugging_align(ctx, node["align"]) if hugs
        # Figma rounds an auto-sized text's height up to a whole pixel (a 19.25px line is a 20px box) and
        # pushes what follows down: one line on a fractional line height is held to the line's own height.
        node["maxHeight"] = line if line && (line % 1).nonzero? && run["lines"].to_i <= 1 && !node.dig("sizing", "wrap")
        # Several lines are held to theirs the same way: Sera's Sheet description, two lines of 22.75, was a 46 px
        # box and drew the footer below it half a pixel low. A line a designer adds runs past the cap.
        lines = (line.to_f * run["lines"].to_i).round(2)
        node["maxHeight"] = lines if line && run["lines"].to_i > 1 && (lines % 1).nonzero?
        # Its line, for the column it may sit in to place it (see #place_texts).
        one_line = line && run["lines"].to_i <= 1 && !node.dig("sizing", "wrap")
        (@lines ||= {}.compare_by_identity)[node] = line if one_line
        spaced = spacing_ranges(figure_spacing(run, 0, Hash.new(0.0))) { owner }
        node["ranges"] = spaced unless spaced.empty?
        role = @roles[name]
        node["property"] = role[:text] if role&.key?(:text)
        node
      end

      # A line whose box hugs it has no room to align in, in Chrome: where it sits is its parent's to say.
      # Figma widens the box to the next whole pixel, so the letters go to the side the parent sets the
      # box against, as Chrome draws them: a button that hugs its label starts it at its padding (a
      # centred label would start up to half a pixel right), a calendar's day is centred in its cell.
      def hugging_align(ctx, align)
        side = case ctx && ctx[:mode]
               when "HORIZONTAL" then ctx.dig(:parent_sizing, "h") == "HUG" ? "MIN" : ctx[:primary]
               when "VERTICAL" then ctx[:alone] && ctx.dig(:parent_sizing, "h") == "HUG" ? "MIN" : ctx[:counter]
               end
        { "MIN" => "LEFT", "CENTER" => "CENTER", "MAX" => "RIGHT" }.fetch(side, align)
      end

      # An instance wider than it hugs (a button stretched across a vertical group, a full-width one)
      # sets the lines it hugs where its own layout puts them; its main, which hugs them, sets them
      # left. Nil when the main's alignment is the instance's too.
      def stretched_align(el, sizing)
        return nil if sizing.nil? || sizing["h"] == "HUG"

        shown = flatten(el).reject { |kid| kid["hidden"] }
        layout = layout(el, shown)
        ctx = { mode: layout["mode"], primary: layout["primary"], counter: layout["counter"],
                parent_sizing: sizing, alone: shown.length == 1 }
        align = hugging_align(ctx, "LEFT")
        align == "LEFT" ? nil : align
      end

      def text_sizing(ctx, run, align = "LEFT")
        multi = run["lines"].to_i > 1
        case ctx && ctx[:mode]
        when "VERTICAL"
          return { "h" => "HUG", "v" => "HUG", "wrap" => false } if !multi && align == "LEFT"

          { "h" => ctx[:stretch] ? "FILL" : "HUG", "v" => "HUG", "wrap" => ctx[:stretch] || multi }
        when "GRID" then { "h" => "FILL", "v" => "HUG", "wrap" => true }
        when "NONE" then { "h" => "FIXED", "v" => "FIXED", "wrap" => multi }
        else { "h" => multi ? "FIXED" : "HUG", "v" => "HUG", "wrap" => multi }
        end
      end

      # The text style a run wears, named by the token its size came from
      # and its weight: text-sm/medium, then its leading, tracking, font-mono, italic and uppercase when it has them.
      def text_style(owner, size, weight, line)
        reference = Css.reference(owner.dig("declared", "font-size"))
        size_name = if reference && reference[:kind] == :token && reference[:name].start_with?("text-")
                      reference[:name]
                    else
                      TEXT_SCALE.fetch(size.round(2), "text-#{size.round}px")
                    end
        weight_name = WEIGHT_NAMES.fetch(weight, weight.to_s)
        leading = leading_name(size_name, size, line)
        letter = owner.dig("style", "letterSpacing") == "normal" ? 0.0 : px(owner.dig("style", "letterSpacing")).to_f
        family = owner.dig("style", "fontFamily").to_s.split(",").first.to_s.delete("\"'").strip
        mono = MONO_FAMILIES.include?(family.downcase)
        italic = %w[italic oblique].include?(owner.dig("style", "fontStyle").to_s.split.first)
        upper = owner.dig("style", "textTransform") == "uppercase"
        name = ["#{size_name}/#{weight_name}", leading, tracking_name(size, letter), ("font-mono" if mono),
                ("italic" if italic), ("uppercase" if upper)].compact.join("/")
        warn(name, "font #{family.inspect} is not #{FONT}; #{FONT} used") unless mono || family.casecmp?(FONT)
        @text_styles[name] ||= { "family" => mono ? MONO : FONT, "weight" => weight, "size" => size,
                                 "lineHeight" => line, "letterSpacing" => letter.round(3) }
        @text_styles[name]["italic"] = true if italic
        # Figma unlinks a text from its style when its case is set, so capitals carry their case in their
        # style: Sera's 353 capitals in each file had none (2026-12-11).
        @text_styles[name]["textCase"] = "UPPER" if upper
        name
      end

      # The tracking class a letter spacing is, or nil when there is none. A style named by its size and
      # weight alone took the first text's spacing for every text it named: Sera's tags, unspaced, were
      # drawn with its menus' 0.6 px and wrapped, and the menus' shortcuts, tracking-widest, with none.
      def tracking_name(size, letter)
        return nil if letter.abs < 0.005 || size.to_f.zero?

        step = TRACKING_STEPS.find { |value, _| (value - (letter / size.to_f)).abs < 0.002 }
        step ? step.last : "tracking-[#{letter.round(2)}px]"
      end

      # The leading class a line height is, or nil when it is the size's default.
      def leading_name(size_name, size, line)
        return nil if line.nil? || size.to_f.zero?
        return nil if DEFAULT_LEADING[size_name] && (line - DEFAULT_LEADING[size_name]).abs < 0.5

        ratio = line / size.to_f
        step = LEADING_STEPS.find { |value, _| (value - ratio).abs < 0.02 }
        step ? step.last : "leading-[#{line.round(2)}px]"
      end

      # --- inputs, icons and nested components ------------------------------

      # An input draws its value or placeholder inside its own box, so it
      # becomes a frame holding that text.
      def input(el, ctx)
        name = el.dig("attrs", "data-slot") || el["tag"]
        frame = box(el, ctx, name)
        layout = { "mode" => "HORIZONTAL", "primary" => "MIN", "counter" => "CENTER", "gap" => { "value" => 0 },
                   "padding" => padding(el) }
        frame["layout"] = layout
        facts = el["input"] || {}
        shown = facts["value"].to_s.empty? ? facts["placeholder"].to_s : facts["value"].to_s
        return frame.merge("children" => []) if shown.empty?

        owner = el
        if facts["value"].to_s.empty?
          owner = el.merge("colors" => el["colors"].merge("color" => facts["placeholderColor"]),
                           "declared" => (el["declared"] || {}).merge("color" => el.dig("declared",
                                                                                        "placeholder-color")))
        end
        inner_w = frame["w"] - layout["padding"]["l"] - layout["padding"]["r"]
        run = { "text" => shown, "lines" => 1, "rect" => { "x" => layout["padding"]["l"], "y" => 0, "w" => inner_w,
                                                           "h" => frame["h"] } }
        node = text(run, owner, { mode: "HORIZONTAL" }, "placeholder", by_value: true)
        node["sizing"] = { "h" => "FILL", "v" => "HUG", "wrap" => false }
        # Chrome sizes an input by its font, not its line height: Sera's Combobox search is 17 px
        # tall under a 20 px line. Hugging that line made it 3 px taller than Chrome's, so it keeps
        # Chrome's height, the line centred in it as Chrome centres it.
        room = frame["h"].to_f - layout["padding"]["t"].to_f - layout["padding"]["b"].to_f
        frame["sizing"]["v"] = "FIXED" if frame.dig("sizing", "v") == "HUG" && node_height(node) > room + 0.5
        # Its text lower by what Chrome sets it lower than a line in flow: the box taller by twice that, its text
        # at the bottom, the input's padding untouched. A hugging input keeps its line where it is.
        drop = input_drop(el, owner)
        if drop.positive? && frame.dig("sizing", "v") == "FIXED" && !node["maxHeight"]
          node["minHeight"] = (px(owner.dig("style", "lineHeight")).to_f + (2 * drop)).round(2)
          node["alignVertical"] = "BOTTOM"
        end
        # A select shows its chosen option: the Value property, not a placeholder.
        role = @roles[el["tag"] == "select" ? "value" : "placeholder"]
        node["property"] = role[:text] if role
        frame.merge("children" => [node])
      end

      # How much lower than Figma's centred line Chrome draws a single-line input's text. Chrome centres the line in the
      # input's content box and its glyphs in the line, keeps the fractions, and draws the baseline on the CSS pixel,
      # rounding half up, as it draws a box's edge; the placement pass puts the input's frame on that edge, and Figma
      # draws its own baseline on a whole pixel too. Inter 14 on a 20 px line, its box on a whole pixel: Chrome's
      # baseline at 23.5 is drawn at 24, Figma's at 23.09 at 23, a pixel apart (measured 2026-12-11, 2 device px in the
      # 13 components with one). On a half pixel the edge rounds a half down and the two land together: Lyra's Fieldset
      # and Questionnaire, 12 on 16 at 79.5 and 217.5, were drawn where Figma sets them, and lowered were 0.2 to 0.6
      # worse. Lowered by the fraction alone (0.64 in Lyra) its Input was 0.85 worse than by the pixel. Nothing where
      # the box is shorter than the line: Command's search, 16 px for 20, sat half a pixel low, and Combobox's, 11 px,
      # where Figma sets it. Inter's only, whose metrics these are: Clipboard Text's command, in SF Mono, sat where
      # Figma sets it, and lowered was 2.4 points worse.
      def input_drop(el, owner)
        return 0.0 unless el["tag"] == "input" && TEXT_INPUTS.include?(el.dig("attrs", "type") || "text")

        style = owner["style"]
        family = style["fontFamily"].to_s.split(",").first.to_s.delete("\"'").strip
        return 0.0 if style["lineHeight"].to_s == "normal" || !family.casecmp?(FONT)

        line = px(style["lineHeight"]).to_f
        content = el.dig("rect", "h").to_f - %w[paddingTop paddingBottom borderTopWidth borderBottomWidth].sum do |key|
          px(style[key]).to_f
        end
        return 0.0 if content < line - 0.01

        size = px(style["fontSize"]).to_f
        top = el.dig("rect", "y").to_f
        inset = px(style["borderTopWidth"]).to_f + px(style["paddingTop"]).to_f + ((content - line) / 2.0)
        ascent = (ASCENT * size).round
        chrome = half_up(top + inset + ((line - ascent - (DESCENT * size).round) / 2.0) + ascent)
        figma = half_up(half_up(top) + inset + ((line - ((ASCENT + DESCENT) * size)) / 2.0) + (ASCENT * size))
        [chrome - figma, 0.0].max
      end

      # A CSS pixel's rounding, half up, as Chrome draws an edge or a baseline.
      def half_up(value)
        (value + 0.5 + 1e-6).floor.to_f
      end

      # Figma rounds a text that hugs its width up to a whole pixel, and pushes what follows it in its row by the
      # rest: Trace's title, 142.25 px in Chrome, is 143, and the duration after it sat 0.75 px right (Matt's pick
      # "Trailing spacing", 2026-12-11). Where Chrome's width is less than half a pixel past a whole one, the
      # character before the last is drawn that much closer (and a little more, as Figma's own width can be a few
      # hundredths past Chrome's: "Ran git status --short" holds one line from 142.203), so Figma rounds to the whole
      # pixel under it; the label still hugs and grows when edited. Spacing after the last character does not count
      # toward Figma's width (measured). Not a Button's label (Matt declined fixing those), nor in a row whose ends
      # place its layers (SPACE_BETWEEN), nor in one that wraps: Meter's value is not placed by its label's width,
      # and trimmed, the label alone moved (Matt's "Rows that don't wrap").
      def hug_widths(node)
        kids = Array(node["children"])
        layout = node["layout"] || {}
        if layout["mode"] == "HORIZONTAL" && layout["primary"] != "SPACE_BETWEEN" && node["name"] != "button"
          flow = kids.reject { |kid| kid["absolute"] || kid["visible"] == false }
          # A block's line items wrap as text does (see #inline_layer): there a text pushes what follows it on
          # its own line, as in a row that does not wrap.
          flow.each_cons(2) do |kid, after|
            next unless !layout["wrap"] || (node["name"] == "::inline" && same_line?(kid, after))

            trim_hug(kid) if kid["type"] == "TEXT" && kid.dig("sizing", "h") == "HUG"
          end
        end
        kids.each { |kid| hug_widths(kid) }
      end

      # Whether two layers sit on one line of a wrapping row: they overlap by more than half the shorter.
      def same_line?(one, other)
        top = [one["y"], other["y"]].max
        bottom = [one["y"] + one["h"], other["y"] + other["h"]].min
        bottom - top > [one["h"], other["h"]].min / 2.0
      end

      def trim_hug(text)
        width = text["w"].to_f
        rest = width - width.floor
        at = text["characters"].to_s.length - 2
        return if rest >= 0.5 || at.negative?

        ranges = (text["ranges"] ||= [])
        spaced = ranges.find { |range| range["letterSpacing"] && range["start"] <= at && at < range["end"] }
        if spaced && spaced["end"] - spaced["start"] == 1
          spaced["letterSpacing"] = (spaced["letterSpacing"] - rest - HUG_MARGIN).round(2)
        else
          styled = ranges.reverse.find { |range| range["style"] && range["start"] <= at && at < range["end"] }
          style = styled&.dig("style") || text["style"]
          base = spaced&.dig("letterSpacing") || @text_styles.dig(style, "letterSpacing").to_f
          ranges << { "start" => at, "end" => at + 1, "letterSpacing" => (base - rest - HUG_MARGIN).round(2) }
        end
      end

      def icon(el, ctx)
        name = icon_name(el)
        @icons[name] ||= self.class.portable_svg(el["svg"], black: true) if name
        warn("icon", "an icon the plan does not know; drawn as a vector") unless name
        fill = paint(el, "color", el.dig("colors", "color"))
        node = { "type" => "ICON", "name" => name ? "icon/#{name}" : "icon", "icon" => name,
                 "svg" => self.class.portable_svg(el["svg"]),
                 "x" => el.dig("rect", "x").round(2), "y" => el.dig("rect", "y").round(2),
                 "w" => el.dig("rect", "w").round(2), "h" => el.dig("rect", "h").round(2),
                 "sizing" => { "h" => "FIXED", "v" => "FIXED" } }
        node["color"] = fill if fill
        part = ctx && ctx[:parent]&.dig("attrs", "data-slot")
        optional = el.dig("attrs", "data-figma-optional")
        role = (optional && @roles["icon:#{part}:#{optional}"]) || @roles["icon:#{part}"] || @roles["icon"]
        node["swap"] = role[:swap] if role&.key?(:swap)
        fitted(node, el)
      end

      # An svg in a box of other proportions (a square chevron in a 32 by 16 box) is drawn
      # fitted and centered in Chrome, and stretched in Figma: the icon goes fitted into a
      # frame of the box's size.
      def fitted(node, el)
        # preserveAspectRatio="none" stretches in Chrome too (a sparkline across its box).
        return node if el["svg"].to_s[/<svg[^>]*>/].to_s.include?(%(preserveAspectRatio="none"))

        box = el["svg"].to_s[/viewBox="([^"]+)"/, 1].to_s.split(/[\s,]+/).map(&:to_f)
        unless box.length == 4 && box[2].positive? && box[3].positive? && node["w"].positive? && node["h"].positive?
          return node
        end

        scale = [node["w"] / box[2], node["h"] / box[3]].min
        width = (box[2] * scale).round(2)
        height = (box[3] * scale).round(2)
        return node if (width - node["w"]).abs <= 0.5 && (height - node["h"]).abs <= 0.5

        node.slice("x", "y", "w", "h").merge(
          "type" => "FRAME", "name" => "#{node["name"]}-box", "sizing" => { "h" => "FIXED", "v" => "FIXED" },
          "fills" => [], "clips" => false,
          "layout" => { "mode" => "HORIZONTAL", "primary" => "CENTER", "counter" => "CENTER", "gap" => { "value" => 0 },
                        "padding" => { "t" => 0, "r" => 0, "b" => 0, "l" => 0 } },
          "children" => [node.merge("w" => width, "h" => height)]
        )
      end

      # The icon's name: from an attribute when the markup carries one, else
      # by its drawing, which is the same wherever the icon renders.
      def icon_name(el)
        attrs = el["attrs"] || {}
        attrs["data-icon"] || attrs["data-name"] || @icon_shapes[self.class.shape(el["svg"])]
      end

      # A Poetry component inside another becomes an instance of its
      # component set, never a copy of its layers.
      def instance(el, ctx, title)
        attrs = el["attrs"] || {}
        target = nested_target(title)
        # Each style axis of the target is on its root as data-<axis>.
        axes = @components.is_a?(Hash) ? Array(@components[target]) : %w[variant size]
        props = axes.each_with_object({}) do |axis, out|
          value = attrs["data-#{axis}"]
          out[axis] = value if value
        end
        runs = []
        collect_text(el, runs)
        # A nested component that is one of this component's parts (a popover's trigger) is named for the part.
        slot = attrs["data-slot"].to_s
        own = @self && slot.start_with?("#{@self.split("/").last.tr("_", "-")}-")
        node = { "type" => "INSTANCE", "name" => own ? slot : title, "component" => target, "props" => props,
                 "x" => el.dig("rect", "x").round(2), "y" => el.dig("rect", "y").round(2),
                 "w" => el.dig("rect", "w").round(2), "h" => el.dig("rect", "h").round(2),
                 "sizing" => sizing(el, ctx) }
        text_property = @text_properties.fetch(target, "Label")
        node["texts"] = { text_property => runs.join(" ") } if !runs.empty? && text_property
        # An icon-only control draws no text: its accessible name is what its label holds.
        node["texts"] = { text_property => attrs["aria-label"] } if runs.empty? && text_property && attrs["aria-label"]
        nested_content(node, el, target, props)
        at = own_content(el, target, props)
        node["at"] = at unless at.nil? || at.empty?
        align = stretched_align(el, node["sizing"])
        node["align"] = align if align
        node
      end

      # What a component inside another shows of its own (a table's filter
      # Input, its value; a pager's Previous Button, its leading chevron),
      # carried by that component's properties.
      def nested_content(node, el, target, props)
        code = @codes[target] || {}
        (code["texts"] || {}).each do |property, hint|
          tags = if hint["to"] == "selected" then %w[select]
                 elsif hint["to"] == "option" && hint["name"] == "placeholder" then %w[input textarea]
                 end
          control = tags && own_controls(el).find { |each| tags.include?(each["tag"]) }
          (node["texts"] ||= {})[property] = field_text(control) if control
        end
        icon = own_icons(el).first
        # An icon form holding text (a pager's page number): its text shown, its icon not.
        if !icon && props["size"].to_s.start_with?("icon") && node["texts"]&.values&.any? { |text| !text.strip.empty? }
          node["toggles"] = { "Text" => true, "Icon" => false }
        end
        return unless icon

        icon_only = props["size"].to_s.start_with?("icon")
        (code["swaps"] || {}).each do |property, hint|
          placed = icon_only ? own_icons(el).first : sided_icon(el, hint["name"])
          next unless placed && (icon_only || hint["toggle"])

          (node["swaps"] ||= {})[property] = swapped_icon(placed)
          (node["toggles"] ||= {})[hint["toggle"]] = true if hint["toggle"] && !icon_only
        end
      end

      # What an instance draws of its own beyond its properties (a table's
      # pager: its own pages), as overrides of its main's layers: the element
      # compiled as its component's own variant and laid over the main it
      # takes (its props, every other axis at its default).
      def own_content(el, target, props)
        main = @mains[target]
        tree = main && main[:trees][main[:axes].to_h { |axis| [axis["name"], props[axis["name"]] || axis["default"]] }]
        return nil unless tree

        # An icon compiling the page draws stays in the plan only if an override swaps it in.
        icons = @icons.dup
        at = Overrides.between(tree, as_own(el, target))
        @icons = icons if at.nil? || at.empty?
        if at.nil?
          where = @self ? " in #{@self.split("/").last}" : ""
          @warnings << "#{target.split("/").last}#{where}: draws content its main has no layer for"
        end
        at
      end

      # The element compiled as its component's own variant is, without
      # touching this variant's state (its roles, its component, what it
      # built) or the plan's sizes and text styles.
      def as_own(el, target)
        saved = [@roles, @self, @built, @warnings.length, @sizes.dup, @text_styles.dup]
        @roles = @component_roles.fetch(target, {})
        @self = target
        @built = {}.compare_by_identity
        element(el, nil)
      ensure
        @roles, @self, @built = saved
        @warnings.slice!(saved[3]..)
        @sizes, @text_styles = saved.last(2)
      end

      # An icon an instance swaps in (a sort button's arrows), drawn into the plan's icons
      # so the swap finds it: an icon no variant draws would otherwise leave the slot's default.
      def swapped_icon(svg)
        name = icon_name(svg)
        @icons[name] ||= self.class.portable_svg(svg["svg"], black: true)
        "icon/#{name}"
      end

      # The icon on a slot's side of the text: before it for a leading one, after it for a trailing one.
      def sided_icon(el, slot)
        runs = text_runs(el)
        return nil if runs.empty?

        start = runs.map { |run| run.dig("rect", "x").to_f }.min
        finish = runs.map { |run| run.dig("rect", "x").to_f + run.dig("rect", "w").to_f }.max
        own_icons(el).find do |icon|
          x = icon.dig("rect", "x").to_f
          slot == "trailing" ? x >= finish : x < start
        end
      end

      def text_runs(el, out = [])
        Array(el["children"]).each { |kid| kid["kind"] == "text" ? out << kid : text_runs(kid, out) }
        out
      end

      # The named icons a component draws itself, not those of a nested one.
      def own_icons(el, out = [])
        Array(el["children"]).each do |kid|
          next unless kid["kind"] == "element"

          if kid["tag"] == "svg"
            out << kid if icon_name(kid)
          elsif !kid.dig("attrs", "data-component")
            own_icons(kid, out)
          end
        end
        out
      end

      # What a control shows: its value, else its placeholder.
      def field_text(control)
        value = control.dig("input", "value").to_s
        value.empty? ? control.dig("input", "placeholder").to_s : value
      end

      # The form controls a component draws itself, not those of a nested one.
      def own_controls(el, out = [])
        out << el if %w[input textarea select].include?(el["tag"])
        Array(el["children"]).each do |kid|
          next unless kid["kind"] == "element" && !kid.dig("attrs", "data-component")

          own_controls(kid, out)
        end
        out
      end

      def collect_text(el, runs)
        Array(el["children"]).each do |kid|
          kid["kind"] == "text" ? runs << kid["text"] : collect_text(kid, runs)
        end
      end

      # --- helpers ----------------------------------------------------------

      # The line CSS draws through or under a text, as Figma names it: one only, the underline first.
      def decoration(style)
        line = style["textDecorationLine"].to_s
        if line.include?("underline") then "UNDERLINE"
        elsif line.include?("line-through") then "STRIKETHROUGH"
        end
      end

      # The element whose line CSS draws under or through an element's text: its own, or the one around it
      # that draws through it. CSS carries a line to the in-flow content of the box that sets it, a flex
      # item's too, but not into an inline block's content or a box out of the flow.
      def decorator(el, ctx)
        style = el["style"] || {}
        return el if decoration(style)
        return nil if ATOMIC_INLINE.include?(style["display"]) || OUT_OF_FLOW.include?(style["position"])

        ctx && ctx[:decorator]
      end

      # How an underline is drawn where it is not drawn as its text is: a link's
      # line in a muted color, set further below the text, thicker or thinner.
      # A line through takes its color and thickness; the offset is an underline's.
      def underline_look(style, owner)
        look = {}
        color = Color.parse(style["textDecorationColor"].to_s)
        text = Color.parse(owner.dig("colors", "color").to_s)
        if color && !(text && Color.close?(color, text, tolerance: 1.0 / 255))
          look["color"] = { "r" => color["r"], "g" => color["g"], "b" => color["b"], "opacity" => color["a"] }
        end
        offset = decoration(style) == "UNDERLINE" && px(style["textUnderlineOffset"])
        look["offset"] = offset.round(2) if offset
        thickness = px(style["textDecorationThickness"])
        look["thickness"] = thickness.round(2) if thickness
        look.empty? ? nil : look
      end

      # Each text bound to a property, by property, with the frame it sits in (not an instance's: its
      # main's are its own set's).
      def bound_texts(node, parent, out)
        out[node["property"]] << [node, parent] if node["type"] == "TEXT" && node["property"] && parent
        return if node["type"] == "INSTANCE"

        Array(node["children"]).each { |kid| bound_texts(kid, node, out) }
      end

      # The line Chrome draws under a text, out of its parent's auto layout: its top the baseline plus the
      # offset (Link's, 4 px under a baseline 16 px into its box, at y 22, measured), as thick as set, or a
      # pixel as Link's at 16 px, in the line's color or the text's. An auto offset is put a pixel under the
      # baseline, unmeasured: no component in the library draws one.
      def underline_layer(text, parent)
        look = text["underline"] || {}
        size = @text_styles.dig(text["style"], "size").to_f
        top = text["y"].to_f + (ASCENT * size).round + (look["offset"] || 1)
        fills = look["color"] ? [look["color"]] : Array(text["fills"])
        { "type" => "FRAME", "name" => "::underline", "x" => laid_x(text, parent), "y" => top.round(2),
          "w" => text["w"], "h" => look["thickness"] || 1, "sizing" => { "h" => "FIXED", "v" => "FIXED" },
          "fills" => fills.map(&:dup), "clips" => false, "children" => [], "absolute" => true,
          "constraints" => { "h" => "STRETCH", "v" => "MIN" }, "afterSizing" => true }
      end

      # Where Figma's auto layout sets a text in a row, which an absolute layer does not follow: a hidden layer
      # takes no room there (a Button's icons, filled in for the capture and hidden until a designer shows
      # one; Sera's link Button set its label 20 px right of its line without this).
      def laid_x(text, parent)
        layout = parent["layout"] || {}
        return text["x"] unless layout["mode"] == "HORIZONTAL"

        gap = layout.dig("gap", "value").to_f
        index = parent["children"].index { |kid| kid.equal?(text) }
        room = lambda do |kids|
          kids.select { |kid| kid["visible"] == false && !kid["absolute"] }.sum { |kid| kid["w"].to_f + gap }
        end
        before = room.call(parent["children"][0...index])
        after = room.call(parent["children"][(index + 1)..])
        hugs = parent.dig("sizing", "h") == "HUG"
        shift = if !hugs && layout["primary"] == "CENTER" then (before - after) / 2
                elsif !hugs && layout["primary"] == "MAX" then -after
                else before
                end
        (text["x"].to_f - shift).round(2)
      end

      def px(css)
        Tokens.pixels(css)
      end

      def warn(where, message)
        @warnings << "#{where}: #{message}"
      end
    end
  end
end
