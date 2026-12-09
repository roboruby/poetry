# frozen_string_literal: true

module Poetry
  module Ui
    # Hierarchical expandable lists.
    module Tree
      # A hierarchical expandable list - file navigators, nested
      # categories, org structures. The DOM is a flat list of sibling
      # rows; hierarchy lives entirely in server-computed
      # aria-level/posinset/setsize, so no nested markup is needed and
      # the whole tree server-renders. Rows under a collapsed ancestor
      # render hidden. Arrow keys move over visible rows,
      # ArrowLeft/Right collapse and expand (ArrowLeft on a leaf walks to
      # the parent), Enter follows a link row's link and toggles any other
      # parent, a press toggles, and typing jumps to a matching row.
      #
      # Items build through a nested builder (see with_item). Expansion
      # state lives in the DOM - persist it by listening for
      # poetry:tree:toggle and re-rendering with expanded: from your
      # store. href: items navigate, and current: true marks the page
      # being shown: its label says aria-current="page", every row above
      # it carries data-current-ancestor (a collapsed one hides it), and
      # Tab lands on it, or on the collapsed row that holds it. A Tree
      # offers no selection modes.
      #
      # @example
      #   <%= poetry_tree(label: "Files") do |tree| %>
      #     <% tree.with_item(text: "docs", value: "docs", expanded: true) do |docs| %>
      #       <% docs.with_item(text: "intro.md", value: "intro", href: "/docs/intro") %>
      #     <% end %>
      #   <% end %>
      class Component < Poetry::Core::Component
        # Projected into the registry, llms.txt, and the agent surface.
        AGENT_RULES = [
          "Hierarchical expandable lists are a Tree - never hand-rolled nested <ul>s with " \
          "click handlers; the treegrid semantics, expansion keys, and focus rules ride the " \
          "controller.",
          "label: is REQUIRED (the treegrid's accessible name).",
          "Items: tree.with_item(text:, value:, expanded:, disabled:, href:, current:) with " \
          "nesting via the block - the component flattens and computes aria-level/posinset/setsize.",
          "Expansion is client state; persist it by listening for poetry:tree:toggle and " \
          "re-rendering with expanded: from your store.",
          "Navigation destinations take href: (the label renders as a link); a Tree is not a " \
          "menu - actions belong to DropdownMenu, picking to Select/Combobox.",
          "Mark the page being shown with current: true on its item, never with a class: its " \
          "label gets aria-current=\"page\", its row data-current, every row above it " \
          "data-current-ancestor (style a collapsed one with " \
          "[data-current-ancestor]:not([data-expanded])), and it takes Tab."
        ].freeze

        use_stimulus do
          on :root do
            controller :tree do
              register
              action :keydown, on: :keydown
              action :press, on: :click
            end
          end
          on :toggle do
            controller :tree do
              action :pressStart, on: :pointerdown
              action :toggle, on: :click
            end
          end
        end

        option :label, :string, required: true, doc: "The tree's accessible name. Required."

        part "tree", "The treegrid container (role=treegrid, the accessible name) - roving " \
                     "focus, expansion keys, and typeahead ride here; rows are FLAT siblings"
        part "tree-item", "One row (role=row > gridcell) - hierarchy in aria-level/posinset/" \
                          "setsize, indentation via --poetry-tree-level; rows under a " \
                          "collapsed ancestor render hidden",
             states: {
               "data-expanded" => "the row's subtree is open (parents only; aria-expanded " \
                                  "is the canonical twin)",
               "data-disabled" => "the item is disabled (skipped by arrows and typeahead)",
               "data-current" => "the item is the page being shown (current: true; its label " \
                                 "carries aria-current=\"page\")",
               "data-current-ancestor" => "a row above the current one, so it holds the current " \
                                          "page; without data-expanded it hides it",
               "data-value" => { condition: "always - the toggle event's identity" },
               "data-level" => { condition: "always - the 1-based depth (aria-level's twin; " \
                                            "--poetry-tree-level drives the indent)" }
             },
             vars: {
               "--poetry-tree-level" => "the 1-based depth - indentation is " \
                                        "calc((level - 1) * step) in the dictionary"
             }
        part "tree-item-toggle", "The chevron (parents only): tabindex -1, never steals " \
                                 "focus, named by its aria-label (flips Expand/Collapse) and " \
                                 "the row's label - \"Collapse Documents\"",
             states: {
               "data-expand-label" => "always - the localized Expand string the controller " \
                                      "swaps in on collapse",
               "data-collapse-label" => "always - the localized Collapse string the " \
                                        "controller swaps in on expand"
             }
        part "tree-item-label", "The row's text - a link when href: is given; it names the row " \
                                "(aria-labelledby) and, after its word, the row's toggle; the " \
                                "current row's carries aria-current=\"page\""

        # Raises without a label, then consumes the builder block.
        # @api private
        def before_render
          raise ArgumentError, "Tree requires label: (the treegrid's accessible name)" if label.blank?

          # Consume the content block: it runs for its with_item side
          # effects (the builder API), never for output.
          content
        end

        # Declares one row. Nest children by calling with_item again on the
        # yielded builder. Keywords: text: (the row's label, required), value:
        # (the toggle event's identity, defaults to text:), expanded: (render
        # the subtree open), disabled:, href: (the label renders as a link),
        # current: (the page being shown - aria-current="page" on its label).
        #
        # @example
        #   tree.with_item(text: "docs", value: "docs", expanded: true) do |docs|
        #     docs.with_item(text: "intro.md", href: "/docs/intro", current: true)
        #   end
        def with_item(**, &block)
          root_items << Item.new(**).tap { |item| block&.call(item) }
          nil
        end

        # The top-level items, in order.
        # @api private
        def root_items
          @root_items ||= []
        end

        # The items flattened into rows, memoized.
        # @api private
        def rows
          @rows ||= flatten(root_items, level: 1, hidden: false)
        end

        # The root's attributes: this component's markup over the core default.
        def root_attributes
          super(
            {
              "role" => "treegrid",
              "aria-label" => label, "class" => css
            }
          )
        end

        # One row's attributes: its level, position, tab stop and expanded state.
        # @api private
        def row_attributes(row, index)
          # The row is named by its label alone: left to its content, its
          # name would take in the chevron's name too.
          attrs = {
            "id" => row_id(index), "role" => "row", "data-value" => row.value, "data-level" => row.level,
            "aria-labelledby" => label_id(index),
            "aria-level" => row.level, "aria-posinset" => row.posinset,
            "aria-setsize" => row.setsize,
            "tabindex" => index == tab_stop ? "0" : "-1",
            "style" => "--poetry-tree-level: #{row.level}"
          }
          attrs["class"] = css(:item, class: current_classes(row))
          attrs = element_attributes(:item, attrs)
          attrs["aria-expanded"] = row.expanded.to_s if row.expandable
          attrs["data-expanded"] = "" if row.expanded
          attrs["data-current"] = "" if row.current
          attrs["data-current-ancestor"] = "" if row.current_ancestor
          if row.disabled
            attrs["data-disabled"] = ""
            attrs["aria-disabled"] = "true"
          end
          attrs["hidden"] = "" if row.hidden
          attrs
        end

        # One row's expand toggle attributes with its labels and wiring. The
        # toggle is named by its own word (Expand or Collapse, flipped by the
        # controller) and the row's label: "Collapse Documents".
        # @api private
        def toggle_attributes(row, index)
          attrs = {
            "type" => "button", "tabindex" => "-1",
            "data-slot" => "tree-item-toggle",
            "aria-label" => row.expanded ? t("poetry.tree.collapse") : t("poetry.tree.expand"),
            "aria-labelledby" => "#{row_id(index)}-toggle #{label_id(index)}",
            "id" => "#{row_id(index)}-toggle",
            "data-expand-label" => t("poetry.tree.expand"),
            "data-collapse-label" => t("poetry.tree.collapse")
          }
          element_attributes(:toggle, attrs)
        end

        # One row's id by index.
        # @api private
        def row_id(index)
          "#{tree_id}-item-#{index}"
        end

        # One row's label id by index: the row's and its toggle's name.
        # @api private
        def label_id(index)
          "#{row_id(index)}-label"
        end

        # The index of the row Tab lands on: the current row, or, when a
        # collapsed parent hides it, the nearest row above it that shows.
        # The first row when no row is current.
        # @api private
        def tab_stop
          @tab_stop ||= begin
            current = rows.index(&:current)
            current ? current.downto(0).find { |index| takes_tab?(index, current) } : 0
          end
        end

        # The server-stable id the row ids derive from.
        # @api private
        def tree_id
          @tree_id ||= poetry_instance_id("poetry-tree")
        end

        # One flattened row (built by #flatten below).
        # @api private
        Row = Struct.new(
          :text, :value, :href, :level, :posinset, :setsize,
          :expanded, :expandable, :disabled, :hidden, :current, :current_ancestor,
          keyword_init: true
        )

        # The nested builder yielded to item blocks - call with_item on it
        # to declare children. Never constructed directly.
        class Item
          # The item's options and its child items.
          # @api private
          attr_reader :options, :children

          # An item with its options and no children.
          # @api private
          def initialize(**options)
            @options = options
            @children = []
          end

          # Declares a child row; takes the same keywords as the
          # component's with_item and yields its own builder for nesting.
          def with_item(**)
            child = Item.new(**)
            @children << child
            yield child if block_given?
            child
          end
        end

        private

        # The items as rows, depth first, with their levels, positions and hidden state.
        def flatten(items, level:, hidden:)
          items.flat_map.with_index do |item, index|
            expandable = item.children.any?
            expanded = expandable && item.options.fetch(:expanded, false)
            row = Row.new(
              text: item.options.fetch(:text), value: item.options[:value] || item.options.fetch(:text),
              href: item.options[:href], level: level,
              posinset: index + 1, setsize: items.size,
              expanded: expanded, expandable: expandable,
              disabled: item.options.fetch(:disabled, false), hidden: hidden,
              current: item.options.fetch(:current, false), current_ancestor: holds_current?(item)
            )

            [row] + flatten(item.children, level: level + 1, hidden: hidden || !expanded)
          end
        end

        # Whether the current item is somewhere below this one.
        def holds_current?(item)
          item.children.any? { |child| child.options.fetch(:current, false) || holds_current?(child) }
        end

        # The classes a row adds to its item's for being the current one or
        # holding it; nil for any other row, which keeps the item's alone.
        def current_classes(row)
          [(css(:current) if row.current), (css(:current_ancestor) if row.current_ancestor)].compact.join(" ").presence
        end

        # Whether the row at an index at or above the current one takes Tab:
        # it shows, and it is the current row or holds it.
        def takes_tab?(index, current)
          row = rows[index]
          !row.hidden && (index == current || row.current_ancestor)
        end

        private :root_items, :rows, :row_attributes, :toggle_attributes, :row_id, :label_id, :tab_stop,
                :tree_id
      end
    end
  end
end
