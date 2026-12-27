# table - poetry data components

Contracts generated from the registry. `RULE` lines are constraints,
not suggestions. Options are keywords; content is the block.

## table (`poetry_table`)

A semantic table for rows and columns of data.

Class: Poetry::Ui::Table::Component - BEM block `poetry-ui-table`.
Content block REQUIRED (the table sections (poetry_table_* helpers)) - a blockless call raises.
- `container_class:` (string) - Extra classes for the scroll container - e.g. "max-h-96" to cap its height.
- `resizable:` (boolean) - default false - Lets a person size the columns whose heads hold poetry_table_resizer: a drag of the handle or the arrow keys on it. The column takes the width and the table scrolls sideways; once a column is sized the columns are fixed and a cell cuts text that no longer fits. Widths are not stored: poetry:table:resize carries them.
- `scroll_label:` (string) - The scroll region's accessible name, required with sticky_header: a scrollable region a keyboard can't reach fails WCAG (axe scrollable-region-focusable), and a focusable region needs a name.
- `sticky_header:` (boolean) - default false - Pins the <thead> while the container scrolls; needs a height cap (container_class:) to take effect, and requires scroll_label:.
- PART `table` - The semantic <table> element itself - the root the part helpers compose into
- PART `table-caption` - The <caption> (poetry_table_caption) - the table's accessible purpose
- PART `table-header` - The <thead> (poetry_table_header) holding the column-header row
- PART `table-body` - The <tbody> (poetry_table_body) holding the data rows
- PART `table-footer` - The <tfoot> (poetry_table_footer) - totals/summary rows
- PART `table-row` - A <tr> (poetry_table_row) in any section | states: data-selected (the row is marked selected (presence attribute, no value) - the theme tints it)
- PART `table-head` - A column header <th> (poetry_table_head)
- PART `table-cell` - A data <td> (poetry_table_cell)
- PART `table-resizer` - A column's handle (poetry_table_resizer, in a table with resizable: true): a focusable role=separator at the end edge of its header cell, named "Resize" and its column. aria-valuenow is the column's width in pixels and aria-valuetext the same in words, both written by the controller (the server renders the floor until it has read the column); aria-valuemin and aria-valuemax are the bounds, or the width itself while the column is drawn outside them | states: data-resizing (the handle is held by a pointer (from the press to the release)); data-column (the handle names its column (column:) - the name the resize event calls it by); data-min-size (min_size: is given - the narrowest the column goes, in pixels (48 without it)); data-max-size (max_size: is given - the widest the column goes, in pixels (800 without it))
In blocks: `dashboard`, `data-index` - for a screen, start from the block (MCP compose/describe_block, or `bin/rails g poetry:block`), not from scratch.
- WIRING root (if resizable): `poetry--core--table-resize` registers; values text; actions keep on turbo:before-morph-attribute, refresh on turbo:morph-element
- WIRING resizer: `poetry--core--table-resize` actions dragStart on pointerdown, dragMove on pointermove, dragEnd on pointerup/pointercancel, keydown on keydown, reset on dblclick
- RULE: Compose the table with the part helpers (poetry_table_header/_body/_row/_head/_cell) - they carry the data-slot + classes onto real thead/tbody/tr/th/td.
- RULE: A column header is poetry_table_head (a <th>); a data cell is poetry_table_cell (a <td>).
- RULE: Mark a selected row with data-selected on poetry_table_row - never a bespoke highlight class.
- RULE: sticky_header: true pins the thead while the container scrolls - it only scrolls once container_class: caps the height ("max-h-96"); without a cap nothing sticks.
- RULE: sticky_header requires scroll_label: - the container becomes a focusable scroll region (tabindex=0 + role=region) and a keyboard-reachable region needs a name (the ScrollArea rule).
- RULE: Columns a person sizes take resizable: true on the table and poetry_table_resizer(label:) inside each head of the FIRST header row that can be sized - never a drag handle of your own: the helper writes a focusable separator with the keys, and the bounds from min_size: and max_size: (pixels).
- RULE: Widths are the page's alone. To keep them, give each resizer a column: name and listen for poetry:table:resize ({ column, width, widths }); widths holds every named column's width.
- TROUBLE: A table in a narrow column scrolls sideways instead of wrapping its text. FIX: Cells keep their text on one line (`whitespace-nowrap`), which suits prices, dates and buttons. Give the cells that hold prose `class: "whitespace-normal"`, and fold a secondary fact into a note under the main one rather than adding a column.
- TROUBLE: A column's handle is drawn and takes focus, but dragging it or pressing an arrow key does nothing. FIX: The handles are run by the table: pass `resizable: true` to `poetry_table` (or to `poetry_data_table`, or to the column). Without it the table carries no controller.
