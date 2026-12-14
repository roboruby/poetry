# frozen_string_literal: true

require "date"
require "poetry/core"

module Poetry
  module Figma
    # A designer's edits to the library's components, read back from a file
    # and turned into what Poetry can take: CSS overrides on the theme's
    # cn-* classes, each declared under `overrides:` in
    # config/poetry_components.yml, and change requests for the rest.
    #
    # The applier fingerprints every variant it builds; the plugin returns
    # only the variants that no longer match, as they stand now. Each is
    # compared with the plan it was built from, node by node (nodes carry
    # their path in the plan's tree):
    #
    # - A changed value (padding, gap, radius, a fill or stroke color, a
    #   stroke weight, opacity, a fixed size, a text's style or color) goes
    #   back to the rule that set it, which the capture recorded per node in
    #   sources.json. The value is written as the token it matches: a
    #   spacing step, a radius step or a color token, or the variable the
    #   designer bound. A value the component's own utility classes set has
    #   no theme rule to override and becomes a change request.
    # - The rule is the theme's own class when every variant that uses it
    #   had the same edit; otherwise it is scoped to the edited variant's
    #   classes, so one Button's padding does not move every Button.
    # - A structural change (a layer added, removed, hidden or moved, a text
    #   rewritten, a nested component swapped) becomes a change request: a
    #   gem's component cannot be restructured from the theme, so the
    #   request names the route, `bin/rails generate poetry:add` or
    #   report_feedback.
    #
    # Nothing is written into the app: the overrides and their declarations
    # are proposals for the developer to review.
    #
    # @example
    #   pull = Poetry::Figma::ComponentPull.new(plan: plan, sources: sources, edits: edits)
    #   File.write("figma-overrides.css", pull.css)
    #   puts pull.report
    class ComponentPull
      # Where the overrides go in the app, outside the vendored theme files.
      OVERRIDES_FILE = "app/assets/tailwind/figma-overrides.css"
      # Colors within two 8-bit steps are the same color; sizes within half a pixel the same size.
      COLOR_TOLERANCE = 2.0 / 255
      SIZE_TOLERANCE = 0.5
      SIDES = %w[top right bottom left].freeze
      CORNERS = %w[top-left top-right bottom-right bottom-left].freeze
      FIGMA_PADDING = %w[paddingTop paddingRight paddingBottom paddingLeft].freeze
      FIGMA_CORNERS = %w[topLeftRadius topRightRadius bottomRightRadius bottomLeftRadius].freeze
      FIGMA_WEIGHTS = %w[strokeTopWeight strokeRightWeight strokeBottomWeight strokeLeftWeight].freeze

      # One changed value: where it is, what it was and is, the CSS it
      # becomes and the rule that set it.
      Edit = Struct.new(:component, :variant, :path, :node, :longhand, :from, :to, :value, :selector, :rebind,
                        :carried, keyword_init: true)
      # A change the theme cannot carry.
      Request = Struct.new(:component, :variant, :what, keyword_init: true)
      # One override rule: its selector, declarations and the edits behind it.
      Rule = Struct.new(:selector, :declarations, :notes, keyword_init: true) do
        # The cn-* classes the selector names, for the declaration.
        def classes = selector.scan(/\.(cn-[a-z0-9-]+)/).flatten.uniq
      end

      # @return [Array<Edit>]
      attr_reader :edits
      # @return [Array<Request>]
      attr_reader :requests

      # @param plan [Hash] the plan the file was built from
      # @param sources [Hash] the capture's sources.json for that plan
      # @param edits [Array<Hash, nil>] PoetryApplier.componentEdits() for each component
      # @param library [String, nil] the file's library mark, for the notes
      def initialize(plan:, sources:, edits:, library: nil)
        @sources = sources
        @library = library
        @components = plan.fetch("components").to_h { |component| [component["id"], component] }
        @variables = plan.fetch("collections").flat_map { |collection| collection["variables"] }
                         .to_h { |variable| [variable["name"], variable] }
        @styles = plan.fetch("textStyles").to_h { |style| [style["name"], style] }
        @edits = []
        @requests = []
        edits.compact.each { |component| read_component(component) }
      end

      # The override rules, one per selector.
      #
      # @return [Array<Rule>]
      def rules
        @rules ||= begin
          grouped = {}
          @edits.select(&:selector).each do |edit|
            selector = scoped(edit)
            rule = grouped[selector] ||= Rule.new(selector: selector, declarations: {}, notes: [])
            rule.declarations[edit.longhand] = edit.value
            (rule.notes << edit).uniq!
          end
          grouped.each_value { |rule| rule.notes = notes(rule.notes) }
          grouped.values.sort_by(&:selector)
        end
      end

      # The proposed figma-overrides.css.
      #
      # @param date [String] the day of the pull
      # @return [String]
      def css(date: Date.today.iso8601)
        lines = ["/* Generated by poetry-figma from designers' edits in Figma#{" (#{@library})" if @library}, #{date}.",
                 "   Unlayered, so these rules win over the theme's layer(base); each is declared under",
                 "   overrides: in config/poetry_components.yml. Review before merging. */"]
        rules.each do |rule|
          lines << ""
          rule.notes.each { |note| lines << "/* #{note} */" }
          lines << "#{rule.selector} {"
          shorthand(rule.declarations).each { |longhand, value| lines << "  #{longhand}: #{value};" }
          lines << "}"
        end
        "#{lines.join("\n")}\n"
      end

      # The declarations for config/poetry_components.yml's `overrides:` list.
      #
      # @param date [String]
      # @return [String]
      def declarations(date: Date.today.iso8601)
        rules.map do |rule|
          classes = rule.classes
          cn = classes.length == 1 ? classes.first.inspect : "[#{classes.map(&:inspect).join(", ")}]"
          <<~YAML
            - cn: #{cn}
              files: ["#{OVERRIDES_FILE}"]
              reason: #{"From Figma: #{rule.notes.join("; ")}".inspect}
              created: #{date}
          YAML
        end.join
      end

      # The change requests, as a note addressed to whoever changes the component.
      #
      # @return [String]
      def change_requests
        return "" if @requests.empty?

        out = ["# Change requests from Figma#{" (#{@library})" if @library}", "",
               "Edits the theme cannot carry. A gem's component is not restructured in place: copy it into " \
               "the app with `bin/rails generate poetry:add <component>` and change it there, or send the " \
               "request to Poetry with report_feedback.", ""]
        @requests.group_by(&:component).each do |component, list|
          out << "## #{name_of(component)}" << ""
          list.each { |request| out << "- #{request.variant}: #{request.what}" }
          out << ""
        end
        out.join("\n")
      end

      # The pull as text.
      #
      # @return [String]
      def report
        edits = @edits.count(&:selector)
        lines = ["#{edits} value #{edits == 1 ? "edit becomes" : "edits become"} #{rules.length} override " \
                 "#{rules.length == 1 ? "rule" : "rules"}; #{@requests.length} change " \
                 "#{@requests.length == 1 ? "request" : "requests"}."]
        rules.each do |rule|
          lines << "  #{rule.selector} { #{shorthand(rule.declarations).map { |k, v| "#{k}: #{v}" }.join("; ")} }"
        end
        @requests.each do |request|
          lines << "  request: #{name_of(request.component)} · #{request.variant}: #{request.what}"
        end
        lines.join("\n")
      end

      private

      def read_component(component)
        spec = @components[component["id"]]
        return note_unknown(component) unless spec

        Array(component["edited"]).each do |edited|
          variant = spec["variants"].find { |entry| entry["id"] == edited["variant"] } ||
                    spec["variants"].find { |entry| entry["key"] == edited["key"] }
          unless variant && variant["hash"] == edited["hash"]
            request(spec["id"], edited["key"], "edited in the file, and its plan has changed since it was built: " \
                                               "pull against the plan it was built from, or bring the edit " \
                                               "across by hand (--force rebuilds it from this plan)")
            next
          end
          sources = @sources.dig(spec["id"], variant["key"]) || {}
          @at = { component: spec["id"], variant: variant["key"], sources: sources }
          compare(variant["tree"], edited["tree"], "")
        end
      end

      def note_unknown(component)
        request(component["id"], "all", "not in this plan")
      end

      def compare(plan, state, path)
        unless compatible?(plan["type"], state["type"])
          return request_here("#{plan["name"]} (#{path_label(path)}) became a #{state["type"].downcase}")
        end

        case plan["type"]
        when "TEXT" then compare_text(plan, state, path)
        when "INSTANCE" then compare_instance(plan, state, path)
        when "ICON" then compare_icon(plan, state, path)
        else
          compare_frame(plan, state, path)
          compare_children(plan, state, path)
        end
      end

      def compatible?(planned, now)
        case planned
        when "TEXT", "INSTANCE" then planned == now
        when "ICON" then true
        else %w[FRAME COMPONENT SLOT].include?(now)
        end
      end

      # --- frames -------------------------------------------------------------

      def compare_frame(plan, state, path)
        layout = plan["layout"] || {}
        vars = state["vars"] || {}
        padding = layout["padding"] || {}
        SIDES.each_with_index do |side, index|
          size_edit(path, plan, "padding-#{side}", [padding[side[0]].to_f, padding.dig("vars", side[0])],
                    [state.dig("padding", index), vars[FIGMA_PADDING[index]]], :spacing)
        end
        gap_longhand = { "HORIZONTAL" => "column-gap", "VERTICAL" => "row-gap" }[layout["mode"]]
        if gap_longhand
          size_edit(path, plan, gap_longhand, [layout.dig("gap", "value").to_f, layout.dig("gap", "var")],
                    [state["gap"], vars["itemSpacing"]], :spacing)
        end
        radius = plan["radius"] || {}
        %w[tl tr br bl].each_with_index do |corner, index|
          size_edit(path, plan, "border-#{CORNERS[index]}-radius",
                    [radius[corner].to_f, plan.dig("radiusVars", corner)],
                    [state.dig("radius", index), vars[FIGMA_CORNERS[index]]], :radius)
        end
        weights = plan["strokeWeights"] || {}
        if Array(plan["strokes"]).any? || Array(state["strokes"]).any?
          SIDES.each_with_index do |side, index|
            size_edit(path, plan, "border-#{side}-width", [weights[side[0]].to_f, nil],
                      [state.dig("strokeWeights", index), vars[FIGMA_WEIGHTS[index]]], :pixels)
          end
        end
        paint_edit(path, plan, %w[background-color], plan["fills"], state["fills"])
        paint_edit(path, plan, SIDES.map { |side| "border-#{side}-color" }, plan["strokes"], state["strokes"])
        opacity_edit(path, plan, plan.fetch("opacity", 1.0).to_f, state["opacity"])
        fixed_size_edits(path, plan, state)
        effects_edit(path, plan, state)
        return if layout.empty? || layout["mode"] == state["layout"] || state["layout"].nil?

        request_here("#{plan["name"]} (#{path_label(path)}) changed its layout from #{layout["mode"]} " \
                     "to #{state["layout"]}")
      end

      def fixed_size_edits(path, plan, state)
        sizing = plan["sizing"] || {}
        { "w" => %w[h width], "h" => %w[v height] }.each do |key, (axis, longhand)|
          next unless sizing[axis] == "FIXED" && state[key]

          size_edit(path, plan, longhand, [plan[key].to_f, plan.dig("vars", key)],
                    [state[key], state.dig("vars", key == "w" ? "width" : "height")], :spacing)
        end
      end

      def effects_edit(path, plan, state)
        planned = Array(plan["effects"]).map { |effect| [effect["type"], effect["x"], effect["y"], effect["blur"]] }
        now = Array(state["effects"]).map { |effect| [effect["type"], effect["x"], effect["y"], effect["blur"]] }
        return if planned.length == now.length &&
                  planned.zip(now).all? do |a, b|
                    a[0] == b[0] && a[1..].zip(b[1..]).all? do |x, y|
                      (x.to_f - y.to_f).abs <= 0.5
                    end
                  end

        request_here("#{plan["name"]} (#{path_label(path)}) changed its shadow (not traced back to a rule yet)")
      end

      # A size the designer changed, or bound to another variable: +before+ and
      # +after+ are each [pixels, variable name or nil].
      def size_edit(path, plan, longhand, before, after, scale)
        was, was_var = before
        now, now_var = after
        # Still bound to the same variable: the token's business, whatever its value now.
        return if now.nil? || (now_var && now_var == was_var)

        moved = (now.to_f - was).abs > SIZE_TOLERANCE
        rebound = now_var && now_var != was_var
        return unless moved || rebound

        value = now_var ? code(now_var) : snap(now.to_f, scale)
        from, to = rebound ? [was_var || was, now_var] : [was, now.to_f]
        record(path, plan, longhand, from, to, value, rebind: !!rebound)
      end

      def paint_edit(path, plan, longhands, planned, now)
        was = Array(planned).first
        is = Array(now).first
        return if was.nil? && is.nil?

        if is.nil?
          return longhands.each { |longhand| record(path, plan, longhand, paint_color(was), nil, "transparent") }
        end

        return if was && is["var"] && is["var"] == was["var"] && (is["opacity"].to_f - was["opacity"].to_f).abs < 0.01

        same_color = was && Color.close?(paint_color(was), paint_color(is), tolerance: COLOR_TOLERANCE)
        rebound = is["var"] && is["var"] != was&.dig("var")
        return if same_color && !rebound

        value = is["var"] ? color_code(is) : color_value(paint_color(is))
        from, to = if rebound
                     [was&.dig("var") || (was && paint_color(was)),
                      is["var"]]
                   else
                     [was && paint_color(was), paint_color(is)]
                   end
        longhands.each { |longhand| record(path, plan, longhand, from, to, value, rebind: !!rebound) }
      end

      def opacity_edit(path, plan, was, now)
        return if now.nil? || (now.to_f - was).abs < 0.01

        record(path, plan, "opacity", was, now.to_f, format("%g", now.to_f.round(3)))
      end

      # --- text, instances and icons --------------------------------------------

      def compare_text(plan, state, path)
        if state["characters"] != plan["characters"] && !plan["property"]
          request_here("the text #{plan["characters"].inspect} became #{state["characters"].inspect} " \
                       "(text comes from the template, not the theme)")
        end
        if state["style"] != plan["style"]
          was = @styles[plan["style"]]
          is = @styles[state["style"]]
          if was && is
            text_style_edits(path, plan, was, is)
          else
            request_here("#{plan["name"]} (#{path_label(path)}) took the text style #{state["style"].inspect}")
          end
        end
        paint_edit(path, plan, %w[color], plan["fills"], state["fills"])
      end

      def text_style_edits(path, plan, was, now)
        if (now["size"].to_f - was["size"].to_f).abs > 0.01
          record(path, plan, "font-size", was["size"], now["size"], rem(now["size"].to_f))
        end
        if now["weight"] != was["weight"]
          record(path, plan, "font-weight", was["weight"], now["weight"],
                 now["weight"].to_s)
        end
        return if now["lineHeight"] == was["lineHeight"]

        record(path, plan, "line-height", was["lineHeight"], now["lineHeight"],
               now["lineHeight"] ? snap(now["lineHeight"].to_f, :spacing) : "normal")
      end

      def compare_instance(plan, state, _path)
        if state["component"] != plan["component"]
          return request_here("the nested #{name_of(plan["component"])} became #{name_of(state["component"])}")
        end

        Array(plan["props"]).each do |name, value|
          now = state.dig("props", name)
          next if now.nil? || now.to_s == value.to_s

          request_here("the nested #{name_of(plan["component"])}'s #{name} went from #{value} to #{now}")
        end
      end

      # The plan names an icon bare ("chevron-right"); the file's instance
      # names its icon component ("icon/chevron-right").
      def compare_icon(plan, state, path)
        was = plan["icon"].to_s.delete_prefix("icon/")
        now = state["component"].to_s.delete_prefix("icon/")
        return if was.empty? || now.empty? || was == now

        request_here("the icon #{was} became #{now} (#{path_label(path)})")
      end

      def compare_children(plan, state, path)
        planned = Array(plan["children"]).each_with_index.map do |child, index|
          [path.empty? ? index.to_s : "#{path}/#{index}", child]
        end
        known = planned.to_h
        now = Array(state["children"])
        now.reject { |child| known.key?(child["path"]) }.each do |child|
          request_here("added a layer #{child["name"].inspect} (#{child["type"].downcase}) inside #{plan["name"]}")
        end
        present = now.filter_map { |child| child["path"] if known.key?(child["path"]) }
        planned.each do |child_path, child|
          next if present.include?(child_path) || child["name"] == "spacer"

          request_here("removed the layer #{child["name"].inspect} from #{plan["name"]}")
        end
        if present != planned.map(&:first).select { |child_path| present.include?(child_path) }
          request_here("moved the layers inside #{plan["name"]}")
        end
        now.each do |child|
          next unless known.key?(child["path"])

          if child["hidden"] && !known[child["path"]]["hidden"]
            request_here("hid the layer #{child["name"].inspect} in #{plan["name"]}")
          else
            compare(known[child["path"]], child, child["path"])
          end
        end
      end

      # --- recording ------------------------------------------------------------

      def record(path, plan, longhand, from, to, value, rebind: false)
        selector = rule_for(@at[:component], @at[:variant], path, longhand)
        carried = selector && !@at[:sources].dig("nodes", path, longhand)
        @edits << Edit.new(component: @at[:component], variant: @at[:variant], path: path, node: plan["name"],
                           longhand: longhand, from: from, to: to, value: value, selector: selector, rebind: rebind,
                           carried: carried)
        return if selector

        request_here("#{plan["name"]} #{longhand} #{show(from)} -> #{show(to)}: set outside the theme's rules, " \
                     "and the layer has no cn-* class to carry an override")
      end

      # The rule an edit at this node goes to: the theme rule that set the
      # value, else the node's own cn-* class, which an unlayered override
      # lets carry a value from any layered rule (a component's utilities, the
      # base layer's border color).
      def rule_for(component, variant, path, longhand)
        found = @sources.dig(component, variant) || {}
        rule = found.dig("nodes", path, longhand)
        return rule if rule

        own = Array(found.dig("own", path)).first
        own && ".#{own}"
      end

      # The notes of a rule, one line per node and change, sides folded.
      def notes(edits)
        groups = edits.group_by do |edit|
          [edit.component, edit.variant, edit.node, show(edit.from), show(edit.to), edit.carried]
        end
        groups.map do |(component, variant, node, from, to, carried), list|
          longhands = shorthand(list.to_h { |edit| [edit.longhand, true] }).keys.join(", ")
          note = "#{name_of(component)} · #{variant}: #{node} #{longhands} #{from} -> #{to}"
          carried ? "#{note} (set outside the theme; carried on the layer's own class)" : note
        end
      end

      def request_here(what)
        request(@at[:component], @at[:variant], what)
      end

      def request(component, variant, what)
        @requests << Request.new(component: component, variant: variant, what: what)
      end

      # The rule's selector: the theme's class when every variant using it at
      # this node took the same value, else scoped to the edited variant.
      def scoped(edit)
        sharing = @components[edit.component]["variants"].select do |variant|
          rule_for(edit.component, variant["key"], edit.path, edit.longhand) == edit.selector
        end
        same = @edits.select do |other|
          other.component == edit.component && other.path == edit.path && other.longhand == edit.longhand &&
            other.selector == edit.selector && other.value == edit.value
        end.map(&:variant)
        return edit.selector if sharing.all? { |variant| same.include?(variant["key"]) }

        classes = Array(@sources.dig(edit.component, edit.variant, "classes"))
        return edit.selector if classes.empty?

        compound = classes.map { |name| ".#{name}" }.join
        if edit.path.empty?
          suffix = edit.selector.sub(/\A\.cn-[a-z0-9-]+/, "")
          "#{compound}#{suffix}"
        else
          "#{compound} #{edit.selector}"
        end
      end

      # Longhands folded into shorthands where all their sides agree.
      def shorthand(declarations)
        out = declarations.dup
        fold(out, %w[padding-left padding-right], "padding-inline")
        fold(out, %w[padding-top padding-bottom], "padding-block")
        fold(out, CORNERS.map { |corner| "border-#{corner}-radius" }, "border-radius")
        fold(out, SIDES.map { |side| "border-#{side}-color" }, "border-color")
        fold(out, SIDES.map { |side| "border-#{side}-width" }, "border-width")
        out.sort.to_h
      end

      def fold(declarations, longhands, shorthand)
        values = longhands.map { |longhand| declarations[longhand] }
        return unless values.compact.length == longhands.length && values.uniq.length == 1

        longhands.each { |longhand| declarations.delete(longhand) }
        declarations[shorthand] = values.first
      end

      # --- values ---------------------------------------------------------------

      # A variable's CSS, as the plan carries it for Figma's code syntax.
      def code(name)
        @variables.dig(name, "codeSyntax") || "var(--#{name.tr("/", "-")})"
      end

      def color_code(paint)
        variable = @variables[paint["var"]]
        css = variable ? variable["codeSyntax"] : "var(--#{paint["var"]})"
        opacity = paint["opacity"].to_f
        opacity < 0.999 ? "color-mix(in oklab, #{css} #{(opacity * 100).round}%, transparent)" : css
      end

      # A color written as the token it matches, else as OKLCH.
      def color_value(color)
        token = @variables.values.find do |variable|
          variable["type"] == "COLOR" && variable["values"].values.any? do |value|
            Color.close?(value, color, tolerance: COLOR_TOLERANCE)
          end
        end
        return token["codeSyntax"] if token

        Poetry::Core::Tokens::Color.from_srgb(color.values_at("r", "g", "b"), alpha: color.fetch("a", 1.0)).css
      end

      def paint_color(paint)
        { "r" => paint["r"].to_f, "g" => paint["g"].to_f, "b" => paint["b"].to_f,
          "a" => paint.fetch("opacity", 1.0).to_f }
      end

      # A length written as the step it matches: spacing in quarter-rem steps
      # (Tailwind's calc(var(--spacing) * n), halves allowed), radius as a
      # radius step, anything else in pixels.
      def snap(pixels, scale)
        case scale
        when :spacing
          base = spacing_base
          steps = pixels / base
          return "calc(var(--spacing) * #{format("%g", steps)})" if base && ((steps * 2) - (steps * 2).round).abs < 0.01
        when :radius
          step = @variables.values.find do |variable|
            variable["name"].start_with?("radius") && (variable.dig("values", "default").to_f - pixels).abs < 0.01
          end
          return step["codeSyntax"] if step
        end
        "#{format("%g", pixels.round(2))}px"
      end

      def spacing_base
        @spacing_base ||= @variables.values.filter_map do |variable|
          step = variable["name"][%r{\Aspacing/(\d+(?:_\d+)?)\z}, 1]
          step && (variable.dig("values", "default").to_f / Float(step.tr("_", ".")))
        end.first || 4.0
      end

      def rem(pixels) = "#{format("%g", (pixels / Tokens::REM).round(4))}rem"

      def show(value)
        case value
        when Hash then "##{value.values_at("r", "g", "b").map { |x| format("%02x", (x.to_f * 255).round) }.join}"
        when Numeric then "#{format("%g", value.round(2))}px"
        when nil then "none"
        else value.to_s
        end
      end

      def name_of(id)
        @components.dig(id, "name") || id.to_s.split("/").last.to_s.tr("_", " ").capitalize
      end

      def path_label(path) = path.empty? ? "the root" : "layer #{path}"
    end
  end
end
