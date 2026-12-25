# frozen_string_literal: true

module Poetry
  module Ui
    # DataTable family: the sortable, filterable, paginated table plus
    # its URL-state object.
    module DataTable
      # A data table: the composed Table with sortable column headers, a
      # filter box, and Pagination, where sort/filter/page live in the
      # URL as query params - shareable and back-button-correct. Data
      # stays with the host: the controller builds a sanitized State from
      # params, runs its own scope, and hands the page of rows in.
      # Row-level mutation (inline edit, row actions) belongs to reactive
      # components rendered inside cells, never to this component.
      #
      # children: makes it a table whose rows open. Every row is rendered,
      # children too, as a sibling of the others: a row says its depth, and
      # a row under a closed parent is hidden. A parent's first cell holds
      # a chevron button that shows or hides the rows under it in the
      # browser, indented by depth; nothing posts. It stays a table: the
      # button says expanded or collapsed and names its row, and depth is
      # not announced. To keep what a person opened, listen for
      # poetry:data-table:toggle and render expanded: from your store.
      #
      # resizable: true lets a person size the columns: every column's
      # header gets a handle at its end edge (resizable: on a column sizes
      # that column alone, and resizable: false keeps one out). A drag of
      # the handle, or the arrow keys on it, widens or narrows the column
      # between min_size: and max_size: (pixels); the column takes the
      # width and the table scrolls sideways. Widths live in the browser:
      # poetry:table:resize carries them to a host that keeps them.
      #
      # @example A sortable notes table
      #   <%= poetry_data_table(rows: @notes, state: state, total: @pages,
      #                         path: ->(p) { notes_path(**p) }, caption: "Notes") do |t| %>
      #     <% t.with_column("Title", key: :title, sortable: true) { |note| note.title } %>
      #     <% t.with_column("Created", key: :created_at, sortable: true) { |note| note.created_at.to_date } %>
      #   <% end %>
      #
      # @example Folders that open, with the open ones kept by the host
      #   <%= poetry_data_table(rows: @folders, state: state, path: ->(p) { files_path(**p) }, caption: "Files",
      #                         children: ->(entry) { entry.children },
      #                         expanded: ->(entry) { @open.include?(dom_id(entry)) }) do |t| %>
      #     <% t.with_column("Name") { |entry| entry.name } %>
      #     <% t.with_column("Kind") { |entry| entry.kind } %>
      #   <% end %>
      #
      # @example Columns a person sizes, one held between two widths and one kept out
      #   <%= poetry_data_table(rows: @notes, state: state, path: ->(p) { notes_path(**p) }, caption: "Notes",
      #                         resizable: true) do |t| %>
      #     <% t.with_column("Title", key: :title, min_size: 160, max_size: 480) { |note| note.title } %>
      #     <% t.with_column("Author", key: :author) { |note| note.author } %>
      #     <% t.with_column("Created", resizable: false) { |note| note.created_at.to_date } %>
      #   <% end %>
      class Component < Poetry::Core::Component
        # Projected into the registry, llms.txt, and the agent surface.
        AGENT_RULES = [
          "Build State.from_params(params, sortable: [...]) in the controller - NEVER order by raw params; " \
          "the whitelist is what makes state.order_clause injection-safe.",
          "Column cell blocks RETURN the cell content ({ |row| row.title }) - they must not write to the " \
          "template buffer.",
          "Sort/filter/page are URL state over GET links and a GET form. Row mutations (inline edit, row " \
          "actions) belong to poetry-reactive components rendered inside cells - never to this component.",
          "Give the table a caption: - it is the table's accessible purpose.",
          "Rows that hold rows (folders, threads, an outline with columns) take children: on the table - a " \
          "lambda from a row to the rows under it - never a second table in a cell or a chevron of your own: " \
          "every row is rendered, a closed parent's hidden, and the first column gets the chevron button.",
          "Opening and closing is the page's alone. To keep it, listen for poetry:data-table:toggle " \
          "({ id, value, expanded, values }) and render expanded: - a lambda from a row to true or false - " \
          "from what you stored; values names every open row. A row's value is the id selectable: gives it, " \
          "else a record's dom_id, else its place among the rows (\"2-1\").",
          "Columns a person sizes take resizable: true on the table (every column) or on with_column (that " \
          "column; false keeps one out), with min_size: and max_size: in pixels - never a drag handle of your " \
          "own in a header. Widths are the page's alone: poetry:table:resize ({ column, width, widths }) " \
          "carries them, and column is the column's key:, or its label when it has none."
        ].freeze

        # The cell block is a per-row RENDERER, not captured content: it
        # receives each row record (SLOT_BLOCK_YIELDS exempts it from the
        # yieldless contract), and a column cannot exist without one.
        SLOT_BLOCK_YIELDS = { column: "the row record" }.freeze
        # Slots whose block content is required, with the hint the check surfaces.
        SLOT_REQUIRED_CONTENT = { column: "the cell renderer - { |row| ... }" }.freeze

        # The required slots, stated statically so static checks can flag
        # a missing column without rendering.
        REQUIRED_SLOTS = { column: "at least one column" }.freeze

        renders_many :columns,
                     doc: "Columns are DECLARED here and rendered per row by the template. A sortable column's key " \
                          "must be in the state's whitelist - catching drift between the view's columns and the " \
                          "controller's sortable: list at render, not as a silently unsortable header. " \
                          "resizable: sizes the column (true) or keeps it out of a table that is sized (false); " \
                          "min_size: and max_size: hold a sized column between two widths, in pixels.",
                     renders: lambda { |label, key: nil, sortable: false, classes: nil,
                                        resizable: nil, min_size: nil, max_size: nil, &cell|
                       if sortable && !key
                         raise ArgumentError,
                               "DataTable column #{label.inspect}: sortable: true requires a key:"
                       end
                       if sortable && !state.sortable?(key)
                         raise ArgumentError,
                               "DataTable column #{key.inspect} is sortable in the view but missing from the " \
                               "controller's State sortable: whitelist (#{state.sortable.inspect}) - add it there"
                       end
                       raise ArgumentError, "DataTable column #{label.inspect} requires a cell block" unless cell

                       # The column's own word wins over the table's.
                       sized = resizable.nil? ? self.resizable : resizable
                       if (min_size || max_size) && !sized
                         raise ArgumentError,
                               "DataTable column #{label.inspect}: min_size: and max_size: bound a column a person " \
                               "sizes - add resizable: true to the column or to the table"
                       end

                       column_defs << Column.new(label: label, key: key&.to_s, sortable: sortable, classes: classes,
                                                 cell: cell, resizable: sized, min_size: min_size, max_size: max_size)
                       nil
                     }

        # The whole selection surface is selectable?-gated, and the rows that
        # open are tree?-gated: a table given neither wires nothing.
        use_stimulus do
          on :root do
            controller :table_selection, if: :selectable? do
              register
              value :label, from: :selected_count_label
            end
            # Rows that open: the root reads its rows again after a morph.
            controller :table_tree, if: :tree? do
              register
              action :refresh, on: :"turbo:morph-element"
            end
          end
          # A parent row's chevron (children: only).
          on :toggle do
            controller(:table_tree) { action :toggle, on: :click }
          end
          # The boxes are Poetry Checkboxes: each answers a toggle with
          # poetry:checkbox:change on its button, which is what selection hears.
          on :select_all do
            controller :table_selection do
              target :all
              action :toggleAll, on: "poetry:checkbox:change"
            end
          end
          on :row_checkbox do
            controller :table_selection do
              action :press, on: %i[pointerdown keydown]
              action :toggled, on: "poetry:checkbox:change"
            end
          end
          # select_on_row_click: a click on the row's own text toggles its box.
          on :body_row, if: :select_on_row_click do
            controller(:table_selection) { action :rowClick, on: :click }
          end
        end

        option :caption, :string, doc: "The table's accessible purpose, rendered as its <caption>."
        option :empty_text, :string, default: "No results.", doc: "Shown in a full-width row when rows are empty."
        option :filter, :boolean, default: true, doc: "Renders the filter form; false drops the toolbar row."
        option :filter_label, :string, default: "Filter", doc: "The filter input's accessible label."
        option :filter_placeholder, :string, default: "Filter…", doc: "The filter input's placeholder text."
        option :filter_name, :string, default: "q", doc: "The query-param key the filter submits under."
        option :frame, :string,
               doc: "Wrap in a <turbo-frame data-turbo-action=\"advance\"> so hosts with Turbo scope the round trip " \
                    "to the table while the URL still advances. The host response must render the same frame id."
        option :sticky_header, :boolean, default: false,
                                         doc: "Forwarded to the inner Table: sticky_header pins the thead while the " \
                                              "table's scroll container scrolls; container_class caps that " \
                                              "container's height (\"max-h-96\") - without a cap nothing sticks. The " \
                                              "sticky scroll region needs an accessible name (the ScrollArea rule); " \
                                              "scroll_label: falls back to caption:."
        option :container_class, :string,
               doc: "Caps the scroll container's height (e.g. \"max-h-96\") - without a cap the sticky header has " \
                    "nothing to stick inside."
        option :scroll_label, :string, doc: "Accessible name for the sticky scroll region; falls back to caption:."
        option :selectable, ActiveModel::Type::Value.new,
               doc: "Row selection: a lambda mapping each row to its id turns the feature ON - a leading column " \
                    "of Poetry Checkboxes (select-all with a real indeterminate middle state, shift ranges, count " \
                    "announcements) whose native inputs ARE the form value (selection_name[], the row's id when " \
                    "checked). Pair with the action-bar block for bulk actions."
        option :selection_name, :string, default: "selected_ids",
                                         doc: "The checkbox field name; selected row ids post as selection_name[]."
        option :select_on_row_click, :boolean, default: false,
                                               doc: "With selectable:, a click anywhere on a row toggles its " \
                                                    "checkbox (Shift ranges as a Shift click on the box does); a " \
                                                    "click on a link, button, field or other control in the row " \
                                                    "keeps its own job, and the checkbox stays the row's keyboard " \
                                                    "and screen-reader path. ArgumentError without selectable:."
        option :children, ActiveModel::Type::Value.new,
               doc: "Rows that open: a lambda mapping each row to the rows under it turns the feature ON. Every row " \
                    "is rendered, the rows under a closed parent hidden, and a parent's cell in the first column " \
                    "gets a chevron button that shows or hides them in the browser, indented by depth. Nothing " \
                    "posts. Sorting within a level and paging by top-level rows are the query's."
        option :expanded, ActiveModel::Type::Value.new,
               doc: "With children:, a lambda mapping each row to whether it renders open; without it every parent " \
                    "renders closed. A press changes the page alone - listen for poetry:data-table:toggle and " \
                    "render this from your store to keep what was open. ArgumentError without children:."
        option :resizable, :boolean, default: false,
                                     doc: "Columns a person sizes: every column's header gets a handle at its end " \
                                          "edge, which a drag or the arrow keys move (resizable: on with_column " \
                                          "sizes one column, or keeps one out with false). The column takes the " \
                                          "width and the table scrolls sideways; once a column is sized the columns " \
                                          "are fixed and a cell cuts text that no longer fits. Widths are not " \
                                          "stored: poetry:table:resize carries them."

        part "data-table", "Root surface - toolbar, table, and pagination footer stack here"
        part "data-table-toolbar", "The row above the table holding the filter form - " \
                                   "renders unless filter: false"
        part "data-table-filter", "The GET filter form (role=search) - hidden fields carry the " \
                                  "current sort; a new filter resets the page"
        part "table-container", "The composed Table's scroll container - Table renders it, " \
                                "this surface owns where it sits"
        part "data-table-footer", "The Pagination row - renders when total: is more than one page"
        # The selection checkboxes (selectable: only) render INSIDE the
        # composed Table's root, so ownership attributes them to Table
        # (the NumberField-stepper precedent) - prose, not parts. Each is
        # Poetry's Checkbox (button[role=checkbox] + its native input, the
        # theme's cn-checkbox look) with its slot renamed:
        # data-slot="data-table-select-all" is the header box (visual-only;
        # the controller sets it checked, unchecked or indeterminate
        # through the box's own controller); data-slot="data-table-select-row"
        # is one row's box, whose native input is THE form value
        # (selection_name[], value from the selectable: lambda); the
        # controller mirrors aria-selected/data-selected onto rows.
        #
        # The rows that open (children: only) are the Table's too, and prose
        # for the same reason. Each body row carries an id, data-value (its
        # identity: the selectable: id, else a record's dom_id, else its
        # place), data-level and --poetry-table-level (its depth, from 1),
        # data-expanded while it is an open parent, and hidden under a closed
        # one. The first column's cell holds data-slot="data-table-tree-cell"
        # (the indent, read from --poetry-table-level), and in it
        # data-slot="data-table-toggle" on a parent (a button: aria-expanded,
        # named "Expand" or "Collapse" and by the row's content,
        # data-expand-label and data-collapse-label the two words) or
        # data-slot="data-table-toggle-spacer" on a leaf, then
        # data-slot="data-table-tree-label" around the cell's content.
        #
        # A sized column's handle (resizable:) is the Table's own part,
        # data-slot="table-resizer", declared there.

        # The structural collaborators handed in at construction.
        # @api private
        attr_reader :rows, :state, :total

        # Enforces at least one declared column, row-click selection only
        # where there is a selection, and open rows only where rows open,
        # each told apart from the others.
        # @api private
        def before_render
          raise ArgumentError, "DataTable requires at least one with_column" unless columns?
          if select_on_row_click && !selectable?
            raise ArgumentError, "DataTable select_on_row_click: needs selectable: - there is no selection to toggle"
          end

          ensure_tree!
        end

        # The declared columns in order.
        # @api private
        def column_defs
          @column_defs ||= []
        end

        # Attributes for the root surface.

        # Whether row selection is on (selectable: present).
        # @api private
        def selectable?
          selectable.present?
        end

        # The select-all header box: Poetry's Checkbox, visual-only (it
        # submits nothing), wearing the data-table-select-all slot and the
        # controller's all target.
        # @api private
        def select_all_options
          { label: t("poetry.data_table.select_all"), **element_attributes(:select_all, { "class" => nil }) }
        end

        # One row's box: Poetry's Checkbox, whose native input carries THE
        # form value (selection_name[], the selectable: id, nothing when
        # unchecked), wearing the data-table-select-row slot and the row
        # wiring.
        # @api private
        def select_row_options(row)
          {
            name: "#{selection_name}[]", value: selectable.call(row).to_s, unchecked_value: nil,
            label: t("poetry.data_table.select_row"),
            **element_attributes(:select_row, { "class" => nil }, stimulus: :row_checkbox)
          }
        end

        # The localized count-announcement template.
        # @api private
        def selected_count_label = t("poetry.data_table.selected_count")

        # Whether rows open (children: present).
        # @api private
        def tree?
          children.present?
        end

        # The body's rows in the order they render: the rows handed in, and
        # in a table whose rows open each row's children after it, depth
        # first, every one with its depth, its identity and its state.
        # @api private
        def body_rows
          @body_rows ||= tree? ? tree_rows(rows, level: 1, hidden: false, place: []) : plain_rows
        end

        # Attributes for one body row: the Table's row, with the row-click
        # wiring when select_on_row_click: is on, and in a table whose rows
        # open what the row says of itself.
        # @api private
        def body_row_attributes(entry)
          attrs = { "data-slot" => "table-row", "class" => Table::Style.css(:row) }
          attrs.merge!(tree_row_attributes(entry)) if tree?
          element_attributes(attrs, stimulus: :body_row)
        end

        # Whether a column's cells hold the chevron: the first declared
        # column of a table whose rows open. The template writes every other
        # cell at the indent it had before rows could open, out of step with
        # the lines around it: the markup of a table given no children: is
        # held byte for byte, its whitespace too.
        # @api private
        def tree_column?(column)
          tree? && column.equal?(column_defs.first)
        end

        # The wrapper inside a tree cell: it indents its row by depth.
        # @api private
        def tree_cell_attributes
          element_attributes(:tree_cell)
        end

        # A parent row's chevron: a button that says whether its row is open,
        # named by its own word (Expand or Collapse, which the controller
        # moves between the two it is given here) and by the row's content -
        # "Collapse Documents".
        # @api private
        def toggle_attributes(entry)
          id = row_id(entry)
          attrs = {
            "type" => "button", "id" => "#{id}-toggle",
            "aria-expanded" => entry.expanded.to_s,
            "aria-label" => entry.expanded ? t("poetry.data_table.collapse") : t("poetry.data_table.expand"),
            "aria-labelledby" => "#{id}-toggle #{id}-label",
            "data-expand-label" => t("poetry.data_table.expand"),
            "data-collapse-label" => t("poetry.data_table.collapse")
          }
          element_attributes(:toggle, attrs)
        end

        # A leaf's spacer: the chevron's footprint, so the content of a row
        # with no chevron lines up with the content of one that has it.
        # @api private
        def toggle_spacer_attributes
          element_attributes(:toggle_spacer, { "aria-hidden" => "true" })
        end

        # The wrapper around a tree cell's content, which names the row's
        # chevron after its word.
        # @api private
        def tree_label_attributes(entry)
          element_attributes(:tree_label, { "id" => "#{row_id(entry)}-label" })
        end

        # Whether any column is sized: the table inside then runs the handles.
        # @api private
        def resizes?
          column_defs.any?(&:resizable)
        end

        # A sized column's handle, as the Table writes one: named after the
        # column's label, with the column's bounds, and called in the resize
        # event by the column's key:, or by its label when it has none.
        # @api private
        def resizer_attributes(column)
          Table::Component.resizer_attributes(label: column.label, column: column.key || column.label,
                                              min_size: column.min_size, max_size: column.max_size)
        end

        # Builds a URL for the given state params via the path: lambda.
        # @api private
        def path_for(params)
          @path.call(params)
        end

        # th attributes: the Table head classes plus aria-sort on the
        # actively sorted column (the APG announcement mechanism - one
        # column at a time).
        # @api private
        def head_attributes(column)
          attrs = { "data-slot" => "table-head", class: merge_classes(Table::Style.css(:head), column.classes) }
          if column.sortable && state.sorted_by?(column.key)
            attrs["aria-sort"] = state.dir == "asc" ? "ascending" : "descending"
          end
          attrs
        end

        # td attributes for one column's cells.
        # @api private
        def cell_attributes(column)
          { "data-slot" => "table-cell", class: merge_classes(Table::Style.css(:cell), column.classes) }
        end

        # The sort affordance: a ghost Button-styled LINK to the toggled
        # ordering (a real href - keyboard, middle-click, and share all work).
        # @api private
        def sort_link_options(column)
          {
            tag: :a, href: path_for(state.toggle_params(column.key)),
            variant: :ghost, size: :sm, class: Style.css(:sort_link),
            data: { slot: "data-table-sort" }
          }
        end

        # The header glyph for a column's current sort state.
        # @api private
        def sort_icon(column)
          return :"arrow-up-down" unless state.sorted_by?(column.key)

          state.dir == "asc" ? :"arrow-up" : :"arrow-down"
        end

        # The filter input's id (the label's for= target).
        # @api private
        def filter_id
          "#{table_id}-filter"
        end

        # The filter form's action is the bare collection URL; the current
        # sort rides hidden fields and the page deliberately resets (a new
        # filter is a new list).
        # @api private
        def filter_form_action
          path_for({})
        end

        # Whether the pagination footer renders (total: > 1 page).
        # @api private
        def pagination?
          total.present? && total > 1
        end

        # A declared column: header label, the whitelisted sort key, the
        # cell block (called per row, returns the cell content), whether a
        # person sizes it, and between which two widths.
        # @api private
        Column = Data.define(:label, :key, :sortable, :classes, :cell, :resizable, :min_size, :max_size)

        # One body row of a table whose rows do not open, as the template
        # renders it: the row handed in.
        # @api private
        PlainRow = Data.define(:row)

        # One body row of a table whose rows open: the row handed in, its
        # depth (from 1), its identity (value: what the toggle event names
        # it by; token: the same, fit for an id), whether it holds rows,
        # whether it renders open, and whether a closed row above hides it.
        # @api private
        BodyRow = Data.define(:row, :level, :value, :token, :expandable, :expanded, :hidden)

        private

        # rows/state/path/total are structural collaborators, not typed
        # options (see Pagination's path: for the precedent).
        def initialize(rows:, state:, path:, total: nil, **)
          super(**)
          @rows = rows
          @state = state
          @path = path
          @total = total
        end

        # The class values joined, nils dropped.
        def merge_classes(*values)
          values.compact.join(" ")
        end

        # The server-stable id the filter's and the rows' ids derive from.
        def table_id
          @table_id ||= poetry_instance_id("poetry-data-table")
        end

        # Refuses expanded: on a table whose rows do not open, and, on one
        # whose rows do, two rows the page could not tell apart.
        def ensure_tree!
          unless tree?
            return if expanded.blank?

            raise ArgumentError, "DataTable expanded: needs children: - there are no rows to open"
          end

          shared, = body_rows.map(&:token).tally.find { |_token, count| count > 1 }
          return unless shared

          raise ArgumentError, "DataTable rows share the id #{shared.inspect} - a table whose rows open tells " \
                               "them apart by the id selectable: gives each, or by the record"
        end

        # The rows of a table whose rows do not open: the rows handed in.
        def plain_rows
          rows.map { |row| PlainRow.new(row) }
        end

        # The rows of a table whose rows open, depth first: each row, then
        # the rows under it. place is the row's path of positions, counted
        # from one. A row with no rows under it never renders open, and
        # every row under a closed one is hidden, however deep.
        def tree_rows(list, level:, hidden:, place:)
          list.each_with_index.flat_map do |row, index|
            here = place + [index + 1]
            under = children.call(row).to_a
            open = under.any? && opens?(row)
            value = row_value(row, here)
            entry = BodyRow.new(row: row, level: level, value: value, token: row_token(value, here),
                                expandable: under.any?, expanded: open, hidden: hidden)
            [entry] + tree_rows(under, level: level + 1, hidden: hidden || !open, place: here)
          end
        end

        # Whether expanded: says a row renders open.
        def opens?(row)
          return false if expanded.blank?

          expanded.call(row) ? true : false
        end

        # A row's identity, which the toggle event names it by: the id
        # selectable: gives it, else a record's dom_id, else its place among
        # the rows ("2-1": the first row under the second).
        def row_value(row, place)
          given = selectable.call(row).to_s if selectable?
          given = Poetry::Core::StableId.key_token(row) if given.blank? && row.respond_to?(:to_model)
          given.presence || place.join("-")
        end

        # A row's identity as part of an id: lowercase words and dashes. A
        # value with nothing an id can hold falls back to the row's place.
        def row_token(value, place)
          value.parameterize.presence || place.join("-")
        end

        # One body row's id, in a table whose rows open: a morph follows the
        # row by it, and the chevron's and the content's ids derive from it.
        def row_id(entry)
          "#{table_id}-row-#{entry.token}"
        end

        # What a row of a table whose rows open says of itself: its id, its
        # identity, its depth (as an attribute, and as the variable the
        # indent reads), that it is an open parent, and that it is hidden.
        def tree_row_attributes(entry)
          attrs = {
            "id" => row_id(entry), "data-value" => entry.value, "data-level" => entry.level,
            "style" => "--poetry-table-level: #{entry.level}"
          }
          attrs["data-expanded"] = "" if entry.expanded
          attrs["hidden"] = "" if entry.hidden
          attrs
        end

        private :column_defs, :selectable?, :select_all_options, :select_row_options, :body_row_attributes
        private :selected_count_label, :path_for, :head_attributes, :cell_attributes, :sort_link_options, :sort_icon
        private :filter_id, :filter_form_action, :pagination?
        private :tree?, :body_rows, :tree_column?, :tree_cell_attributes, :toggle_attributes, :toggle_spacer_attributes
        private :tree_label_attributes, :resizes?, :resizer_attributes
      end
    end
  end
end
