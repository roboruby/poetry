# frozen_string_literal: true

require "json"

module Poetry
  module Figma
    # Reads a rendered page through Chrome: the walker's facts (boxes,
    # computed styles, text, SVG) and, for every element it numbered, the
    # declarations Chrome matched to it, so the compiler can tell which
    # token each value came from.
    #
    # It drives a Ferrum page (Ferrum is the DevTools-protocol client that
    # Cuprite runs on; the host app's test bundle already carries it) and
    # never navigates: the caller loads the page and waits for its fonts.
    #
    # @example
    #   facts = Poetry::Figma::Capture.new(page).read(token_names)
    class Capture
      # The walker's source, run in the page.
      WALKER = File.read(File.join(__dir__, "walker.js"))
      # The longhands whose declared value the compiler reads.
      LONGHANDS = Css::SOURCES.keys.freeze
      # Every property name worth keeping from a matched rule: the
      # longhands and the shorthands that can set them.
      KEPT = Css::SOURCES.values.flatten(1).map(&:first).uniq.freeze

      # @param page [Ferrum::Page] a page Chrome has finished rendering
      def initialize(page)
        @page = page
      end

      # The page's facts with each element's declared values merged in.
      #
      # @param token_names [Array<String>] the color tokens to resolve in light and dark
      # @return [Hash] {"cells" => [...], "tokens" => {...}}
      def read(token_names)
        json = @page.evaluate("JSON.stringify((#{WALKER.strip.delete_suffix(";")})(#{JSON.generate(token_names)}))")
        facts = JSON.parse(json)
        declared = declarations
        facts.fetch("cells").each { |cell| merge(cell.fetch("root"), declared) }
        facts
      end

      private

      # data-pf-id => {longhand => [value, inherited?]} for every element the walker numbered.
      def declarations
        command("DOM.enable")
        command("CSS.enable")
        root = command("DOM.getDocument", depth: 0).dig("root", "nodeId")
        ids = command("DOM.querySelectorAll", nodeId: root, selector: "[data-pf-id]").fetch("nodeIds")
        ids.to_h do |node_id|
          attributes = command("DOM.getAttributes", nodeId: node_id).fetch("attributes").each_slice(2).to_h
          [attributes.fetch("data-pf-id").to_i, winners(command("CSS.getMatchedStylesForNode", nodeId: node_id))]
        end
      end

      # The winning declared value for each longhand, own rules first and,
      # for the inherited longhands, the nearest ancestor that declares one.
      def winners(matched)
        own = flatten(matched["matchedCSSRules"], matched["inlineStyle"])
        out = {}
        LONGHANDS.each do |longhand|
          value = Css.winning(own, longhand)
          if deferred?(value) && Css::INHERITED.include?(longhand)
            value = nil
            Array(matched["inherited"]).each do |entry|
              value = Css.winning(flatten(entry["matchedCSSRules"], entry["inlineStyle"]), longhand)
              break unless deferred?(value)
            end
            out[longhand] = [value, true] unless deferred?(value)
          elsif value
            out[longhand] = [value, false]
          end
        end
        placeholder = Array(matched["pseudoElements"]).find { |entry| entry["pseudoType"] == "placeholder" }
        if placeholder
          value = Css.winning(flatten(placeholder["matches"], nil), "color")
          out["placeholder-color"] = [value, false] if value
        end
        out
      end

      # A value that hands the decision to the parent.
      def deferred?(value)
        value.nil? || %w[inherit unset revert revert-layer].include?(value.to_s.strip)
      end

      # A rule list's declarations as [name, value, important] in cascade
      # order, the user agent's rules left out (they carry no tokens).
      def flatten(rules, inline)
        list = Array(rules).reject { |match| match.dig("rule", "origin") == "user-agent" }.flat_map do |match|
          properties(match.dig("rule", "style"))
        end
        list + properties(inline)
      end

      def properties(style)
        Array(style && style["cssProperties"]).filter_map do |property|
          next if property["disabled"] || property["parsedOk"] == false
          next unless KEPT.include?(property["name"])

          [property["name"], property["value"], property["important"] == true]
        end
      end

      def merge(node, declared)
        return unless node["kind"] == "element"

        node["declared"] = declared.fetch(node["id"], {}).transform_values(&:first)
        Array(node["children"]).each { |child| merge(child, declared) }
      end

      def command(method, **params)
        @page.command(method, **params)
      end
    end
  end
end
