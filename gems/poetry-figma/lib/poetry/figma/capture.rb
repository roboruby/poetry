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
      # Finds, in each cell marked data-pf-state, the element a pointer or
      # keyboard would put in that state: the component's root when it is
      # interactive, else its own trigger, control or input (never a nested
      # component's, which has states of its own). Marks it, and the
      # elements around it up to the cell, for {FORCED}.
      MARK_STATES = <<~JS
        (() => {
          const INTERACTIVE = "button, a[href], input, textarea, select, [role=button], [role=switch], " +
            "[role=checkbox], [role=combobox], [tabindex]:not([tabindex='-1'])";
          for (const cell of document.querySelectorAll("[data-pf-state]")) {
            const dir = cell.getAttribute("data-pf-component");
            const root = cell.querySelector(`[data-component="${dir}"]`);
            if (!root) continue;
            let target = root.matches(INTERACTIVE) ? root : null;
            for (const el of target ? [] : root.querySelectorAll(`[data-slot^="${dir.replace(/_/g, "-")}-"]`)) {
              if (!/-(trigger|control|input)$/.test(el.dataset.slot) || el.closest("[data-component]") !== root) continue;
              target = el.matches(INTERACTIVE) ? el
                : [...el.querySelectorAll(INTERACTIVE)].find((inner) => inner.closest("[data-component]") === root);
              if (target) break;
            }
            if (!target) continue;
            const state = cell.getAttribute("data-pf-state");
            target.setAttribute("data-pf-force", state);
            for (let up = target.parentElement; up && up !== cell; up = up.parentElement) {
              up.setAttribute("data-pf-force-up", state);
            }
          }
        })()
      JS
      # The pseudo-classes each state forces: on the element, and around it
      # (a hovered element's ancestors are hovered too; a focused one's hold focus within).
      FORCED = {
        "hover" => [%w[hover], %w[hover]],
        "pressed" => [%w[hover active], %w[hover active]],
        "focus" => [%w[focus focus-visible focus-within], %w[focus-within]]
      }.freeze
      # The longhands whose declared value the compiler reads.
      LONGHANDS = Css::SOURCES.keys.freeze
      # Every property name worth keeping from a matched rule: the
      # longhands and the shorthands that can set them.
      KEPT = Css::SOURCES.values.flatten(1).map(&:first).uniq.freeze

      # The selector a matched rule applied through: the one of its list that
      # matched, inside the rules it is nested in (Tailwind writes an
      # `@apply has-[>svg]:px-3` as a nested `&:has(>svg)` rule). Chrome
      # lists the nesting selectors innermost first.
      #
      # @param match [Hash] one of CSS.getMatchedStylesForNode's matchedCSSRules
      # @return [String, nil]
      def self.selector(match)
        rule = match["rule"] || {}
        list = rule.dig("selectorList", "selectors") || []
        index = Array(match["matchingSelectors"]).first
        text = (index && list[index]&.fetch("text", nil)) || rule.dig("selectorList", "text")
        return nil unless text

        Array(rule["nestingSelectors"]).reduce(text.strip) do |inner, outer|
          inner.include?("&") ? inner.gsub("&", outer.strip) : "#{outer.strip} #{inner}"
        end
      end

      # @param page [Ferrum::Page] a page Chrome has finished rendering
      def initialize(page)
        @page = page
      end

      # The page's facts with each element's declared values merged in.
      #
      # Nearly all of a read is Chrome matching each element's rules (CSS.getMatchedStylesForNode, 140 to 200
      # ms an element; Button's page has 1,080), and a tab does that on one thread. Other tabs on the same page
      # share the work: each is put in the same states and numbered by the same walker, then asked for its
      # share of the elements, all at once. Four tabs matched 240 elements in 12 s where one took 47
      # (measured 2026-12-13); the facts are the same.
      #
      # @param token_names [Array<String>] the color tokens to resolve in light and dark
      # @param hidden [Boolean] read closed panels too, marked hidden (a screen's accordion answers)
      # @param helpers [Array<Ferrum::Page>] other tabs on the same page, loaded and settled as this one is
      # @return [Hash] {"cells" => [...], "tokens" => {...}}
      def read(token_names, hidden: false, helpers: [])
        readers = [self] + helpers.map { |tab| Capture.new(tab) }
        walked = at_once(readers) { |reader| reader.send(:walk, token_names, hidden) }
        declared = at_once(readers.each_with_index.to_a) do |reader, share|
          reader.send(:declarations, walked[share].first, share, readers.size)
        end.reduce({}, :merge)
        facts = walked.first.last
        facts.fetch("cells").each { |cell| merge(cell.fetch("root"), declared) }
        facts
      end

      private

      # Puts each state cell's element in its state, as DevTools' :hov
      # panel does; the states hold for the screenshots taken after.
      def force_states(document)
        @page.evaluate(MARK_STATES)
        ids = command("DOM.querySelectorAll", nodeId: document,
                                              selector: "[data-pf-force], [data-pf-force-up]").fetch("nodeIds")
        ids.each do |node_id|
          attributes = command("DOM.getAttributes", nodeId: node_id).fetch("attributes").each_slice(2).to_h
          classes = if attributes["data-pf-force"]
                      FORCED.fetch(attributes["data-pf-force"]).first
                    else
                      FORCED.fetch(attributes["data-pf-force-up"]).last
                    end
          command("CSS.forcePseudoState", nodeId: node_id, forcedPseudoClasses: classes)
        end
      end

      # Each item on a thread of its own, the answers in the items' order.
      def at_once(items, &)
        return items.map(&) if items.size == 1

        items.map { |item| Thread.new { yield(*item) } }.map(&:value)
      end

      # The page put in its states and numbered: its document, and the walker's facts.
      def walk(token_names, hidden)
        command("DOM.enable")
        command("CSS.enable")
        document = command("DOM.getDocument", depth: 0).dig("root", "nodeId")
        force_states(document)
        walker = WALKER.strip.delete_suffix(";")
        arguments = [token_names, { hidden: }].map { |argument| JSON.generate(argument) }.join(", ")
        [document, JSON.parse(@page.evaluate("JSON.stringify((#{walker})(#{arguments}))"))]
      end

      # data-pf-id => {longhand => [value, inherited?]} for the elements the walker numbered: every one, or a
      # tab's share of them (by their place in the document, the same in every tab).
      def declarations(root, share = 0, shares = 1)
        ids = command("DOM.querySelectorAll", nodeId: root, selector: "[data-pf-id]").fetch("nodeIds")
        ids.each_with_index.filter_map do |node_id, place|
          next unless place % shares == share

          attributes = command("DOM.getAttributes", nodeId: node_id).fetch("attributes").each_slice(2).to_h
          [attributes.fetch("data-pf-id").to_i, winners(command("CSS.getMatchedStylesForNode", nodeId: node_id))]
        end.to_h
      end

      # The winning declared value for each longhand, own rules first and,
      # for the inherited longhands, the nearest ancestor that declares one.
      def winners(matched)
        own = flatten(matched["matchedCSSRules"], matched["inlineStyle"])
        out = {}
        LONGHANDS.each do |longhand|
          value, selector = Css.winning(own, longhand, source: true)
          if deferred?(value) && Css::INHERITED.include?(longhand)
            value = nil
            Array(matched["inherited"]).each do |entry|
              value, selector = Css.winning(flatten(entry["matchedCSSRules"], entry["inlineStyle"]), longhand,
                                            source: true)
              break unless deferred?(value)
            end
            out[longhand] = [value, true, selector] unless deferred?(value)
          elsif value
            out[longhand] = [value, false, selector]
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

      # A rule list's declarations as [name, value, important, selector] in
      # cascade order, the user agent's rules left out (they carry no tokens).
      def flatten(rules, inline)
        list = Array(rules).reject { |match| match.dig("rule", "origin") == "user-agent" }.flat_map do |match|
          properties(match.dig("rule", "style"), Capture.selector(match))
        end
        list + properties(inline, "style")
      end

      def properties(style, selector)
        Array(style && style["cssProperties"]).filter_map do |property|
          next if property["disabled"] || property["parsedOk"] == false
          next unless KEPT.include?(property["name"])

          [property["name"], property["value"], property["important"] == true, selector]
        end
      end

      def merge(node, declared)
        return unless node["kind"] == "element"

        node["declared"] = declared.fetch(node["id"], {}).transform_values(&:first)
        node["sources"] = declared.fetch(node["id"], {}).transform_values { |entry| entry[2] }.compact
        Array(node["children"]).each { |child| merge(child, declared) }
      end

      def command(method, **params)
        @page.command(method, **params)
      end
    end
  end
end
