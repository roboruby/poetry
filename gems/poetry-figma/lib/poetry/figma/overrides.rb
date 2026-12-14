# frozen_string_literal: true

module Poetry
  module Figma
    # What an instance changes to show content of its own (a table's pager:
    # three pages, the second current, where Pagination's main shows ten),
    # found by laying the page's tree, compiled as its component's own
    # variant, over the main's. Layers it lacks are hidden; a component it
    # holds takes its variant, text, booleans and icons; a text no property
    # carries takes its characters, and a text drawn in another color its
    # fills (a field's typed value against the main's placeholder). The
    # alignment makes as few changes as it can, so the current page lands on
    # the main's current page and only its number changes.
    #
    # Each override names its layer by its place in the main (child indexes
    # from the root) and by its name, which the applier checks. Content the
    # main has no layer for cannot be shown this way, and gives nil.
    #
    # @example
    #   Poetry::Figma::Overrides.between(main_tree, page_tree)
    #   # => [{"path" => [0, 2], "name" => "pagination-item", "visible" => false}, ...]
    module Overrides
      # What a component the instance holds takes from the page: its variant and content, and how its text
      # layers are set (a pager's labels in bold capitals, as the page styles them).
      NESTED = %w[props texts toggles swaps textFills textLooks].freeze

      module_function

      # @param main [Hash] the main's tree, a plan node
      # @param page [Hash] the page's tree, compiled the same way
      # @return [Array<Hash>, nil] the overrides, or nil where the page's content does not fit the main's layers
      def between(main, page)
        found = children(main, page, [])
        found && found[1]
      end

      # [changes, overrides] for one layer of the main against the page's, or nil.
      def node(main, page, path)
        # An icon the page draws bare where the main boxes it (an icon-only button's) is that icon.
        return boxed_icon(main, page, path) if main["type"] == "FRAME" && page["type"] == "ICON" && boxes_icon?(main)
        return image_box(main, page, path) if page["image"] && main["type"] == "FRAME" && boxes_icon?(main)
        return nil unless same_layer?(main, page)

        shown = page["visible"] != false
        out = []
        # A layer a boolean shows (an icon form's text) is the instance's toggles' to set, and a text a
        # property carries shows what the property holds (hidden, it would hide what a designer types).
        if shown != shown?(main) && !main["toggle"] && !carried?(main)
          out << { "path" => path, "name" => main["name"], "visible" => shown }
        end
        return [out.size, out] unless shown

        own = case main["type"]
              when "INSTANCE" then instance(main, page, path)
              when "TEXT" then text(main, page, path)
              # An icon a swap property holds is the instance's swaps' to set.
              when "ICON" then main["icon"] == page["icon"] || main["swap"] ? [0, []] : nil
              else children(main, page, path)
              end
        own && [out.size + own[0], out + own[1]]
      end

      # The same layer in both: an icon is named for its drawing, which a swap changes, and a text a
      # property carries is that property's, whatever the page calls it (a link's label in a span).
      def same_layer?(main, page)
        return false unless main["type"] == page["type"]
        return true if main["type"] == "ICON" || carried?(main)

        main["name"] == page["name"]
      end

      def boxes_icon?(frame) = Array(frame["children"]).map { |kid| kid["type"] } == ["ICON"]

      # An image where the main draws an icon (an avatar in an icon button): the icon's box takes the
      # image and the page's corners, and its icon is hidden (by place: a swap renames it).
      def image_box(main, page, path)
        change = { "path" => path, "name" => main["name"], "image" => page["image"],
                   "radius" => page["radius"] || { "tl" => 0, "tr" => 0, "br" => 0, "bl" => 0 } }
        change["visible"] = true unless shown?(main) || main["toggle"]
        [2, [{ "path" => path + [0], "name" => nil, "visible" => false }, change]]
      end

      def boxed_icon(main, page, path)
        found = node(main["children"].first, page, path + [0])
        return nil unless found

        # The box shows as the page draws the icon; a boolean on the box is the instance's to set.
        out = []
        out << { "path" => path, "name" => main["name"], "visible" => true } unless shown?(main) || main["toggle"]
        [found[0] + out.size, out + found[1]]
      end

      # A component the main holds: the page's takes its own variant and content.
      def instance(main, page, path)
        return nil unless main["component"] == page["component"]

        nested = NESTED.each_with_object({}) do |key, out|
          mine = main[key] || {}
          changed = (page[key] || {}).reject { |name, value| mine[name] == value }
          out[key] = changed unless changed.empty?
        end
        out = nested.empty? ? [] : [{ "path" => path, "name" => main["name"], "nested" => nested }]
        return [nested.values.sum(&:size), out] if main["at"] == page["at"]
        # What the main changes inside it, the page would have to undo: not carried.
        return nil unless Array(main["at"]).empty?

        # Deeper layers are overridden from the outer instance, by their place inside this one.
        deeper = page["at"].map { |each| each.merge("path" => path + each["path"]) }
        [nested.values.sum(&:size) + deeper.size, out + deeper]
      end

      def text(main, page, path)
        change = {}
        # A text a property carries is the instance's texts' to set.
        change["characters"] = page["characters"] if !main["property"] && main["characters"] != page["characters"]
        change["fills"] = page["fills"] if page["fills"] && main["fills"] != page["fills"]
        change.empty? ? [0, []] : [change.size, [{ "path" => path, "name" => main["name"] }.merge(change)]]
      end

      # The page's children laid over the main's in order, each main child matched or hidden,
      # for the fewest changes; a page child left over has no layer to show it.
      def children(main, page, path)
        mains = Array(main["children"])
        pages = Array(page["children"])
        memo = {}
        best = lambda do |i, j|
          memo.fetch([i, j]) do
            memo[[i, j]] = if i == pages.size
                             rest = (j...mains.size).filter_map { |k| hide(mains[k], path + [k]) }
                             [rest.size, rest]
                           elsif j == mains.size
                             false
                           else
                             options = []
                             matched = node(mains[j], pages[i], path + [j])
                             rest = matched && best.call(i + 1, j + 1)
                             options << [matched[0] + rest[0], matched[1] + rest[1]] if rest
                             skip = best.call(i, j + 1)
                             if skip
                               gone = hide(mains[j], path + [j])
                               options << [skip[0] + (gone ? 1 : 0), [gone, *skip[1]].compact]
                             end
                             options.min_by(&:first) || false
                           end
          end
        end
        best.call(0, 0) || nil
      end

      # A main layer the page does not draw: hidden, unless it is already, or a boolean shows it.
      def hide(main, path)
        return nil if !shown?(main) || main["toggle"] || carried?(main)

        { "path" => path, "name" => main["name"], "visible" => false }
      end

      def shown?(node)
        node["visible"] != false
      end

      def carried?(node)
        node["type"] == "TEXT" && !node["property"].nil?
      end
    end
  end
end
