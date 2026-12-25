# data_table - poetry data components

Contracts generated from the registry. `RULE` lines are constraints,
not suggestions. Options are keywords; content is the block.

## data_table (`poetry_data_table`)

A table with sorting, row selection, and sticky headers.

Class: Poetry::Ui::DataTable::Component - BEM block `poetry-ui-data_table`.
Slot REQUIRED: with_column (at least one column) - a call without it raises.
- `caption:` (string) - The table's accessible purpose, rendered as its <caption>.
- `children:` (any) - Rows that open: a lambda mapping each row to the rows under it turns the feature ON. Every row is rendered, the rows under a closed parent hidden, and a parent's cell in the first column gets a chevron button that shows or hides them in the browser, indented by depth. Nothing posts. Sorting within a level and paging by top-level rows are the query's.
- `container_class:` (string) - Caps the scroll container's height (e.g. "max-h-96") - without a cap the sticky header has nothing to stick inside.
- `empty_text:` (string) - default "No results." - Shown in a full-width row when rows are empty.
- `expanded:` (any) - With children:, a lambda mapping each row to whether it renders open; without it every parent renders closed. A press changes the page alone - listen for poetry:data-table:toggle and render this from your store to keep what was open. ArgumentError without children:.
- `filter:` (boolean) - default true - Renders the filter form; false drops the toolbar row.
- `filter_label:` (string) - default "Filter" - The filter input's accessible label.
- `filter_name:` (string) - default "q" - The query-param key the filter submits under.
- `filter_placeholder:` (string) - default "Filter…" - The filter input's placeholder text.
- `frame:` (string) - Wrap in a <turbo-frame data-turbo-action="advance"> so hosts with Turbo scope the round trip to the table while the URL still advances. The host response must render the same frame id.
- `resizable:` (boolean) - default false - Columns a person sizes: every column's header gets a handle at its end edge, which a drag or the arrow keys move (resizable: on with_column sizes one column, or keeps one out with false). The column takes the width and the table scrolls sideways; once a column is sized the columns are fixed and a cell cuts text that no longer fits. Widths are not stored: poetry:table:resize carries them.
- `scroll_label:` (string) - Accessible name for the sticky scroll region; falls back to caption:.
- `select_on_row_click:` (boolean) - default false - With selectable:, a click anywhere on a row toggles its checkbox (Shift ranges as a Shift click on the box does); a click on a link, button, field or other control in the row keeps its own job, and the checkbox stays the row's keyboard and screen-reader path. ArgumentError without selectable:.
- `selectable:` (any) - Row selection: a lambda mapping each row to its id turns the feature ON - a leading column of Poetry Checkboxes (select-all with a real indeterminate middle state, shift ranges, count announcements) whose native inputs ARE the form value (selection_name[], the row's id when checked). Pair with the action-bar block for bulk actions.
- `selection_name:` (string) - default "selected_ids" - The checkbox field name; selected row ids post as selection_name[].
- `sticky_header:` (boolean) - default false - Forwarded to the inner Table: sticky_header pins the thead while the table's scroll container scrolls; container_class caps that container's height ("max-h-96") - without a cap nothing sticks. The sticky scroll region needs an accessible name (the ScrollArea rule); scroll_label: falls back to caption:.
Slots: columns (Columns are DECLARED here and rendered per row by the template. A sortable column's key must be in the state's whitelist - catching drift between the view's columns and the controller's sortable: list at render, not as a silently unsortable header. resizable: sizes the column (true) or keeps it out of a table that is sized (false); min_size: and max_size: hold a sized column between two widths, in pixels.; many; with_column REQUIRES a content block (the cell renderer - { |row| ... })).
- PART `data-table` - Root surface - toolbar, table, and pagination footer stack here
- PART `data-table-toolbar` - The row above the table holding the filter form - renders unless filter: false
- PART `data-table-filter` - The GET filter form (role=search) - hidden fields carry the current sort; a new filter resets the page
- PART `table-container` - The composed Table's scroll container - Table renders it, this surface owns where it sits
- PART `data-table-footer` - The Pagination row - renders when total: is more than one page
In blocks: `action-bar` - for a screen, start from the block (MCP compose/describe_block, or `bin/rails g poetry:block`), not from scratch.
- WIRING root: `poetry--core--table-selection` (if selectable?) registers; values label | `poetry--core--table-tree` (if tree?) registers; actions refresh on turbo:morph-element
- WIRING toggle: `poetry--core--table-tree` actions toggle on click
- WIRING select_all: `poetry--core--table-selection` actions toggleAll on poetry:checkbox:change; targets all
- WIRING row_checkbox: `poetry--core--table-selection` actions press on pointerdown/keydown, toggled on poetry:checkbox:change
- WIRING body_row (if select_on_row_click): `poetry--core--table-selection` actions rowClick on click
- RULE: Build State.from_params(params, sortable: [...]) in the controller - NEVER order by raw params; the whitelist is what makes state.order_clause injection-safe.
- RULE: Column cell blocks RETURN the cell content ({ |row| row.title }) - they must not write to the template buffer.
- RULE: Sort/filter/page are URL state over GET links and a GET form. Row mutations (inline edit, row actions) belong to poetry-reactive components rendered inside cells - never to this component.
- RULE: Give the table a caption: - it is the table's accessible purpose.
- RULE: Rows that hold rows (folders, threads, an outline with columns) take children: on the table - a lambda from a row to the rows under it - never a second table in a cell or a chevron of your own: every row is rendered, a closed parent's hidden, and the first column gets the chevron button.
- RULE: Opening and closing is the page's alone. To keep it, listen for poetry:data-table:toggle ({ id, value, expanded, values }) and render expanded: - a lambda from a row to true or false - from what you stored; values names every open row. A row's value is the id selectable: gives it, else a record's dom_id, else its place among the rows ("2-1").
- RULE: Columns a person sizes take resizable: true on the table (every column) or on with_column (that column; false keeps one out), with min_size: and max_size: in pixels - never a drag handle of your own in a header. Widths are the page's alone: poetry:table:resize ({ column, width, widths }) carries them, and column is the column's key:, or its label when it has none.
