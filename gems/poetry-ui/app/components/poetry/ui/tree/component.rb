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
      # parent, a press toggles, and typing jumps to a matching row. A
      # disabled row is no stop: the arrow keys, Home, End and typing pass
      # over it, the walk to a parent goes on to the nearest row above that
      # is not disabled, a press on it does nothing, and Tab lands on it
      # only when the tree has no other row to land on.
      #
      # Items build through a nested builder (see with_item). Expansion
      # state lives in the DOM - persist it by listening for
      # poetry:tree:toggle and re-rendering with expanded: from your
      # store. href: items navigate, and current: true marks the page
      # being shown: its label says aria-current="page", every row above
      # it carries data-current-ancestor (a collapsed one hides it), and
      # Tab lands on it, or on the collapsed row that holds it.
      #
      # selection_mode: :single or :multiple lets a person select rows.
      # Every row then holds a Checkbox whose native input posts the row's
      # value under selection_name: (selection_name[] in :multiple), so the
      # selection is a form value: nothing selected posts nothing, and
      # selected: takes the posted list straight back. A press on a row,
      # Space, or Enter on a row that is no link, selects it or lets it go,
      # and no longer opens or closes a parent: the chevron and the arrow
      # keys do that. In :multiple, Shift with a press or with Up or Down
      # selects a run of rows, and Ctrl or Cmd with A every row that is not
      # disabled. A disabled row cannot be selected or let go; rendered
      # selected it shows selected and posts nothing. Each change sends
      # poetry:tree:selection-change with the selected values and their
      # count. Every item of a selecting tree needs a value: of its own.
      #
      # with_group(heading:) holds rows in a group of the same tree: a
      # rowgroup named by its heading row, with the group's rows inside
      # it, counted from one. The tree stays one treegrid and one Tab
      # stop, and the arrow keys, Home, End and typing cross from one
      # group into the next; a heading row is never a stop. Items written
      # beside groups stay outside them, each run a set of its own, and a
      # run of selected rows ends at a group's edge.
      #
      # toggle_position: :end writes each row's chevron after its label,
      # at the row's end, where a sidebar keeps it: the document says
      # label, then chevron, so a screen reader meets the label first and
      # the look follows with no reordering in CSS. The label takes the
      # row's free width, so a link row's link reaches from the row's
      # start to its chevron. A selecting tree's box stays first in the
      # row either way.
      #
      # @example
      #   <%= poetry_tree(label: "Files") do |tree| %>
      #     <% tree.with_item(text: "docs", value: "docs", expanded: true) do |docs| %>
      #       <% docs.with_item(text: "intro.md", value: "intro", href: "/docs/intro") %>
      #     <% end %>
      #   <% end %>
      #
      # @example Rows a form posts, and the posted list put back
      #   <%= poetry_tree(label: "Files", selection_mode: :multiple, selection_name: "file_ids",
      #                   selected: params[:file_ids]) do |tree| %>
      #     <% tree.with_item(text: "Budget", value: "budget") %>
      #     <% tree.with_item(text: "Notes", value: "notes") %>
      #   <% end %>
      #
      # @example Groups under headings, in one tree
      #   <%= poetry_tree(label: "Library") do |tree| %>
      #     <% tree.with_group(heading: "Favourites") do |group| %>
      #       <% group.with_item(text: "Inbox") %>
      #     <% end %>
      #     <% tree.with_group(heading: "Folders") do |group| %>
      #       <% group.with_item(text: "Work", expanded: true) do |work| %>
      #         <% work.with_item(text: "Reports") %>
      #       <% end %>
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
          "[data-current-ancestor]:not([data-expanded])), and it takes Tab.",
          "Rows a person selects take selection_mode: :single or :multiple on the tree, never a " \
          "checkbox of your own in a row or a hand-written data-selected: every row gets a Checkbox " \
          "whose native input posts the row's value under selection_name: (selection_name[] in " \
          ":multiple), and every item needs a value: of its own.",
          "Put a selection back with selected: on the tree, a list of values (selected: " \
          "params[:file_ids]) - with_item takes no selected: keyword. Nothing selected posts nothing.",
          "In a selecting tree a press on a row selects it; only the chevron and the arrow keys open " \
          "and close. Follow the selection with the form, or by listening for " \
          "poetry:tree:selection-change ({ values, count }).",
          "Sections of one list are groups of one tree - tree.with_group(heading:) { |group| " \
          "group.with_item(...) } - never a Tree per section under headings of your own: one tree " \
          "is one Tab stop and its arrow keys cross from group to group. A group needs a heading: " \
          "and at least one item.",
          "A chevron after the label (a sidebar's look) is toggle_position: :end on the tree, never " \
          "a CSS order on the toggle: the option writes the label first in the document, which is " \
          "the order a screen reader reads."
        ].freeze

        # What selection_mode: takes.
        SELECTION_MODES = %i[none single multiple].freeze

        # What toggle_position: takes.
        TOGGLE_POSITIONS = %i[start end].freeze

        use_stimulus do
          on :root do
            controller :tree do
              register
              value :selected_label, from: :selected_count_label, if: :multiple?
              action :keydown, on: :keydown
              action :press, on: :click
              # A selecting tree hears each row's box, and reads the rows
              # again once a morph has put the server's attributes back.
              action :selected, on: "poetry:checkbox:change", if: :selects?
              action :refresh, on: :"turbo:morph-element", if: :selects?
            end
          end
          # A row's box (selecting trees only): a press on it never takes
          # focus off the row.
          on :checkbox do
            controller(:tree) { action :selectStart, on: :pointerdown }
          end
          on :toggle do
            controller :tree do
              action :pressStart, on: :pointerdown
              action :toggle, on: :click
            end
          end
        end

        option :label, :string, required: true, doc: "The tree's accessible name. Required."
        option :selection_mode, :symbol, default: :none,
                                         doc: "Whether rows can be selected: :none, :single (one row at a time) or " \
                                              ":multiple. A selecting tree renders a Checkbox in every row, a press " \
                                              "on a row selects it, and only the chevron and the arrow keys open and " \
                                              "close. Every item then needs a value: of its own."
        option :selection_name, :string, default: "selected",
                                         doc: "The field the selected rows' values post under: selection_name in " \
                                              ":single, selection_name[] in :multiple. Nothing selected posts " \
                                              "nothing (add a hidden field of your own to tell none from not " \
                                              "sent), and a disabled row never posts."
        option :selected, :list, default: -> { [] },
                                 doc: "The values of the rows rendered selected - the posted list goes straight " \
                                      "back (selected: params[:file_ids]). A value no row carries is ignored; in " \
                                      ":single the first value that names a row wins. ArgumentError with " \
                                      "selection_mode: :none."
        option :toggle_position, :symbol, default: :start,
                                          doc: "Where a row's chevron is written: :start, before the label, or " \
                                               ":end, after it and at the row's end. The document follows the " \
                                               "option, so with :end a screen reader meets the label first, and " \
                                               "the label takes the row's free width (a link row's link reaches " \
                                               "to the chevron). A selecting tree's box stays first either way."

        validates :selection_mode, inclusion: { in: SELECTION_MODES }
        validates :toggle_position, inclusion: { in: TOGGLE_POSITIONS }

        part "tree", "The treegrid container (role=treegrid, the accessible name) - roving " \
                     "focus, expansion keys, and typeahead ride here; rows are FLAT siblings, " \
                     "of the tree or of a group in it",
             states: {
               "data-selection-mode" => { condition: "a selecting tree (aria-multiselectable says " \
                                                     "so too in multiple)",
                                          values: %w[single multiple] },
               "data-toggle-position" => { condition: "toggle_position: :end - every row's chevron " \
                                                      "is written after its label",
                                           values: %w[end] }
             }
        part "tree-group", "A group of rows (with_group; role=rowgroup, named by its heading) - " \
                           "its heading row first, then its rows as flat siblings, counted from " \
                           "one within the group; a run of selected rows ends at its edge"
        part "tree-group-heading", "A group's heading row (role=row > rowheader, the group's " \
                                   "name) - no row of the tree's: never a Tab stop, and no key " \
                                   "or press lands on it"
        part "tree-item", "One row (role=row > gridcell) - hierarchy in aria-level/posinset/" \
                          "setsize, indentation via --poetry-tree-level; rows under a " \
                          "collapsed ancestor render hidden",
             states: {
               "data-expanded" => "the row's subtree is open (parents only; aria-expanded " \
                                  "is the canonical twin)",
               "data-disabled" => "the item is disabled: the arrow keys, Home, End and typing pass " \
                                  "over it, a press does nothing, and it takes Tab only when no " \
                                  "other row can (aria-disabled is its twin)",
               "data-current" => "the item is the page being shown (current: true; its label " \
                                 "carries aria-current=\"page\")",
               "data-current-ancestor" => "a row above the current one, so it holds the current " \
                                          "page; without data-expanded it hides it",
               "data-selected" => "the row is selected (selecting trees; aria-selected is the " \
                                  "canonical twin and the row's checkbox the store)",
               "data-selected-above" => "the row is selected and shows, and so does the row " \
                                        "showing directly above it - join the two rows' corners on it",
               "data-selected-below" => "the row is selected and shows, and so does the row " \
                                        "showing directly below it",
               "data-value" => { condition: "always - the toggle event's identity, and what a " \
                                            "selected row posts" },
               "data-level" => { condition: "always - the 1-based depth (aria-level's twin; " \
                                            "--poetry-tree-level drives the indent)" }
             },
             vars: {
               "--poetry-tree-level" => "the 1-based depth - indentation is " \
                                        "calc((level - 1) * step) in the dictionary"
             }
        part "tree-item-checkbox", "A row's selection box (selecting trees only): Poetry's Checkbox " \
                                   "wearing this slot, first in the row, tabindex -1 (the tree is one " \
                                   "tab stop; Space on the row presses it), named by its word and the " \
                                   "row's label - \"Select Documents\"",
             states: {
               "data-checked" => "the row is selected (aria-checked in step; the controller " \
                                 "mirrors it onto the row)",
               "data-unchecked" => "the row is not selected"
             }
        part "checkbox-input", "A selection box's native input, beside its button in the row: the " \
                               "form value (selection_name, the row's value) and the store of the " \
                               "selection"
        part "tree-item-toggle", "The chevron (parents only): tabindex -1, never steals " \
                                 "focus, named by its aria-label (flips Expand/Collapse) and " \
                                 "the row's label - \"Collapse Documents\"; before the label, or " \
                                 "after it under toggle_position: :end",
             states: {
               "data-expand-label" => "always - the localized Expand string the controller " \
                                      "swaps in on collapse",
               "data-collapse-label" => "always - the localized Collapse string the " \
                                        "controller swaps in on expand"
             }
        part "tree-item-label", "The row's text - a link when href: is given; it names the row " \
                                "(aria-labelledby) and, after its word, the row's toggle and its " \
                                "selection box; the current row's carries aria-current=\"page\""

        # Raises without a label, consumes the builder block, then refuses a
        # selection the tree cannot hold.
        # @api private
        def before_render
          raise ArgumentError, "Tree requires label: (the treegrid's accessible name)" if label.blank?

          # Consume the content block: it runs for its with_item side
          # effects (the builder API), never for output.
          content
          ensure_selection!
        end

        # Declares one row. Nest children by calling with_item again on the
        # yielded builder. Keywords: text: (the row's label, required), value:
        # (the toggle event's identity, defaults to text:; in a selecting tree
        # it is what the row posts, and every item gives its own), expanded:
        # (render the subtree open), disabled:, href: (the label renders as a
        # link), current: (the page being shown - aria-current="page" on its
        # label).
        #
        # @example
        #   tree.with_item(text: "docs", value: "docs", expanded: true) do |docs|
        #     docs.with_item(text: "intro.md", href: "/docs/intro", current: true)
        #   end
        def with_item(**, &block)
          root_items << Item.new(**).tap { |item| block&.call(item) }
          nil
        end

        # Declares a group of rows under a heading, inside the same tree:
        # call with_item on the yielded builder for each of the group's
        # rows, nesting as anywhere else. heading: is required (the
        # group's accessible name) and a group with no item is refused.
        # The tree stays one Tab stop, and the arrow keys cross from one
        # group into the next. Items written beside groups stay outside
        # them.
        #
        # @example
        #   tree.with_group(heading: "Favourites") do |group|
        #     group.with_item(text: "Inbox", href: "/inbox")
        #   end
        def with_group(heading:, &block)
          raise ArgumentError, "Tree group requires heading: (the group's accessible name)" if heading.blank?

          group = Group.new(heading)
          block&.call(group)
          raise ArgumentError, "Tree group requires at least one item" if group.children.empty?

          root_items << group
          nil
        end

        # The top-level items and groups, in the order written.
        # @api private
        def root_items
          @root_items ||= []
        end

        # The rows in the sections they render in, memoized: each group
        # is one, and so is each run of top-level items outside any
        # group. Every row knows whether selected: names it.
        # @api private
        def sections
          @sections ||= mark_selected(build_sections)
        end

        # Every row of the tree in reading order, across its sections:
        # what a row's id and the tab stop count by.
        # @api private
        def rows
          @rows ||= sections.flat_map(&:rows)
        end

        # Whether rows can be selected (selection_mode: :single or :multiple).
        # @api private
        def selects?
          selection_mode == :single || multiple?
        end

        # Whether several rows can be selected at once.
        # @api private
        def multiple?
          selection_mode == :multiple
        end

        # Whether a row's chevron is written after its label
        # (toggle_position: :end).
        # @api private
        def toggle_at_end?
          toggle_position == :end
        end

        # The localized count-announcement template.
        # @api private
        def selected_count_label = t("poetry.tree.selected_count")

        # The root's attributes: this component's markup over the core default.
        def root_attributes
          attrs = {
            "role" => "treegrid",
            "aria-label" => label, "class" => css
          }
          if selects?
            attrs["data-selection-mode"] = selection_mode
            attrs["aria-multiselectable"] = "true" if multiple?
          end
          attrs["data-toggle-position"] = "end" if toggle_at_end?
          super(attrs)
        end

        # A group's attributes: a rowgroup named by its heading.
        # @api private
        def group_attributes(section)
          element_attributes(:group, { "role" => "rowgroup", "aria-labelledby" => heading_id(section) })
        end

        # A group's heading row: a row of the grid that is no row of the
        # tree's, so it carries no level, no place and no tab stop.
        # @api private
        def group_heading_attributes
          element_attributes(:group_heading, { "role" => "row" })
        end

        # The id of a group's heading, which names the group: groups are
        # counted from zero in the order written.
        # @api private
        def heading_id(section)
          "#{tree_id}-group-#{section.number}-heading"
        end

        # One row's attributes: its level, position, tab stop and expanded
        # state, and in a selecting tree whether it is selected.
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
          attrs["class"] = css(:item, class: row_classes(row))
          attrs = element_attributes(:item, attrs)
          attrs["aria-expanded"] = row.expanded.to_s if row.expandable
          attrs["data-expanded"] = "" if row.expanded
          attrs["data-current"] = "" if row.current
          attrs["data-current-ancestor"] = "" if row.current_ancestor
          attrs.merge!(selection_attributes(row)) if selects?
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

        # One row's selection box: Poetry's Checkbox wearing the
        # tree-item-checkbox slot, whose native input carries the row's
        # value to the form (selection_name, or selection_name[] when
        # several rows can be selected; nothing when unchecked). It takes
        # no Tab - the tree is one tab stop - and is named by its word and
        # the row's label: "Select Documents". A disabled row's box is
        # disabled, and so posts nothing.
        # @api private
        def checkbox_options(row, index)
          box_id = "#{row_id(index)}-checkbox"
          markup = {
            "data-slot" => "tree-item-checkbox", "id" => box_id, "tabindex" => "-1",
            "aria-labelledby" => "#{box_id} #{label_id(index)}"
          }
          {
            name: multiple? ? "#{selection_name}[]" : selection_name,
            value: row.value, unchecked_value: nil,
            checked: row.selected, disabled: row.disabled,
            label: t("poetry.tree.select"),
            **element_attributes(:checkbox, markup)
          }
        end

        # One row's id by index.
        # @api private
        def row_id(index)
          "#{tree_id}-item-#{index}"
        end

        # One row's label id by index: the row's name, and after their own
        # words its toggle's and its selection box's.
        # @api private
        def label_id(index)
          "#{row_id(index)}-label"
        end

        # A label's classes: its own, and with the chevron after it the
        # ones that give it the row's free width.
        # @api private
        def label_classes
          toggle_at_end? ? css(:label, class: css(:label_before_toggle)) : css(:label)
        end

        # The index of the row Tab lands on: the current row, or, when a
        # collapsed parent hides it, the nearest row above it that shows -
        # the collapsed row that holds it, as every row between the two is
        # hidden under it. When no row is current, or the one found is
        # disabled, the first row that shows and is not disabled; and the
        # first row of all when every row that shows is disabled, so Tab
        # still finds the tree.
        # @api private
        def tab_stop
          @tab_stop ||= begin
            current = rows.index(&:current)
            held = current.downto(0).find { |index| !rows[index].hidden } if current
            held = nil if held && rows[held].disabled
            held || rows.index { |row| !row.hidden && !row.disabled } || 0
          end
        end

        # The server-stable id the row ids derive from.
        # @api private
        def tree_id
          @tree_id ||= poetry_instance_id("poetry-tree")
        end

        # One flattened row (built by #flatten below). The last three say
        # whether the row is selected, and whether the row showing above it
        # and the one below are too.
        # @api private
        Row = Struct.new(
          :text, :value, :href, :level, :posinset, :setsize,
          :expanded, :expandable, :disabled, :hidden, :current, :current_ancestor,
          :selected, :selected_above, :selected_below,
          keyword_init: true
        )

        # One section of the tree (built by #build_sections below): a
        # group, with its number among the groups, or a run of top-level
        # items outside any group, with neither; then its rows, and the
        # place its first row has among all the tree's rows, where the
        # count of its rows starts.
        # @api private
        Section = Struct.new(:group, :number, :rows, :start, keyword_init: true)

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

        # The builder yielded to a group's block - call with_item on it to
        # declare the group's rows, as on an item's builder. Never
        # constructed directly.
        class Group < Item
          # The group's heading text.
          # @api private
          attr_reader :heading

          # A group with its heading and no rows.
          # @api private
          def initialize(heading)
            super()
            @heading = heading
          end
        end

        private

        # The top-level items and groups cut into sections, in the order
        # written: a group is a section, and so is each run of items
        # between groups. Rows are counted within their section, so a
        # group's top rows are level 1 and placed among themselves.
        def build_sections
          groups = root_items.grep(Group)
          runs = root_items.slice_when { |above, below| above.is_a?(Group) || below.is_a?(Group) }
          runs.each_with_object([]) do |run, built|
            group = run.find { |entry| entry.is_a?(Group) }
            rows = flatten(group ? group.children : run, level: 1, hidden: false)
            built << Section.new(group: group, number: groups.index(group), rows: rows,
                                 start: built.sum { |section| section.rows.size })
          end
        end

        # The items as rows, depth first, with their levels, positions and hidden state.
        def flatten(items, level:, hidden:)
          items.flat_map.with_index do |item, index|
            expandable = item.children.any?
            expanded = expandable && item.options.fetch(:expanded, false)
            row = Row.new(
              text: item.options.fetch(:text), value: value_of(item),
              href: item.options[:href], level: level,
              posinset: index + 1, setsize: items.size,
              expanded: expanded, expandable: expandable,
              disabled: item.options.fetch(:disabled, false), hidden: hidden,
              current: item.options.fetch(:current, false), current_ancestor: holds_current?(item)
            )

            [row] + flatten(item.children, level: level + 1, hidden: hidden || !expanded)
          end
        end

        # An item's value: its value:, or its text. A selecting tree posts
        # the value, so there an item without one is refused by name.
        def value_of(item)
          given = item.options[:value]
          if selects? && given.blank?
            raise ArgumentError, "Tree item #{item.options[:text].inspect} needs a value: - a selecting tree " \
                                 "posts each selected row's value"
          end

          given || item.options.fetch(:text)
        end

        # Whether the current item is somewhere below this one.
        def holds_current?(item)
          item.children.any? { |child| child.options.fetch(:current, false) || holds_current?(child) }
        end

        # Refuses what the selection cannot hold: selected: on a tree that
        # does not select, and in one that does, two rows with one value
        # (each selected row posts its own; an item with none is refused as
        # the rows are built).
        def ensure_selection!
          unless selects?
            return if selected.empty?

            raise ArgumentError, "Tree selected: needs selection_mode: :single or :multiple - a tree that " \
                                 "does not select has no selection to put back"
          end

          shared, = rows.map { |row| row.value.to_s }.tally.find { |_value, count| count > 1 }
          return unless shared

          raise ArgumentError, "Tree items share the value #{shared.inspect} - in a selecting tree each row " \
                               "posts a value of its own"
        end

        # Marks the rows selected: names - every one of them when several
        # can be selected, else the first that names a row - and, on each
        # selected row that shows, whether the row showing directly above
        # it and the one directly below are selected too. A collapsed
        # parent's hidden rows stand between no two rows, and a run ends
        # where its section does: a heading row, or a group's edge, stands
        # between the two rows on either side of it. Hands the sections
        # back.
        def mark_selected(built)
          flat = built.flat_map(&:rows)
          named = selected & flat.map { |row| row.value.to_s }
          named = named.first(1) unless multiple?
          flat.each { |row| row.selected = named.include?(row.value.to_s) }
          built.each do |section|
            section.rows.reject(&:hidden).each_cons(2) do |above, below|
              next unless above.selected && below.selected

              above.selected_below = true
              below.selected_above = true
            end
          end
        end

        # What a selecting tree's row says of its selection: aria-selected
        # as true or false (a disabled row that is not selected says
        # nothing - it cannot be selected), data-selected, and the two
        # marks of a run.
        def selection_attributes(row)
          attrs = {}
          attrs["aria-selected"] = row.selected.to_s if row.selected || !row.disabled
          attrs["data-selected"] = "" if row.selected
          attrs["data-selected-above"] = "" if row.selected_above
          attrs["data-selected-below"] = "" if row.selected_below
          attrs
        end

        # The classes a row adds to its item's: for being the current one or
        # holding it (each mark names its element), and in a selecting tree
        # the selected look. nil for a row that adds none, which keeps the
        # item's alone.
        def row_classes(row)
          marks = %i[current current_ancestor].select { |mark| row[mark] }
          marks << :selectable if selects?
          marks.map { |mark| css(mark) }.presence
        end

        private :root_items, :sections, :rows, :selects?, :multiple?, :toggle_at_end?, :selected_count_label,
                :group_attributes, :group_heading_attributes, :heading_id, :row_attributes,
                :toggle_attributes, :checkbox_options, :row_id, :label_id, :label_classes, :tab_stop, :tree_id
      end
    end
  end
end
