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
      # ArrowLeft/Right collapse and expand (ArrowRight on an open row
      # goes to the first row inside it, ArrowLeft on a leaf to its
      # parent), Enter follows a link row's link and toggles any other
      # parent, a press toggles, and typing jumps to a matching row. A
      # disabled row is no stop: the arrow keys, Home, End and typing pass
      # over it, the walk to a parent goes on to the nearest row above that
      # is not disabled, a press on it does nothing, and Tab lands on it
      # only when the tree has no other row to land on.
      #
      # Items build through a nested builder (see with_item). Expansion
      # state lives in the DOM - persist it by listening for
      # poetry:tree:toggle and re-rendering with expanded: from your
      # store. A refresh that morphs the page leaves what a person opened,
      # closed and selected with the item of the same value:, wherever it
      # stands now, and what they left alone follows the server. href:
      # items navigate, and current: true marks the page being shown: its
      # label says aria-current="page", every row above it carries
      # data-current-ancestor (a collapsed one hides it), and Tab lands on
      # it, or on the collapsed row that holds it.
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
      # reorderable: true lets a person move a row, the rows under it
      # going with it: among the rows of its own parent, and to another
      # parent. Every item then needs a value: (the id a move names) and
      # a url: (where its PATCH goes, the record's own update route).
      # Each row gains a grip a pointer drags it by and four buttons,
      # each a PATCH that works with no JavaScript: Up and Down for its
      # place among its siblings, Outdent (after its parent, a level
      # out) and Indent (under the sibling above it, as its last). Alt
      # with Up or Down, and Alt and Shift with Left or Right, press the
      # focused row's buttons. A drag lands a row on a line between two
      # rows, at the level the pointer's sideways travel chooses where a
      # folder ends, or onto a row, to go under it. A move names
      # records, never an index, in two fields: the position (param:,
      # position unless named) is first, last, or JSON {"before":id} /
      # {"after":id}, always a sibling under the new parent, the values
      # the positioning gem reads; the parent (parent_param:, parent_id
      # unless named) is the new parent's value, empty at the top level.
      # The tree offers no move of a row under itself, and the server
      # still refuses one. No row moves on the page until the server
      # answers: a drag draws a line where the row would land, or marks
      # the row it would go under. One move at a time; then the page
      # shows the server's order (a refresh, a Turbo Stream or a
      # redirect), and a refused move leaves the row where it was and
      # says so on the tree's status row and to assistive technology.
      # Row ids are made from value:, and the tree's from id:, key: or
      # its label, so a morph that brings the order back pairs every row
      # with itself and the folders a person opened stay open. In a tree
      # with groups a row stays in its group.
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
      #
      # @example Rows a person moves, each move saved by the server
      #   <%= poetry_tree(label: "Files", reorderable: true) do |tree| %>
      #     <% tree.with_item(text: "Documents", value: documents.id, url: folder_path(documents),
      #                       expanded: true) do |node| %>
      #       <% node.with_item(text: "Budget", value: budget.id, url: folder_path(budget)) %>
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
          "the order a screen reader reads.",
          "Rows a person puts in order, or moves from one parent to another, take reorderable: true " \
          "on the tree, never a sortable script of your own over its rows: give every item value: " \
          "(the record's id, what a move names) and url: (the record's own update route). Each row " \
          "gets a grip and Up, Down, Outdent and Indent buttons that work with no JavaScript; Alt " \
          "with Up or Down, and Alt and Shift with Left or Right, move the focused row.",
          "A move names records, never an index, in two fields: the position (param:, default " \
          "position) is first, last, or JSON {\"before\":id} / {\"after\":id}, naming a sibling under " \
          "the new parent, the positioning gem's own values; the parent (parent_param:, default " \
          "parent_id) is the new parent's id, empty at the top level. The controller looks the " \
          "parent up among the records the person may change and calls @node.update!(parent: parent, " \
          "position: params.expect(:position)) on a model positioned within its parent.",
          "Answer a move sent by Turbo with a Turbo Stream, which is the answer, or with nothing to " \
          "draw, after which the tree asks for a refresh: 204 or a bare 200 for a move made, a bare " \
          "422 for one refused. A refusal may carry a Turbo Stream too, to say why in an element of " \
          "your own or to render the tree as it stands, and no refresh follows it; never answer one " \
          "with a page. The line on the tree's status row is the tree's own " \
          "(poetry.tree.messages.failed), the same for every refusal. Answer a form sent with no " \
          "JavaScript with a 303 redirect back, and put turbo_refreshes_with method: :morph, scroll: " \
          ":preserve in the layout, so a refresh keeps the folders a person opened.",
          "Refuse a row moved under itself or under a row of its own, with a validation on the " \
          "model: the tree offers no such move, and a request can still ask.",
          "Never put a reorderable tree inside a form: every row holds a form of its own, and HTML " \
          "drops a form nested in another, so the row's buttons would submit the outer one. A tree " \
          "that selects and reorders therefore posts no selection through a form around it: follow " \
          "the selection by listening for poetry:tree:selection-change."
        ].freeze

        # What selection_mode: takes.
        SELECTION_MODES = %i[none single multiple].freeze

        # What toggle_position: takes.
        TOGGLE_POSITIONS = %i[start end].freeze

        # The moves a reorderable tree's row can make, in the order its
        # buttons render, each with the icon it shows: two for its place
        # among its siblings, two for its level.
        MOVES = { up: :"chevron-up", down: :"chevron-down", outdent: :"list-indent-decrease",
                  indent: :"list-indent-increase" }.freeze

        # The announcements a reorderable tree's controller fills in
        # ({label}, {other}, {parent}).
        MESSAGES = %i[before after first last into unmoved failed].freeze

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
              # A reorderable tree hears every row's form: it sends one
              # move at a time and reads the server's answer.
              value :messages, from: :messages_json, if: :reorderable
              action :submit, on: :submit, if: :reorderable
              action :submit_end, on: "turbo:submit-end", if: :reorderable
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
          # A reorderable tree's row: the grip a pointer drags it by, its
          # move buttons (a press never takes focus off the row), and the
          # cell a refused move is written in.
          on :grip do
            controller :tree do
              action :grab, on: :pointerdown
              action :drag, on: :pointermove
              action :drop, on: :pointerup
              action :cancel, on: :pointercancel
            end
          end
          on :move do
            controller(:tree) { action :pressStart, on: :pointerdown }
          end
          on :status_text do
            controller(:tree) { target :status }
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

        option :reorderable, :boolean, default: false,
                                       doc: "true lets a person move a row among the rows of its own parent " \
                                            "and to another parent: every row gets a grip and Up, Down, Outdent " \
                                            "and Indent buttons, each a PATCH to the item's url:, and every item " \
                                            "then needs a value: and a url:. false renders the tree with none " \
                                            "of it, url: or not."
        option :param, :string, default: "position",
                                doc: "The name of the field a reorderable tree sends a move's position in: " \
                                     "first, last, or JSON naming the sibling the row goes before or after."
        option :parent_param, :string, default: "parent_id",
                                       doc: "The name of the field a reorderable tree sends a move's parent " \
                                            "in: the value of the row the moved row goes under, empty at the " \
                                            "top level."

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
                                           values: %w[end] },
               "data-reorderable" => { condition: "reorderable: true - every row holds a grip and " \
                                                  "its form" },
               "data-busy" => "a move is waiting for the server's answer (aria-busy is its twin); " \
                              "written by the controller, and gone when the server's order is rendered",
               "data-dragging" => "a row is held by its grip"
             },
             vars: {
               "--poetry-tree-drop-level" => "the depth of the line a drag draws, written by the " \
                                             "controller while a row is held: indent the line with " \
                                             "it as --poetry-tree-level indents a row"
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
                                            "--poetry-tree-level drives the indent)" },
               "data-dragging" => "the row is held by its grip (reorderable trees); it stays where " \
                                  "it is until the server answers",
               "data-drop-position" => { condition: "a held row would land at this row: draw the line " \
                                                    "above it (before) or under it (after), indented by " \
                                                    "--poetry-tree-drop-level, or mark the row itself " \
                                                    "(on), which the held row would go under",
                                         values: %w[before after on] }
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
        part "tree-item-grip", "What a pointer drags a row by (reorderable trees only): first in " \
                               "the row, hidden from assistive technology, which moves rows with " \
                               "the buttons, and hidden when scripting is off"
        part "tree-item-moves", "A row's moves (reorderable trees only), last in the row: its forms " \
                                "and their buttons, in the order Up, Down, Outdent, Indent. The " \
                                "buttons are Poetry Buttons that say data-move (up, down, outdent, " \
                                "indent), take no Tab and are named for the row - \"Move Budget up\"; " \
                                "a move the row cannot make is a disabled button with no form"
        part "tree-item-form", "A form of a row: a PATCH to the item's url: that sends one move, the " \
                               "position in its button and the parent in a hidden field. The first " \
                               "holds Up and Down, the parent the row has, and the field a drag " \
                               "sends through; Outdent and Indent each have their own, with the " \
                               "parent the move names"
        part "tree-item-field", "The hidden field a drag sends its position in, switched off otherwise"
        part "tree-item-parent", "The hidden field of a form that names the parent its move puts the " \
                                 "row under (parent_param:), empty at the top level; a drag writes the " \
                                 "first form's for the time of its sending"
        part "tree-status", "The row that closes a reorderable tree (role=row): it shows only while " \
                            "it says a move was refused, and is no row of the tree's - never a Tab " \
                            "stop, and no key or press lands on it"
        part "tree-status-text", "The status row's cell: what a refused move says, empty otherwise " \
                                 "(the announcement reaches assistive technology)"

        # Raises without a label, consumes the builder block, then refuses a
        # selection the tree cannot hold and rows a reorderable tree cannot
        # move.
        # @api private
        def before_render
          raise ArgumentError, "Tree requires label: (the treegrid's accessible name)" if label.blank?

          # Consume the content block: it runs for its with_item side
          # effects (the builder API), never for output.
          content
          ensure_selection!
          ensure_moves!
        end

        # Declares one row. Nest children by calling with_item again on the
        # yielded builder. Keywords: text: (the row's label, required), value:
        # (the toggle event's identity, defaults to text:; in a selecting tree
        # it is what the row posts, and every item gives its own), expanded:
        # (render the subtree open), disabled:, href: (the label renders as a
        # link), current: (the page being shown - aria-current="page" on its
        # label), url: (where a reorderable tree sends the row's move, the
        # record's own update route; every item of one needs it, and a
        # value: of its own).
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

        # The announcements of a reorderable tree, as the controller reads
        # them.
        # @api private
        def messages_json
          MESSAGES.to_h { |name| [name, t("poetry.tree.messages.#{name}")] }.to_json
        end

        # The moves among a row's siblings, each with whether it is off:
        # Up goes before the sibling above and Down after the sibling
        # below, under the parent the row has, so the first of its
        # siblings has no Up and the last no Down, and a disabled row has
        # neither.
        #
        # @param row [Row]
        # @return [Array<Move>]
        # @api private
        def place_moves(row)
          [
            Move.new(name: :up, position: beside(:before, row.above), parent: row.under,
                     disabled: row.disabled || row.above.nil?),
            Move.new(name: :down, position: beside(:after, row.below), parent: row.under,
                     disabled: row.disabled || row.below.nil?)
          ]
        end

        # The moves between levels, each with whether it is off: Outdent
        # goes after the row's parent, under that row's own parent, so a
        # top-level row has none; Indent goes under the sibling above, as
        # its last, so the first of its siblings has none; and a disabled
        # row has neither.
        #
        # @param row [Row]
        # @return [Array<Move>]
        # @api private
        def level_moves(row)
          [
            Move.new(name: :outdent, position: beside(:after, row.under), parent: row.over,
                     disabled: row.disabled || row.under.nil?),
            Move.new(name: :indent, position: ("last" unless row.above.nil?), parent: row.above,
                     disabled: row.disabled || row.above.nil?)
          ]
        end

        # A move button's options for the Button it renders: a submit of
        # the row's form that takes no Tab (the tree is one tab stop) and
        # is named for the row - "Move Budget up".
        #
        # @param row [Row]
        # @param move [Move]
        # @return [Hash]
        # @api private
        def move_options(row, move)
          { type: :submit, variant: :ghost, size: :"icon-xs", disabled: move.disabled,
            label: t("poetry.tree.#{move.name}", label: row.text), name: param, value: move.position, class: css(:move),
            **element_attributes({ "data-move" => move.name, "tabindex" => "-1" }, stimulus: :move) }
        end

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
          attrs.merge!(reorderable_attributes) if reorderable
          super(attrs)
        end

        # What a reorderable tree's root adds: that it is one, and an id
        # that is the same in every render, so the tree a refresh or a
        # stream renders again is known as the same.
        # @api private
        def reorderable_attributes
          { "data-reorderable" => "", "id" => tree_id }
        end

        # A group's attributes: a rowgroup named by its heading. In a
        # reorderable tree it stands apart from a row of the tree's
        # written below it, and never from the status row.
        # @api private
        def group_attributes(section)
          attrs = { "role" => "rowgroup", "aria-labelledby" => heading_id(section) }
          attrs["class"] = css(:movable_group) if reorderable
          element_attributes(:group, attrs)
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

        # The grip's attributes, hidden from assistive technology.
        # @api private
        def grip_attributes
          element_attributes(:grip, { "data-slot" => "tree-item-grip", "aria-hidden" => "true" })
        end

        # The attributes of what holds a row's forms and their buttons.
        # @api private
        def moves_attributes
          element_attributes(:moves, { "data-slot" => "tree-item-moves" })
        end

        # A row's form's attributes, for form_with's html:.
        # @api private
        def form_attributes
          { "data-slot" => "tree-item-form", "class" => css(:form) }
        end

        # The hidden field a drag sends its position in, switched off.
        # @api private
        def field_attributes
          { "data-slot" => "tree-item-field", "type" => "hidden", "name" => param, "disabled" => true }
        end

        # The hidden field that names the parent a form's move puts the
        # row under: a row's value, or nothing at the top level.
        # @api private
        def parent_attributes(value)
          { "data-slot" => "tree-item-parent", "type" => "hidden", "name" => parent_param, "value" => value.to_s }
        end

        # The status row's attributes: a row of the grid that is no row of
        # the tree's. It has an id of its own, as every row beside it has:
        # a morph may take an element with none for any row it is looking
        # for, and make that row anew, without what a person did to it.
        # @api private
        def status_attributes
          element_attributes(:status, { "role" => "row", "id" => "#{tree_id}-status" })
        end

        # The status row's cell, which the controller writes in.
        # @api private
        def status_text_attributes
          element_attributes(:status_text, { "role" => "gridcell" })
        end

        # One row's id: by index, or in a reorderable tree from its value,
        # so a row keeps its id wherever a move puts it.
        # @api private
        def row_id(index)
          "#{tree_id}-item-#{reorderable ? row_token(rows[index].value) : index}"
        end

        # One row's label id by index: the row's name, and after their own
        # words its toggle's and its selection box's.
        # @api private
        def label_id(index)
          "#{row_id(index)}-label"
        end

        # The part of a row's id that stands for its value: the value as it
        # is when it is safe in an id, else a digest of it.
        # @api private
        def row_token(value)
          text = value.to_s
          text.match?(/\A[A-Za-z0-9_-]+\z/) ? text : Digest::SHA256.hexdigest(text)[0, 12]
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

        # The server-stable id the row ids derive from: the one given, or
        # one made from key:; else, in a reorderable tree, one made from
        # the label, the same in every render.
        # @api private
        def tree_id
          @tree_id ||= begin
            named = html_attributes["id"].present? || Poetry::Core::StableId.key_token(stable_key)
            from_label = reorderable && !named
            if from_label
              "poetry-tree-#{Digest::SHA256.hexdigest(label.to_s)[0,
                                                                  12]}"
            else
              poetry_instance_id("poetry-tree")
            end
          end
        end

        # One flattened row (built by #flatten below). Three say whether
        # the row is selected, and whether the row showing above it and the
        # one below are too; the last five are a reorderable tree's: where
        # the row's move is sent, the values of the siblings directly
        # above and below it (nil at an edge of its siblings), the value
        # of the row it stands under (nil at the top level) and the value
        # of the row that one stands under.
        # @api private
        Row = Struct.new(
          :text, :value, :href, :level, :posinset, :setsize,
          :expanded, :expandable, :disabled, :hidden, :current, :current_ancestor,
          :selected, :selected_above, :selected_below,
          :url, :above, :below, :under, :over,
          keyword_init: true
        )

        # One move button of a reorderable tree's row: its name, the
        # position and the parent it sends, and whether it is off.
        # @api private
        Move = Data.define(:name, :position, :parent, :disabled)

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
            rows = flatten(group ? group.children : run, level: 1, hidden: false, above: [])
            built << Section.new(group: group, number: groups.index(group), rows: rows,
                                 start: built.sum { |section| section.rows.size })
          end
        end

        # The items as rows, depth first, with their levels, positions and
        # hidden state. above holds the values of the rows an item stands
        # under, the nearest last: each row knows the last of them, and
        # the one before it.
        def flatten(items, level:, hidden:, above:)
          items.flat_map.with_index do |item, index|
            expandable = item.children.any?
            expanded = expandable && item.options.fetch(:expanded, false)
            row = Row.new(
              text: item.options.fetch(:text), value: value_of(item),
              href: item.options[:href], level: level,
              posinset: index + 1, setsize: items.size,
              expanded: expanded, expandable: expandable,
              disabled: item.options.fetch(:disabled, false), hidden: hidden,
              current: item.options.fetch(:current, false), current_ancestor: holds_current?(item),
              url: item.options[:url], above: (value_of(items[index - 1]) if index.positive?),
              below: (value_of(items[index + 1]) if index + 1 < items.size), under: above[-1], over: above[-2]
            )

            [row] + flatten(item.children, level: level + 1, hidden: hidden || !expanded, above: [*above, row.value])
          end
        end

        # An item's value: its value:, or its text. A selecting tree posts
        # the value and a reorderable one names a row by it in a move, so
        # in either an item without one is refused by name.
        def value_of(item)
          given = item.options[:value]
          return given || item.options.fetch(:text) unless given.blank? && (selects? || reorderable)

          raise ArgumentError, "Tree item #{item.options[:text].inspect} needs a value: - #{value_reason}"
        end

        # Why this tree needs a value: of every item: it posts it, or it
        # names a row by it in a move.
        def value_reason
          return "a selecting tree posts each selected row's value" if selects?

          "a move in a reorderable tree names a row by it"
        end

        # A move before or after a sibling, as JSON; nil with no sibling
        # there.
        def beside(side, value)
          { side => value }.to_json unless value.nil?
        end

        # Refuses what a reorderable tree cannot move: an item with no
        # url: to send its move to, and two rows with one value (a move
        # names a row by its value; an item with none is refused as the
        # rows are built).
        def ensure_moves!
          return unless reorderable

          stranded = rows.find { |row| row.url.blank? }
          if stranded
            raise ArgumentError, "Tree item #{stranded.text.inspect} needs a url: - where a reorderable tree sends " \
                                 "the row's move"
          end

          shared, = rows.map { |row| row.value.to_s }.tally.find { |_value, count| count > 1 }
          return unless shared

          raise ArgumentError, "Tree items share the value #{shared.inspect} - in a reorderable tree a move names " \
                               "each row by a value of its own"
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
          marks << :movable if reorderable
          marks.map { |mark| css(mark) }.presence
        end

        private :root_items, :sections, :rows, :selects?, :multiple?, :toggle_at_end?, :selected_count_label,
                :group_attributes, :group_heading_attributes, :heading_id, :row_attributes,
                :toggle_attributes, :checkbox_options, :row_id, :label_id, :label_classes, :tab_stop, :tree_id,
                :messages_json, :place_moves, :level_moves, :move_options, :reorderable_attributes,
                :grip_attributes, :moves_attributes, :form_attributes, :field_attributes, :parent_attributes,
                :status_attributes, :status_text_attributes, :row_token
      end
    end
  end
end
